"""Build the Partner Center Store listing import folder for manot.

Adapted from pasmembersort's make_store_listing.py (itself from OpenWP's).
Rows, IDs and types copy a real Partner Center export (Field / ID / Type
are not to be changed). Writes UTF-8 with BOM, CRLF, every cell quoted,
as the export does.

    python3 make_store_listing.py      (from src)

writes store-listing/listing.csv, store-listing/screenshots/ (the
captioned shots in images/store-screenshots/captioned/, which
images/store-screenshots/make_captioned.sh makes; its SHOTS list gives
their order and the Store's caption for each) and
store-listing/images/store-logo-300.png (from images/manot-icon.svg):
the store-listing folder is in src, and git ignores it. In Partner Center: the app's Store listing page -> Import
and export Store listings -> Import, and choose the store-listing folder.

For each release, set release_notes and check the text and the
screenshots against the program as it then is.
"""
import csv, re, shutil, subprocess, sys
from pathlib import Path

here = Path(__file__).resolve().parent
shots_root = here / "images" / "store-screenshots"
shots_src = shots_root / "captioned"
icon_svg = here / "images" / "manot-icon.svg"
out = here / "store-listing"
shots_dir = out / "screenshots"
images_dir = out / "images"
ROOT = out.name  # paths in the CSV must start with the imported folder's name

PATH_T = "Relative path (or URL to file in Partner Center)"

# Must match the reserved app name in Partner Center exactly.
title = "manot (Mishloach Manot Manager)"
dev_studio = "Mark A Paley Software"
copyright_ = "Copyright (C) 2026 Mark A. Paley"
license_terms = "https://www.gnu.org/licenses/old-licenses/gpl-2.0.html"
# Partner Center asks for this on the Properties page, not in the listing CSV.
# It is PRIVACY.md, published as a public gist (update the gist when PRIVACY.md changes).
privacy_url = "https://gist.github.com/MarkAPaley/5bfbc8307ac6a31b5cdcfcb6a167a564"

description = """manot runs a synagogue's Mishloach Manot fundraiser from start to finish: the households and their orders, who sends to whom, payments and baskets, then the cards, labels, packing lists and delivery routes, and a permanent record of the season. Hebrew and English work together throughout.

Orders the way your congregation takes them. Record orders by hand, with a running total, or import the order-form exports from Tally and similar online forms, with a review before anything changes. Groups have their own prices: "everyone in the congregation", the Sisterhood sending as one, or one basket for a whole group. manot works out the rest: it expands group orders, adds reciprocal gifts in first-come order with the caps you set, counts the baskets (including card-only gifts and baskets shipped to members away for Purim), and tells you who owes what, who needs a phone call, and what to check.

Find anyone at once. One search box finds a household by any part of a name, in English or Hebrew, a street, a phone number or an email. It matches names that sound alike (Rosenberg, Rosenburg), nicknames (Bob for Robert) and spellings like Cohen, Kohen and כהן.

Cards that fit. Start from one of four ready-made designs, or bring your own background from Canva, Word or any program that saves a picture, and drag on the preview to set where the text goes. Each card's names are fitted automatically, in up to three columns with smaller type as needed; a card that is still too long continues onto another card or ends with "...and N more", as you choose. Check the fit of every card in the season before printing, then print all the cards, only the ones that changed since the final print, or one PDF per family for cards sent by email.

Labels, lists and routes. Print basket and shipping labels on standard Avery sheets (starting part-way down a used sheet), packing lists, statements and driver sheets with Google Maps QR codes. Find the delivery addresses on the map and plan driving routes automatically, see them on a map, and change any route by hand. A calibration page makes the cards and labels line up on your printer.

Handled with care. When a member passes away, mark the household and nothing more is sent to it. Gifts to a family in mourning are flagged for a volunteer to review, until an end date you may set or leave open, and a household's card can carry an "In memory of" line. A family's number is never given to another, and contacts or order forms that share an email or phone with more than one household are never guessed at: manot asks.

A record of the season. The archive makes one master PDF of everything that went out, a snapshot of every table, a public thank-you list, and checksums that prove later that a file is exactly the one archived, all in one zip encrypted with AES-256 if you give a password.

Also: import and export contacts as vCards (Google Contacts, Outlook, iPhone, Android), matched back to your own congregation's households, watch your Downloads folder for new order forms, drag files onto the window, type Hebrew names even without a Hebrew keyboard (with an on-screen one in the Tools menu), choose large, readable fonts for the screen and the buttons, and a change log of who changed what. The Hebrew calendar is built in, so Purim and the order deadline are always right. Try it on a fictional sample congregation of 300 households: File > Create a demo congregation.

Your data stays on your PC, in a folder you choose, which can be copied or backed up like any other. manot connects to the internet only when you ask it to find addresses on the map (only street addresses are sent, to the U.S. Census Bureau's free geocoder), and the route map loads its streets from OpenStreetMap. Printing uses Microsoft Edge, already on every Windows 10 and 11 PC, to make the PDFs, with the Hebrew and English fonts included.

manot is free software under the GNU General Public License, version 2 or later. The program's menus and windows are in English."""

