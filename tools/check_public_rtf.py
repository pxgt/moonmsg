"""Compare a pinned Outlook 3.0 sample's RTF bytes with an independent reader."""
import argparse
import base64
import json
import hashlib
from pathlib import Path
import tempfile
from urllib.request import urlopen

from aspose.email_foss import msg
from compressed_rtf import decompress
from verify import run

NAME = "outlook_30_msg.msg"
REV = "9af0ab6b9eadf71f7a3f1ea1a8877d286f112e1c"
SHA256 = "4ca32fdfeba6317ad0c818e4c12948bdbb385465e4665430b10751e13ea2adeb"


def download(name, expected):
    # Use the same immutable revision over two public GitHub endpoints.
    # No credentials are needed. Never fall back on a checksum failure.
    path = "test-data/hsmf/" + name
    try:
        with urlopen(f"https://raw.githubusercontent.com/apache/poi/{REV}/{path}", timeout=30) as response:
            data = response.read()
    except OSError:
        with urlopen(f"https://api.github.com/repos/apache/poi/contents/{path}?ref={REV}", timeout=40) as response:
            data = base64.b64decode(json.load(response)["content"])
    if hashlib.sha256(data).hexdigest() != expected:
        raise ValueError("sample digest mismatch: " + name)
    return data


def check(target, source, root):
    assert hashlib.sha256(source.read_bytes()).hexdigest() == SHA256
    with msg.MapiMessage.from_file(str(source)) as reference:
        packed = reference.get_property_value(0x1009, 0x0102, decode=False)
        expected = decompress(packed)
    assert len(expected) == 25200
    assert hashlib.sha256(expected).hexdigest() == "8db632926911dd503e002470d56465ee3456788c2d6b99ddb732e0dbcc9560c1"
    report = run(target, "extract", source, root / "export")
    assert report["mail"]["has_rtf"]
    assert (root / "export/body.rtf").read_bytes() == expected
    print(f"{target}: Outlook 3.0 MSG; {len(expected)} RTF bytes match.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", choices=["js", "native"])
    parser.add_argument("--file", type=Path, help="existing unmodified sample of the pinned revision")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as temp:
        root = Path(temp)
        source = args.file
        if source is None:
            source = root / NAME
            source.write_bytes(download(NAME, SHA256))
        check(args.target, source, root)
