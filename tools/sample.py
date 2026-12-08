"""Build public, synthetic Outlook mail from the text and bytes below."""
import argparse
from pathlib import Path
from msgforge import Message

SUBJECT = "Invoice 复核"
BODY = "Check two attachments: 甲 and 乙."
FILES = [b"id,value\n1,A\n", b"id,value\n2,B\n"]


def build(folder, payloads=FILES):
    folder.mkdir(parents=True, exist_ok=True)
    mail = Message(subject=SUBJECT, text_body=BODY,
                   sender=("sender@example.test", "Sender"),
                   to=[("desk@example.test", "Desk")],
                   cc=[("archive@example.test", "Archive")])
    for index, payload in enumerate(payloads):
        parent = folder / str(index)
        parent.mkdir(exist_ok=True)
        path = parent / "report.csv"
        path.write_bytes(payload)
        mail.attach(str(path), mime_type="text/csv")
    result = folder / "invoice.msg"
    mail.save(str(result))
    return result


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("directory", type=Path)
    print(build(ap.parse_args().directory))
