"""Run from the module root. Usage: python tools/verify.py js|native"""
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile

from aspose.email_foss import msg
from preview_samples import check_previews
from sample import BODY, FILES, SUBJECT, build
from rtf_cases import verify_rtf


def run(target, *args, error=None, package="cmd/moonmsg", expected_status=0):
    command = ["moon", "run", package, "--target", target, "--", *map(str, args)]
    result = subprocess.run(command, capture_output=True, encoding="utf-8")
    if error is not None:
        assert result.returncode != 0 and error in result.stdout, (result.stdout, result.stderr)
        return
    assert result.returncode == expected_status, (result.stdout, result.stderr)
    return json.loads(result.stdout)


def index_and_extract(target, folder, path, payloads):
    with msg.MapiMessage.from_file(str(path)) as reference:
        email = reference.to_email_message()
        assert str(email["Subject"]) == SUBJECT
        assert email.get_body(preferencelist=("plain",)).get_content().rstrip("\r\n") == BODY
        parts = list(email.iter_attachments())
        assert [part.get_payload(decode=True) for part in parts] == payloads
        expected = {
            "mail": {
                "message_class": "IPM.Note", "subject": str(email["Subject"]),
                "sender_name": email["From"].addresses[0].display_name,
                "sender_address": email["From"].addresses[0].addr_spec,
                "recipients": [
                    {"kind": k.lower(), "name": a.display_name, "address": a.addr_spec}
                    for k in ("To", "Cc") for a in email[k].addresses
                ],
                "text": BODY, "has_html": False, "has_rtf": False,
            },
            "attachments": [
                {"filename": part.get_filename(), "media_type": part.get_content_type(),
                 "output": f"part-{i}.bin", "size": len(data),
                 "sha256": hashlib.sha256(data).hexdigest()}
                for i, (part, data) in enumerate(zip(parts, payloads))
            ],
        }
    assert run(target, "inspect", path) == expected
    dest = folder / "export"
    assert run(target, "extract", path, dest) == expected
    assert json.loads((dest / "manifest.json").read_text(encoding="utf-8")) == expected
    for i, data in enumerate(payloads):
        assert (dest / f"part-{i}.bin").read_bytes() == data
    existing = dest / "part-0.bin"
    existing.write_bytes(b"keep my edits")
    run(target, "extract", path, dest, error="output directory must be new")
    assert existing.read_bytes() == b"keep my edits"


def run_cases(target, root):
    verify_rtf(run, target, root)
    check_previews(run, target, root)
    verify_encodings(target, root)
    small = root / "small"
    index_and_extract(target, small, build(small), FILES)
    large = root / "large"
    data = [b"s" * 4095, b"r" * 4096, b"x" * 8600]
    index_and_extract(target, large, build(large, data), data)
    path = root / "independent.msg"
    second = msg.MapiMessage.create("Receipt", "")
    second.add_recipient("audit@example.test", display_name="Audit", recipient_type=3)
    second.add_attachment("../report.csv", b"", mime_type="text/csv")
    second.save(str(path))
    exported = root / "separate"
    report = run(target, "extract", path, exported)
    assert report["mail"]["recipients"] == [{"kind":"bcc", "name":"Audit", "address":"audit@example.test"}]
    assert report["attachments"][0]["filename"] == "../report.csv"
    assert (exported / "part-0.bin").read_bytes() == b""
    assert not (root / "report.csv").exists()
    second.add_embedded_message_attachment(msg.MapiMessage.create("Forwarded", "Nested"))
    second.save(str(path))
    forwarded = root / "forwarded"
    child, = run(target, "extract", path, forwarded)["embedded"]
    assert (child["index"], child["output"]) == (1, "mail-1")
    assert child["message"]["mail"]["subject"] == "Forwarded"
    assert child["message"]["mail"]["text"] == "Nested"
    manifest = forwarded / "mail-1/manifest.json"
    assert json.loads(manifest.read_bytes()) == child["message"]
    assert (forwarded / "part-0.bin").read_bytes() == b""
    path.write_bytes(b"From: a@example.test\r\nSubject: Text mail\r\n\r\nHi\r\n")
    run(target, "inspect", path, error="expected binary")
    path.write_bytes((small / "invoice.msg").read_bytes()[:-1])
    run(target, "inspect", path, error="truncated sector")
    good = small / "invoice.msg"
    index = run(target, good, package="examples/index")
    assert index == {"title": SUBJECT, "body": BODY, "contacts": [
        {"kind": "to", "name": "Desk", "address": "desk@example.test"},
        {"kind": "cc", "name": "Archive", "address": "archive@example.test"}]}
    rows = run(target, "inventory", path, good, expected_status=1)
    assert [row["path"] for row in rows] == [str(path), str(good)]
    assert "truncated sector" in rows[0]["error"]
    assert rows[1]["result"] == run(target, "inspect", good)


