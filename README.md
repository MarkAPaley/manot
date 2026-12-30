# manot 1.0

A free (GPL v2+) desktop program for running a synagogue's Mishloach Manot
fundraiser: households, groups, orders, reciprocity, payments and baskets,
then the cards, labels, packing and delivery lists, and a permanent record
of the season, with Hebrew and English throughout. Built with
Lazarus/FreePascal on the filey skeleton, storing its data in dBase (DBF)
tables through TDbf.

The interface is in English by design (see "Not planned" below);
everything typed in, printed or archived can be Hebrew, English or both.

## Screenshots

The same pictures as in the Microsoft Store, taken with the made-up
demo congregation, Beth Demo: none of the names or numbers are real.

![Every household in one place: People, addresses and this season's gifts, with one search box for names, streets, phones and email.](images/store-screenshots/captioned/01-households.png)

![Finds the family you mean: Names that sound alike or are spelled differently all turn up: Cohen, Kohen, Cohn.](images/store-screenshots/captioned/02-search.png)

![Hebrew without a Hebrew keyboard: Type Hebrew names as on an Israeli keyboard, or click them on the on-screen keyboard in the Tools menu.](images/store-screenshots/captioned/08-hebrew-keyboard.png)

![An order in a few clicks: Pick the families and groups; the running total suggests the next multiple of 18.](images/store-screenshots/captioned/03-new-order.png)

![One click works out the whole season: Group orders expanded, gifts back added, baskets and money counted, and who to call listed.](images/store-screenshots/captioned/04-compute.png)

![Who has paid, and who still owes: Charged, paid and balance for every household, and each total rounded up to a multiple of 18.](images/store-screenshots/captioned/05-payments.png)

![Cards with every name, fitted for you: Preview any household's card, then check that every card fits before printing.](images/store-screenshots/captioned/06-cards.png)

![One household, every detail: A field per line: type, status, delivery, what to do if they are away, diet and mourning.](images/store-screenshots/captioned/07-one-household.png)

## Downloads

A release is these files (bundleme.sh writes them to `src/releases`, which git ignores):

| File | For |
| --- | --- |
| `manot-1.0.15.0-x86_64.AppImage` | Linux (64-bit): make it executable and run it. It carries its own Qt 6, so it needs nothing installed but a desktop. |
| `manot-1.0.15.0-setup-win64.exe` | Windows (64-bit) installer: for you alone by default (no administrator rights needed), or for all users. Uninstalling leaves your data and settings alone. |
| `manot-1.0.15.0-setup-win32.exe` | Windows (32-bit) installer, the same. |
| `manot-1.0.15.0-win64.zip` | Windows (64-bit) without installing: unzip anywhere and run `manot\manot.exe`. |
| `manot-1.0.15.0-win32.zip` | Windows (32-bit), the same. |
| `manot-1.0.15.0-x64.msix` | The Microsoft Store package (the Store signs and installs it). |
| `manot-1.0.15.0-SHA256SUMS.txt` | Checksums: `sha256sum -c manot-1.0.15.0-SHA256SUMS.txt --ignore-missing` |

While there is no desktop icon, manot offers at start to put one on the
desktop (and, on Linux, in the applications menu) until the offer is
declined; Tools > "Create a desktop icon" does it at any time. The Windows
build run under Wine makes a Linux launcher instead (`manot-Wine.desktop`,
on the desktop and in the menu) that starts that copy of `manot.exe`
through Wine.

## What it does

| Tab | What it does |
| --- | --- |
| Households | One search box finds a household by any part of a name (English or Hebrew), street, phone, email or `#ID`, with sound-alike matching (Daitch-Mokotoff), nicknames (Bob = Robert) and typo tolerance (Rosenburg finds Rosenberg). English and Hebrew spellings find each other letter by letter (Cohen finds כהן and כהן finds Cohen, Kohen and Cohn), without lumping together names that only sound vaguely alike (Hannah). Grid for households; people, addresses (home, winter, college, with date ranges) and this season's gifts underneath. Hebrew names can be typed without a Hebrew keyboard: in the Hebrew name column the keys give the letters of an Israeli keyboard (T for Alef), and Tools > Hebrew keyboard shows an on-screen one that types into the last box or cell used. |
| Groups | Groups with prices; list members (add with the multi-family picker). "Everyone in the congregation" is computed. One-basket groups and sending groups (the Sisterhood). |
| Orders | This season's orders with names. New order dialog (sender or sending group, families, groups, running total, next multiple of 18). Import order-form CSVs (Tally or similar), with a review window; families can be picked from a list on the form or simply typed (see "Order forms" below). |
| Compute | Expands group orders, adds reciprocal gifts in first-come order with caps (hold for contact, or drop), counts baskets (including card-only and shipped for members away at Purim), and reports money, people to contact, warnings and the three biggest cards. |
| Payments | Each household's charges, held amounts, payments and balance, with filters; record payments. |
| Baskets | Basket types and contents; shopping list with spares and cost. |
| **Cards** | The card designer. Four ready-made designs (Classic, Modern, Festive, Pre-printed stock) and your own; paper (Letter/A4) and 1, 2 or 4 cards per sheet; a background image from Canva, Word or anything that exports PNG/JPG, with the text window drawn by dragging on the preview; headline, "To:" line, "Sent with love by:", footer, fonts, sizes, colours, name order, overflow rule, route code, QR code, cut lines, and extra CSS for experts. Live preview of the biggest, smallest or any household's card. **Check fit of every card** lays out the whole season and reports what shrank or continued. Print all cards, only the cards changed since the last final print, one household's card, or the emailed cards (one PDF each plus a CSV for a mail merge). |
| **Print** | Locate addresses on the map and plan delivery routes (see below), or number them by ZIP, street and house number; show the routes on a map; basket labels and shipping labels on Avery 5160 / 5163 / 5164 / L7160 (start part-way down a used sheet); packing list; driver sheets with Google Maps QR codes; statements (everyone, or balance due); shipping-address CSV; printer calibration. |
| **Archive** | The season's master PDF, snapshot of every table, public summary, SHA-256 checksums, and the office copy as one AES-256-encrypted zip. "Check a file" tells you whether a PDF or zip is exactly the one archived. |
| Settings | Prices and policies for the working season, printing settings; switch seasons. |
| File menu | **Import contacts (vCard)**, **export all households (or one) as contacts**, and **watch a folder** for new order-form exports and contacts. Order-form CSVs and .vcf files can also be dragged onto the window. |
| Log | Every change, with who made it. |
| Tools menu | **Screen font** (every window, grid and list) and **Button and menu font**, kept in the settings file. They start as manot's standard fonts, picked for readability: DejaVu Serif 12 and DejaVu Sans 11 bold on Linux, Georgia 12 and Segoe UI 11 bold on Windows (the desktop's own font where one is missing); **Default fonts** goes back to them. **Ctrl+mouse wheel**, **Ctrl+NumPad+ / Ctrl+NumPad-** (or Ctrl+= / Ctrl+-) make both a point larger or smaller in any window, and the sizes are kept. (In the Linux AppImage the menus keep the desktop's font; buttons and everything else follow these.) **Create a desktop icon.** |
| Help menu | **License** and **Privacy policy** open the text in a window (both are built into the program, so every package shows the same words), with a button for the full GPL or the published policy on the web; **About manot**. |
| Layout | Every splitter (between the household list and the grid, the grid and the People pane, and on the Groups, Payments, Baskets and Cards tabs) is put back where it was left last time. The search box has a Clear button (the broom), and Esc clears it too. In the Households grid, Type, Status, Delivery and If away drop down a list of their only choices, and a letter that is not one of them is refused with a note saying what fits; one-letter columns are centred, and every column title is centred. |
| Help menu | **About** shows the version and the build: `[WPO build]` for a release, `[Release build]` for the everyday Release mode, `[Debug build]` for the Debug mode. The Microsoft Store version adds `Microsoft Store package`: `[WPO build, Microsoft Store package]`. |

**File > Create a demo congregation** fills an empty folder with 300
fictional sample households (plus staff), orders and payments, including the hard
cases (Rosenbaum/Rosenberg/Rosenfeld on one street, Cohen/Kohen/כהן,
Hebrew-script households, snowbirds, and Ichabod Ferguson). Use it to try
the Cards, Print and Archive tabs.

## Privacy, and checking the figures

manot collects nothing and sends nothing to its author: no accounts,
analytics or update checks, and the data stays in the congregation's own
data folder. Only the delivery-route features use the internet, and only
when someone uses them: Locate addresses sends street addresses (no names)
to the U.S. Census Bureau's geocoder, the route map shows streets from
OpenStreetMap, and the drivers' links and QR codes open the route in
Google Maps. The congregation is responsible for what it keeps; disk
encryption (BitLocker, LUKS) is the recommended protection, rather than a
password of manot's own that a volunteer could forget.

**Check the figures.** manot works out prices, totals and balances, but it
is provided as is, without warranty (GPL v2, sections 11 and 12). Check
the amounts before charging anyone or reporting the results.

The full policy is [PRIVACY.md](PRIVACY.md), published at
<https://gist.github.com/MarkAPaley/5bfbc8307ac6a31b5cdcfcb6a167a564> (the Store listing's privacy policy link).

## How printing works

manot writes each print-out as an HTML page and has a browser print it to
PDF in the background, headless: **Microsoft Edge** (already on every
Windows 10/11 PC), or Google Chrome or Chromium. The browser does the hard
parts of Hebrew and English together (bidi, shaping, line breaking), and the
PDF has real, searchable text with the fonts embedded. The PDF opens in your
PDF viewer; print it at **Actual size / 100%**.

* The six fonts are bundled (`fonts/`, SIL Open Font License), loaded by
  the page itself, so nothing is installed and every PC prints the same.
* Print-outs go to `print/<year>/` in the data folder, each with a copy of
  `fonts/` and `assets/`, so the folder can be copied to another PC.
* No browser found? The HTML opens in your web browser instead: print it
  with Ctrl+P at 100% with "Background graphics" on. Settings > "Browser
  used for printing" can point manot at a browser it did not find (on
  Linux a snap-packaged Chromium may not be able to read hidden folders).

### Cards: the auto-fit ladder

Each card's names are tried at full size in one column, then two, then
three (the design's limit), first insisting that no name wraps onto a second
line (down to three quarters of full size), then allowing it; then smaller
type, down to the design's smallest size. A card that still does not fit
either **continues on another card** (marked "continued", printed right
after it) or **ends with "...and N more"**, as the design says. "Check fit
of every card" reports the result for the whole season before you print.

Names on a card come from each sender's "Name on cards" (DONATEDBY; type
"Anonymous" there for anonymous senders), in the order the design asks for
(sending groups first, by surname, or as ordered).

A household's "In memory of (card line)" (INMEMORY) is printed as typed,
in smaller italics under its name (in brackets after it when names flow
on one line), for example "In memory of David Cohen" or "לעילוי נשמת ...".
It is a dedication for one season's cards: when the working season moves on
to a later year (Settings), manot empties every household's line, after
saying how many it will clear and then listing them (the change log keeps
what each one said). Type it again for the new year where it is wanted.

A household's Status is A (active), D (deceased: nothing is sent to it,
and it is left out of reciprocity and exported contacts), M (moved away;
also left out of exported contacts) or L (in mourning: still a member, so
its contact is exported, but Compute warns about every gift to it, so a
volunteer can review). "Mourning until" (MOURNTO) is optional: when it is set,
Compute stops warning once mourning ends before Purim, and manot sets the
household back to A, through the change log, the first time it opens the
data after that date, clearing the date. Left blank, L stays until someone
changes it.

