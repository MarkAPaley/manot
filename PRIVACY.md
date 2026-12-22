# manot privacy policy

*Effective 19 December 2026. Applies to manot 1.0.0 and later.*

manot is a desktop program for running a synagogue's Mishloach Manot
fundraiser. This policy explains what happens to the information you put
into it.

## The short version

- **manot collects nothing.** It has no accounts, no sign-in, no
  analytics, no advertising, no crash reporting and no update check. The
  author never receives, sees or stores any of your information.
- **Your data stays on your computer**, in a folder you choose.
- **Only the delivery-route features use the internet**, and only when
  someone uses them: finding map locations sends street addresses (not
  names) to the U.S. Census Bureau, the route map shows streets from
  OpenStreetMap, and drivers' directions open in Google Maps (details
  below).
- **Your congregation is responsible for the information it keeps** in
  manot, just as it is for a spreadsheet or a paper list.
- **Check the figures.** manot does the arithmetic for prices, totals and
  balances, but it comes with no warranty. Check the amounts before you
  charge anyone or rely on them.

## What manot stores, and where

Everything you enter is kept in ordinary files (dBase tables) in your
congregation's data folder. That is `manot-data` in your home folder
unless you choose another, and you can change it at any time with File >
Open data folder. This includes:

- households and the people in them: names in English and Hebrew,
  addresses, phone numbers and email addresses;
- orders, groups, payments, baskets, delivery routes and map locations;
- each household's status, including optional notes such as an
  "In memory of" line for this season's cards or a date until which gifts
  are paused (see "What manot keeps no record of" below);
- your settings, and a change log. The log records who changed what and
  when, using the computer's sign-in name as "who".

manot also keeps a small settings file, `manot.ini`, with your window size,
fonts and the location of the data folder. On Windows it is in
`%LOCALAPPDATA%\manot`, and on Linux in `~/.config/manot`. It holds no
information about members.

Files you create yourself (printed cards, labels, PDFs, exported contacts
or CSV files, and the yearly archive) are saved where you choose to save
them.

## What leaves your computer

All three uses below are part of delivery-route planning. A congregation
that delivers nothing, or plans its routes by hand, never uses them.

**Finding map locations.** The *Locate addresses* button (on the Print
tab, after a confirmation that says what will be sent) sends the
street addresses of the households to be delivered to, plus the
synagogue's own address, to the U.S. Census Bureau's public geocoder
(`geocoding.geo.census.gov`) over an encrypted connection (HTTPS). It sends
the street, city, state and ZIP code, plus a row number. It sends no names,
phone numbers, email addresses or anything else. It only happens when you
ask for it and confirm. The Census Bureau's own privacy policy covers what
happens to the request there: <https://www.census.gov/about/policies/privacy.html>.
If you prefer, type the locations in by hand (in the Addresses grid) and
never use it.

**The route map.** The route map is a page saved on your computer and
opened in your browser. It draws the routes over street maps that your
browser downloads from OpenStreetMap (`tile.openstreetmap.org`). The
browser asks for the map squares of the area being shown, so OpenStreetMap
can tell roughly which area is being looked at. The page sends no names
or addresses. See the OpenStreetMap Foundation's privacy policy:
<https://osmfoundation.org/wiki/Privacy_Policy>.

**Directions for drivers.** The drivers' sheets carry links and QR codes
that open the route in Google Maps. The QR codes are made on your own
computer. When a driver opens one, the street addresses of that route's
stops (not names) go to Google, under Google's privacy policy
(<https://policies.google.com/privacy>). Nothing is sent until someone
opens a link or scans a code.

Nothing else is sent anywhere by manot. When it prints, it hands a page
on your own computer to your own browser (Edge, Chrome or Chromium) to make
the PDF. manot itself sends no email: for emailed cards, it saves the PDFs
and a mailing list for you to send with your own email program.

## What manot keeps no record of

On purpose, manot has no fields for dates of birth, gender, religious
observance, income, health, or dates of death. It is not a yahrzeit or
memorial tracker. A date until which gifts are paused (for example during
mourning) clears itself once it has passed, and the "In memory of" card
line is emptied when the working season moves on to the next year. The
change log still records what those fields said, so that changes can be
checked later.

## Your congregation's responsibilities

Because the data never reaches the author, the congregation (or whoever
runs the fundraiser) decides what is entered, who may use the computer,
and how long the information is kept. Your local privacy law, and any
promises your congregation has made to its members, apply to that data in
the usual way. We suggest:

- **Encrypt the computer's disk:** BitLocker or Device Encryption on
  Windows, or disk encryption (LUKS) on Linux. This protects manot's
  folder, and everything else, if the computer is lost or stolen. manot
  does not encrypt its own data folder, and it does not have its own
  password, because a forgotten password would lock a congregation out of
  its records.
- **Use a separate sign-in** on a shared computer, so that the data folder
  is not open to everyone who uses it.
- **Think before putting the data folder in a shared or cloud folder**
  (OneDrive, Google Drive, Dropbox): everyone who can open that folder can
  read the data.
- **Keep backups**, and keep the yearly archive somewhere safe.
- **Enter only what the fundraiser needs**, and remove households that
  have left or asked to be removed.

The yearly archive can be saved as a password-protected zip (AES-256, a
standard format that common zip programs can open). It is only as strong
as the password you choose. If the password is lost, the archive cannot be
opened, by you or by anyone else.

## Accuracy of the figures

manot works out prices, reciprocal gifts, basket counts, totals and
balances from the orders, groups, prices and settings you enter. It is
tested, but it is free software provided **"as is", without warranty of
any kind**, under the GNU General Public License, version 2. It may contain
mistakes, and it can only be as right as the information entered. Please:

- **check the amounts** (each household's total, what it has paid and what
  it owes) before charging anyone, sending a bill or a reminder, or
  reporting the results;
- read the warnings Compute shows before relying on the results;
- check the printed reports against the payments you have actually
  received.

As the licence says, the author is not liable for any loss or damage
arising from use of the program, including incorrect amounts.

## Children

manot is a tool for synagogue volunteers and staff. It is not directed at
children, and it collects nothing from anyone, child or adult. A household
record may list children's names when the congregation chooses to enter
them, and that information stays on the congregation's computer like
everything else.

## Changes to this policy

If a future version of manot changes what it stores or sends, this policy
will be updated before that version is released, and the date at the top
will change.
