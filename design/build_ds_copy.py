"""Copies the HiCoach design system into the two Design canvases, coach and student (stdlib only).

The canvas's artboards link `ds/hicoach/tokens.css` and `ds/hicoach/components/bundle.css`.
This script compiles design/system/project/tokens.json into tokens.css the way the
design-system type compiles it, and copies tokens.json, components/bundle.css and the fonts
to design/canvas/project/ds/hicoach/ and design/student/project/ds/hicoach/ at the same relative paths.

Run from anywhere: python3 design/build_ds_copy.py
"""
import json
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SYSTEM = ROOT / "design" / "system" / "project"
OUT = ROOT / "design" / "canvas" / "project" / "ds" / "hicoach"
STUDENT_OUT = ROOT / "design" / "student" / "project" / "ds" / "hicoach"

HEADER = ("/* HiCoach tokens, compiled from design/system/project/tokens.json by\n"
          "   design/build_ds_copy.py. Do not edit: change tokens.json and re-run the script. */\n")


def length(value):
    """A token length: a bare number is px."""
    if isinstance(value, (int, float)):
        return "0" if value == 0 else f"{value:g}px"
    return str(value)


def line_height(value):
    if isinstance(value, (int, float)):
        return f"{value:g}" if value < 10 else f"{value:g}px"
    return str(value)


def compile_tokens(tokens):
    first_theme = tokens["color"]["themes"][0]["id"]
    out = [HEADER]

    themed = [f"  --{t['name']}: {t['value']};" for t in tokens["color"]["tokens"]]
    themed += [f"  --{t['name']}: {t['value']};" for t in tokens.get("shadow", {}).get("tokens", [])]
    out.append(f':root, [data-theme="{first_theme}"] {{\n' + "\n".join(themed) + "\n}\n")

    plain = [f"  --{t['name']}: {length(t['value'])};" for t in tokens["spacing"]["tokens"]]
    plain += [f"  --{t['name']}: {length(t['value'])};" for t in tokens["radius"]["tokens"]]
    plain += [f"  --font-{key}: {stack};" for key, stack in tokens["type"]["families"].items()]
    out.append(":root {\n" + "\n".join(plain) + "\n}\n")

    for group in tokens["type"]["groups"]:
        for s in group["styles"]:
            family = s.get("family", group["family"])
            out.append(
                f".{s['name']} {{\n"
                f"  font-family: var(--font-{family});\n"
                f"  font-size: {length(s['fontSize'])};\n"
                f"  line-height: {line_height(s['lineHeight'])};\n"
                f"  font-weight: {s['fontWeight']};\n"
                f"  letter-spacing: {length(s.get('letterSpacing', 0))};\n"
                "}\n")

    for f in tokens["type"]["fonts"]:
        file = f["file"] if "/" in f["file"] else f"fonts/{f['file']}"
        out.append(
            "@font-face {\n"
            f"  font-family: \"{f['family']}\";\n"
            f"  src: url(\"{file}\") format(\"woff2\");\n"
            f"  font-weight: {f['weight']};\n"
            f"  font-style: {f.get('style', 'normal')};\n"
            "  font-display: swap;\n"
            "}\n")
    return "\n".join(out)


def build(out=OUT):
    out = Path(out)
    if out.exists():
        shutil.rmtree(out)
    (out / "components").mkdir(parents=True)
    (out / "fonts").mkdir()
    tokens_json = (SYSTEM / "tokens.json").read_bytes()
    (out / "tokens.json").write_bytes(tokens_json)
    css = compile_tokens(json.loads(tokens_json.decode("utf-8")))
    (out / "tokens.css").write_bytes(css.encode("utf-8"))
    shutil.copyfile(SYSTEM / "components" / "bundle.css", out / "components" / "bundle.css")
    for font in sorted((SYSTEM / "fonts").glob("*.woff2")):
        shutil.copyfile(font, out / "fonts" / font.name)
    return out


if __name__ == "__main__":
    for out in [Path(sys.argv[1])] if len(sys.argv) > 1 else [OUT, STUDENT_OUT]:
        target = build(out)
        print(f"Wrote {target.relative_to(ROOT) if target.is_relative_to(ROOT) else target}")
