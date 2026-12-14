"""Make a three-level forward with original data and predictable ownership."""
import argparse
from pathlib import Path

from aspose.email_foss import msg
from aspose.email_foss.cfb.writer import CFBDocument, CFBWriter
from compressed_rtf import compress
from rtf_cases import RTF

# These paths are specified before running either the library or CLI.
FILES = {
    "part-0.bin": b"parent before",
    "mail-1/part-0.bin": b"ticket",
    "mail-1/mail-1/part-0.bin": bytes(range(256)) * 16,
    "mail-1/part-2.bin": b"",
    "part-2.bin": b"parent after",
    "mail-3/part-0.bin": b"sibling",
}
RTFS = {"mail-1/body.rtf": RTF, "mail-3/body.rtf": br"{\rtf1\ansi Also rich}"}
CHILD = "__substg1.0_3701000D"
PROPS = "__properties_version1.0"


def member(storage, name):
    return next(c for c in storage.children if c.name.lower() == name.lower())


def branch(storage, index):
    return member(storage, f"__attach_version1.0_#{index:08X}")


def put_file(message, path):
    message.add_attachment("report.csv", FILES[path], mime_type="text/csv")


def forward(parent, message):
    parent.add_embedded_message_attachment(message, filename="request.msg", mime_type="message/rfc822")


def embedded_headers(storage):
    # This writer retains a 32-byte header in attached mail. Remove the last
    # eight reserved bytes for MS-OXMSG 2.4.1.2 before serializing the CFB.
    for item in storage.children:
        if item.name.lower().startswith("__attach_version1.0_#"):
            for child in item.children:
                if child.name.lower() == CHILD.lower():
                    table = member(child, PROPS)
                    assert table.data[24:32] == bytes(8) and len(table.data) % 16 == 0
                    table.data = table.data[:24] + table.data[32:]
                    embedded_headers(child)


def build(path, major=3, standard=True):
    root = msg.MapiMessage.create("Cover", "Route to support")
    root.add_recipient("desk@example.test", display_name="Desk")
    put_file(root, "part-0.bin")
    ticket = msg.MapiMessage.create("工单")
    ticket.properties.remove(0x1000)
    ticket.set_property(0x1009, 0x0102, compress(RTF))
    ticket.add_recipient("audit@example.test", display_name="Audit", recipient_type=2)
    put_file(ticket, "mail-1/part-0.bin")
    inner = msg.MapiMessage.create(unicode_strings=False)
    inner.properties.remove(0x1000)
    inner.set_property(0x3FFD, 3, 1251)
    inner.set_property(0x0037, 0x001E, "Тест".encode("cp1251"))
    inner.set_property(0x3FDE, 3, 936)
    inner.set_property(0x1013, 0x0102, "<p>附件</p>".encode("gbk"))
    put_file(inner, "mail-1/mail-1/part-0.bin")
    forward(ticket, inner)
    put_file(ticket, "mail-1/part-2.bin")
    forward(root, ticket)
    put_file(root, "part-2.bin")
    reply = msg.MapiMessage.create("Reply", "Plain reply")
    reply.set_property(0x1013, 0x1F, "<p>Reply</p>")
    reply.set_property(0x1009, 0x0102, compress(RTFS["mail-3/body.rtf"], compressed=False))
    put_file(reply, "mail-3/part-0.bin")
    forward(root, reply)
    root.save(str(path))
    doc = CFBDocument.from_file(path)
    if standard:
        embedded_headers(doc.root)
    doc.major_version = major
    path.write_bytes(CFBWriter.to_bytes(doc))
    return doc


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("path", type=Path)
    parser.add_argument("--v4", action="store_true")
    args = parser.parse_args()
    if args.path.exists():
        parser.error("choose a new file")
    build(args.path, 4 if args.v4 else 3)