def verify_encodings(target, root):
    # Independent input bytes from Python's codecs. This writer otherwise
    # defaults to CP1252 for string-valued STRING8 properties.
    path = root / "legacy.msg"
    markup = "<p>原件 €</p>"
    for page, codec, title in [
        (28591, "latin-1", "Café £"), (20127, "ascii", "Archive"), (1250, "cp1250", "Łódź"), (1251, "cp1251", "Письмо"),
        (1252, "cp1252", "Résumé €"), (1253, "cp1253", "Αθήνα"),
        (1254, "cp1254", "Iğdır"), (1255, "cp1255", "שלום"),
        (1256, "cp1256", "بريد"), (1257, "cp1257", "Rīga"),
        (1258, "cp1258", "Đông"), (932, "cp932", "添付"),
        (936, "gbk", "收件箱"), (949, "cp949", "메일"),
        (950, "cp950", "郵件"), (54936, "gb18030", "郵件😀"),
        (65001, "utf-8", "📬"),
    ]:
        mail = msg.MapiMessage.create(unicode_strings=False)
        mail.set_property(0x3FFD, 3, page)
        mail.set_property(0x0037, 0x1E, title.encode(codec))
        mail.set_property(0x1000, 0x1E, title.encode(codec))
        mail.set_property(0x3FDE, 3, 65001)
        mail.set_property(0x1013, 0x0102, markup.encode("utf-8"))
        # The writer encodes child display names as CP1252. Supply a
        # reversible carrier for the CP1251 case to check inheritance.
        child = "Тест" if page == 1251 else "archive"
        carrier = child.encode(codec).decode("cp1252")
        mail.add_recipient("audit@example.test", display_name=carrier)
        mail.add_attachment(carrier + ".txt", b"archive")
        mail.save(str(path))
        result = run(target, "inspect", path)
        env = result["mail"]
        assert (env["subject"], env["text"], env["html"], env["has_html"]) == (title, title, markup, True), (page, env)
        assert env["recipients"][0]["name"] == child and result["attachments"][0]["filename"] == child + ".txt", page

    html_only = msg.MapiMessage.create("HTML")
    html_only.properties.remove(0x1000)
    html_only.set_property(0x3FDE, 3, 936)
    html_only.set_property(0x1013, 0x0102, "<p>附件</p>".encode("gbk"))
    html_only.save(str(path))
    env = run(target, "inspect", path)["mail"]
    assert env.get("text") is None and env["html"] == "<p>附件</p>"
    assert run(target, path, package="examples/index")["html"] == env["html"]
    html_only.set_property(0x1013, 0x0102, markup.encode("utf-8-sig"))
    html_only.save(str(path))
    assert run(target, "inspect", path)["mail"]["html"] == markup
    html_only.properties.remove(0x1013)
    html_only.set_property(0x1013, 0x1F, markup)
    html_only.save(str(path))
    assert run(target, "inspect", path)["mail"]["html"] == markup
    legacy_html = msg.MapiMessage.create(unicode_strings=False)
    legacy_html.properties.remove(0x3FFD)
    legacy_html.set_property(0x1013, 0x1E, "<p>café €</p>".encode("cp1252"))
    legacy_html.save(str(path))
    assert run(target, "inspect", path)["mail"]["html"] == "<p>café €</p>"
    for codec, bom in [("utf-16le", b"\xff\xfe"), ("utf-16be", b"\xfe\xff")]:
        html_only.properties.remove(0x1013)
        html_only.set_property(0x1013, 0x0102, bom + markup.encode(codec))
        html_only.save(str(path))
        assert run(target, "inspect", path)["mail"]["html"] == markup
    mail.set_property(0x3FFD, 3, 99999)
    mail.save(str(path))
    run(target, "inspect", path, error="code page 99999")


if __name__ == "__main__":
    if not __debug__:
        sys.exit("Assertions must be enabled")
    target = sys.argv[1]
    if target not in ("native", "js"):
        sys.exit("Expected native or js")
    with tempfile.TemporaryDirectory() as tmp:
        run_cases(target, Path(tmp))
    print(f"{target}: both writers, 17 code pages, HTML forms, addressing, stream boundaries, export and rejection checks passed.")
