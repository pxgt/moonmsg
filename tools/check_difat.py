"""An independently written v3 file that needs two external DIFAT sectors."""
import argparse
import hashlib
from pathlib import Path
import struct
import tempfile

from aspose.email_foss import msg
from verify import run


def exercise(target, root):
    path = root / "wide.msg"
    payload = bytes(range(256)) * 65537
    writer = msg.MapiMessage.create("Wide", "Two DIFAT pages")
    writer.add_attachment("wide.bin", payload, mime_type="application/octet-stream")
    writer.save(str(path))
    data = path.read_bytes()
    word = lambda pos: struct.unpack_from("<i", data, pos)[0]
    assert struct.unpack_from("<HHH", data, 26) == (3, 65534, 9)
    assert word(44) > 109 + 127 and word(72) == 2
    first = word(68)
    last_link = lambda page: (page + 2) * 512 - 4
    second = word(last_link(first))
    assert second >= 0 and second != first and word(last_link(second)) == -2
    output = root / "export"
    obj = run(target, "extract", path, output)
    assert obj["mail"]["text"] == "Two DIFAT pages"
    item, = obj["attachments"]
    saved = output / item["output"]
    sha = hashlib.sha256(payload).hexdigest()
    assert item["size"] == len(payload) and item["sha256"] == sha and saved.read_bytes() == payload

    def reject(pos, value, error):
        damaged = bytearray(data)
        struct.pack_into("<i", damaged, pos, value)
        bad = root / "broken.msg"
        bad.write_bytes(damaged)
        dest = root / "refused"
        run(target, "extract", bad, dest, error=error)
        assert not dest.exists()

    reject(last_link(first), first, "cyclic DIFAT")
    reject(last_link(second), first, "inconsistent DIFAT")
    reject((second + 1) * 512, word(76), "overlapping allocation tables")
    reject(76, first, "overlapping allocation tables")
    print(target, word(44), "FAT sectors, 2 external DIFAT pages,", len(payload), "bytes", sha)
    print("DIFAT loop, invalid termination and two overlapping table cases rejected without output")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", choices=["js", "native"])
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as root:
        exercise(args.target, Path(root))
