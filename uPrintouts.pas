{ manot - uPrintouts.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

{ ==============================================================================
   uPrintouts

   The working print-outs for packing and delivery day, all from one
   TSeason so they agree with each other and with the cards:

   * Labels for the baskets (route code, name, address or "PICK-UP",
     diet badges, basket type), or mailing labels for shipped baskets, on
     Avery 5160 / 5163 / 5164 or A4 L7160 sheets (and the many compatible
     sheets, e.g. OnlineLabels' equivalents). Printing can start part-way
     down a used sheet. The printer offsets from calibration apply.
   * Packing lists: a summary (baskets per type and per route), then one
     section per route with a tick box per basket.
   * Driver sheets: one page per delivery route, stops in order, address,
     phone, notes, a "Delivered" box, and QR codes that open the route in
     Google Maps (six stops per code).
   * Statements: per household, every gift and its price, reciprocal gifts,
     shipping, payments and the balance. All households, or only those who
     still owe.
   * CSV files: shipping addresses (for a shipping website's bulk import)
     and the list of emailed cards with addresses (for a mail merge).

   Each returns a complete HTML page; uPrint turns it into a PDF.
============================================================================== }

unit uPrintouts;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, uData, uSeason, uPrint, uMUtils;

type
  TLabelSpec = record
    Code: String;
    Caption: String;
    Paper: TPaper;
    Cols, Rows: Integer;
    W, H, Top, Left, HPitch, VPitch: Double; // inches
  end;

  TLabelKind = (lkBaskets, lkShipping);

const
  LABEL_SPECS: array[0..3] of TLabelSpec = (
    (Code: '5160'; Caption: 'Avery 5160 / 8160 - 30 per sheet, 2.625 x 1 in'; Paper: ppLetter;
     Cols: 3; Rows: 10; W: 2.625; H: 1.0; Top: 0.5; Left: 0.1875; HPitch: 2.75; VPitch: 1.0),
    (Code: '5163'; Caption: 'Avery 5163 / 8163 - 10 per sheet, 4 x 2 in'; Paper: ppLetter;
     Cols: 2; Rows: 5; W: 4.0; H: 2.0; Top: 0.5; Left: 0.15625; HPitch: 4.1875; VPitch: 2.0),
    (Code: '5164'; Caption: 'Avery 5164 / 8164 - 6 per sheet, 4 x 3.33 in'; Paper: ppLetter;
     Cols: 2; Rows: 3; W: 4.0; H: 3.333; Top: 0.5; Left: 0.15625; HPitch: 4.1875; VPitch: 3.333),
    (Code: 'L7160'; Caption: 'Avery L7160 (A4) - 21 per sheet, 63.5 x 38.1 mm'; Paper: ppA4;
     Cols: 3; Rows: 7; W: 2.5; H: 1.5; Top: 0.5965; Left: 0.2854; HPitch: 2.6; VPitch: 1.5)
  );

function FindLabelSpec(const ACode: String): TLabelSpec;

function LabelsHTML(ASeason: TSeason; const ACards: TSeasonCardArray; AKind: TLabelKind;
  const ASpec: TLabelSpec; AStartAt: Integer; DXmm, DYmm: Double): String;
function PackingListHTML(ASeason: TSeason; const AStamp: String): String;
function DriverSheetsHTML(ASeason: TSeason; const AStamp: String): String;
function StatementsHTML(ASeason: TSeason; ABalanceDueOnly: Boolean;
  const AStamp: String; out ACount: Integer): String;
procedure WriteShippingCSV(ASeason: TSeason; const AFileName: String);
// AFiles: Objects-free list, one PDF file name per email card (same order).
procedure WriteEmailListCSV(ASeason: TSeason; const ACards: TSeasonCardArray;
  AFiles: TStrings; const AFileName: String);

function SectionName(const C: TSeasonCard): String;
function AddressOneLine(const C: TSeasonCard): String;
// A page (open it in a browser) with every delivery route drawn on a map:
// the synagogue, the stops in order, each route in its own colour, the
// distances, and the stops that have no map location yet. The map tiles
// come from OpenStreetMap, so it needs the internet to show streets.
function RouteMapHTML(ASeason: TSeason): String;
// Straight-line km of the cards of one section in stop order, from the
// synagogue when its location is known; -1 when no stop is located.
function SectionKm(ASeason: TSeason; const ACards: TSeasonCardArray; const ASection: String): Double;

implementation

uses
  Dbf, uDBF, uEngine, Math, uGeo, uRoute, uDiet;

{ ---------------------------------------------------------------------------
  Packing lists
  --------------------------------------------------------------------------- }

procedure AddSectionCounts(ASeason: TSeason; const ACards: TSeasonCardArray;
  Sections: TStringList);
var
  k: Integer;
  s: String;
begin
  for k := 0 to High(ACards) do
  begin
    s := SectionName(ACards[k]);
    if Sections.IndexOf(s) < 0 then Sections.Add(s);
  end;
end;

function CityLine(const C: TSeasonCard): String;
begin
  Result := Trim(C.City);
  if Trim(C.State) <> '' then
  begin
    if Result <> '' then Result := Result + ', ';
    Result := Result + Trim(C.State);
  end;
  if Trim(C.Zip) <> '' then Result := Trim(Result + ' ' + Trim(C.Zip));
end;

function AddressOneLine(const C: TSeasonCard): String;
begin
  Result := Trim(C.Addr1);
  if Trim(C.Addr2) <> '' then Result := Result + ', ' + Trim(C.Addr2);
  if CityLine(C) <> '' then
  begin
    if Result <> '' then Result := Result + ', ';
    Result := Result + CityLine(C);
  end;
  if (Trim(C.Country) <> '') and not SameText(Trim(C.Country), 'USA') and
    not SameText(Trim(C.Country), 'US') and not SameText(Trim(C.Country), 'United States') then
    Result := Result + ', ' + Trim(C.Country);
end;

function DietBadges(const ADiet: String): String;
var
  k: Integer;
begin
  Result := '';
  for k := 0 to High(DIET_CODES) do
    if DietHas(ADiet, DIET_CODES[k].Code) then
      Result := Result + '<span class="badge">' + DIET_CODES[k].Badge + '</span>';
end;

function FindLabelSpec(const ACode: String): TLabelSpec;
var
  k: Integer;
begin
  for k := 0 to High(LABEL_SPECS) do
    if SameText(LABEL_SPECS[k].Code, Trim(ACode)) then Exit(LABEL_SPECS[k]);
  Result := LABEL_SPECS[0];
end;

{ ---------------------------------------------------------------------------
  Labels
  --------------------------------------------------------------------------- }

function LabelsHTML(ASeason: TSeason; const ACards: TSeasonCardArray; AKind: TLabelKind;
  const ASpec: TLabelSpec; AStartAt: Integer; DXmm, DYmm: Double): String;
var
  H: THtmlOut;
  PerSheet, Slot, k, r, c: Integer;
  Base: Double;
  C2: TSeasonCard;
  Open: Boolean;
begin
  PerSheet := ASpec.Cols * ASpec.Rows;
  if AStartAt < 1 then AStartAt := 1;
  if AStartAt > PerSheet then AStartAt := 1;
  // type size follows the label height
  Base := Min(13, Max(7.5, ASpec.H * 8.5));
  H := THtmlOut.Create;
  try
    H.Line('<!DOCTYPE html><html lang="en"><head><meta charset="utf-8">');
    H.Line('<title>manot labels</title>');
    H.Line('<link rel="stylesheet" href="fonts/manot-fonts.css"><style>');
    H.Line('@page { size: ' + PaperCSSName(ASpec.Paper) + '; margin: 0; }');
    H.Line('* { box-sizing: border-box; } html, body { margin: 0; }');
    H.Line('body { font: ' + CssNum(Base) + 'pt/1.18 "Heebo", "Frank Ruhl Libre", sans-serif; color: #000; }');
    H.Line('.lsheet { width: ' + CssNum(PaperWidthMM(ASpec.Paper)) + 'mm; height: ' +
      CssNum(PaperHeightMM(ASpec.Paper)) + 'mm; position: relative; overflow: hidden;' +
      ' break-after: page; page-break-after: always; }');
    H.Line('.lsheet:last-child { break-after: auto; page-break-after: auto; }');
    H.Line('.lgrid { position: absolute; inset: 0; transform: translate(' + CssNum(DXmm) + 'mm, ' +
      CssNum(DYmm) + 'mm); }');
    H.Line('.lbl { position: absolute; width: ' + CssNum(ASpec.W) + 'in; height: ' + CssNum(ASpec.H) +
      'in; padding: 0.07in 0.12in; overflow: hidden; display: flex; flex-direction: column; justify-content: center; }');
    H.Line('.lbl .code { position: absolute; right: 0.1in; top: 0.05in; font-weight: 700; font-size: ' +
      CssNum(Base * 1.05) + 'pt; }');
    H.Line('.lbl .nm { font-weight: 700; font-size: ' + CssNum(Base * 1.08) +
      'pt; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; padding-right: 0.45in; }');
    H.Line('.lbl .ad { white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }');
    H.Line('.lbl .meta { font-size: ' + CssNum(Base * 0.82) + 'pt; color: #333; margin-top: 1pt; }');
    H.Line('.badge { display: inline-block; font-size: ' + CssNum(Base * 0.7) +
      'pt; font-weight: 700; border: 0.6pt solid #000; border-radius: 2pt; padding: 0 2pt; margin-right: 2pt; }');
    H.Line('.ship .nm { font-size: ' + CssNum(Base * 1.12) + 'pt; padding-right: 0; }');
    H.Line('@media screen { body { background: #888; } .lsheet { background: white; margin: 12px auto; } .lbl { outline: 0.5pt dotted #bbb; } }');
    H.Line('</style></head><body>');
    Slot := AStartAt - 1;
    Open := False;
    for k := 0 to High(ACards) do
    begin
      C2 := ACards[k];
      if (AKind = lkShipping) and (C2.Delivery <> DLV_SHIP) then Continue;
      if not Open or (Slot >= PerSheet) then
      begin
        if Open then H.Line('</div></div>');
        H.Line('<div class="lsheet"><div class="lgrid">');
        Open := True;
        if Slot >= PerSheet then Slot := 0;
      end;
      r := Slot div ASpec.Cols;
      c := Slot mod ASpec.Cols;
      if AKind = lkShipping then H.Add('<div class="lbl ship" style="left:') else H.Add('<div class="lbl" style="left:');
      H.Add(CssNum(ASpec.Left + c * ASpec.HPitch) + 'in;top:' + CssNum(ASpec.Top + r * ASpec.VPitch) + 'in">');
      if AKind = lkBaskets then
      begin
        H.Add('<div class="code">');
        H.Esc(C2.RouteCode);
        H.Add('</div>');
      end;
      H.Add('<div class="nm" dir="auto">');
      if AKind = lkShipping then H.Esc(C2.LegalName) else H.Esc(C2.Recipient);
      H.Add('</div>');
      case C2.Delivery of
        DLV_DELIVER, DLV_HOMEBOUND, DLV_SHIP:
          begin
            if Trim(C2.Addr1) <> '' then
            begin
              H.Add('<div class="ad" dir="auto">');
              H.Esc(Trim(C2.Addr1));
              H.Add('</div>');
            end;
            if (Trim(C2.Addr2) <> '') and (ASpec.H >= 1.4) then
            begin
              H.Add('<div class="ad" dir="auto">');
              H.Esc(Trim(C2.Addr2));
              H.Add('</div>');
            end;
            H.Add('<div class="ad" dir="auto">');
            H.Esc(CityLine(C2));
            H.Add('</div>');
          end;
        DLV_PICKUP: H.Add('<div class="ad"><b>PICK-UP</b> at the synagogue</div>');
        DLV_HOLD: H.Add('<div class="ad"><b>HOLD</b> until they are back</div>');
        DLV_DONATE: H.Add('<div class="ad"><b>DONATE</b> in their name</div>');
        DLV_GROUP: H.Add('<div class="ad"><b>GROUP BASKET</b></div>');
      end;
      if AKind = lkBaskets then
      begin
        H.Add('<div class="meta">');
        if C2.Delivery = DLV_HOMEBOUND then H.Add('<span class="badge">HOMEBOUND</span>');
        H.Add(DietBadges(C2.Diet));
        H.Esc(C2.BasketType);
        H.Add('</div>');
      end;
      H.Line('</div>');
      Inc(Slot);
    end;
    if Open then H.Line('</div></div>')
    else H.Line('<p style="margin:1in">There are no labels to print.</p>');
    H.Line('</body></html>');
    Result := H.Text;
  finally
    H.Free;
  end;
end;

{ ---------------------------------------------------------------------------
  Driver sheets
  --------------------------------------------------------------------------- }

function MapsURL(const AStops: TStringArray; AFrom, ATo: Integer): String;
var
  k: Integer;
begin
  // https://developers.google.com/maps/documentation/urls/get-started
  Result := 'https://www.google.com/maps/dir/?api=1&travelmode=driving';
  if AFrom = ATo then
  begin
    Result := Result + '&destination=' + URLEncode(AStops[AFrom]);
    Exit;
  end;
  Result := Result + '&origin=' + URLEncode(AStops[AFrom]) +
    '&destination=' + URLEncode(AStops[ATo]);
  if ATo - AFrom > 1 then
  begin
    Result := Result + '&waypoints=';
    for k := AFrom + 1 to ATo - 1 do
    begin
      if k > AFrom + 1 then Result := Result + '%7C';
      Result := Result + URLEncode(AStops[k]);
    end;
  end;
end;

function DriverSheetsHTML(ASeason: TSeason; const AStamp: String): String;
const
  STOPS_PER_QR = 6; // more makes the code too dense to scan from paper
var
  H: THtmlOut;
  Cards: TSeasonCardArray;
  Sections: TStringList;
  si, k, n, a, b: Integer;
  Stops: TStringArray;
  PurimStr: String;
  Km: Double;
begin
  Cards := ASeason.PrintedCards;
  Sections := TStringList.Create;
  H := THtmlOut.Create;
  try
    for k := 0 to High(Cards) do
      if Cards[k].Delivery in [DLV_DELIVER, DLV_HOMEBOUND] then
        if Sections.IndexOf(SectionName(Cards[k])) < 0 then Sections.Add(SectionName(Cards[k]));
    ReportHead(H, 'Driver sheets', AStamp, ppLetter, '', True,
      'window.MANOT_CFG = {mode: "report"};');
    PurimStr := FormatDateTime('dddd d mmmm yyyy', ASeason.Purim);
    if Sections.Count = 0 then
      H.Line('<h1>Driver sheets</h1><p>There are no deliveries this season.</p>');
    for si := 0 to Sections.Count - 1 do
    begin
      if si > 0 then H.Add('<h1 class="pagebreak">') else H.Add('<h1>');
      H.Esc('Driver sheet · ' + Sections[si]);
      H.Line('</h1>');
      H.Add('<div class="sub">');
      H.Esc(ASeason.Synagogue + ' · Purim, ' + PurimStr);
      Km := SectionKm(ASeason, Cards, Sections[si]);
      if Km >= 0 then H.Esc(' · ' + DrivingDistanceText(ASeason.Data, Km) + ' of driving');
      H.Line('</div>');
      H.Line('<p>Driver: ______________________________ &nbsp; Phone: ____________________ ' +
        '&nbsp; Out: ______ &nbsp; Back: ______</p>');
      Stops := nil;
      H.Line('<table class="list"><thead><tr><th>Stop</th><th>For</th><th>Address</th>' +
        '<th>Phone</th><th>Notes</th><th>Delivered</th></tr></thead><tbody>');
      for k := 0 to High(Cards) do
      begin
        if SectionName(Cards[k]) <> Sections[si] then Continue;
        n := Length(Stops);
        SetLength(Stops, n + 1);
        Stops[n] := AddressOneLine(Cards[k]);
        H.Add('<tr><td><b>');
        H.Esc(Cards[k].RouteCode);
        H.Add('</b></td><td dir="auto">');
        H.Esc(Cards[k].Recipient);
        if Cards[k].Delivery = DLV_HOMEBOUND then H.Add('<span class="badge">HOMEBOUND</span>');
        H.Add(DietBadges(Cards[k].Diet));
        H.Add('</td><td dir="auto">');
        H.Esc(Trim(Cards[k].Addr1));
        if Trim(Cards[k].Addr2) <> '' then
        begin
          H.Add('<br>');
          H.Esc(Trim(Cards[k].Addr2));
        end;
        H.Add('<br><span class="muted">');
        H.Esc(CityLine(Cards[k]));
        H.Add('</span></td><td>');
        H.Esc(Cards[k].Phone);
        H.Add('</td><td dir="auto" style="max-width:1.8in">');
        H.Esc(Cards[k].Notes);
        H.Line('</td><td><span class="tick"></span></td></tr>');
      end;
      H.Line('</tbody></table>');
      if Length(Stops) > 0 then
      begin
        H.Line('<h3>Directions (scan with a phone camera)</h3><div class="qrrow">');
        a := 0;
        while a <= High(Stops) do
        begin
          b := Min(High(Stops), a + STOPS_PER_QR - 1);
          H.Add('<figure><div class="qrcode" data-text="');
          H.Esc(MapsURL(Stops, a, b));
          H.Add('"></div><figcaption>');
          H.Esc(sb(['Stops ', a + 1, '-', b + 1]));
          H.Line('</figcaption></figure>');
          // the next code starts where this one ended, so the legs join up
          if b = High(Stops) then Break;
          a := b;
        end;
        H.Line('</div>');
      end;
    end;
    ReportFoot(H);
    Result := H.Text;
  finally
    H.Free;
    Sections.Free;
  end;
end;

function PackingListHTML(ASeason: TSeason; const AStamp: String): String;
var
  H: THtmlOut;
  Cards: TSeasonCardArray;
  Sections, TypeNames: TStringList;
  Counts: array of array of Integer;
  k, si, ti, n, Total: Integer;
  s: String;
begin
  Cards := ASeason.PrintedCards;
  Sections := TStringList.Create;
  TypeNames := TStringList.Create;
  H := THtmlOut.Create;
  try
    AddSectionCounts(ASeason, Cards, Sections);
    for k := 0 to High(ASeason.BasketTypes) do TypeNames.Add(ASeason.BasketTypes[k].Name);
    if TypeNames.Count = 0 then TypeNames.Add('(no basket types set up)');
    Counts := nil;
    SetLength(Counts, Sections.Count, TypeNames.Count);
    for k := 0 to High(Cards) do
    begin
      si := Sections.IndexOf(SectionName(Cards[k]));
      ti := TypeNames.IndexOf(Cards[k].BasketType);
      if ti < 0 then ti := 0;
      Inc(Counts[si][ti]);
    end;
    ReportHead(H, 'Packing list', AStamp, ppLetter);
    H.Add('<h1>Packing list · Purim ');
    H.Esc(IntToStr(ASeason.HebYear) + ' / ' + IntToStr(ASeason.Year));
    H.Line('</h1>');
    H.Add('<div class="sub">');
    H.Esc(sb([ASeason.Synagogue, ' · ', Length(Cards), ' baskets with printed cards · ',
      Length(ASeason.EmailCards), ' cards by email only (no basket)']));
    H.Line('</div>');
    H.Line('<h2>Baskets per route and type</h2>');
    H.Add('<table class="list"><thead><tr><th>Route</th>');
    for ti := 0 to TypeNames.Count - 1 do
    begin
      H.Add('<th class="num">');
      H.Esc(TypeNames[ti]);
      H.Add('</th>');
    end;
    H.Line('<th class="num">Total</th></tr></thead><tbody>');
    for si := 0 to Sections.Count - 1 do
    begin
      H.Add('<tr><td>');
      H.Esc(Sections[si]);
      H.Add('</td>');
      n := 0;
      for ti := 0 to TypeNames.Count - 1 do
      begin
        H.Add('<td class="num">' + IntToStr(Counts[si][ti]) + '</td>');
        Inc(n, Counts[si][ti]);
      end;
      H.Line('<td class="num">' + IntToStr(n) + '</td></tr>');
    end;
    H.Add('<tr class="totals"><td>All</td>');
    Total := 0;
    for ti := 0 to TypeNames.Count - 1 do
    begin
      n := 0;
      for si := 0 to Sections.Count - 1 do Inc(n, Counts[si][ti]);
      Inc(Total, n);
      H.Add('<td class="num">' + IntToStr(n) + '</td>');
    end;
    H.Line('<td class="num">' + IntToStr(Total) + '</td></tr></tbody></table>');
    H.Line('<p class="muted">Each basket gets its card (in the same order as the printed ' +
      'cards) and its label. Tick the box when the basket is packed.</p>');

    for si := 0 to Sections.Count - 1 do
    begin
      H.Add('<h2 class="pagebreak">');
      H.Esc(Sections[si]);
      n := 0;
      for k := 0 to High(Cards) do
        if SectionName(Cards[k]) = Sections[si] then Inc(n);
      H.Esc(sb([' · ', n, ' baskets']));
      H.Line('</h2>');
      H.Line('<table class="list"><thead><tr><th>Packed</th><th>Code</th><th>For</th>' +
        '<th>Basket</th><th>Diet / notes</th><th class="num">Names on card</th></tr></thead><tbody>');
      for k := 0 to High(Cards) do
      begin
        if SectionName(Cards[k]) <> Sections[si] then Continue;
        H.Add('<tr><td><span class="tick"></span></td><td><b>');
        H.Esc(Cards[k].RouteCode);
        H.Add('</b></td><td dir="auto">');
        H.Esc(Cards[k].Recipient);
        H.Add('</td><td>');
        H.Esc(Cards[k].BasketType);
        H.Add('</td><td>');
        s := DietBadges(Cards[k].Diet);
        if Cards[k].Delivery = DLV_HOMEBOUND then s := s + '<span class="badge">HOMEBOUND</span>';
        H.Add(s);
        H.Add('</td><td class="num">' + IntToStr(Length(Cards[k].Senders)) + '</td></tr>');
        H.Line('');
      end;
      H.Line('</tbody></table>');
    end;
    ReportFoot(H);
    Result := H.Text;
  finally
    H.Free;
    Sections.Free;
    TypeNames.Free;
  end;
end;

function SectionName(const C: TSeasonCard): String;
begin
  case C.Delivery of
    DLV_DELIVER, DLV_HOMEBOUND:
      if C.Route <> '' then Result := 'Route ' + C.Route
      else Result := 'Delivery (no route yet)';
    DLV_PICKUP: Result := 'Pick-up';
    DLV_HOLD: Result := 'Held until they are back';
    DLV_DONATE: Result := 'Donated';
    DLV_SHIP: Result := 'Shipped';
    DLV_GROUP: Result := 'Group baskets';
    DLV_EMAIL: Result := 'Card by email';
  else
    Result := 'Other';
  end;
end;

{ ---------------------------------------------------------------------------
  Statements
  --------------------------------------------------------------------------- }

type
  TStmtLine = record
    HHID: Integer;
    Text: String;
    Kind: String;
    Amount: Currency;
    Held: Boolean;
  end;

{ ---------------------------------------------------------------------------
  CSV files
  --------------------------------------------------------------------------- }

function CsvField(const s: String): String;
begin
  if (Pos(',', s) > 0) or (Pos('"', s) > 0) or (Pos(#10, s) > 0) or (Pos(#13, s) > 0) then
    Result := '"' + StringReplace(s, '"', '""', [rfReplaceAll]) + '"'
  else
    Result := s;
end;

function JsQ(const s: String): String;
var
  i: Integer;
begin
  Result := '"';
  for i := 1 to Length(s) do
    case s[i] of
      '"': Result := Result + '\"';
      '\': Result := Result + '\\';
      '<': Result := Result + '<';
      #10, #13: Result := Result + ' ';
    else
      Result := Result + s[i];
    end;
  Result := Result + '"';
end;

function RouteMapHTML(ASeason: TSeason): String;
const
  COLOURS: array[0..11] of String = ('#1f77b4', '#d62728', '#2ca02c', '#9467bd', '#ff7f0e',
    '#17becf', '#8c564b', '#e377c2', '#bcbd22', '#7f7f7f', '#1a237e', '#004d40');
var
  H: THtmlOut;
  Cards: TSeasonCardArray;
  Sections: TStringList;
  si, k, n: Integer;
  DLat, DLon, Km: Double;
  HaveDepot, First: Boolean;
begin
  Cards := ASeason.PrintedCards;
  Sections := TStringList.Create;
  H := THtmlOut.Create;
  try
    for k := 0 to High(Cards) do
      if Cards[k].Delivery in [DLV_DELIVER, DLV_HOMEBOUND] then
        if Sections.IndexOf(SectionName(Cards[k])) < 0 then Sections.Add(SectionName(Cards[k]));
    HaveDepot := DepotLocation(ASeason.Data, DLat, DLon);
    H.Line('<!DOCTYPE html><html lang="en"><head><meta charset="utf-8">');
    H.Line('<meta name="viewport" content="width=device-width, initial-scale=1">');
    H.Add('<title>');
    H.Esc('Delivery routes · Purim ' + IntToStr(ASeason.Year));
    H.Line('</title>');
    H.Line('<link rel="stylesheet" href="fonts/manot-fonts.css">');
    H.Line('<link rel="stylesheet" href="assets/leaflet/leaflet.css">');
    H.Line('<script src="assets/leaflet/leaflet.js"></script>');
    H.Line('<style>');
    H.Line('html, body { margin: 0; height: 100%; font: 13px/1.35 "Heebo", sans-serif; }');
    H.Line('#wrap { display: flex; height: 100%; }');
    H.Line('#side { width: 300px; overflow: auto; padding: 10px 12px; border-right: 1px solid #ccc; box-sizing: border-box; }');
    H.Line('#map { flex: 1; background: #e8e8e8; }');
    H.Line('h1 { font: 600 17px "Rubik", sans-serif; color: #1f3a68; margin: 2px 0 6px; }');
    H.Line('.r { display: flex; align-items: center; gap: 6px; margin: 3px 0; cursor: pointer; }');
    H.Line('.sw { width: 14px; height: 14px; border-radius: 3px; flex: none; }');
    H.Line('.muted { color: #666; } .warn { color: #a33; }');
    H.Line('.num { background: none; border: none; }');
    H.Line('.num span { display: block; background: white; border: 2px solid; border-radius: 10px; font: 600 10px "Heebo", sans-serif; text-align: center; line-height: 14px; }');
    H.Line('@media (max-width: 700px) { #wrap { flex-direction: column; } #side { width: auto; height: 35%; border-right: none; border-bottom: 1px solid #ccc; } }');
    H.Line('</style></head><body><div id="wrap"><div id="side">');
    H.Add('<h1>');
    H.Esc('Delivery routes · Purim ' + IntToStr(ASeason.HebYear));
    H.Line('</h1>');
    H.Add('<div class="muted">');
    H.Esc(ASeason.Synagogue);
    if not HaveDepot then H.Esc(' (the synagogue''s address is not located; routes start at their first stop)');
    H.Line('</div><div id="list"></div><div id="unloc"></div>');
    H.Line('<p class="muted">Distances are straight lines times 1.3, a rough guide to driving. ' +
      'Map © <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> contributors; ' +
      'without the internet the stops show on a blank background.</p>');
    H.Line('</div><div id="map"></div></div>');
    H.Line('<script>');
    if HaveDepot then
      H.Line('var depot = [' + CssNum6(DLat) + ', ' + CssNum6(DLon) + '];')
    else
      H.Line('var depot = null;');
    H.Line('var routes = [');
    for si := 0 to Sections.Count - 1 do
    begin
      Km := SectionKm(ASeason, Cards, Sections[si]);
      H.Add('{name: ' + JsQ(Sections[si]) + ', colour: "' + COLOURS[si mod Length(COLOURS)] +
        '", dist: ');
      if Km >= 0 then H.Add(JsQ(DrivingDistanceText(ASeason.Data, Km))) else H.Add('""');
      H.Add(', stops: [');
      First := True;
      n := 0;
      for k := 0 to High(Cards) do
      begin
        if SectionName(Cards[k]) <> Sections[si] then Continue;
        Inc(n);
        if not First then H.Add(',');
        First := False;
        H.Add('{code: ' + JsQ(Cards[k].RouteCode) + ', name: ' + JsQ(Cards[k].Recipient) +
          ', addr: ' + JsQ(AddressOneLine(Cards[k])) + ', n: ' + IntToStr(n));
        if Cards[k].Located then
          H.Add(', ll: [' + CssNum6(Cards[k].Lat) + ', ' + CssNum6(Cards[k].Lon) + ']')
        else
          H.Add(', ll: null');
        H.Add('}');
      end;
      H.Line(']},');
    end;
    H.Line('];');
    H.Line(
      'var map = L.map("map");' + LineEnding +
      'L.tileLayer("https://tile.openstreetmap.org/{z}/{x}/{y}.png", {maxZoom: 19,' + LineEnding +
      '  attribution: "&copy; OpenStreetMap contributors"}).addTo(map);' + LineEnding +
      'var all = [], layers = [], unloc = [];' + LineEnding +
      '// a view must exist before anything is drawn on the map' + LineEnding +
      'var first = depot; routes.forEach(function (r) { r.stops.forEach(function (s) {' + LineEnding +
      '  if (!first && s.ll) first = s.ll; }); });' + LineEnding +
      'map.setView(first || [39.8, -98.6], first ? 14 : 4);' + LineEnding +
      'function esc(s) { var d = document.createElement("div"); d.textContent = s; return d.innerHTML; }' + LineEnding +
      'routes.forEach(function (r, i) {' + LineEnding +
      '  var g = L.layerGroup().addTo(map), line = depot ? [depot] : [];' + LineEnding +
      '  r.stops.forEach(function (s) {' + LineEnding +
      '    if (!s.ll) { unloc.push(s); return; }' + LineEnding +
      '    line.push(s.ll); all.push(s.ll);' + LineEnding +
      '    L.marker(s.ll, {icon: L.divIcon({className: "num", html: "<span style=\"border-color:" +' + LineEnding +
      '      r.colour + "\">" + s.n + "</span>", iconSize: [22, 18]})}).bindPopup("<b>" +' + LineEnding +
      '      esc(s.code) + "</b> " + esc(s.name) + "<br>" + esc(s.addr)).addTo(g);' + LineEnding +
      '  });' + LineEnding +
      '  L.polyline(line, {color: r.colour, weight: 4, opacity: 0.8}).addTo(g);' + LineEnding +
      '  layers.push(g);' + LineEnding +
      '  var row = document.createElement("div"); row.className = "r";' + LineEnding +
      '  row.innerHTML = "<input type=checkbox checked><span class=sw style=background:" + r.colour +' + LineEnding +
      '    "></span><span><b>" + esc(r.name) + "</b> · " + r.stops.length + " stops" +' + LineEnding +
      '    (r.dist ? " · " + esc(r.dist) : "") + "</span>";' + LineEnding +
      '  row.querySelector("input").onchange = function () {' + LineEnding +
      '    if (this.checked) g.addTo(map); else map.removeLayer(g); };' + LineEnding +
      '  document.getElementById("list").appendChild(row);' + LineEnding +
      '});' + LineEnding +
      'if (depot) { all.push(depot); L.circleMarker(depot, {radius: 9, color: "#000", fillColor: "#ffd54f",' + LineEnding +
      '  fillOpacity: 1}).bindPopup("Start: the synagogue").addTo(map); }' + LineEnding +
      'if (all.length) map.fitBounds(L.latLngBounds(all).pad(0.08)); else map.setView([39.8, -98.6], 4);' + LineEnding +
      'if (unloc.length) document.getElementById("unloc").innerHTML = "<p class=warn><b>" + unloc.length +' + LineEnding +
      '  " stops have no map location</b> (Print tab, Locate addresses; or type the latitude and" +' + LineEnding +
      '  " longitude in the Addresses grid):</p>" + unloc.map(function (s) { return "<div>" +' + LineEnding +
      '  esc(s.code) + " " + esc(s.name) + " <span class=muted>" + esc(s.addr) + "</span></div>"; }).join("");');
    H.Line('</script></body></html>');
    Result := H.Text;
  finally
    H.Free;
    Sections.Free;
  end;
end;

procedure SaveUTF8WithBOM(L: TStrings; const AFileName: String);
var
  FS: TFileStream;
  s: String;
begin
  s := #$EF#$BB#$BF + L.Text; // Excel needs the BOM to read UTF-8
  FS := TFileStream.Create(AFileName, fmCreate);
  try
    FS.WriteBuffer(s[1], Length(s));
  finally
    FS.Free;
  end;
end;

{ ---------------------------------------------------------------------------
  Route map
  --------------------------------------------------------------------------- }

function SectionKm(ASeason: TSeason; const ACards: TSeasonCardArray; const ASection: String): Double;
var
  k: Integer;
  PLat, PLon, DLat, DLon: Double;
  HavePrev, Any: Boolean;
begin
  Result := 0;
  Any := False;
  HavePrev := DepotLocation(ASeason.Data, DLat, DLon);
  PLat := DLat;
  PLon := DLon;
  for k := 0 to High(ACards) do
  begin
    if (SectionName(ACards[k]) <> ASection) or not ACards[k].Located then Continue;
    if HavePrev then Result := Result + DistanceKm(PLat, PLon, ACards[k].Lat, ACards[k].Lon);
    PLat := ACards[k].Lat;
    PLon := ACards[k].Lon;
    HavePrev := True;
    Any := True;
  end;
  if not Any then Result := -1;
end;

function StatementsHTML(ASeason: TSeason; ABalanceDueOnly: Boolean;
  const AStamp: String; out ACount: Integer): String;
var
  H: THtmlOut;
  D: TDbf;
  Lines: array of TStmtLine;
  Pays: array of record
    HHID: Integer;
    Amount: Currency;
    When: TDateTime;
    Method, Ref: String;
  end;
  BillAddr: array of String;
  BillRank: array of Integer;
  k, i, n, hh, ci: Integer;
  Paid: TCurrencyArray;
  Charged, Bal: Currency;
  Sym, s: String;
  First: Boolean;
  Order: TIntArray;

  procedure AddLine(AHH: Integer; const AText, AKind: String; AAmount: Currency; AHeld: Boolean);
  var
    m: Integer;
  begin
    m := Length(Lines);
    SetLength(Lines, m + 1);
    Lines[m].HHID := AHH;
    Lines[m].Text := AText;
    Lines[m].Kind := AKind;
    Lines[m].Amount := AAmount;
    Lines[m].Held := AHeld;
  end;

  function RcptName(ARcptHH, ARcptGroup: Integer): String;
  begin
    if ARcptHH > 0 then Result := ASeason.Info(ARcptHH).CardName
    else Result := ASeason.Data.GroupName(ARcptGroup);
  end;

begin
  ACount := 0;
  Sym := ASeason.CurrencySym;
  Lines := nil;
  Pays := nil;
  // explicit orders
  D := ASeason.Data.OpenReader(tbOrders);
  try
    while not D.EOF do
    begin
      if (D.FieldByName('YEAR').AsInteger = ASeason.Year) and
        (D.FieldByName('SOURCE').AsString = SRC_EXPLICIT) and
        (D.FieldByName('SENDERID').AsInteger > 0) and
        (D.FieldByName('STATUS').AsString <> ST_DROPPED) then
      begin
        if D.FieldByName('RCPTGRPID').AsInteger > 0 then
          s := 'Group: ' + RcptName(0, D.FieldByName('RCPTGRPID').AsInteger)
        else
          s := RcptName(D.FieldByName('RCPTHHID').AsInteger, 0);
        AddLine(D.FieldByName('SENDERID').AsInteger, s, 'Gift',
          RoundCents(D.FieldByName('PRICE').AsFloat), False);
        if D.FieldByName('SHIPFEE').AsFloat > 0 then
          AddLine(D.FieldByName('SENDERID').AsInteger, 'Shipping', 'Shipping',
            RoundCents(D.FieldByName('SHIPFEE').AsFloat), False);
      end;
      D.Next;
    end;
  finally
    D.Free;
  end;
  // reciprocal gifts (and those held for a phone call)
  for k := 0 to High(ASeason.R.Computed) do
    if ASeason.R.Computed[k].Source = SRC_RECIPROCAL then
      case ASeason.R.Computed[k].Status of
        ST_OK:
          AddLine(ASeason.R.Computed[k].SenderID, RcptName(ASeason.R.Computed[k].RcptHHID,
            ASeason.R.Computed[k].RcptGroupID), 'Reciprocal', ASeason.R.Computed[k].Price, False);
        ST_CONTACT:
          AddLine(ASeason.R.Computed[k].SenderID, RcptName(ASeason.R.Computed[k].RcptHHID,
            ASeason.R.Computed[k].RcptGroupID), 'Reciprocal (over your limit; we will call)',
            ASeason.R.Computed[k].Price, True);
      end;
  // shipping charged through the engine (away members who asked to ship)
  for k := 0 to High(ASeason.R.Charges) do
    if ASeason.R.Charges[k].Shipping > 0 then
    begin
      n := 0;
      for i := 0 to High(Lines) do
        if (Lines[i].HHID = ASeason.R.Charges[k].HHID) and (Lines[i].Kind = 'Shipping') then
          Inc(n);
      if n = 0 then
        AddLine(ASeason.R.Charges[k].HHID, 'Shipping your basket to you', 'Shipping',
          ASeason.R.Charges[k].Shipping, False);
    end;
  // payments
  D := ASeason.Data.OpenReader(tbPayments);
  try
    while not D.EOF do
    begin
      if D.FieldByName('YEAR').AsInteger = ASeason.Year then
      begin
        n := Length(Pays);
        SetLength(Pays, n + 1);
        Pays[n].HHID := D.FieldByName('HHID').AsInteger;
        Pays[n].Amount := RoundCents(D.FieldByName('AMOUNT').AsFloat);
        Pays[n].When := D.FieldByName('PAIDDATE').AsDateTime;
        Pays[n].Method := D.FieldByName('METHOD').AsString;
        Pays[n].Ref := D.FieldByName('REF').AsString;
      end;
      D.Next;
    end;
  finally
    D.Free;
  end;
  // billing addresses: the one marked for billing, else home, else any
  BillAddr := nil;
  BillRank := nil;
  SetLength(BillAddr, Length(ASeason.HH));
  SetLength(BillRank, Length(ASeason.HH));
  D := ASeason.Data.OpenReader(tbAddresses);
  try
    while not D.EOF do
    begin
      hh := D.FieldByName('HHID').AsInteger;
      if (hh > 0) and (hh <= High(BillAddr)) then
      begin
        if D.FieldByName('FORBILL').AsBoolean then n := 3
        else if D.FieldByName('ADDRTYPE').AsString = 'H' then n := 2
        else n := 1;
        if n > BillRank[hh] then
        begin
          s := Trim(D.FieldByName('ADDR1').AsString);
          if Trim(D.FieldByName('ADDR2').AsString) <> '' then
            s := s + #10 + Trim(D.FieldByName('ADDR2').AsString);
          s := s + #10 + Trim(Trim(D.FieldByName('CITY').AsString) + ', ' +
            Trim(D.FieldByName('STATE').AsString) + ' ' + Trim(D.FieldByName('ZIP').AsString));
          BillAddr[hh] := s;
          BillRank[hh] := n;
        end;
      end;
      D.Next;
    end;
  finally
    D.Free;
  end;
  Paid := ASeason.Data.PaymentsByHousehold;

  // households in name order
  Order := nil;
  for hh := 1 to High(ASeason.HH) do
    if ASeason.HH[hh].Exists then
    begin
      ci := ChargeIndex(ASeason.R, hh);
      n := 0;
      for i := 0 to High(Lines) do if Lines[i].HHID = hh then Inc(n);
      if (n = 0) and ((hh > High(Paid)) or (Paid[hh] = 0)) and (ci < 0) then Continue;
      IntArrayAdd(Order, hh);
    end;
  for k := 1 to High(Order) do
  begin
    hh := Order[k];
    i := k - 1;
    while (i >= 0) and (CompareStr(ASeason.HH[hh].SortKey, ASeason.HH[Order[i]].SortKey) < 0) do
    begin
      Order[i + 1] := Order[i];
      Dec(i);
    end;
    Order[i + 1] := hh;
  end;

  H := THtmlOut.Create;
  try
    ReportHead(H, 'Statements', AStamp, ppLetter,
      '.stmt-head { display: flex; justify-content: space-between; gap: 20pt; }' +
      ' .addr { white-space: pre-line; margin: 10pt 0 14pt; font-size: 10.5pt; }' +
      ' .balance { font-size: 13pt; font-weight: 700; color: #1f3a68; margin-top: 8pt; }');
    First := True;
    for k := 0 to High(Order) do
    begin
      hh := Order[k];
      ci := ChargeIndex(ASeason.R, hh);
      Charged := 0;
      if ci >= 0 then
        Charged := ASeason.R.Charges[ci].Explicit + ASeason.R.Charges[ci].Reciprocal +
          ASeason.R.Charges[ci].Shipping;
      if hh <= High(Paid) then Bal := Charged - Paid[hh] else Bal := Charged;
      if ABalanceDueOnly and (Bal <= 0) then Continue;
      Inc(ACount);
      if First then H.Add('<section>') else H.Add('<section class="pagebreak">');
      First := False;
      H.Add('<div class="stmt-head"><div><h1>');
      H.Esc(ASeason.Synagogue);
      H.Add('</h1><div class="sub">');
      H.Esc(sb(['Mishloach Manot · Purim ', ASeason.HebYear, ' (', FormatDateTime('d mmmm yyyy',
        ASeason.Purim), ')']));
      H.Add('</div></div><div class="muted" style="text-align:right">Statement<br>');
      H.Esc(FormatDateTime('d mmmm yyyy', Date));
      H.Add('<br>Household #' + IntToStr(hh) + '</div></div>');
      H.Add('<div class="addr" dir="auto"><b>');
      H.Esc(ASeason.HH[hh].LegalName);
      H.Add('</b>' + #10);
      H.Esc(BillAddr[hh]);
      H.Line('</div>');
      H.Line('<table class="list"><thead><tr><th>Gift to</th><th>Kind</th>' +
        '<th class="num">Amount</th></tr></thead><tbody>');
      for i := 0 to High(Lines) do
      begin
        if Lines[i].HHID <> hh then Continue;
        if Lines[i].Held then H.Add('<tr class="muted"><td dir="auto">') else H.Add('<tr><td dir="auto">');
        H.Esc(Lines[i].Text);
        H.Add('</td><td>');
        H.Esc(Lines[i].Kind);
        H.Add('</td><td class="num">');
        if Lines[i].Held then H.Esc('(' + MoneyStr(Lines[i].Amount, Sym) + ' not charged)')
        else H.Esc(MoneyStr(Lines[i].Amount, Sym));
        H.Line('</td></tr>');
      end;
      H.Add('<tr class="totals"><td colspan="2">Total charged</td><td class="num">');
      H.Esc(MoneyStr(Charged, Sym));
      H.Line('</td></tr></tbody></table>');
      n := 0;
      for i := 0 to High(Pays) do if Pays[i].HHID = hh then Inc(n);
      if n > 0 then
      begin
        H.Line('<h3>Payments received</h3><table class="list"><tbody>');
        for i := 0 to High(Pays) do
        begin
          if Pays[i].HHID <> hh then Continue;
          H.Add('<tr><td>');
          if Pays[i].When > 0 then H.Esc(FormatDateTime('d mmm yyyy', Pays[i].When));
          H.Add('</td><td>');
          H.Esc(Trim(Pays[i].Method + ' ' + Pays[i].Ref));
          H.Add('</td><td class="num">');
          H.Esc(MoneyStr(Pays[i].Amount, Sym));
          H.Line('</td></tr>');
        end;
        H.Line('</tbody></table>');
      end;
      H.Add('<div class="balance">');
      if Bal > 0 then H.Esc('Balance due: ' + MoneyStr(Bal, Sym))
      else if Bal < 0 then H.Esc('Credit: ' + MoneyStr(-Bal, Sym) + ' - thank you!')
      else H.Esc('Paid in full - thank you!');
      H.Line('</div>');
      H.Line('<p class="muted" style="margin-top:14pt">Thank you for sharing the joy of Purim. ' +
        'Questions about this statement? Please contact the synagogue office.</p>');
      H.Line('</section>');
    end;
    if ACount = 0 then
      H.Line('<h1>Statements</h1><p>No household matches (nothing is owed).</p>');
    ReportFoot(H);
    Result := H.Text;
  finally
    H.Free;
  end;
end;

procedure WriteEmailListCSV(ASeason: TSeason; const ACards: TSeasonCardArray;
  AFiles: TStrings; const AFileName: String);
var
  L: TStringList;
  k: Integer;
begin
  L := TStringList.Create;
  try
    L.Add('HouseholdID,Name,NameOnCard,Email,Senders,CardFile');
    for k := 0 to High(ACards) do
      L.Add(IntToStr(ACards[k].RcptHH) + ',' + CsvField(ACards[k].LegalName) + ',' +
        CsvField(ACards[k].Recipient) + ',' + CsvField(ACards[k].Email) + ',' +
        IntToStr(Length(ACards[k].Senders)) + ',' + CsvField(AFiles[k]));
    SaveUTF8WithBOM(L, AFileName);
  finally
    L.Free;
  end;
end;

procedure WriteShippingCSV(ASeason: TSeason; const AFileName: String);
var
  L: TStringList;
  k: Integer;
  C: TSeasonCard;
begin
  L := TStringList.Create;
  try
    L.Add('Name,Address1,Address2,City,State,Zip,Country,Phone,Email,Reference,Basket');
    for k := 0 to High(ASeason.Cards) do
    begin
      C := ASeason.Cards[k];
      if C.Delivery <> DLV_SHIP then Continue;
      L.Add(CsvField(C.LegalName) + ',' + CsvField(C.Addr1) + ',' + CsvField(C.Addr2) + ',' +
        CsvField(C.City) + ',' + CsvField(C.State) + ',' + CsvField(C.Zip) + ',' +
        CsvField(C.Country) + ',' + CsvField(C.Phone) + ',' + CsvField(C.Email) + ',' +
        CsvField(C.RouteCode + ' #' + IntToStr(C.RcptHH)) + ',' + CsvField(C.BasketType));
    end;
    SaveUTF8WithBOM(L, AFileName);
  finally
    L.Free;
  end;
end;

end.
