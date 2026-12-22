{ manot - uArchive.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

{ ==============================================================================
   uArchive

   The season's permanent record (design plan, "Master PDF archive"):

   1. A snapshot: a zip of every table (.DBF and .MDX) as it stands, a CSV
      copy of each table (readable without manot in twenty years), the card
      designs, and CHECKSUMS.txt (SHA-256 of every file).
   2. The master PDF, from the same HTML pipeline as the cards:
        cover summary (year, date, totals, checksums)
        every card as printed, four to a page, "Card N of M" and route code
        index by recipient, linked to the cards
        sender cross-reference
        reciprocity log (added, held for a call, dropped by caps)
        changes appendix (print batches, reprinted cards, late orders)
        table appendix: every DBF's structure, record count including
          deleted rows, and every record (full master only)
      Every page is stamped "manot · Purim 5787 · Final · generated ..."
      with "page N of M"; the text is real, searchable text with the fonts
      embedded.
   3. A public summary PDF: totals and the list of participating households
      (without the ones who asked not to be listed), no addresses or money.
   4. The office copy: master PDF + snapshot + public summary + checksums in
      one zip, encrypted with AES-256 when a password is given (uZipWrite).
      The unencrypted master and snapshot are then removed, since the data
      folder may be on a shared drive.

   The SHA-256 of the master PDF and of the snapshot are stored in SETTINGS
   (ARCHMASTER, ARCHSNAP, ARCHWHEN, ARCHSTATUS for the year), so a copy found
   later can be checked against what the committee made.
============================================================================== }

unit uArchive;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, uData, uSeason, uCards, uPrint, uMUtils;

type
  TProgressProc = procedure(const AMessage: String) of object;

  TArchiveOptions = record
    Final: Boolean;          // "Final" or "Draft" in the stamp
    Password: String;        // '' = office zip not encrypted
    KeepPlainCopies: Boolean;
    IncludeTables: Boolean;  // the table appendix (full master)
  end;

  TArchiveResult = record
    Folder: String;
    OfficeZip: String;
    PublicPDF: String;
    MasterPDF: String;       // '' when removed after zipping
    TablesPDF: String;       // only when the appendix had to be its own PDF
    SnapshotZip: String;     // '' when removed after zipping
    MasterSHA, SnapshotSHA, OfficeSHA: String;
    Encrypted: Boolean;
  end;

function ArchiveFolder(AData: TManotData): String;
// Writes the snapshot zip. AChecksums receives "sha256  name" lines.
// Returns the zip's SHA-256.
function MakeSnapshot(AData: TManotData; const AZipFile, AWorkDir: String;
  AChecksums: TStrings): String;
function MasterHTML(AData: TManotData; ASeason: TSeason; const D: TCardDesign;
  const AOutDir, AStamp, ASnapshotSHA: String; AChecksums: TStrings;
  AIncludeTables: Boolean): String;
function PublicSummaryHTML(AData: TManotData; ASeason: TSeason; const AStamp: String): String;
function BuildArchive(AData: TManotData; const ABrowser: String; const AOptions: TArchiveOptions;
  AOnWait: TWaitCallback; AOnProgress: TProgressProc; out AResult: TArchiveResult;
  out AError: String): Boolean;

implementation

uses
  db, Dbf, uDBF, uEngine, uCrypt, uZipWrite, uHebCal, LazUTF8;

const
  CHUNK_ROWS = 150; // one huge <table> makes the browser's print layout slow
                    // enough to fail (seen at ~25,000 rows); many small ones
                    // print quickly

procedure AddIndex(H: THtmlOut; ASeason: TSeason);
var
  Order: array of Integer;
  i, j, t: Integer;
begin
  Order := nil;
  SetLength(Order, Length(ASeason.Cards));
  for i := 0 to High(Order) do Order[i] := i;
  for i := 1 to High(Order) do
  begin
    t := Order[i];
    j := i - 1;
    while (j >= 0) and (CompareStr(ASeason.Cards[t].SortKey, ASeason.Cards[Order[j]].SortKey) < 0) do
    begin
      Order[j + 1] := Order[j];
      Dec(j);
    end;
    Order[j + 1] := t;
  end;
  H.Line('<h1 id="index" class="pagebreak">Index by recipient</h1>');
  H.Line('<table class="list small"><thead><tr><th>Recipient</th><th>Name on card</th>' +
    '<th>Code</th><th>How</th><th class="num">Names</th><th class="num">Card</th></tr></thead><tbody>');
  for i := 0 to High(Order) do
    with ASeason.Cards[Order[i]] do
    begin
      if (i > 0) and (i mod CHUNK_ROWS = 0) then
        H.Line('</tbody></table><table class="list small"><thead><tr><th>Recipient</th>' +
          '<th>Name on card</th><th>Code</th><th>How</th><th class="num">Names</th>' +
          '<th class="num">Card</th></tr></thead><tbody>');
      H.Add('<tr><td dir="auto">');
      H.Esc(LegalName);
      H.Add('</td><td dir="auto">');
      H.Esc(Recipient);
      H.Add('</td><td>');
      H.Esc(RouteCode);
      H.Add('</td><td>');
      H.Esc(DeliveryCaption(Delivery));
      H.Add('</td><td class="num">' + IntToStr(Length(Senders)) + '</td>');
      H.Line('<td class="num"><span class="cardref" data-k="' + Key + '"></span></td></tr>');
    end;
  H.Line('</tbody></table>');
end;

function ArchiveCSS: String;
begin
  Result :=
    '.cover .kicker { font: 600 10pt "Heebo", sans-serif; color: #b08d3c; letter-spacing: .08em; text-transform: uppercase; margin-top: 0.4in; }' + LineEnding +
    '.cover .title { font: 700 30pt/1.1 "Frank Ruhl Libre", serif; color: #1f3a68; margin: 6pt 0; }' + LineEnding +
    '.cover .subtitle { font: 15pt "Frank Ruhl Libre", serif; margin-bottom: 4pt; }' + LineEnding +
    '.cover .cols { display: grid; grid-template-columns: 1fr 1fr; gap: 0.35in; margin-top: 10pt; }' + LineEnding +
    '.cover .sha { font: 6.5pt/1.35 monospace; color: #333; word-break: break-all; margin: 3pt 0; }' + LineEnding +
    '.toc a { color: #1f3a68; } a { color: inherit; text-decoration: none; }' + LineEnding +
    '#cards-h { break-before: page; }' + LineEnding +
    'section.wide { page: wide; }' + LineEnding +
    'section.wide table.tiny { font-size: 6pt; }' + LineEnding +
    'table.tiny td { overflow-wrap: anywhere; }' + LineEnding +
    'table.tiny td.s { white-space: nowrap; overflow-wrap: normal; }' + LineEnding +
    'table.tiny th { word-break: break-all; font-size: 5.5pt; }' + LineEnding +
    'table.struct { width: auto; min-width: 3.5in; }' + LineEnding +
    'table.struct th { word-break: normal; font-size: 6.5pt; }';
end;

function ArchiveFolder(AData: TManotData): String;
begin
  Result := CombinePath(CombinePath(AData.Dir, 'archive'), IntToStr(AData.Year));
end;

procedure DeleteFolder(const ADir: String);
var
  SR: TSearchRec;
begin
  if FindFirst(CombinePath(ADir, '*'), faAnyFile, SR) = 0 then
    try
      repeat
        if (SR.Name = '.') or (SR.Name = '..') then Continue;
        if (SR.Attr and faDirectory) <> 0 then DeleteFolder(CombinePath(ADir, SR.Name))
        else DeleteFile(CombinePath(ADir, SR.Name));
      until FindNext(SR) <> 0;
    finally
      FindClose(SR);
    end;
  RemoveDir(ADir);
end;

function FieldText(AField: TField): String;
begin
  if AField.IsNull then Exit('');
  case AField.DataType of
    ftBoolean: if AField.AsBoolean then Result := 'Y' else Result := 'N';
    ftDate: Result := FormatDateTime('yyyy-mm-dd', AField.AsDateTime);
    ftDateTime, ftTimeStamp: Result := FormatDateTime('yyyy-mm-dd hh:nn:ss', AField.AsDateTime);
    ftFloat, ftCurrency, ftBCD: Result := FloatToStr(AField.AsFloat);
  else
    Result := AField.AsString;
  end;
end;

function FieldTypeName(AField: TField): String;
begin
  case AField.DataType of
    ftString, ftFixedChar, ftWideString: Result := 'Character';
    ftInteger, ftSmallint, ftWord, ftLargeint, ftAutoInc: Result := 'Integer';
    ftFloat, ftCurrency, ftBCD: Result := 'Number';
    ftBoolean: Result := 'Logical';
    ftDate: Result := 'Date';
    ftDateTime, ftTimeStamp: Result := 'Date/time';
    ftMemo, ftWideMemo: Result := 'Memo';
  else
    Result := 'Other';
  end;
end;

function FilterNote(t: TTable; AYear: Integer; const ASince: TDateTime): String;
begin
  case t of
    tbOrders: Result := sb(['Listed: the orders for Purim ', AYear,
      ' (other seasons, and blank rows kept for reuse by Compute, are counted but not listed).']);
    tbPayments, tbShipments, tbCardLog, tbImports:
      Result := sb(['Listed: the rows for Purim ', AYear, '.']);
    tbSettings: Result := sb(['Listed: settings for every season, and for Purim ', AYear, '.']);
    tbChangeLog: Result := 'Listed: changes since ' + FormatDateTime('d mmmm yyyy', ASince) + '.';
    tbNameKeys: Result := 'Not listed: search keys are made from the household, people and ' +
      'address tables and are rebuilt by manot (Tools > Rebuild search keys).';
  else
    Result := 'Listed: every row.';
  end;
end;

{ ---------------------------------------------------------------------------
  Snapshot
  --------------------------------------------------------------------------- }

function MakeSnapshot(AData: TManotData; const AZipFile, AWorkDir: String;
  AChecksums: TStrings): String;
var
  Z: TZipWriter;
  t: TTable;
  F, CsvDir, Name: String;
  SR: TSearchRec;
  Sums, Readme: TStringList;
begin
  Sums := TStringList.Create;
  Readme := TStringList.Create;
  try
    CsvDir := CombinePath(AWorkDir, 'csv');
    ForceDirectories(CsvDir);
    AData.ExportAllCSV(CsvDir);
    Z := TZipWriter.Create(AZipFile);
    try
      for t := Low(TTable) to High(TTable) do
      begin
        Name := TableSpec(t).FileName;
        F := CombinePath(AData.Dir, Name);
        if FileExists(F) then
        begin
          Sums.Add(SHA256FileHex(F) + '  tables/' + Name);
          Z.AddFile(F, 'tables/' + Name);
        end;
        F := ChangeFileExt(F, '.MDX');
        if FileExists(F) then
        begin
          Sums.Add(SHA256FileHex(F) + '  tables/' + ExtractFileName(F));
          Z.AddFile(F, 'tables/' + ExtractFileName(F));
        end;
      end;
      if FindFirst(CombinePath(CsvDir, '*.csv'), faAnyFile, SR) = 0 then
        try
          repeat
            F := CombinePath(CsvDir, SR.Name);
            Sums.Add(SHA256FileHex(F) + '  csv/' + SR.Name);
            Z.AddFile(F, 'csv/' + SR.Name);
          until FindNext(SR) <> 0;
        finally
          FindClose(SR);
        end;
      if FindFirst(CombinePath(DesignsDir(AData), '*'), faAnyFile, SR) = 0 then
        try
          repeat
            if (SR.Attr and faDirectory) <> 0 then Continue;
            F := CombinePath(DesignsDir(AData), SR.Name);
            Sums.Add(SHA256FileHex(F) + '  designs/' + SR.Name);
            Z.AddFile(F, 'designs/' + SR.Name);
          until FindNext(SR) <> 0;
        finally
          FindClose(SR);
        end;
      Readme.Add('manot yearly snapshot');
      Readme.Add('');
      Readme.Add(sb(['Season: Purim ', AData.Year, '   Synagogue: ', AData.GetSetting('SYNAGOGUE')]));
      Readme.Add('Taken: ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now) + ' by ' + AData.User);
      Readme.Add('');
      Readme.Add('tables/   the dBase (DBF) tables exactly as manot stores them, with their');
      Readme.Add('          .MDX index files. Open with manot (File > Open data folder) after');
      Readme.Add('          unzipping, or with any dBase-compatible program. Text is UTF-8.');
      Readme.Add('csv/      the same tables as UTF-8 CSV files (Excel, LibreOffice, anything).');
      Readme.Add('designs/  the card designs and their background images.');
      Readme.Add('CHECKSUMS.txt  SHA-256 of every file above (sha256sum -c CHECKSUMS.txt).');
      Z.AddString('README.txt', Readme.Text);
      Z.AddString('CHECKSUMS.txt', Sums.Text);
      Z.Finish;
    finally
      Z.Free;
    end;
    if AChecksums <> nil then AChecksums.AddStrings(Sums);
    Result := SHA256FileHex(AZipFile);
  finally
    Sums.Free;
    Readme.Free;
  end;
end;

{ ---------------------------------------------------------------------------
  Master document
  --------------------------------------------------------------------------- }

function Money(ASeason: TSeason; AValue: Currency): String;
begin
  Result := MoneyStr(AValue, ASeason.CurrencySym);
end;

function PublicSummaryHTML(AData: TManotData; ASeason: TSeason; const AStamp: String): String;
var
  H: THtmlOut;
  Names: TStringList;
  k, Hidden: Integer;
  Senders: TIntArray;
  Groups: TStringList;
begin
  H := THtmlOut.Create;
  Names := TStringList.Create;
  Groups := TStringList.Create;
  try
    Senders := nil;
    for k := 0 to High(ASeason.R.Edges) do
      if ASeason.R.Edges[k].SenderHH > 0 then
      begin
        if not IntArrayContains(Senders, ASeason.R.Edges[k].SenderHH) then
          IntArrayAdd(Senders, ASeason.R.Edges[k].SenderHH);
      end
      else if Groups.IndexOf(ASeason.Data.GroupName(ASeason.R.Edges[k].SenderGroup)) < 0 then
        Groups.Add(ASeason.Data.GroupName(ASeason.R.Edges[k].SenderGroup));
    Hidden := 0;
    for k := 0 to High(Senders) do
      if ASeason.Info(Senders[k]).ListOptOut then Inc(Hidden)
      else Names.Add(ASeason.Info(Senders[k]).SortKey + #1 + ASeason.Info(Senders[k]).CardName);
    Names.Sort;
    Groups.Sort;
    ReportHead(H, sb(['Purim ', ASeason.Year, ' summary']), AStamp, ppLetter,
      '.names { columns: 3; column-gap: 0.3in; font-size: 9.5pt; } .names div { break-inside: avoid; }' +
      ' .big { font: 700 26pt/1.1 "Frank Ruhl Libre", serif; color: #1f3a68; }' +
      ' .stats { display: grid; grid-template-columns: repeat(4, 1fr); gap: 10pt; margin: 14pt 0; }' +
      ' .stats div { border: 0.6pt solid #c4c9d0; border-radius: 5pt; padding: 8pt; text-align: center; }' +
      ' .stats b { display: block; font: 700 20pt "Rubik", sans-serif; color: #1f3a68; }');
    H.Add('<div class="big">');
    H.Esc('פורים שמח · Purim ' + IntToStr(ASeason.HebYear));
    H.Add('</div><h1>');
    H.Esc(ASeason.Synagogue + ' · Mishloach Manot');
    H.Line('</h1>');
    H.Line('<div class="stats">');
    H.Line('<div><b>' + IntToStr(Length(Senders)) + '</b>households took part</div>');
    H.Line('<div><b>' + IntToStr(Length(ASeason.R.Edges)) + '</b>greetings sent</div>');
    H.Line('<div><b>' + IntToStr(BasketCount(ASeason.R)) + '</b>baskets delivered or shipped</div>');
    H.Line('<div><b>' + IntToStr(Length(ASeason.Cards)) + '</b>households and groups received</div>');
    H.Line('</div>');
    H.Line('<h2>Thank you to everyone who took part</h2><div class="names">');
    for k := 0 to Names.Count - 1 do
    begin
      H.Add('<div dir="auto">');
      H.Esc(Copy(Names[k], Pos(#1, Names[k]) + 1, MaxInt));
      H.Line('</div>');
    end;
    for k := 0 to Groups.Count - 1 do
    begin
      H.Add('<div dir="auto"><b>');
      H.Esc(Groups[k]);
      H.Line('</b></div>');
    end;
    H.Line('</div>');
    if Hidden > 0 then
    begin
      H.Add('<p class="muted">');
      H.Esc(sb(['…and ', Hidden, ' households who preferred not to be listed.']));
      H.Line('</p>');
    end;
    ReportFoot(H);
    Result := H.Text;
  finally
    H.Free;
    Names.Free;
    Groups.Free;
  end;
end;

procedure Row(H: THtmlOut; const ACaption, AValue: String);
begin
  H.Add('<tr><td>');
  H.Esc(ACaption);
  H.Add('</td><td class="num">');
  H.Esc(AValue);
  H.Line('</td></tr>');
end;

procedure AddCover(H: THtmlOut; AData: TManotData; ASeason: TSeason; const AStamp,
  ASnapshotSHA: String; AChecksums: TStrings; AIncludeTables: Boolean);
var
  k, Recip, Held, Dropped, Senders, Active, Shipped: Integer;
  Paid: TCurrencyArray;
  PaidTotal, Charged, Outstanding: Currency;
  SenderSet: TIntArray;
  Types: TStringList;
  ti: Integer;
begin
  Recip := 0; Held := 0; Dropped := 0;
  for k := 0 to High(ASeason.R.Computed) do
    if ASeason.R.Computed[k].Source = SRC_RECIPROCAL then
      case ASeason.R.Computed[k].Status of
        ST_OK: Inc(Recip);
        ST_CONTACT: Inc(Held);
        ST_DROPPED: Inc(Dropped);
      end;
  SenderSet := nil;
  for k := 0 to High(ASeason.R.Edges) do
    if (ASeason.R.Edges[k].SenderHH > 0) and
      not IntArrayContains(SenderSet, ASeason.R.Edges[k].SenderHH) then
      IntArrayAdd(SenderSet, ASeason.R.Edges[k].SenderHH);
  Senders := Length(SenderSet);
  Active := 0;
  for k := 1 to High(ASeason.HH) do
    if ASeason.HH[k].Exists and (ASeason.HH[k].Status = 'A') and
      (ASeason.HH[k].MemberType = 'M') then Inc(Active);
  Shipped := 0;
  for k := 0 to High(ASeason.Cards) do
    if ASeason.Cards[k].Delivery = DLV_SHIP then Inc(Shipped);
  Paid := AData.PaymentsByHousehold;
  PaidTotal := 0;
  for k := 0 to High(Paid) do PaidTotal := PaidTotal + Paid[k];
  Outstanding := 0;
  for k := 0 to High(ASeason.R.Charges) do
  begin
    Charged := ASeason.R.Charges[k].Explicit + ASeason.R.Charges[k].Reciprocal +
      ASeason.R.Charges[k].Shipping;
    if ASeason.R.Charges[k].HHID <= High(Paid) then
      Charged := Charged - Paid[ASeason.R.Charges[k].HHID];
    if Charged > 0 then Outstanding := Outstanding + Charged;
  end;

  H.Line('<section class="cover">');
  H.Add('<div class="kicker">Mishloach Manot · Master record</div><h1 class="title">');
  H.Esc(ASeason.Synagogue);
  H.Add('</h1><div class="subtitle">');
  H.Esc(sb(['Purim ', ASeason.HebYear, ' · פורים ', HebrewNumeral(ASeason.HebYear), ' · ',
    FormatDateTime('dddd d mmmm yyyy', ASeason.Purim)]));
  H.Add('</div><div class="muted">');
  H.Esc(AStamp + ' by ' + AData.User);
  H.Line('</div>');
  H.Line('<div class="cols"><div>');
  H.Line('<h2>The season in numbers</h2><table class="list">');
  Row(H, 'Member households (active)', IntToStr(Active));
  Row(H, 'Households sending gifts', IntToStr(Senders));
  Row(H, 'Gifts (card lines)', IntToStr(Length(ASeason.R.Edges)));
  Row(H, 'Reciprocal gifts added', IntToStr(Recip));
  Row(H, 'Reciprocal gifts held for a call (over a cap)', IntToStr(Held));
  Row(H, 'Reciprocal gifts dropped (over a cap)', IntToStr(Dropped));
  Row(H, 'Baskets', IntToStr(BasketCount(ASeason.R)));
  Row(H, 'Baskets shipped', IntToStr(Shipped));
  Row(H, 'Cards printed', IntToStr(Length(ASeason.PrintedCards)));
  Row(H, 'Cards sent by email (no basket)', IntToStr(Length(ASeason.EmailCards)));
  H.Line('</table>');
  Types := TStringList.Create;
  try
    for k := 0 to High(ASeason.Cards) do
      if ASeason.Cards[k].BasketType <> '' then
      begin
        ti := Types.IndexOf(ASeason.Cards[k].BasketType);
        if ti < 0 then ti := Types.AddObject(ASeason.Cards[k].BasketType, TObject(PtrInt(0)));
        Types.Objects[ti] := TObject(PtrInt(Types.Objects[ti]) + 1);
      end;
    if Types.Count > 0 then
    begin
      H.Line('<h3>Baskets by type</h3><table class="list">');
      for k := 0 to Types.Count - 1 do Row(H, Types[k], IntToStr(PtrInt(Types.Objects[k])));
      H.Line('</table>');
    end;
  finally
    Types.Free;
  end;
  H.Line('</div><div>');
  H.Line('<h2>Money</h2><table class="list">');
  Row(H, 'Gifts ordered', Money(ASeason, ASeason.R.ExplicitRevenue));
  Row(H, 'Reciprocal gifts', Money(ASeason, ASeason.R.ReciprocalRevenue));
  Row(H, 'Shipping fees', Money(ASeason, ASeason.R.ShippingRevenue));
  Row(H, 'Total charged', Money(ASeason, TotalRevenue(ASeason.R)));
  Row(H, 'Held for a call (not charged)', Money(ASeason, ASeason.R.PendingRevenue));
  Row(H, 'Payments received', Money(ASeason, PaidTotal));
  Row(H, 'Still owed', Money(ASeason, Outstanding));
  Row(H, 'Basket cost (estimate)', Money(ASeason, ASeason.R.BasketCost));
  Row(H, 'Shipping cost', Money(ASeason, ASeason.R.ShippingCost));
  Row(H, 'Net (charged less costs)', Money(ASeason, TotalRevenue(ASeason.R) - TotalCost(ASeason.R)));
  H.Line('</table>');
  H.Line('<p class="muted">Worked out by manot from the orders, prices and payments entered, ' +
    'without warranty: check them against the payments actually received.</p>');
  H.Line('<h2>Contents</h2><ol class="toc">');
  H.Line('<li><a href="#cards">Every card as printed</a> (<span id="cardtotal"></span> cards)</li>');
  H.Line('<li><a href="#index">Index by recipient</a></li>');
  H.Line('<li><a href="#senders">Sender cross-reference</a></li>');
  H.Line('<li><a href="#recip">Reciprocity log</a></li>');
  H.Line('<li><a href="#changes">Changes and reprints</a></li>');
  if AIncludeTables then H.Line('<li><a href="#tables">Every table, every record</a></li>');
  H.Line('</ol>');
  H.Line('</div></div>');
  H.Line('<h3>Checksums (SHA-256)</h3>');
  H.Add('<div class="sha">Snapshot zip: ');
  H.Esc(ASnapshotSHA);
  H.Line('</div>');
  if AChecksums <> nil then
  begin
    H.Add('<div class="sha">');
    for k := 0 to AChecksums.Count - 1 do
      if Pos('  tables/', AChecksums[k]) > 0 then
      begin
        H.Esc(AChecksums[k]);
        H.Add('<br>');
      end;
    H.Line('</div>');
  end;
  H.Line('<p class="muted">The checksums identify the exact files in the snapshot zip that ' +
    'travels with this PDF. manot also keeps the snapshot''s and this PDF''s checksums in the ' +
    'SETTINGS table.</p>');
  H.Line('</section>');
end;

// Which rows of a table belong in this season's record.
function RowWanted(t: TTable; D: TDbf; AYear: Integer; const ASince: TDateTime): Boolean;
begin
  case t of
    tbOrders:
      Result := (D.FieldByName('YEAR').AsInteger = AYear) and
        (D.FieldByName('SOURCE').AsString <> SRC_VOID);
    tbPayments, tbShipments, tbCardLog, tbImports:
      Result := D.FieldByName('YEAR').AsInteger = AYear;
    tbSettings:
      Result := (D.FieldByName('YEAR').AsInteger = 0) or (D.FieldByName('YEAR').AsInteger = AYear);
    tbChangeLog:
      Result := D.FieldByName('WHEN').AsDateTime >= ASince;
    tbNameKeys:
      Result := False; // derived from the households; manot rebuilds it
  else
    Result := True;
  end;
end;

procedure AddTables(H: THtmlOut; AData: TManotData; AOnWait: TWaitCallback);
var
  t: TTable;
  D: TDbf;
  k, Active, Deleted, Listed, InChunk: Integer;
  Short: array of Boolean;
  IsWide: Boolean;
  Since: TDateTime;

  procedure OpenChunk;
  var
    f: Integer;
  begin
    H.Add('<table class="list tiny"><thead><tr><th>#</th>');
    for f := 0 to D.FieldCount - 1 do
    begin
      H.Add('<th>');
      H.Esc(D.Fields[f].FieldName);
      H.Add('</th>');
    end;
    H.Line('</tr></thead><tbody>');
    InChunk := 0;
  end;

begin
  // the season runs from a month after last Purim
  Since := PurimDate(AData.Year - 1) + 31;
  H.Line('<h1 id="tables" class="pagebreak">Every table, every record</h1>');
  H.Line('<p class="sub">The contents of each dBase table in the data folder when this ' +
    'record was made, in the order the rows are stored. Tables that hold several seasons ' +
    'list this season''s rows. Deleted rows (still in the file until the table is packed) ' +
    'are shown struck through. The snapshot zip holds every table complete, as files and ' +
    'as CSV.</p>');
  Short := nil;
  for t := Low(TTable) to High(TTable) do
  begin
    if Assigned(AOnWait) then AOnWait;
    D := AData.OpenReader(t);
    try
      D.Close;
      D.ShowDeleted := True;
      D.Open;
      Active := 0;
      Deleted := 0;
      Listed := 0;
      D.First;
      while not D.EOF do
      begin
        if D.IsDeleted then Inc(Deleted) else Inc(Active);
        if RowWanted(t, D, AData.Year, Since) then Inc(Listed);
        D.Next;
      end;
      IsWide := D.FieldCount > 8;
      SetLength(Short, D.FieldCount);
      for k := 0 to D.FieldCount - 1 do
        Short[k] := not (D.Fields[k].DataType in [ftString, ftFixedChar]) or (D.Fields[k].Size <= 16);
      if IsWide then H.Add('<section class="wide">') else H.Add('<section>');
      H.Add('<h2 class="pagebreak">');
      H.Esc(TableSpec(t).Caption + ' · ' + TableSpec(t).FileName);
      H.Line('</h2>');
      H.Add('<p class="muted">');
      H.Esc(sb([Active, ' records and ', Deleted, ' deleted rows in the file · ', D.FieldCount,
        ' fields · ', Listed, ' rows listed below. ', FilterNote(t, AData.Year, Since)]));
      H.Line('</p>');
      H.Add('<table class="list tiny keep struct"><thead><tr><th>Field</th><th>Type</th>' +
        '<th class="num">Size</th></tr></thead><tbody>');
      for k := 0 to D.FieldCount - 1 do
      begin
        H.Add('<tr><td>');
        H.Esc(D.Fields[k].FieldName);
        H.Add('</td><td>');
        H.Esc(FieldTypeName(D.Fields[k]));
        H.Add('</td><td class="num">');
        if D.Fields[k].DataType in [ftString, ftFixedChar] then H.Add(IntToStr(D.Fields[k].Size));
        H.Line('</td></tr>');
      end;
      H.Line('</tbody></table>');
      if Listed > 0 then
      begin
        OpenChunk;
        Listed := 0;
        D.First;
        while not D.EOF do
        begin
          if RowWanted(t, D, AData.Year, Since) then
          begin
            if InChunk = CHUNK_ROWS then
            begin
              H.Line('</tbody></table>');
              OpenChunk;
            end;
            Inc(InChunk);
            Inc(Listed);
            if D.IsDeleted then H.Add('<tr class="deleted"><td>') else H.Add('<tr><td>');
            H.Add(IntToStr(D.RecNo) + '</td>');
            for k := 0 to D.FieldCount - 1 do
            begin
              // short fields stay on one line; long text wraps at spaces
              if Short[k] then H.Add('<td class="s" dir="auto">') else H.Add('<td dir="auto">');
              H.Esc(FieldText(D.Fields[k]));
              H.Add('</td>');
            end;
            H.Line('</tr>');
            if (Listed mod 500 = 0) and Assigned(AOnWait) then AOnWait;
          end;
          D.Next;
        end;
        H.Line('</tbody></table>');
      end;
      H.Line('</section>');
    finally
      D.Free;
    end;
  end;
end;

{ ---------------------------------------------------------------------------
  The whole job
  --------------------------------------------------------------------------- }

procedure SaveText(const AFileName, AText: String);
var
  FS: TFileStream;
begin
  FS := TFileStream.Create(AFileName, fmCreate);
  try
    if AText <> '' then FS.WriteBuffer(AText[1], Length(AText));
  finally
    FS.Free;
  end;
end;

function SenderName(ASeason: TSeason; AHH, AGroup: Integer): String;
begin
  if AHH > 0 then Result := ASeason.Info(AHH).CardName
  else Result := ASeason.Data.GroupName(AGroup);
end;

procedure AddChanges(H: THtmlOut; AData: TManotData; ASeason: TSeason);
var
  D: TDbf;
  Batches, Reprints, Seen: TStringList;
  Key, s: String;
  k, i, Late: Integer;
  Changed: TSeasonCardArray;
begin
  H.Line('<h1 id="changes" class="pagebreak">Changes and reprints</h1>');
  Batches := TStringList.Create;
  Reprints := TStringList.Create;
  Seen := TStringList.Create;
  try
    Seen.Sorted := True;
    D := AData.OpenReader(tbCardLog);
    try
      while not D.EOF do
      begin
        if D.FieldByName('YEAR').AsInteger = AData.Year then
        begin
          s := Format('%.4d', [D.FieldByName('BATCH').AsInteger]);
          i := Batches.IndexOfName(s);
          if i < 0 then
            Batches.Add(s + '=' + FormatDateTime('yyyy-mm-dd hh:nn', D.FieldByName('PRINTED').AsDateTime) +
              #9 + D.FieldByName('PRINTEDBY').AsString + #9 + '1')
          else
          begin
            Key := Batches.ValueFromIndex[i];
            Batches.ValueFromIndex[i] := Copy(Key, 1, LastDelimiter(#9, Key)) +
              IntToStr(StrToIntDef(Copy(Key, LastDelimiter(#9, Key) + 1, MaxInt), 0) + 1);
          end;
          Key := D.FieldByName('CARDKEY').AsString;
          if Seen.IndexOf(Key) >= 0 then
            Reprints.Add(D.FieldByName('RECIPIENT').AsString + #9 + D.FieldByName('ROUTECODE').AsString +
              #9 + FormatDateTime('yyyy-mm-dd hh:nn', D.FieldByName('PRINTED').AsDateTime) + #9 +
              IntToStr(D.FieldByName('SENDERS').AsInteger) + #9 + IntToStr(D.FieldByName('BATCH').AsInteger))
          else
            Seen.Add(Key);
        end;
        D.Next;
      end;
    finally
      D.Free;
    end;
    Batches.Sort;
    H.Line('<h2>Final print runs</h2>');
    if Batches.Count = 0 then
      H.Line('<p class="muted">No cards were printed as final from manot this season.</p>')
    else
    begin
      H.Line('<table class="list small"><thead><tr><th>Batch</th><th>Printed</th><th>By</th>' +
        '<th class="num">Cards</th></tr></thead><tbody>');
      for k := 0 to Batches.Count - 1 do
      begin
        s := Batches.ValueFromIndex[k];
        H.Add('<tr><td>' + IntToStr(StrToIntDef(Batches.Names[k], 0)) + '</td><td>');
        H.Esc(Copy(s, 1, Pos(#9, s) - 1));
        Delete(s, 1, Pos(#9, s));
        H.Add('</td><td>');
        H.Esc(Copy(s, 1, Pos(#9, s) - 1));
        Delete(s, 1, Pos(#9, s));
        H.Line('</td><td class="num">' + HtmlEsc(s) + '</td></tr>');
      end;
      H.Line('</tbody></table>');
    end;
    H.Add('<h2>');
    H.Esc(sb(['Cards reprinted after corrections · ', Reprints.Count]));
    H.Line('</h2>');
    if Reprints.Count = 0 then H.Line('<p class="muted">None.</p>')
    else
    begin
      H.Line('<table class="list small"><thead><tr><th>Recipient</th><th>Code</th>' +
        '<th>Reprinted</th><th class="num">Names</th><th class="num">Batch</th></tr></thead><tbody>');
      for k := 0 to Reprints.Count - 1 do
      begin
        s := Reprints[k];
        H.Add('<tr>');
        for i := 1 to 5 do
        begin
          if i >= 4 then H.Add('<td class="num">') else H.Add('<td dir="auto">');
          if Pos(#9, s) > 0 then
          begin
            H.Esc(Copy(s, 1, Pos(#9, s) - 1));
            Delete(s, 1, Pos(#9, s));
          end
          else
          begin
            H.Esc(s);
            s := '';
          end;
          H.Add('</td>');
        end;
        H.Line('</tr>');
      end;
      H.Line('</tbody></table>');
    end;
    if Batches.Count > 0 then
    begin
      Changed := ChangedCards(AData, ASeason.Cards);
      H.Add('<h2>');
      H.Esc(sb(['Cards that changed after their last final print · ', Length(Changed)]));
      H.Line('</h2>');
      if Length(Changed) = 0 then
        H.Line('<p class="muted">None: every card in this record matches what was printed.</p>')
      else
      begin
        H.Line('<p class="muted">These cards differ from the last copy printed as final (a ' +
          'name, a sender or a route changed afterwards). The cards section shows them as ' +
          'they are now.</p><ul>');
        for k := 0 to High(Changed) do
        begin
          H.Add('<li dir="auto">');
          H.Esc(Changed[k].Recipient + ' (' + Changed[k].RouteCode + ')');
          H.Line('</li>');
        end;
        H.Line('</ul>');
      end;
    end;
    // late orders
    Late := 0;
    D := AData.OpenReader(tbOrders);
    try
      H.Line('<h2>Late orders</h2>');
      while not D.EOF do
      begin
        if (D.FieldByName('YEAR').AsInteger = AData.Year) and D.FieldByName('LATE').AsBoolean and
          (D.FieldByName('SOURCE').AsString = SRC_EXPLICIT) then
        begin
          if Late = 0 then
            H.Line('<table class="list small"><thead><tr><th>Order</th><th>From</th><th>To</th>' +
              '<th>Entered</th><th>By</th></tr></thead><tbody>');
          Inc(Late);
          H.Add('<tr><td>' + IntToStr(D.FieldByName('ID').AsInteger) + '</td><td dir="auto">');
          H.Esc(SenderName(ASeason, D.FieldByName('SENDERID').AsInteger, D.FieldByName('SENDGRPID').AsInteger));
          H.Add('</td><td dir="auto">');
          H.Esc(SenderName(ASeason, D.FieldByName('RCPTHHID').AsInteger, D.FieldByName('RCPTGRPID').AsInteger));
          H.Add('</td><td>');
          H.Esc(FormatDateTime('yyyy-mm-dd hh:nn', D.FieldByName('ENTERED').AsDateTime));
          H.Add('</td><td>');
          H.Esc(D.FieldByName('ENTEREDBY').AsString);
          H.Line('</td></tr>');
        end;
        D.Next;
      end;
      if Late > 0 then H.Line('</tbody></table>')
      else H.Line('<p class="muted">None.</p>');
    finally
      D.Free;
    end;
  finally
    Batches.Free;
    Reprints.Free;
    Seen.Free;
  end;
end;

procedure AddReciprocity(H: THtmlOut; ASeason: TSeason);
var
  st: Char;
  k, n: Integer;
  O: uEngine.TEngOrder;
  Title, Expl: String;
begin
  H.Line('<h1 id="recip" class="pagebreak">Reciprocity log</h1>');
  H.Line('<p class="sub">A household that asked to reciprocate gets a gift added back to ' +
    'everyone who sent to them and is not already on their list, in the order the ' +
    'triggering gifts were ordered, up to the household''s cap.</p>');
  for st in [ST_OK, ST_CONTACT, ST_DROPPED] do
  begin
    case st of
      ST_OK:
        begin
          Title := 'Reciprocal gifts added';
          Expl := '';
        end;
      ST_CONTACT:
        begin
          Title := 'Held for a call (over the household''s cap)';
          Expl := 'Not charged and not on any card until the household says yes.';
        end;
    else
      Title := 'Dropped (over the household''s cap)';
      Expl := 'The cap policy was "drop": these gifts were not sent.';
    end;
    n := 0;
    for k := 0 to High(ASeason.R.Computed) do
      if (ASeason.R.Computed[k].Source = SRC_RECIPROCAL) and (ASeason.R.Computed[k].Status = st) then
        Inc(n);
    H.Add('<h2>');
    H.Esc(sb([Title, ' · ', n]));
    H.Line('</h2>');
    if Expl <> '' then
    begin
      H.Add('<p class="muted">');
      H.Esc(Expl);
      H.Line('</p>');
    end;
    if n = 0 then
    begin
      H.Line('<p class="muted">None.</p>');
      Continue;
    end;
    H.Line('<table class="list small"><thead><tr><th>From (reciprocating)</th><th>To</th>' +
      '<th>Because they sent on</th><th class="num">Price</th></tr></thead><tbody>');
    n := 0;
    for k := 0 to High(ASeason.R.Computed) do
    begin
      O := ASeason.R.Computed[k];
      if (O.Source <> SRC_RECIPROCAL) or (O.Status <> st) then Continue;
      Inc(n);
      if n mod CHUNK_ROWS = 0 then
        H.Line('</tbody></table><table class="list small"><thead><tr><th>From (reciprocating)</th>' +
          '<th>To</th><th>Because they sent on</th><th class="num">Price</th></tr></thead><tbody>');
      H.Add('<tr><td dir="auto">');
      H.Esc(SenderName(ASeason, O.SenderID, O.SendGroupID));
      H.Add('</td><td dir="auto">');
      H.Esc(SenderName(ASeason, O.RcptHHID, O.RcptGroupID));
      H.Add('</td><td>');
      if O.Entered > 0 then H.Esc(FormatDateTime('yyyy-mm-dd hh:nn', O.Entered));
      H.Add('</td><td class="num">');
      H.Esc(Money(ASeason, O.Price));
      H.Line('</td></tr>');
    end;
    H.Line('</tbody></table>');
  end;
end;

procedure AddSenders(H: THtmlOut; ASeason: TSeason);
var
  Keys: TStringList;
  k, i: Integer;
  Key: String;
  E: TGiftEdge;
  Lists: array of TStringList;
  ci: Integer;
begin
  Keys := TStringList.Create;
  try
    // sort key + #1 + sender key -> index into Lists
    for k := 0 to High(ASeason.R.Edges) do
    begin
      E := ASeason.R.Edges[k];
      if E.SenderHH > 0 then
        Key := ASeason.Info(E.SenderHH).SortKey + #1 + 'h' + IntToStr(E.SenderHH)
      else
        Key := UTF8UpperCase(ASeason.Data.GroupName(E.SenderGroup)) + #1 + 'g' + IntToStr(E.SenderGroup);
      if Keys.IndexOf(Key) < 0 then Keys.Add(Key);
    end;
    Keys.Sort;
    Lists := nil;
    SetLength(Lists, Keys.Count);
    for i := 0 to Keys.Count - 1 do Lists[i] := TStringList.Create;
    try
      for k := 0 to High(ASeason.R.Edges) do
      begin
        E := ASeason.R.Edges[k];
        if E.SenderHH > 0 then
          Key := ASeason.Info(E.SenderHH).SortKey + #1 + 'h' + IntToStr(E.SenderHH)
        else
          Key := UTF8UpperCase(ASeason.Data.GroupName(E.SenderGroup)) + #1 + 'g' + IntToStr(E.SenderGroup);
        i := Keys.IndexOf(Key);
        if E.RcptHH > 0 then ci := ASeason.CardIndex('h' + IntToStr(E.RcptHH))
        else ci := ASeason.CardIndex('g' + IntToStr(E.RcptGroup));
        if ci >= 0 then
        begin
          if E.Source = SRC_RECIPROCAL then
            Lists[i].Add(ASeason.Cards[ci].Recipient + ' (' + ASeason.Cards[ci].RouteCode + ', reciprocal)')
          else
            Lists[i].Add(ASeason.Cards[ci].Recipient + ' (' + ASeason.Cards[ci].RouteCode + ')');
        end;
      end;
      H.Line('<h1 id="senders" class="pagebreak">Sender cross-reference</h1>');
      H.Line('<p class="sub">Who each household (or sending group) sent to, with the ' +
        'recipient''s route code. Reciprocal gifts added by manot are marked.</p>');
      H.Line('<table class="list small"><thead><tr><th style="width:30%">Sender</th>' +
        '<th class="num">Gifts</th><th>Sent to</th></tr></thead><tbody>');
      for i := 0 to Keys.Count - 1 do
      begin
        if (i > 0) and (i mod (CHUNK_ROWS div 2) = 0) then
          H.Line('</tbody></table><table class="list small"><thead><tr><th style="width:30%">' +
            'Sender</th><th class="num">Gifts</th><th>Sent to</th></tr></thead><tbody>');
        Lists[i].Sort;
        Key := Copy(Keys[i], Pos(#1, Keys[i]) + 1, MaxInt);
        H.Add('<tr><td dir="auto"><b>');
        if Key[1] = 'h' then H.Esc(SenderName(ASeason, StrToInt(Copy(Key, 2, MaxInt)), 0))
        else H.Esc(SenderName(ASeason, 0, StrToInt(Copy(Key, 2, MaxInt))) + ' (group)');
        H.Add('</b></td><td class="num">' + IntToStr(Lists[i].Count) + '</td><td dir="auto">');
        for k := 0 to Lists[i].Count - 1 do
        begin
          if k > 0 then H.Add(' · ');
          H.Add('<bdi>');
          H.Esc(Lists[i][k]);
          H.Add('</bdi>');
        end;
        H.Line('</td></tr>');
      end;
      H.Line('</tbody></table>');
    finally
      for i := 0 to High(Lists) do Lists[i].Free;
    end;
  finally
    Keys.Free;
  end;
end;

function MasterHTML(AData: TManotData; ASeason: TSeason; const D: TCardDesign;
  const AOutDir, AStamp, ASnapshotSHA: String; AChecksums: TStrings;
  AIncludeTables: Boolean): String;
var
  H: THtmlOut;
  Cfg: String;
begin
  H := THtmlOut.Create;
  try
    Cfg := CardsScriptConfig(D, crmArchive) + ' window.MANOT_CFG.areaW = 7.5; window.MANOT_CFG.areaH = 9.5;';
    ReportHead(H, sb(['manot master record · Purim ', ASeason.Year]), AStamp, ppLetter,
      CardsCSS(AData, D, crmArchive, 0, 0) + LineEnding + ArchiveCSS, True, Cfg);
    AddCover(H, AData, ASeason, AStamp, ASnapshotSHA, AChecksums, AIncludeTables);
    H.Line('<h1 id="cards" class="pagebreak">Every card as printed</h1>');
    H.Add('<p class="sub">');
    H.Esc(sb(['Design "', D.Name, '", ', D.Layout, ' per sheet, shown four to a page in packing ',
      'order. Emailed cards (no basket) follow the printed ones.']));
    H.Line('</p>');
    H.Line('<div id="pool">');
    AddCardsMarkup(H, AData, ASeason, D, ASeason.PrintedCards, AOutDir);
    AddCardsMarkup(H, AData, ASeason, D, ASeason.EmailCards, AOutDir);
    H.Line('</div><div id="sheets"></div><pre id="fitreport"></pre>');
    AddIndex(H, ASeason);
    AddSenders(H, ASeason);
    AddReciprocity(H, ASeason);
    AddChanges(H, AData, ASeason);
    if AIncludeTables then AddTables(H, AData, nil);
    ReportFoot(H);
    Result := H.Text;
  finally
    H.Free;
  end;
end;

function TablesHTML(AData: TManotData; const AStamp: String): String;
var
  H: THtmlOut;
begin
  H := THtmlOut.Create;
  try
    ReportHead(H, sb(['manot tables · Purim ', AData.Year]), AStamp, ppLetter, ArchiveCSS);
    AddTables(H, AData, nil);
    ReportFoot(H);
    Result := H.Text;
  finally
    H.Free;
  end;
end;

function BuildArchive(AData: TManotData; const ABrowser: String; const AOptions: TArchiveOptions;
  AOnWait: TWaitCallback; AOnProgress: TProgressProc; out AResult: TArchiveResult;
  out AError: String): Boolean;
var
  Season: TSeason;
  Design: TCardDesign;
  Work, Base, Stamp, Status, MasterHtmlFile, PublicHtmlFile, TablesHtmlFile, SumsFile: String;
  Sums: TStringList;
  Z: TZipWriter;

  procedure Progress(const s: String);
  begin
    if Assigned(AOnProgress) then AOnProgress(s);
    LogInfo('Archive: ' + s);
  end;

begin
  Result := False;
  AError := '';
  AResult := Default(TArchiveResult);
  AResult.Folder := ArchiveFolder(AData);
  Work := CombinePath(AResult.Folder, 'work');
  Base := sb(['manot-', AData.Year]);
  if AOptions.Final then Status := 'Final' else Status := 'Draft';
  Sums := TStringList.Create;
  Season := TSeason.Create(AData);
  try
    try
      PrepareOutputDir(Work);
      Stamp := ReportStamp(Season.HebYear, Status);
      Design := LoadDesign(AData, AData.GetSetting('CARDDESIGN'));

      Progress('Taking the snapshot of every table...');
      AResult.SnapshotZip := CombinePath(AResult.Folder, Base + '-snapshot.zip');
      AResult.SnapshotSHA := MakeSnapshot(AData, AResult.SnapshotZip, Work, Sums);

      Progress('Writing the master record...');
      MasterHtmlFile := CombinePath(Work, Base + '-master.html');
      SaveText(MasterHtmlFile, MasterHTML(AData, Season, Design, Work, Stamp,
        AResult.SnapshotSHA, Sums, AOptions.IncludeTables));
      Progress('Printing the master PDF (this can take a minute)...');
      AResult.MasterPDF := CombinePath(AResult.Folder, Base + '-master.pdf');
      if not RenderHTML(ABrowser, MasterHtmlFile, AResult.MasterPDF, rkPDF, AError, 816, 1056,
        1, 600, AOnWait) then
      begin
        if not AOptions.IncludeTables then Exit;
        // Too much for one print job on this PC: the record and its table
        // appendix become two PDFs.
        Progress('That was too big for one PDF; printing the tables separately...');
        SaveText(MasterHtmlFile, MasterHTML(AData, Season, Design, Work, Stamp,
          AResult.SnapshotSHA, Sums, False));
        if not RenderHTML(ABrowser, MasterHtmlFile, AResult.MasterPDF, rkPDF, AError, 816, 1056,
          1, 600, AOnWait) then Exit;
        TablesHtmlFile := CombinePath(Work, Base + '-tables.html');
        SaveText(TablesHtmlFile, TablesHTML(AData, Stamp));
        AResult.TablesPDF := CombinePath(AResult.Folder, Base + '-tables.pdf');
        if not RenderHTML(ABrowser, TablesHtmlFile, AResult.TablesPDF, rkPDF, AError, 816, 1056,
          1, 600, AOnWait) then Exit;
      end;
      AResult.MasterSHA := SHA256FileHex(AResult.MasterPDF);

      Progress('Printing the public summary...');
      PublicHtmlFile := CombinePath(Work, Base + '-public-summary.html');
      SaveText(PublicHtmlFile, PublicSummaryHTML(AData, Season, Stamp));
      AResult.PublicPDF := CombinePath(AResult.Folder, Base + '-public-summary.pdf');
      if not RenderHTML(ABrowser, PublicHtmlFile, AResult.PublicPDF, rkPDF, AError, 816, 1056,
        1, 120, AOnWait) then Exit;

      Progress('Packing the office copy...');
      SumsFile := CombinePath(Work, 'CHECKSUMS.txt');
      Sums.Clear;
      Sums.Add(AResult.MasterSHA + '  ' + ExtractFileName(AResult.MasterPDF));
      Sums.Add(AResult.SnapshotSHA + '  ' + ExtractFileName(AResult.SnapshotZip));
      Sums.Add(SHA256FileHex(AResult.PublicPDF) + '  ' + ExtractFileName(AResult.PublicPDF));
      if AResult.TablesPDF <> '' then
        Sums.Add(SHA256FileHex(AResult.TablesPDF) + '  ' + ExtractFileName(AResult.TablesPDF));
      Sums.SaveToFile(SumsFile);
      AResult.OfficeZip := CombinePath(AResult.Folder, Base + '-office.zip');
      Z := TZipWriter.Create(AResult.OfficeZip);
      try
        Z.Password := AOptions.Password;
        Z.AddFile(AResult.MasterPDF, ExtractFileName(AResult.MasterPDF));
        Z.AddFile(AResult.SnapshotZip, ExtractFileName(AResult.SnapshotZip));
        Z.AddFile(AResult.PublicPDF, ExtractFileName(AResult.PublicPDF));
        if AResult.TablesPDF <> '' then
          Z.AddFile(AResult.TablesPDF, ExtractFileName(AResult.TablesPDF));
        Z.AddFile(SumsFile, 'CHECKSUMS.txt');
        Z.Finish;
      finally
        Z.Free;
      end;
      AResult.Encrypted := AOptions.Password <> '';
      AResult.OfficeSHA := SHA256FileHex(AResult.OfficeZip);

      AData.SetSetting('ARCHMASTER', AResult.MasterSHA, AData.Year);
      AData.SetSetting('ARCHSNAP', AResult.SnapshotSHA, AData.Year);
      AData.SetSetting('ARCHWHEN', FormatDateTime('yyyy-mm-dd hh:nn', Now) + ' ' + AData.User, AData.Year);
      AData.SetSetting('ARCHSTATUS', Status, AData.Year);
      AData.LogChange(tbSettings, 0, sb(['Archive made (', Status, '): master ',
        Copy(AResult.MasterSHA, 1, 16), '..., snapshot ', Copy(AResult.SnapshotSHA, 1, 16), '...']));

      // The working HTML holds everything in readable form: never leave it.
      DeleteFolder(Work);
      if AResult.Encrypted and not AOptions.KeepPlainCopies then
      begin
        DeleteFile(AResult.MasterPDF);
        DeleteFile(AResult.SnapshotZip);
        if AResult.TablesPDF <> '' then DeleteFile(AResult.TablesPDF);
        AResult.MasterPDF := '';
        AResult.SnapshotZip := '';
        AResult.TablesPDF := '';
      end;
      Progress('Done.');
      Result := True;
    except
      on E: Exception do
      begin
        AError := E.Message;
        LogError('Archive', E);
        {$IFDEF DEBUG}
        DumpExceptionBackTrace(Output);
        {$ENDIF}
      end;
    end;
  finally
    Season.Free;
    Sums.Free;
    if not Result and DirectoryExists(Work) then DeleteFolder(Work);
  end;
end;

end.
