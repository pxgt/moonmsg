"""Run from the module root. Usage: python tools/verify.py js|native"""
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile

from aspose.email_foss import msg
from sample import BODY, FILES, SUBJECT, build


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
    refused = root / "refused"
    run(target, "extract", path, refused, error="by-value")
    assert not refused.exists()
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


if __name__ == "__main__":
    if not __debug__:
        sys.exit("Assertions must be enabled")
    target = sys.argv[1]
    if target not in ("native", "js"):
        sys.exit("Expected native or js")
    with tempfile.TemporaryDirectory() as tmp:
        run_cases(target, Path(tmp))
    print(f"{target}: both writers, Unicode, addressing, size boundaries, export and rejection checks passed.")
