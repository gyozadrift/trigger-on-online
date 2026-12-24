# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
"""Build the Japanese fallback for client labels and generated Branch names."""
import argparse
import hashlib
import json
from pathlib import Path

from fontTools import subset
from fontTools.ttLib import TTFont


CLIENT = Path(__file__).resolve().parents[1] / "client"
SOURCE_SHA256 = "5113756f8a3b5d01b2211025e267c50121e3b36f465b7bbaf3cdaf4c3430bfd0"


def build(source, catalog):
    with source.open("rb") as file:
        if hashlib.file_digest(file, "sha256").hexdigest() != SOURCE_SHA256:
            raise ValueError("Expected the reviewed Noto Sans JP source.")
    codepoints = set(range(0x20, 0x7F))
    for path in sorted(CLIENT.rglob("*")):
        if path.suffix in {".gd", ".tscn"}:
            codepoints.update(ord(char) for char in path.read_text(encoding="utf-8") if ord(char) > 127)
    branch = json.loads(catalog.read_text(encoding="utf-8"))
    name_codepoints = {
        ord(char)
        for category in ("given", "family", "towns")
        for name in branch[category].values()
        for char in name
    }
    codepoints.update(name_codepoints)
    with TTFont(source, recalcTimestamp=False) as font:
        options = subset.Options()
        options.name_IDs = ["*"]
        options.name_languages = ["*"]
        options.layout_features = ["*"]
        subsetter = subset.Subsetter(options=options)
        subsetter.populate(unicodes=codepoints)
        subsetter.subset(font)
        missing = name_codepoints.difference(font.getBestCmap())
        if missing:
            raise ValueError(f"The subset cannot display catalog characters {sorted(missing)}")
        # The frozen layout selects 450 for body copy and 700 for buttons and headings.
        if not any(a.axisTag == "wght" and a.minValue <= 450 and a.maxValue >= 700 for a in font["fvar"].axes):
            raise ValueError("The subset must retain both frozen menu weights.")
        font.save(CLIENT / "fonts/lobby-ja.ttf")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("catalog", type=Path, help="The server's list of the names it can show")
    args = parser.parse_args()
    build(args.source, args.catalog)
