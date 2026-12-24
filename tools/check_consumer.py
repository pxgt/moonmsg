"""Exercise the library in a fresh, independent module outside this checkout."""
import argparse
import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

from check_forward import expected
from forward import build, FILES, RTFS
from preview_samples import generate

ROOT = Path(__file__).resolve().parents[1]
NAME = "Xpeng/moonmsg"
VERSION = "0.2.2"

CHECK = r'''
fn check_tree(m : @mail.Message) -> Json {
  let files : Array[Json] = []
  for a in m.attachments {
    files.push([Json(a.index), a.filename.map_or(Json::null(), Json::string), a.media_type.map_or(Json::null(), Json::string),
                Json(@crypto.bytes_to_hex_string(a.data))])
  }
  let children : Array[Json] = []
  for c in m.embedded {
    children.push([Json(c.index), c.filename.map_or(Json::null(), Json::string), c.media_type.map_or(Json::null(), Json::string), check_tree(c.message)])
  }
  let raw = m.rtf.map(bytes => @crypto.bytes_to_hex_string(bytes))
  return [Json(m.envelope), Json(files), Json(children), raw.map_or(Json::null(), Json::string)]
}

fn main raise {
  let args = @env.args()
  // Node and Native have different argv prefixes.
  let first = args.search("--files").unwrap() + 1
  for path in args[first:] {
    let message = @mail.parse(@fs.read_file_to_bytes(path))
    println(check_tree(message).stringify())
  }
}
'''


def command(cwd, *args):
    result = subprocess.run(args, cwd=cwd, capture_output=True, encoding="utf8", timeout=420)
    if result.returncode:
        raise RuntimeError(args, result.returncode, result.stderr[-1300:])
    return result.stdout.strip()


def want(report, prefix=""):
    files = [[int(a["output"][5:-4]), a["filename"], a["media_type"], FILES[prefix + a["output"]].hex()]
             for a in report["attachments"]]
    children = [[a["index"], a["filename"], a["media_type"], want(a["message"], prefix + a["output"] + "/")]
                for a in report.get("embedded", [])]
    rtf = RTFS.get(prefix + "body.rtf")
    return [report["mail"], files, children, rtf.hex() if rtf is not None else None]


def check(target, root, local):
    pkg, main = re.findall(r"```moonbit\n(.*?)```", (ROOT / "README.md").read_text("utf8"), re.S)
    path = root / "forward.msg"
    build(path, major=4)
    client = root / "client"
    client.mkdir()
    assert not any((base / "moon.work").exists() for base in client.parents)
    extra = f'  "{NAME}@{VERSION}",\n' if local else ""
    module = ('name = "demo/reader"\nversion = "0.1.0"\nimport {\n'
              '  "moonbitlang/x@0.5.5",\n' + extra + '}\n')
    (client / "moon.mod").write_text(module, encoding="utf8")
    (client / "moon.pkg").write_text(pkg, encoding="utf8")
    app = client / "main.mbt"
    app.write_text(main, encoding="utf8")
    if local:
        lib = root / "library"
        lib.mkdir()
        for file in [*ROOT.glob("*.mbt"), ROOT / "moon.mod", ROOT / "moon.pkg"]:
            shutil.copyfile(file, lib / file.name)
        command(root, "moon", "work", "init", "./library", "./client")
    else:
        command(client, "moon", "add", NAME + "@" + VERSION)
    tree = json.loads(command(client, "moon", "tree", "--json"))
    module, = [m for m in tree["modules"] if m["name"] == NAME]
    kind = module["source"]["kind"]
    assert kind == ("local" if local else "registry") and module["version"] == VERSION
    print("moon tree --json", NAME, VERSION, kind, target, flush=True)
    for dep in tree["modules"]:
        if dep["name"] not in (NAME, "demo/reader"):
            assert dep["source"]["kind"] == "registry"
    args = ("moon", "run", ".", "--target", target, "--", str(path))
    expected_mail = expected()
    assert json.loads(command(client, *args)) == [1, expected_mail["embedded"][0]["message"]["mail"], 6]
    app.write_text(CHECK, encoding="utf8")
    (client / "moon.pkg").write_text(pkg.replace("import {", 'import {\n  "moonbitlang/x/crypto",'), encoding="utf8")
    # Do not relink a just-executed reader.exe on Windows. Keep a distinct
    # build directory for the second program on every target.
    full = ("moon", "run", ".", "--target", target, "--target-dir", str(root / "api-build"),
            "--", "--files", str(path))
    samples = list(generate(root / "preview"))
    assert len(samples) == 8
    output = command(client, *full, *(str(p) for p, _, _ in samples))
    results = [json.loads(line) for line in output.splitlines()]
    assert len(results) == 9 and results[0] == want(expected_mail)
    for actual, (p, raw, env) in zip(results[1:], samples):
        assert actual == [env, [], [], raw.hex()], p.stem
    print("PASS 8 public API previews, original text fields and RTF bytes")
    print("PASS README and independent public API: 4 envelopes, every part, 6 file byte strings, 2 RTF originals")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", choices=["js", "native"])
    parser.add_argument("--local", action="store_true", help="prepublication workspace mode only")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as work:
        check(args.target, Path(work), args.local)
