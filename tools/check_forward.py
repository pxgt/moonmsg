"""Independent expectations for forwarded messages, output trees and bad inputs."""
import argparse
import hashlib
import json
from pathlib import Path
import struct
import sys
import os
import tempfile

from aspose.email_foss.cfb.writer import CFBWriter, CFBDocument
from forward import build, member, branch, CHILD, PROPS, FILES, RTFS
from rtf_cases import VISIBLE
from verify import run


def expected():
    def node(title, folder, slots, children=(), plain=None, html=None, rich=None, contacts=()):
        mail = dict(message_class="IPM.Note", subject=title, recipients=list(contacts),
                    has_html=html is not None, has_rtf=rich is not None)
        for k, body in [("text", plain), ("html", html), ("rtf_text", rich)]:
            if body is not None:
                mail[k] = body
        attachments = []
        for i in slots:
            path = f"part-{i}.bin"
            data = FILES[folder + path]
            attachments.append(dict(filename="report.csv", output=path, media_type="text/csv",
                                    size=len(data), sha256=hashlib.sha256(data).hexdigest()))
        obj = dict(mail=mail, attachments=attachments)
        if children:
            obj["embedded"] = [dict(index=i, filename="request.msg", media_type="message/rfc822",
                                    output=f"mail-{i}", message=child) for i, child in children]
        return obj

    inner = node("Тест", "mail-1/mail-1/", [0], html="<p>附件</p>")
    ticket = node("工单", "mail-1/", [0, 2], [(1, inner)], rich=VISIBLE, contacts=[
        dict(kind="cc", name="Audit", address="audit@example.test")])
    reply = node("Reply", "mail-3/", [0], plain="Plain reply", html="<p>Reply</p>", rich="Also rich")
    return node("Cover", "", [0, 2], [(1, ticket), (3, reply)], plain="Route to support", contacts=[
        dict(kind="to", name="Desk", address="desk@example.test")])


def as_index(report):
    mail = report["mail"]
    text = mail.get("text")
    body = text if text is not None and text.strip() else mail.get("rtf_text", text)
    obj = dict(title=mail["subject"], contacts=mail["recipients"], body=body)
    if "html" in mail:
        obj["html"] = mail["html"]
    if "embedded" in report:
        obj["embedded"] = [dict(index=e["index"], message=as_index(e["message"])) for e in report["embedded"]]
    return obj


def verify_tree(dest, report):
    manifests = {}

    def visit(prefix, current):
        manifests[prefix + "manifest.json"] = current
        for child in current.get("embedded", []):
            visit(prefix + child["output"] + "/", child["message"])

    visit("", report)
    actual = {f.relative_to(dest).as_posix(): f.read_bytes() for f in dest.rglob("*") if f.is_file()}
    assert actual.keys() == FILES.keys() | RTFS.keys() | manifests.keys(), actual.keys()
    for f, value in {**FILES, **RTFS}.items():
        assert actual[f] == value, f
    for f, obj in manifests.items():
        assert json.loads(actual[f].decode("utf8")) == obj, f


def check_rollback(target, work, source):
    # Force an actual write error after parent files have been created.
    # Linux limits a whole path to 4096 bytes even with short components.
    if not sys.platform.startswith("linux"):
        return
    parent = work.resolve()
    limit = os.pathconf(parent, "PC_PATH_MAX")
    if limit != 4096:
        return
    while len(os.fsencode(parent)) + 201 < limit - 100:
        parent /= "d" * 199
        parent.mkdir()
    remaining = limit - 23 - len(os.fsencode(parent)) - 1
    if remaining > 240:
        parent /= "q" * 149
        parent.mkdir()
        remaining -= 150
    dest = parent / ("r" * remaining)
    assert len(os.fsencode(dest / "mail-1/body.rtf")) < limit
    assert len(os.fsencode(dest / "mail-1/mail-1/part-0.bin")) >= limit
    sibling = parent / "keep"
    sibling.write_bytes(b"preserve")
    run(target, "extract", source, dest, error="moonmsg:")
    assert not dest.exists() and sibling.read_bytes() == b"preserve"
    print(target, "nested write failure rolled back, adjacent file retained")


