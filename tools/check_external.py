"""Known Apache POI samples. Only download to a temporary review directory."""
import argparse
import hashlib
import json
from pathlib import Path
import tempfile
from urllib.request import urlopen

from aspose.email_foss.cfb.writer import CFBDocument
from compressed_rtf import decompress
from check_public_rtf import REV
from verify import run

CASES = {
    "58214_with_attachment.msg": "06a7b97925615e2296fa166db26da8b57d14f2eb3332da36dd6dd23a7a259517",
    "attachment_msg_pdf.msg": "439a1fb117edd4c84b780fcf44bf1d5167166694130ced5743a70132a83c6970",
    "attachment_msg_inlineImg.msg": "b693cff4adde108a8067c8e3f16b1f7056963f415be09713ef26579434babd3e",
}


def members(entry):
    return {item.name.lower(): item for item in entry.children}


def compare(reference, output, tree, embedded=False):
    fields = members(reference)
    assert json.loads((output / "manifest.json").read_bytes()) == tree
    # Header size is independent of the MoonBit parser.
    header = 24 if embedded else 32
    assert len(fields["__properties_version1.0"].data) % 16 == header % 16
    for tag, key in [("0037", "subject"), ("1000", "text")]:
        raw = fields["__substg1.0_" + tag + "001f"].data
        assert tree["mail"][key] == raw.decode("utf-16-le").removesuffix("\0")
    original = decompress(fields["__substg1.0_10090102"].data)
    assert original and (output / "body.rtf").read_bytes() == original
    if "__substg1.0_10130102" in fields:
        raw = fields["__substg1.0_10130102"].data
        assert tree["mail"]["html"] == raw.decode("latin-1")
    parts = [fields[k] for k in sorted(fields) if k.startswith("__attach_version1.0_#")]
    files, messages = 0, 0
    for i, part in enumerate(parts):
        props = members(part)
        if "__substg1.0_3701000d" in props:
            child = tree["embedded"][messages]
            assert child["index"] == i and child["output"] == f"mail-{i}"
            compare(props["__substg1.0_3701000d"], output / child["output"], child["message"], True)
            messages += 1
        else:
            raw = props["__substg1.0_37010102"].data
            item = tree["attachments"][files]
            assert item["output"] == f"part-{i}.bin"
            assert (output / item["output"]).read_bytes() == raw
            assert (item["size"], item["sha256"]) == (len(raw), hashlib.sha256(raw).hexdigest())
            files += 1
    assert len(tree["attachments"]) == files and len(tree.get("embedded", [])) == messages
    return messages, files


def check(target, cache):
    with tempfile.TemporaryDirectory() as temp:
        for name, sha in CASES.items():
            path = (cache or Path(temp)) / name
            if cache is None:
                url = f"https://raw.githubusercontent.com/apache/poi/{REV}/test-data/hsmf/{name}"
                with urlopen(url, timeout=60) as response:
                    path.write_bytes(response.read())
            assert hashlib.sha256(path.read_bytes()).hexdigest() == sha
            dest = Path(temp) / (name + "-export")
            result = run(target, "extract", path, dest)
            counts = compare(CFBDocument.from_file(path).root, dest, result)
            expected = [(1, 0), (1, 1), (0, 4)][list(CASES).index(name)]
            assert counts == expected
            print(target, name, "embedded / files", counts, "bodies and original bytes verified")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", choices=["js", "native"])
    parser.add_argument("--folder", type=Path, help="existing, unmodified samples at the pinned revision")
    args = parser.parse_args()
    check(args.target, args.folder)
