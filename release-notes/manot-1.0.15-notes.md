## What's new in 1.0.15

- **Starts on scaled Windows displays:** with Windows display scaling above 100% (150% is common on laptops), manot could stop at the start with "Position range overflow in .SendMoveSizeMessages". It now starts and lays out its windows properly at every scaling from 100% to 500%.
- **Hebrew keyboard the right way round:** the on-screen keyboard (Tools > Hebrew keyboard) showed its rows upside down and each row reversed. The letters are now where an Israeli keyboard has them, with the space bar at the bottom.
- **Otherwise the same:** nothing else looks or works differently, and your data files are unchanged.

## Also in 1.0.14

- **Order forms need not list your families:** a form can have a plain text box, "Who would you like to send to? One family per line", so the congregation's directory never has to go online. When the CSV is imported, manot matches the typed names on your own computer. It takes a name without asking only when it clearly means one household: "The Fergusons", "Bob Ferguson" and "Cohen, David & Sarah" all work.
- **Doubtful names wait for you** under the new **Typed names...** button in the import window: other spellings, initials, first names alone, two families with the same surname, and households in mourning or moved away. Accept manot's suggestion, choose one or more families, or leave the name out.
- **No name is dropped silently:** manot warns before importing if any typed name is still unmatched, lists those names afterwards, and records them in the Log. Forms with entries such as "Cohen, David & Sarah (#0142)" work as before.
- **OK no longer picks a family you did not choose:** in every "which family?" window, clicking OK with several matches and none clicked used to take the first one, or, where several families can be chosen, none at all. Now manot asks which one. One click and OK is enough.
- **Easier with the mouse:** an **Add to Chosen list** button where several families can be chosen, and right-click menus there, in the order-form and contacts import reviews, on the families of a new order and on the members of a group. Double-clicking a row in an import review matches its household.

## Also in 1.0.13

- **Column titles in full:** "Last name" in the People grid and "From MMDD" in the Addresses grid could be cut off at the sides, depending on the font and its size. Every column is now wide enough for the widest word of its title.
- **Otherwise the same:** nothing else looks or works differently, and your data files are unchanged.
- **For programmers:** objects used within a single routine (table readers, lists, files, dialogs) now mostly free themselves when it ends, through a small record, `TOwned`, in `uMUtils.pas`. It replaces 140 `try..finally` blocks in 24 units.

## Also in 1.0.12

- **Windows installers:** `manot-…-setup-win64.exe` and `-setup-win32.exe` install manot with a Start menu entry and, if you like, a desktop icon: for you alone by default (no administrator rights needed), or for all users. Uninstalling leaves your data and settings alone. The zips are still there for running manot without installing it.
- **One desktop icon, not two:** when the installer has put an icon on the desktop all users share, manot no longer offers to make another.

## Also in 1.0.11

- **Hebrew search finds the right families:** Hebrew and English spellings are now matched letter by letter. כהן finds Cohen, Kohen and Cohn (and Cohen finds כהן) but no longer every Hannah, and לוי finds Levi and Levy but no longer Leah. Before, names whose consonants merely sounded alike were matched too.

## Also in 1.0.10

- **Diet codes:** a household's Diet takes GF (gluten-free), LF (lactose-free), DF (dairy-free, which covers LF) and NF (nut-free), in any combination and typed any way ("nf gf" is kept as "GF NF"); anything else is refused with a note of what fits. NF picks the nut-free basket, and the basket labels, packing lists and driver sheets show a badge for each code. The older letters (N, G, D) become codes when the data opens; anything else that was in Diet moves to the household's Notes, through the change log.
- **Diet note on cards:** the card that goes with a basket for a household with a diet code carries a short note that the committee did its best but cannot guarantee the basket (Settings, "Diet note"; leave it blank for none). `{DIET}` names the household's diets in it, and in any card text. Cards sent by email and baskets donated in a household's name never carry it.
- **Phone search:** the search box finds a phone number however it is typed: "(201) 555-0101", "555-0101", "201-555-0101", "201.555.0101" or "+1 ...". Before, only the bare digits found it.
- **Right-click Cut, Copy, Paste and Delete** work in text fields in the Linux AppImage; before, Copy copied nothing and Cut and Delete did nothing (Ctrl+C, Ctrl+X and Ctrl+V were fine).
- **Narrower columns:** the Reciprocate title wraps as "Recip-" / "rocate", and the Cap is right-aligned like the other amounts.

## Also in 1.0.9

