"""Subset the bundled MiSans fonts to GB2312 + common symbols.

MiSans ships ~29k glyphs (~7.7 MB per weight) including Kana, CJK Ext and
Latin glyphs. In this app MiSans is only the Chinese fallback (Inter handles
Latin/digits), so GB2312 (6763 hanzi) + ASCII + common punctuation/symbols
covers normal Chinese input while cutting the raw font size by ~80%.

Usage:
    python -m pip install fonttools
    python mobile/tool/subset_misans.py

By default it rewrites the fonts under mobile/assets/fonts in place. Full
originals remain available via git history. Pass --source-dir to read from a
different copy of the full fonts.
"""

import argparse
import os
import sys

from fontTools import subset

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_FONT_DIR = os.path.join(ROOT, "assets", "fonts")
FONT_FILES = ("MiSans-Regular.ttf", "MiSans-Semibold.ttf")

# Latin-1 Supplement, common punctuation, symbols, CJK punctuation and
# fullwidth forms (rows are cheap: a few hundred glyphs total).
LATIN_AND_SYMBOLS = (
    "".join(chr(c) for c in range(0x20, 0x7F))
    + "".join(chr(c) for c in range(0xA0, 0x100))
    + "℃℉′″‰№±×÷≈≠≤≥∞←→↑↓↔•·—–‘’“”…「」『』【】《》〈〉￥€£¥©®™°"
)


def build_charset() -> str:
    chars = set(LATIN_AND_SYMBOLS)
    # All GB2312 code points: symbols, kana, and 6763 hanzi.
    for hi in range(0xA1, 0xF8):
        for lo in range(0xA1, 0xFF):
            try:
                chars.update(bytes((hi, lo)).decode("gb2312"))
            except UnicodeDecodeError:
                pass
    return "".join(sorted(chars))


def subset_font(src: str, dst: str, charset: str) -> None:
    options = subset.Options()
    options.layout_features = ["*"]
    options.name_IDs = ["*"]
    options.notdef_outline = True
    options.recalc_bounds = True

    font = subset.load_font(src, options)
    subsetter = subset.Subsetter(options=options)
    subsetter.populate(unicodes=[ord(c) for c in charset])
    subsetter.subset(font)
    subset.save_font(font, dst, options)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--source-dir",
        default=DEFAULT_FONT_DIR,
        help="Directory containing the full MiSans TTF files",
    )
    parser.add_argument(
        "--output-dir",
        default=DEFAULT_FONT_DIR,
        help="Directory to write the subset TTF files",
    )
    args = parser.parse_args()

    charset = build_charset()
    print(f"Charset: {len(charset)} characters (GB2312 + ASCII + symbols)")

    for name in FONT_FILES:
        src = os.path.join(args.source_dir, name)
        dst = os.path.join(args.output_dir, name)
        if not os.path.isfile(src):
            print(f"Missing source font: {src}", file=sys.stderr)
            return 1
        before = os.path.getsize(src)
        subset_font(src, dst, charset)
        after = os.path.getsize(dst)
        print(f"{name}: {before / 1e6:.2f} MB -> {after / 1e6:.2f} MB")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