release_notes = """Version 1.0.14: order forms no longer have to list your families. People can type the names they want to send to, and manot matches them on your computer: clear names are taken, and doubtful ones wait for you under "Typed names...". Choosing a family is easier with the mouse: an "Add to Chosen list" button and right-click menus. OK no longer takes the first match when several fit and you have not clicked one.
Version 1.0.13: column titles such as "Last name" are no longer cut off at the sides. Otherwise manot looks and works as it did before, and your data files are unchanged.
Version 1.0.12: no changes to the Microsoft Store version; this release adds installers for people who download manot outside the Store.
Version 1.0.11: better Hebrew search. Hebrew and English spellings are matched letter by letter, so כהן finds Cohen, Kohen and Cohn but no longer every Hannah, and לוי finds Levi and Levy but no longer Leah.
Version 1.0.10: diet codes GF, LF, DF and NF (gluten-, lactose-, dairy- and nut-free), with a badge on the labels, packing lists and driver sheets and a short diet note on the card; the search box finds a phone number however it is typed, such as "(201) 555-0101" or "555-0101"."""

short_description = ("Runs a synagogue's Mishloach Manot fundraiser: households, orders, "
                      "reciprocity, payments and baskets, then the cards, labels, packing lists "
                      "and delivery routes, with Hebrew and English together throughout.")

features = [
    "Households, groups, orders and payments for a synagogue's Mishloach Manot fundraiser, in Hebrew and English.",
    "Import orders from online order forms (Tally and similar), with a review before anything changes.",
    "Group prices, group orders expanded for you, and reciprocal gifts added in first-come order with your caps.",
    "Counts the baskets, including card-only gifts and baskets shipped to members away for Purim.",
    "One search box finds a household by name (English or Hebrew), street, phone or email, with sound-alike matching.",
    "Card designer: four ready-made designs or your own background, with names fitted to each card automatically.",
    "Check the fit of every card before printing; reprint only the cards that changed after the final print.",
    "Basket and shipping labels on standard Avery sheets, packing lists, statements and driver sheets with map QR codes.",
    "Find addresses on the map and plan delivery routes automatically; every route can be changed by hand.",
    "Season archive: master PDF, table snapshot, public thank-you list and checksums, in an AES-256 encrypted zip.",
    "Import and export contacts as vCards (Google Contacts, Outlook, iPhone, Android).",
    "Members who have passed away or are in mourning are handled with care; cards can carry an \"In memory of\" line.",
    "Shared emails and phones are never guessed at, and a family's number is never reused.",
    "Choose the screen and button fonts; columns and buttons widen to fit them.",
    "Watches your Downloads folder for new order forms; drag order forms and contacts onto the window.",
    "Hebrew calendar built in: Purim and the order deadline for every year.",
    "Type Hebrew names without a Hebrew keyboard, as on an Israeli keyboard, or click them on an on-screen one.",
    "Try it on a fictional sample congregation of 300 households: File > Create a demo congregation.",
    "Your data stays on your PC. Free software under the GNU General Public License, version 2 or later.",
]

search_terms = ["Mishloach Manot", "Purim", "synagogue", "fundraiser", "shul",
                "congregation", "Purim baskets"]

# (file in images/store-screenshots/captioned/, caption) in listing order;
# at most 10. Taken from the Windows 11 build (1920 x 1080) on the demo
# congregation. "file|heading|explanation|crop" lines of make_captioned.sh's
# SHOTS list: the Store's caption is the heading and the explanation.
spec = (shots_root / "make_captioned.sh").read_text(encoding="utf-8")
screenshots = []
for name, head, sub in re.findall(r'^"([^"|]+\.png)\|([^"|]+)\|([^"|]+)\|[^"|]*"$', spec, re.M):
    sep = " " if head.endswith(("?", "!", ".")) else ". "
    screenshots.append((name, head + sep + sub + "."))
if not screenshots:
    sys.exit(f"error: no SHOTS entries found in {shots_root / 'make_captioned.sh'}")

# ---- checks against the limits Partner Center enforces --------------------
assert len(title) <= 256
assert len(description) <= 10000, len(description)
assert len(release_notes) <= 1500, len(release_notes)
assert len(short_description) <= 1000, len(short_description)
assert len(features) <= 20 and all(len(f) <= 200 for f in features), \
    [len(f) for f in features]
assert len(screenshots) <= 10 and all(len(c) <= 200 for _, c in screenshots)
assert len(search_terms) <= 7 and all(len(t) <= 30 for t in search_terms)
assert sum(len(t.split()) for t in search_terms) <= 21
missing = [s for s, _ in screenshots if not (shots_src / s).is_file()]
if missing:
    sys.exit(f"missing in {shots_src}: {', '.join(missing)} "
             "(run images/store-screenshots/make_captioned.sh)")

