"""Builds the two release zips (English and Portuguese) in dist/.

Both hold the same mod. Only the starting language is different.
SPDX-License-Identifier: GPL-3.0-only
"""
import re
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LUA = "reframework/autorun/guile_charge_coach.lua"
DOCS = "reframework/guile_charge_coach"      # next to autorun, so nothing is left loose in the game folder
LANG_LINE = "local DEFAULT_LANG = 1 "
BUILDS = [
    ("EN", 1, "README.md", "English", "Charge bars, ready sound and combo explanations for Guile."),
    ("PT-BR", 2, "README.pt-BR.md", "Português", "Barras de charge, som e explicações de combo para o Guile."),
]


def read(name):
    return (ROOT / name).read_text(encoding="utf-8")


def main():
    code = read(LUA)
    version = re.search(r'local VERSION\s*=\s*"([^"]+)"', code).group(1)
    if code.count(LANG_LINE) != 1:
        raise SystemExit("DEFAULT_LANG line not found")
    out = ROOT / "dist"
    out.mkdir(exist_ok=True)
    for tag, lang, readme, label, about in BUILDS:
        # the preview image and the links between files only work in the repository
        guide = "\n".join(l for l in read(readme).split("\n") if not re.match(r"!\[|\*(Preview|Prévia) |\[(English|Português)\]\(", l))
        guide = re.sub(r"\n{3,}", "\n\n", guide)
        files = {
            "modinfo.ini": f"name=Guile Charge Coach ({label})\nversion={version}\ndescription={about}\nauthor=dan_mineiro\n",
            LUA: code.replace(LANG_LINE, f"local DEFAULT_LANG = {lang} "),
            f"{DOCS}/README.txt": guide,
            f"{DOCS}/LICENSE.txt": read("LICENSE"),
            f"{DOCS}/THIRD_PARTY_NOTICES.txt": read("THIRD_PARTY_NOTICES.md"),
        }
        path = out / f"Guile-Charge-Coach-{version}-{tag}.zip"
        with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
            for name, content in files.items():
                info = zipfile.ZipInfo(name, (2026, 1, 1, 0, 0, 0))
                info.compress_type = zipfile.ZIP_DEFLATED
                info.external_attr = 0o644 << 16
                z.writestr(info, content.encode("utf-8"))
        print(path.name, path.stat().st_size, "bytes")


if __name__ == "__main__":
    main()