- **Clear button** (a broom) beside the filter box in every "which household?" window: Who is sending?, Send to which families?, Payment from which household?, Preview / Print the card for which household?, and the import questions.
- **Drag the divider** between the matches and the Chosen list in "Send to which families?" (and the Groups tab's "Add to ..."); it stays where you leave it.

## Also in 1.0.8

- **Drop-down lists** for A/C (Adult, Child) in the People grid and Type H/W/C/O (Home, Winter or seasonal home, College, Other) in the Addresses grid; any other letter is refused with a note of what fits.
- **Type Hebrew names without a Hebrew keyboard:** in the Hebrew name column, keys type the Hebrew letters an Israeli keyboard gives (T for Alef, C for Bet, ...). Hebrew typed from a Hebrew keyboard comes through as it is.
- **Tools > Hebrew keyboard:** a small on-screen keyboard of Hebrew letters (with space, hyphen, geresh, gershayim and Backspace) that types into the text box or grid cell last used, including the search box.
- **Blank Cap and Diet** show as a centred "-", like a zero; a blank Cap means no limit.
- **Column titles line up:** when the title row is two lines tall, two-word titles such as "Last name" are on two lines too.
- **This season's gifts** names the household it shows, and its hint follows the household picked.

## Also in 1.0.7

- **Panes stay where you leave them:** every splitter is put back where it was left last time.
- **Font zoom:** Ctrl+mouse wheel, Ctrl+NumPad+ / Ctrl+NumPad- (or Ctrl+= / Ctrl+-) make the fonts larger or smaller in every window; the size is kept.
- **Drop-down lists** for Type, Status, Delivery and If away in the Households grid, showing what each letter means; any other letter is refused with a note of what fits.
- **More columns fit:** column titles wrap onto two or three lines when needed, and the title row is only as tall as the columns in view need. Titles are centred, and so are the one-letter columns.
- **Clear button** (a broom) beside the search box; Esc clears it too.
- **Help > License** and **Help > Privacy policy** show both texts in a window.
- **Check the figures:** reminders on the Compute report, the Payments totals and the archive cover that the amounts come without warranty and should be checked before charging anyone.
- **Clearer hints** on the record buttons: "Next household", "New payment", and so on.

## Also in 1.0.6

- **IDs on the right:** household IDs in the household picker ("Who is sending?" and every other "which family?" question), and row numbers in the order-form and contacts import reviews, are now right-aligned like the other numbers.

## Also in 1.0.5

- **"In memory of" lasts one season:** the card line is a dedication for one season's cards. When the working season moves on to a later year (Settings > Switch season), manot says how many households have one, empties them, and lists them; the change log keeps what each said. Type it again for the new year where it is wanted.
- **Not a yahrzeit tracker:** the Mourning until and In memory of hints, and the README, now say plainly that manot keeps no dates of death and is not a yahrzeit or memorial record.

## Earlier, in 1.0.4

- **Numbers line up:** number and money columns are right-aligned, and a zero shows as a centred "-" instead of 0 or $0.00, in the grids and in the Payments, Orders and search lists. Editing a zero still shows 0.00.
- **Empty boxes:** a Yes/No never filled in shows as an empty box in every grid (on Windows it showed a dash).

## Also in 1.0.3

- **Windows:** on the One household tab the choices are spaced out and level with their captions, and a Yes/No field never filled in shows as an empty box instead of a dash.

## Also in 1.0.2

- **One household tab:** the Households list is now on a **Browse** tab, with a **One household** tab beside it that shows the selected household one field per line, using the same record buttons. Double-click a row to open it there; **New household** opens a blank one. The caption column fits the captions on screen, or stays where you drag its divider (double-click to fit again).
- **Hints:** pop-up hints explain every column of the main grids, every field on the One household tab, the search box and the season stage buttons.
- **Columns fit their contents:** grid columns size themselves to their title and the rows on screen, refitting as you scroll, edit or resize (at most about 40 characters; the hint shows a longer value in full).
- **Mourning until** has a calendar; leave it blank for "until further notice" (Delete clears it). The mourning columns are now the last in the list.
- **Change log** times show seconds.
- **Fixes:** showing a household no longer puts it into edit mode in the Linux AppImage, and the "desktop icon is there" message opens in the middle of the window.
- The demo congregation is now described as "fictional sample data".

## Downloads

| File | For |
|---|---|
| `manot-1.0.15.0-x86_64.AppImage` | Linux (64-bit): make it executable and run it. It carries its own Qt 6. |
| `manot-1.0.15.0-setup-win64.exe` | Windows (64-bit) installer. |
| `manot-1.0.15.0-setup-win32.exe` | Windows (32-bit) installer. |
| `manot-1.0.15.0-win64.zip` | Windows (64-bit) without installing: unzip anywhere and run `manot\manot.exe`. |
| `manot-1.0.15.0-win32.zip` | Windows (32-bit), the same. |
| `manot-1.0.15.0-x64.msix` | The Microsoft Store package (unsigned; the Store signs it). |
| `manot-1.0.15.0-SHA256SUMS.txt` | Checksums: `sha256sum -c manot-1.0.15.0-SHA256SUMS.txt --ignore-missing` |