shots_dir.mkdir(parents=True, exist_ok=True)
images_dir.mkdir(parents=True, exist_ok=True)

# The 300x300 Store logo, from the program's icon.
logo = images_dir / "store-logo-300.png"
subprocess.run(["inkscape", str(icon_svg), "--export-type=png", f"--export-filename={logo}",
                "-w", "300", "-h", "300"], check=True, capture_output=True)

rows = []  # (field, id, type, default, en-us)
T = "Text"
rows += [
    ("Description", 2, T, "", description),
    ("ReleaseNotes", 3, T, "", release_notes),
    ("Title", 4, T, title, ""),
    ("ShortTitle", 5, T, "", ""),
    ("SortTitle", 6, T, "", ""),
    ("VoiceTitle", 7, T, "", ""),
    ("ShortDescription", 8, T, "", short_description),
    ("DevStudio", 9, T, dev_studio, ""),
    ("CopyrightTrademarkInformation", 12, T, copyright_, ""),
    ("AdditionalLicenseTerms", 13, T, license_terms, ""),
]
for old in shots_dir.glob("*.png"):
    old.unlink()
for i in range(10):
    path = ""
    if i < len(screenshots):
        name = f"{i + 1:02d}.png"
        shutil.copy2(shots_src / screenshots[i][0], shots_dir / name)
        path = f"{ROOT}/screenshots/{name}"
    rows.append((f"DesktopScreenshot{i + 1}", 100 + i, PATH_T, "", path))
for i in range(10):
    cap = screenshots[i][1] if i < len(screenshots) else ""
    rows.append((f"DesktopScreenshotCaption{i + 1}", 150 + i, T, "", cap))
for kind, base in (("Mobile", 200), ("Xbox", 300), ("Holographic", 400)):
    for i in range(10):
        rows.append((f"{kind}Screenshot{i + 1}", base + i, PATH_T, "", ""))
    for i in range(10):
        rows.append((f"{kind}ScreenshotCaption{i + 1}", base + 50 + i, T, "", ""))
rows.append(("StoreLogo720x1080", 600, PATH_T, "", ""))
rows.append(("StoreLogo1080x1080", 601, PATH_T, "", ""))
rows.append(("StoreLogo300x300", 602, PATH_T, "", f"{ROOT}/images/{logo.name}"))
rows.append(("OverrideLogosForWin10", 603, "True/False", "FALSE", ""))
for name, id_ in [("StoreLogoOverride150x150", 604), ("StoreLogoOverride71x71", 605),
                  ("PromoImage1920x1080", 606), ("PromoImage2400x1200", 607),
                  ("XboxBrandedKeyArt584x800", 608), ("XboxTitledHero1920x1080", 609),
                  ("XboxFeaturedPromo1080x1080", 610), ("OptionalPromo358x358", 611),
                  ("OptionalPromo1000x800", 612), ("OptionalPromo414x180", 613)]:
    rows.append((name, id_, PATH_T, "", ""))
for i in range(20):
    rows.append((f"Feature{i + 1}", 700 + i, T, "", features[i] if i < len(features) else ""))
for i in range(11):
    rows.append((f"MinimumHardwareReq{i + 1}", 800 + i, T, "", ""))
for i in range(11):
    rows.append((f"RecommendedHardwareReq{i + 1}", 850 + i, T, "", ""))
for i in range(7):
    rows.append((f"SearchTerm{i + 1}", 900 + i, T, "", search_terms[i] if i < len(search_terms) else ""))
rows.append(("TrailerToPlayAtTopOfListing", 999, PATH_T, "", ""))
for i in range(15):
    rows.append((f"Trailer{i + 1}", 1000 + i, PATH_T, "", ""))
for i in range(15):
    rows.append((f"TrailerTitle{i + 1}", 1020 + i, T, "", ""))
for i in range(15):
    rows.append((f"TrailerThumbnail{i + 1}", 1040 + i, PATH_T, "", ""))

with open(out / "listing.csv", "w", encoding="utf-8-sig", newline="") as f:
    w = csv.writer(f, quoting=csv.QUOTE_ALL, lineterminator="\r\n")
    w.writerow(["Field", "ID", "Type (Type)", "default", "en-us"])
    for r in rows:
        w.writerow([r[0], str(r[1]), r[2], r[3], r[4]])

print(f"{len(rows)} rows, description {len(description)} chars, "
      f"release notes {len(release_notes)} chars, {len(screenshots)} screenshots -> {out}")
print(f"Privacy policy URL (Partner Center > Properties): {privacy_url}")
if not screenshots:
    print("NOTE: no screenshots yet -- Partner Center needs at least one before submitting.")