A household's Diet takes the codes GF (gluten-free), LF (lactose-free), DF
(dairy-free: no milk at all, so it covers LF) and NF (nut-free), in any
combination, typed any way ("nf gf" is kept as "GF NF"). NF gets the
nut-free basket (a basket type whose name contains "nut"). The codes show
as badges on the basket labels, packing lists and driver sheets, and the
card that goes with the basket carries a short diet note (Settings, "Diet
note"): by default, that the committee did its best but cannot guarantee
the basket, since volunteers do the packing and the packaged foods come
from manufacturers it does not control. `{DIET}` in it becomes the
household's diets; leave it blank for no note. The note is not printed on
a card sent by email or for a basket donated in the household's name.
Before 1.0.10 Diet held letters (N, G, D) and notes: manot changes them to
codes when it opens the data, and anything without a code goes to the
household's Notes, through the change log.

**What manot is not: a yahrzeit or memorial tracker.** It keeps no dates
of death and no Hebrew dates, the mourning date clears itself once it has
passed, and the "In memory of" line lasts one season. That is on purpose:
yahrzeit lists, memorial plaques and their reminders are a solemn service
that belongs in the synagogue's membership or yahrzeit system, not in a
Purim fundraiser. Please don't use these fields for it, and manot will not
grow such a feature.

Texts can use `{SYNAGOGUE}`, `{YEAR}`, `{HEBYEAR}` (5787), `{HEBYEARH}`
(תשפ״ז), `{RECIPIENT}`, `{ROUTE}`, `{COUNT}`, `{ID}` and `{DIET}` (the
recipient's diets, "gluten-free and nut-free"). Extra CSS applies
after manot's own; the card's parts are `.card .bgimg .frame .win
.headline .to .rcpt .intro .names .mem .dietnote .footer .route .qr`
(`.mem` is the "In memory of" line, `.dietnote` the diet note).

**Final print.** Tick "Final print" when printing the real cards: manot
remembers a fingerprint of every card (CARDLOG table). After a late order or
a corrected name, **Print changed cards** prints just the cards that differ,
and the master PDF lists them as reprints.

### Calibration

Print tab > "Print calibration page" prints lines exactly 1 inch from the
top and left edges, the card outlines, and (page 2) the season's biggest and
smallest cards. Measure, enter the error in millimetres for that printer,
Save, print again. Cards and labels then print shifted by that amount.
Offsets are kept per printer name.

### The archive

Archive tab > Make the archive:

1. **Snapshot**: every table as .DBF (+ .MDX) and as CSV, the card designs,
   README and CHECKSUMS.txt (SHA-256 of every file, `sha256sum -c` works).
2. **Master PDF**: cover summary (totals, money, contents, checksums), every
   card as printed four to a page with "Card N of M" and the route code,
   index by recipient (with links to the cards), sender cross-reference,
   reciprocity log (added, held for a call, dropped), print runs and
   reprints and late orders, and every table: structure, record count
   including deleted rows, and this season's rows. Every page is stamped
   "manot · Purim 5787 · Final · generated ..." with "page N of M".
3. **Public summary**: totals and a thank-you list of participating
   households (without those marked "Not listed").
4. **Office copy**: all of the above in one zip, AES-256 encrypted when you
   give a password (open with 7-Zip, WinZip, WinRAR, PeaZip or Keka; the
   weak old "ZipCrypto" is not used). The unencrypted copies are removed.

The checksums of the master PDF and snapshot are kept in SETTINGS for the
year, and Archive > "Check a file against the archive" compares any file
with them.

## Contacts (vCard)

**File > Import contacts** reads .vcf files from Google Contacts, Outlook
(vCard 2.1, including Hebrew in Windows code pages and quoted-printable),
an iPhone or Android, and vCard 4.0, several contacts per file. Each
contact is matched to a household by manot's own ID (on contacts this
congregation's manot exported), then email, then phone, then a clear name
match (an email or phone more than one household has is left for you to
choose, here and in the order-form import), and you review
the result before anything changes:

* **Update** adds only what the household is missing: an email or phone,
  a person, an address if it has none. Nothing is overwritten.
* **New household** creates the household with its people, email, phone
  and address.
* **Skip** leaves it alone.

**File > Export all households as contacts** writes one contact per active
household (vCard 3.0: the name on cards, the adults, emails, phones, home
address and the manot ID), ready for Google Contacts, Outlook or a phone;
**Export this household** writes one, e.g. to share from a phone.

## Order forms, without publishing the directory

An online or typed-up form does not have to list the congregation's
families. Give it a plain text box, "Who would you like to send to? One
family per line", and manot looks the names up on this computer when the
CSV is imported:

* A name is taken without asking only when it can mean one household:
  every word is one of its names as written (or a nickname: Bob for
  Robert), the whole surname is there, the household is active, and no
  other comes close. "The Fergusons" and "Cohen, David & Sarah" both work.
* Anything else (two Cohen families, another spelling, a first name alone,
  an initial, a family in mourning or moved away) waits under **Typed
  names...** in the review window, with manot's best guess if one family
  stands out: accept it, choose another family (or several, for a line that names several), or
  leave it out.
* A name still unmatched gets no order. manot warns before importing, lists
  those names afterwards, and puts them in the Log.

Forms whose list entries end in the member ID, "Cohen, David & Sarah
(#0142)", work as before, and a form can mix the two. The columns are
guessed from their wording; **Columns...** corrects them.

## The watched folder and drag-and-drop

**File > Watch a folder for new files** (your Downloads folder, say): every
10 seconds manot looks for new `.csv` (order-form exports) and `.vcf`
(contacts) files that have finished saving, and asks whether to import
each. After an import the file moves into the folder's `imported`
subfolder; "No" leaves it until manot is next started. It never interrupts
an open window. The folder is remembered on that PC (it is not shared with
other volunteers). Files can also be **dragged onto the manot window**.

## Route planning

Print tab, *Delivery routes*:

1. **Drivers start at**: the synagogue's address.
2. **Locate addresses** finds each delivery address on the map with the
   U.S. Census Bureau's free geocoder (no account or key; only the street
   addresses are sent, no names). It runs through `curl`, which comes with
   Windows 10/11 and Linux. Addresses it cannot find are listed; type their
   latitude and longitude (from any map) into the Addresses grid, or fix the
   spelling and locate again. An edited address counts as not located until
   it is looked up again.
3. **Plan routes** (*By map: shortest drives*) cuts the town into slices
   around the synagogue with the stops-per-route you set, orders each route
   from the nearest stop outward and removes crossings (2-opt), then moves
   stops between routes while that shortens the total. On the demo town it
   cuts 260 km of straight-line driving to 42 km. Stops without a location
   join the route that already visits their street or ZIP code. *By ZIP
   code and street* is still there, and every route stays editable by hand.
4. **Show route map** opens the routes in your web browser over
   OpenStreetMap (internet needed for the streets), each route in its own
   colour with numbered stops and its distance; stops not on the map are
   listed.

Driver sheets show each route's distance ("about 2.0 mi of driving":
straight lines times 1.3, a rough guide). The demo congregation's addresses
are invented, so the demo gives them invented map positions (marked *D*) on
an invented grid; use real addresses to see real streets.

## Building

Developed with Lazarus 4.99 and FPC 3.3.1 (fpcupdeluxe) on Linux; the
release builds are cross-compiled for Windows from there. The program is
plain `{$mode objfpc}`, with no Delphi-only features, and needs only the
LCL package (TDbf, the CSV reader, zlib and fpjson are part of FPC).

    lazbuild manot.lpi                     # Release (Linux GTK2, everyday use)
    lazbuild --build-mode=Debug manot.lpi  # range checks, heap trace

The release builds use whole-program optimisation, two passes each:
"Linux WPO Pass1/2" (the qt6 widgetset), "Win64 WPO Pass1/2" and "Win32 WPO
Pass1/2". `bundleme.sh` does the whole release: it sorts the units' members
with pasmembersort (after saving the sources to `../backups`), builds the six
modes, and packages the downloads above into `src/releases`:

    bash src/bundleme.sh [--no-sort] [--no-build] [--no-win32]
                         [--no-installer] [--no-msix]
    bash src/bundleme.sh --format-only [--dry-run]

`--format-only` only sorts and formats the sources. A version that is already
tagged is not built again, as that would overwrite the published files' local
copies: raise the version first, or add `--rebuild-published`.

Its header lists the tools it needs. Besides lazbuild and the Windows
cross-compilers, the Linux build needs **libQt6Pas** (Lazarus's bridge to
Qt 6), built once from Lazarus's `lcl/interfaces/qt6/cbindings` (`qmake6
Qt6Pas.pro && make`) and kept in `~/.local/lib`; the AppImage also needs
`linuxdeploy-x86_64.AppImage` and `linuxdeploy-plugin-qt-x86_64.AppImage` on
the PATH. The Windows installers are made from `windows/manot-setup.iss` by
Inno Setup, run under Wine. The Store package's identity comes from `Windows Store
Information.txt`. The Linux AppImage is Qt rather than GTK2 because a
bundled GTK2 loads the desktop's own GTK theme engines and modules, which
bring the system's GTK in beside it, and the program hangs at start.

`make_store_listing.py` writes the Microsoft Store listing to import into
Partner Center (`src/store-listing/`, which git ignores), with the
screenshots in `images/store-screenshots/` and the Store logo made from
`images/manot-icon.svg`, the icon's source (`images/manot.png`, 256 x 256,
is the AppImage's icon and `images/manot-1024.png` the MSIX logos').

**Ship the `fonts` and `assets` folders next to the program** (or one or
two folders above it; `/usr/share/manot` on Linux, or set
`MANOT_RESOURCES`). The packages above do.

## Tests

`tests/manottest.lpr` is a console program that tests everything except the
windows: names, calendar, engine, data layer, demo data, search, import,
SHA-256, AES-256, HMAC and PBKDF2 against published test
vectors; zips (read back with FPC's unzipper, and the AES zip decrypted
independently); the season model; routes; card designs; the card page
(valid UTF-8, escaping); the print-outs; final prints and changed cards;
the snapshot (every checksum verified). With a browser present (or
`MANOT_BROWSER` set) it also prints the cards, reads back the fit report,
makes the whole archive and decrypts the office zip. It also tests vCards in
the styles of Google, iPhone, Outlook 2.1 (Hebrew, quoted-printable),
vCard 4.0 and UTF-16; exporting every household and reading it back;
importing new and known contacts; the route planner; the Census reply
parser; and, with curl and the internet, a live lookup of two public
addresses (the Census Bureau and the White House) and one invented one.

    fpc -Mobjfpc -Fu. -Fu<lazarus>/components/lazutils/lib/<cpu>-<os> \
        -FUlib tests/manottest.lpr
    MANOT_RESOURCES=. tests/manottest [some-tally-export.csv]

It passes built normally and with `-Cr -Co -Ct -Ci` (range, overflow,
stack and object checks); the debug build of the program shows no leaks.

## Running

    manot                         # last data folder, or ~/manot-data
    manot --data=/path/to/folder  # a specific data folder
    manot --import=forms.csv      # open the import review on start-up

The data folder holds one `.DBF` (plus `.MDX`) per table, `designs/` (card
designs and background images), `print/<year>/` (print-outs),
`archive/<year>/`, a `backup` folder for upgraded tables, and `manot.log`.

Settings that belong to the PC rather than the congregation live in
`manot.ini`: `~/.config/manot/manot.ini` on Linux,
`%LOCALAPPDATA%\manot\manot.ini` on Windows. It holds the data folder last
used, the watched folder, the window's position and size (restored on the
same monitor, or brought back on screen if that monitor is gone), the two
fonts, and whether the desktop icon offer was declined. A `manot.cfg` from 0.3 is
read once into it.

## Design notes worth knowing

* **Text is UTF-8 everywhere.** DBF character fields are sized in bytes;
  every write is cut on a character boundary. TDbf's code-page translation
  is switched off, so a Hebrew-locale Windows PC cannot corrupt Hebrew text.
* **Reciprocity needs one pass.** A reciprocal gift A to X can only make X
  reciprocate back to A, and X to A already exists, so nothing cascades.
* **Compute rewrites rows in place**, so it takes about 0.2 seconds (TDbf's
  bulk deletes were quadratic). Only ID columns are indexed.
* **Printing never changes orders.** Every print-out runs Compute in memory
  (TSeason) so the cards, labels and lists always agree.
* **PDF tagging is off** (`--disable-pdf-tagging`): the accessibility tree
  made the master PDF 32 MB instead of 3 MB. Links still work.
* **Long tables are printed in chunks** of 150 rows: one table running over
  hundreds of pages made the browser's print layout fail silently. If the
  master is still too big for one print job, the table appendix becomes a
  second PDF in the same zip.
* **IDs are never reused.** A household, order or payment gets one more
  than the highest ID its table has ever handed out (kept in SETTINGS as
  NEXTID.*), so a deleted family's number never goes to a new family, and
  last year's archive, labels and order-form lists keep meaning what they
  said.
* **Each data folder has a congregation code** (CONGCODE: six letters and
  digits, made at random once). Exported contacts carry it with the
  household's ID, and an imported contact's ID is used only when the code
  is this congregation's, so another synagogue's household #38 is never
  taken for this one's.
* **Map locations remember their address.** Each one is stored with a
  fingerprint of the address it was found for (GEOKEY), so changing an
  address can never leave a stale location behind.
* **Your coding conventions:** paths are always joined with `CombinePath`
  (which wraps `TFilePath.Combine`); pages are built with a TStringBuilder
  (`THtmlOut`) and smaller strings with `sb()`; comparisons are UTF-8 aware.

## Not in this version (later, as needed)

* A Mac build, and a web front end for drivers and volunteers.
* Road-network routing: routes are planned on straight-line distances,
  which suit a town but not, say, a river with one bridge.
* Geocoding outside the US (type the location in by hand).

Not planned: a Hebrew (or other) translation of the interface. manot
handles a congregation's money, so its menus, buttons, messages and
reports stay in English only: one wording for every amount, status and
warning, to check and to support. Names, addresses, card texts and
everything printed take Hebrew as well as English.

## Files

| File | Contents |
| --- | --- |
| `manot.lpr`, `manot.lpi` | Program and project |
| `uMain.pas/.lfm` | Main window |
| `uCardsTab.pas` | Cards tab: the card designer, preview, fit check and card printing |
| `uPrintTabs.pas` | Print and Archive tabs, and what they share with the Cards tab |
| `uWatch.pas` | Contacts in and out, files dropped on the window, the watched folder |
| `uSettings.pas` | `manot.ini`: per-PC settings, window position and size |
| `uFonts.pas` | The screen and button/menu fonts, on every window and the menus |
| `uDesktop.pas` | The desktop icon (Linux launcher, Windows shortcut, Linux launcher for the Windows build under Wine) |
| `uDialogs.pas` | Order, payment and import-review windows |
| `uPicker.pas` | Household picker (single and multiple) |
| `uRowMenu.pas` | Right-click menus on the rows of lists and grids |
| `uData.pas` | Data layer: tables, settings, IDs, change log, engine bridge |
| `uDBF.pas` | Table definitions, TAccessDbf (from filey) |
| `uEngine.pas` | Compute: groups, reciprocity, caps, baskets, money |
| `uSeason.pas` | The season for printing: cards, delivery, addresses, routes |
| `uCards.pas` | Card designs, card HTML, fit report, final-print log |
| `uPrintouts.pas` | Labels, packing lists, driver sheets, statements, CSVs |
| `uArchive.pas` | Snapshot, master PDF, public summary, office zip |
| `uPrint.pas` | Browser discovery, headless printing, report pages, running programs |
| `uVCard.pas` | Contacts: vCard reading, writing, matching and import |
| `uGeo.pas` | Map locations: the Census geocoder, the synagogue's location |
| `uRoute.pas` | Route planner: sweep, nearest neighbour, 2-opt, moves between routes |
| `uZipWrite.pas` | Zip writer with AES-256 (WinZip AE-2) |
| `uCrypt.pas` | SHA-256, AES-256, HMAC-SHA1, PBKDF2 |
| `uReport.pas` | The Compute report |
| `uSearch.pas` | In-memory household search |
| `uDiet.pas` | Diet codes (GF, LF, DF, NF): reading, showing, older letters |
| `uNames.pas` | Daitch-Mokotoff, Hebrew normalization, edit distance, nicknames |
| `uImport.pas` | Order-form CSV import |
| `uHebCal.pas` | Hebrew calendar and Purim dates |
| `uDemo.pas` | Demo congregation |
| `uMUtils.pas` | Small shared helpers, and `TOwned`, which frees an object when its routine ends |
| `assets/manot-cards.js` | Auto-fit, card layout, QR codes, fit report (runs in the page) |
| `assets/qrcode*.js` | QR code library (MIT) |
| `assets/leaflet/` | Map library for the route map (BSD) |
| `fonts/` | The six bundled fonts, `manot-fonts.css`, licences |
| `tests/manottest.lpr` | Console tests |
| `bundleme.sh` | Builds and packages a release (see Building) |
| `publish-release.sh` | Checks a packaged release and publishes it on GitHub (`--dry-run` only checks) |
