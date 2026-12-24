"""Original MSG recipes shared by the CLI and the out-of-tree API checks."""
import json
from pathlib import Path

from aspose.email_foss import msg
from compressed_rtf import compress, decompress


def quoted(text, codec):
    """Build RTF hex escapes using Python codecs, independently of MoonMSG."""
    return b"".join(b"\\'%02x" % value for value in text.encode(codec))


def with_font(charset, font, text, codec):
    return (br"{\rtf1\ansi\ansicpg1252\deff0{\fonttbl{\f0\fnil\fcharset0 Arial;}"
            + br"{\f1\fnil\fcharset" + str(charset).encode() + b" " + font
            + br";}}\f0 ID: {\f1 " + quoted(text, codec) + br"} END}")


def cases():
    # name, uncompressed body, expected preview, optional PidTagBody
    yield ("basic", br"{\rtf1\ansi\ansicpg936 " + quoted("你好", "gbk")
           + br"\par \u23398?\u20064?}", "你好\n学习", None)
    yield ("unicode-pair", br"{\rtf1\ansi\ansicpg1252\uc1 ID \u-10179?\u-8704?{\v private}\tab X}",
           "ID 😀\tX", None)
    yield ("east-asian-font", with_font(134, b"SimSun", "你好", "gbk"), "ID: 你好 END", None)
    yield ("cyrillic-font", with_font(204, b"Arial", "Привет", "cp1251"), "ID: Привет END", None)
    for name, plain in (("empty-plain", ""), ("space-plain", "   ")):
        yield (name, br"{\rtf1\ansi\ansicpg1252 Case 42\par Answer}", "Case 42\nAnswer", plain)
    yield ("alternate", br"{\rtf1\ansi\ansicpg1252{\upr{Price ?}{\*\ud Price \u8364?}}}",
           "Price €", None)
    yield ("multilingual-control", br"{\rtf1\ansi\ansicpg1251 " + quoted("Привет", "cp1251")
           + b"}", "Привет", None)


def message(title, raw, plain):
    obj = msg.MapiMessage.create(title)
    obj.properties.remove(0x1000)
    if plain is not None:
        obj.set_property(0x1000, 0x001F, plain)
    packed = compress(raw)
    assert decompress(packed) == raw
    obj.set_property(0x1009, 0x0102, packed)
    return obj


def generate(folder):
    folder.mkdir()
    for name, source, wanted, plain in cases():
        title = "Case " + name
        path = folder / (name + ".msg")
        message(title, source, plain).save(str(path))
        envelope = dict(message_class="IPM.Note", subject=title, recipients=[],
                        has_html=False, has_rtf=True, rtf_text=wanted)
        if plain is not None:
            envelope["text"] = plain
        yield path, source, envelope


def check_fonts(run, target, root):
    # All supported Windows charset IDs in one paragraph. Encode each run
    # with Python and deliberately select the fonts in reverse table order.
    runs = [
        (0, "cp1252", "Café"), (128, "cp932", "日本"), (129, "cp949", "서울"),
        (134, "gbk", "你好"), (136, "big5", "國語"), (161, "cp1253", "Ω"),
        (162, "cp1254", "ğ"), (163, "cp1258", "Đ"), (177, "cp1255", "שלום"),
        (178, "cp1256", "ع"), (186, "cp1257", "ā"), (204, "cp1251", "Я"),
        (238, "cp1250", "Ł"),
    ]
    entries, body, expected = [], [], []
    for i, (charset, codec, text) in enumerate(runs):
        font = b"\\f%d" % (i + 10)
        entries.append(b"{" + font + b"\\fcharset%d Name;}" % charset)
        body.append(font + b" " + quoted(text, codec))
        expected.append(text)
    rtf = (br"{\rtf1\ansi\ansicpg1252{\fonttbl" + b"".join(entries) + b"}"
           + b"".join(reversed(body)) + b"}")
    path = root / "font-switches.msg"
    message("Fonts", rtf, None).save(str(path))
    actual = run(target, "inspect", path)["mail"]["rtf_text"]
    assert actual == "".join(reversed(expected)), actual


def check_previews(run, target, root):
    check_fonts(run, target, root)
    samples = list(generate(root / "preview"))
    assert len(samples) == 8
    for path, raw, env in samples:
        expected = dict(mail=env, attachments=[])
        assert run(target, "inspect", path) == expected, path.stem
        index = run(target, path, package="examples/index")
        assert index == dict(title=env["subject"], body=env["rtf_text"], contacts=[]), path.stem
        dest = path.with_suffix("")
        assert run(target, "extract", path, dest) == expected
        assert json.loads((dest / "manifest.json").read_bytes()) == expected
        assert (dest / "body.rtf").read_bytes() == raw

    # A nonblank parent keeps its whitespace. Its embedded child has only
    # whitespace in the text property and a font switch inside the Unicode arm.
    outer = message("Outer", br"{\rtf1 other}", "  leading and trailing  ")
    rich = (br"{\rtf1\ansi\ansicpg1252{\fonttbl{\f3\fcharset134 SimSun;}}"
            br"{\upr{?}{\*\ud {\f3 " + quoted("你好", "gbk") + br"} \u8364?}}}")
    blank = "\t\r\n\u00a0\u3000"
    child = message("Child", rich, blank)
    outer.add_embedded_message_attachment(child, filename="ticket.msg", mime_type="message/rfc822")
    nested = root / "preview-forward.msg"
    outer.save(str(nested))
    record = run(target, nested, package="examples/index")
    assert record == dict(title="Outer", body="  leading and trailing  ", contacts=[],
                          embedded=[dict(index=0, message=dict(title="Child", body="你好 €", contacts=[]))])
    dest = root / "preview-forward"
    report = run(target, "extract", nested, dest)
    inner = report["embedded"][0]["message"]["mail"]
    assert inner["text"] == blank and inner["rtf_text"] == "你好 €"
    assert (dest / "mail-0" / "body.rtf").read_bytes() == rich
    print(target, "8 RTF preview, index and raw body comparisons, 13 font charsets and embedded fallback passed")


if __name__ == "__main__":
    import argparse

    parser = argparse.ArgumentParser(description="Generate eight synthetic MSGs in a new directory.")
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    if args.output.exists():
        parser.error("choose a new directory")
    for path, _, env in generate(args.output):
        print(path.name, ascii(env["rtf_text"]))
