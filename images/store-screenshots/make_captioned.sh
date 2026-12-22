#!/bin/bash
# make_captioned.sh -- puts a caption over each Microsoft Store screenshot
# here and writes the results, 1920x1080, to captioned/: a heading, a
# smaller line explaining it, and the screenshot below, scaled to fit, with
# a frame and a shadow (the style of myfi's and pasmembersort's store
# screenshots).
#
# Each shot may be cropped first to the part of the window that matters:
# manot's screens are dense, and a whole window shrunk to fit would make
# its text too small to read. A crop is never enlarged, only shrunk if it
# is bigger than the 1800x830 the screenshot has below the caption.
#
# Usage: make_captioned.sh
# Edit the SHOTS list below to change the wording or a crop, then run it
# again, and then python3 make_store_listing.py (in src), which takes the
# Store's caption for each shot from this list too. Needs ImageMagick and
# the Noto Sans font.
set -euo pipefail
cd -- "$(dirname -- "$0")"

command -v convert >/dev/null || { echo "error: ImageMagick's convert is not installed" >&2; exit 1; }
BOLD="$(fc-match -f '%{file}' 'Noto Sans:bold')"
REG="$(fc-match -f '%{file}' 'Noto Sans')"
[[ "$BOLD" == *NotoSans* && "$REG" == *NotoSans* ]] ||
    { echo "error: the Noto Sans font is not installed (fc-match gave $BOLD)" >&2; exit 1; }

OUT=captioned
mkdir -p -- "$OUT"
TMP="$(mktemp -d)"; trap 'rm -rf -- "$TMP"' EXIT
BG='#f3f5f8'

# source | heading | explanation | crop (WxH+X+Y of the 1920x1080 shot; empty: all of it)
# The output keeps the source's name. Listing order is this order; at most 10.
SHOTS=(
"01-households.png|Every household in one place|People, addresses and this season's gifts, with one search box for names, streets, phones and email|1920x885+0+0"
"02-search.png|Finds the family you mean|Names that sound alike or are spelled differently all turn up: Cohen, Kohen, Cohn|1412x706+0+130"
"08-hebrew-keyboard.png|Hebrew without a Hebrew keyboard|Type Hebrew names as on an Israeli keyboard, or click them on the on-screen keyboard in the Tools menu|1510x830+410+130"
"03-new-order.png|An order in a few clicks|Pick the families and groups; the running total suggests the next multiple of 18|1412x706+0+130"
"04-compute.png|One click works out the whole season|Group orders expanded, gifts back added, baskets and money counted, and who to call listed|1500x830+0+125"
"05-payments.png|Who has paid, and who still owes|Charged, paid and balance for every household, and each total rounded up to a multiple of 18|1180x905+0+125"
"06-cards.png|Cards with every name, fitted for you|Preview any household's card, then check that every card fits before printing|1470x950+0+127"
"07-one-household.png|One household, every detail|A field per line: type, status, delivery, what to do if they are away, diet and mourning|1700x780+0+125"
)

MADE=0
for S in "${SHOTS[@]}"; do
    IFS='|' read -r SRC HEAD SUB CROP <<< "$S"
    [[ -f "$SRC" ]] || { echo "skipped: no $SRC" >&2; continue; }
    CROPARGS=()
    [[ -n "$CROP" ]] && CROPARGS=(-crop "$CROP" +repage)
    # (No date or time chunks in the result: an unchanged shot gives the same
    # bytes, so git sees only the shots that really changed.)
    # Fit within 1800x830 below the caption, with a thin frame and a shadow.
    convert "$SRC" "${CROPARGS[@]}" -resize '1800x830>' -bordercolor '#c9ced6' -border 1 -alpha set \
        \( +clone -background black -shadow 45x14+0+10 \) +swap -background none \
        -layers merge +repage "PNG32:$TMP/shot.png"
    convert -size 1920x1080 "xc:$BG" \
        -font "$BOLD" -fill '#1b2a3a' -pointsize 54 -gravity north -annotate +0+38 "$HEAD" \
        -font "$REG" -fill '#4a5868' -pointsize 28 -annotate +0+118 "$SUB" \
        "$TMP/shot.png" -gravity north -geometry +0+190 -composite \
        -depth 8 -define png:exclude-chunks=date,time "PNG24:$OUT/$SRC"
    echo "made $OUT/$SRC"
    MADE=$((MADE + 1))
done
echo "$MADE of ${#SHOTS[@]} made in $OUT"
[[ $MADE -eq ${#SHOTS[@]} ]] || { echo "warning: some screenshots were missing" >&2; exit 2; }
