"""Create original RTF-only and mixed-body MSGs and check their public outputs."""
from pathlib import Path

from aspose.email_foss import msg
from compressed_rtf import compress, decompress

RTF = br"{\rtf1\ansi\ansicpg1252 First \b bold\b0\par Caf\'e9 \u20320?\u22909?}"
VISIBLE = "First bold\nCafé 你好"


def write_msg(path, packed, mixed=False):
    message = msg.MapiMessage.create("Rich body")
    message.properties.remove(0x1000)
    message.set_property(0x1009, 0x0102, packed)
    if mixed:
        message.set_property(0x1000, 0x1F, "Plain alternative")
        message.set_property(0x1013, 0x1F, "<p>HTML alternative</p>")
    message.save(str(path))


def verify_rtf(run, target, folder):
    for name, compressed, mixed in [
        ("compressed-only", True, False), ("stored-only", False, False),
        ("three-bodies", True, True), ("dictionary-rollover", True, False),
    ]:
        source = RTF
        expected_text = VISIBLE
        if name == "dictionary-rollover":
            expected_text = "Repeated archive text. " * 240 + "End"
            source = b"{\\rtf1\\ansi " + expected_text.encode() + b"}"
        packed = compress(source, compressed=compressed)
        assert decompress(packed) == source
        path = folder / (name + ".msg")
        write_msg(path, packed, mixed)
        env = run(target, "inspect", path)["mail"]
        assert env["has_rtf"] and env["rtf_text"] == expected_text, (name, env.get("rtf_text"))
        assert env.get("text") == ("Plain alternative" if mixed else None)
        assert env.get("html") == ("<p>HTML alternative</p>" if mixed else None)
        assert run(target, path, package="examples/index")["body"] == (env["text"] if mixed else expected_text)
        output = folder / name
        assert run(target, "extract", path, output)["mail"] == env
        assert (output / "body.rtf").read_bytes() == source
    path = folder / "bad-rtf.msg"
    broken = bytearray(compress(RTF))
    broken[12] ^= 1
    write_msg(path, bytes(broken))
    run(target, "inspect", path, error="RTF checksum")
    output = folder / "bad-export"
    run(target, "extract", path, output, error="RTF checksum")
    assert not output.exists()
    # MS-OXRTFCP 2.2.3.1 explicitly instructs MELA readers to ignore this field.
    stored = bytearray(compress(RTF, compressed=False))
    stored[12:16] = b"test"
    write_msg(path, bytes(stored))
    assert run(target, "inspect", path)["mail"]["rtf_text"] == VISIBLE


if __name__ == "__main__":
    import argparse
    parser = argparse.ArgumentParser(description="Generate a new RTF-only MSG for the README example.")
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    if args.output.exists():
        parser.error("choose a new output filename")
    write_msg(args.output, compress(RTF))