def check_depth(target, work):
    from aspose.email_foss import msg
    from forward import forward
    from copy import deepcopy

    path = work / "depth.msg"
    root = msg.MapiMessage.create("Outer", "Body")
    forward(root, msg.MapiMessage.create("Inner", "Text"))
    root.save(str(path))
    doc = CFBDocument.from_file(path)
    original = member(branch(doc.root, 0), CHILD)
    current = original
    wrapper = deepcopy(doc.root)
    template = deepcopy(original)
    # Grow one branch from an independent wrapper with one attachment.
    for depth in range(2, 34):
        deeper = deepcopy(template)
        current.children = [deepcopy(c) for c in wrapper.children
                            if not c.name.lower().startswith("__nameid")]
        slot = branch(current, 0)
        slot.children.remove(member(slot, CHILD))
        slot.children.append(deeper)
        current = deeper
        if depth == 32:
            path.write_bytes(CFBWriter.to_bytes(doc))
            report = run(target, "inspect", path)
            for _ in range(32):
                child, = report["embedded"]
                report = child["message"]
            assert report["mail"]["subject"] == "Inner"
    path.write_bytes(CFBWriter.to_bytes(doc))
    dest = work / "depth-limit"
    run(target, "extract", path, dest, error="more than 32 embedded message levels")
    assert not dest.exists()
    print(target, "32 embedded levels accepted, 33 refused")


def exercise(target, work):
    good = expected()
    for major, standard in [(3, False), (3, True), (4, True)]:
        path = work / f"mail-{major}-{standard}.msg"
        build(path, major, standard)
        source = path.read_bytes()
        assert struct.unpack_from("<HHH", source, 26) == (major, 65534, 9 if major == 3 else 12)
        if major == 4:
            assert struct.unpack_from("<I", source, 40)[0] > 1
        assert run(target, "inspect", path) == good
        assert run(target, path, package="examples/index") == as_index(good)
        dest = path.with_suffix(".export")
        assert run(target, "extract", path, dest) == good
        verify_tree(dest, good)
        run(target, "extract", path, dest, error="output directory must be new")
        verify_tree(dest, good)
        assert path.read_bytes() == source
        print(target, f"v{major} / {24 if standard else 32}-byte embedded header:",
              "4 messages, 6 files, 2 RTF originals and 4 manifests verified")

    check_rollback(target, work, path)
    check_depth(target, work)

    def reject(label, raw, detail):
        bad = work / (label + ".msg")
        output = work / label
        bad.write_bytes(raw)
        run(target, "extract", bad, output, error=detail)
        assert not output.exists()
        return bad

    broken = bytearray(source)
    struct.pack_into("<I", broken, 40, 1)
    reject("wrong-directory-size", broken, "directory sector count")
    doc = CFBDocument.from_file(path)
    ticket = member(branch(doc.root, 1), CHILD)
    grandparent = branch(ticket, 1)
    grandparent.children.remove(member(grandparent, CHILD))
    bad = reject("missing-child", CFBWriter.to_bytes(doc), "part 1/part 1: expected only an embedded")
    doc = CFBDocument.from_file(path)
    table = member(branch(doc.root, 3), PROPS)
    raw = bytearray(table.data)
    offset, = [i for i in range(8, len(raw), 16) if struct.unpack_from("<I", raw, i)[0] == 0x37050003]
    struct.pack_into("<I", raw, offset + 8, 6)
    table.data = bytes(raw)
    other = reject("unsupported", CFBWriter.to_bytes(doc), "part 3: attachment method 6")
    doc = CFBDocument.from_file(path)
    storage = member(branch(doc.root, 1), CHILD)
    storage.children.remove(branch(storage, 2))
    reject("lost-file", CFBWriter.to_bytes(doc), "part 1/recipient or attachment count")
    rows = run(target, "inventory", path, bad, other, path, expected_status=1)
    assert [r["path"] for r in rows] == list(map(str, (path, bad, other, path)))
    assert rows[0]["result"] == rows[3]["result"] == good
    assert "part 1/part 1" in rows[1]["error"] and "part 3" in rows[2]["error"]
    print(target, "malformed directory count, missing children, unsupported attachment and batch recovery passed")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", choices=["js", "native"])
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as root:
        exercise(args.target, Path(root))
