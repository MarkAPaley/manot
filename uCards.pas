{ manot - uCards.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

{ ==============================================================================
   uCards

   Card designs and the HTML that prints them.

   A design (TCardDesign) is what the Cards tab edits: paper and layout
   (1, 2 or 4 cards per letter or A4 sheet), an optional background image
   (made in Canva, Word, anything that exports PNG or JPG), the text window
   on top of it, the headline, the "To:" line, the "Sent with love by:"
   line, fonts, sizes and colours, name order, what to do when a card
   overflows, a footer, and the small extras (route code, QR code, cut
   lines). Designs are saved in the data folder's designs/ folder as small
   UTF-8 text files, one per design, next to the background images and an
   optional <name>.css that experts can use to restyle anything.

   The HTML is the same for every use; only the mode differs:
     crmPrint        sheets of cards in packing order, for the printer
     crmPreview      one card on its own, for the PNG preview in the tab
     crmSingle       one card per page at card size (the emailed cards)
     crmArchive      cards scaled 4 to a page with "Card N of M" captions,
                     embedded in the master PDF by uArchive
     crmCalibration  alignment marks and card outlines, then the worst-case
                     cards in place

   The page's own script (assets/manot-cards.js) does the auto-fit ladder
   on each card: full-size names in one column, then two, then three, then
   smaller type down to the design's minimum; a card that still does not
   fit continues on another card ("continued") or ends with "...and N more"
   (the design chooses). It then lays the cards out on sheets, numbers
   them, draws the QR codes, and writes a fit report that CheckFit reads
   back.

   CARDLOG remembers each card printed as final with a fingerprint of its
   contents, so "print only changed cards" can find the cards a correction
   affected, and the master PDF can list the reprints.
============================================================================== }

unit uCards;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, uData, uSeason, uPrint, uMUtils;

type
  TCardRenderMode = (crmPrint, crmPreview, crmSingle, crmArchive, crmCalibration);

  TCardDesign = record
    Name: String;
    Paper: TPaper;
    Layout: Integer;          // cards per sheet: 1, 2 or 4
    BgImage: String;          // file name in designs/, '' for none
    BgFit: String;            // cover, contain or fill
    BgColor, InkColor, AccentColor: String;
    Border: String;           // none, line, double, frame, stripes
    WinTop, WinRight, WinBottom, WinLeft: Double; // inches from the card's edges
    Headline: String;         // may hold several lines
    HeadFont: String;
    HeadSize: Double;         // points
    HeadColor: String;
    ShowTo: Boolean;
    ToLabel: String;
    RcptFont: String;
    RcptSize: Double;
    RcptColor: String;
    Intro: String;
    BodyFont: String;
    BodySize: Double;
    NamesFont: String;
    NamesMax, NamesMin: Double;
    NamesColor: String;
    NamesFlow: Boolean;       // names run on in a paragraph instead of a list
    MaxCols: Integer;
    NameOrder: Char;          // ORDER_ALPHA, ORDER_RECEIVED, ORDER_GROUPS
    Overflow: Char;           // 'C' continue on another card, 'M' "...and N more"
    MoreText: String;
    ContText: String;
    ContFrom: String;
    Footer: String;
    Align: String;            // center or start
    ShowRoute, ShowQR, CutLines: Boolean;
    QRText: String;
  end;

  TFitResult = record
    Key: String;
    Names: Integer;
    Size: Double;
    Cols: Integer;
    Parts: Integer;           // cards used (2+ when continued)
    Hidden: Integer;          // names left off ("...and N more")
  end;
  TFitResultArray = array of TFitResult;

const
  FONT_CHOICES: array[0..7] of String = ('Frank Ruhl Libre', 'Heebo', 'Rubik',
    'Suez One', 'Amatic SC', 'Noto Serif Hebrew', 'serif', 'sans-serif');
  BORDER_CHOICES: array[0..4] of String = ('none', 'line', 'double', 'frame', 'stripes');
  BUILTIN_DESIGNS: array[0..3] of String = ('Classic', 'Modern', 'Festive', 'Pre-printed stock');

function DesignsDir(AData: TManotData): String;
function BuiltInDesign(const AName: String): TCardDesign;
function IsBuiltInName(const AName: String): Boolean;
// Writes the built-in designs into designs/ if that folder has none yet.
procedure EnsureDesigns(AData: TManotData);
function ListDesigns(AData: TManotData): TStringList; // caller frees; sorted names
function LoadDesign(AData: TManotData; const AName: String): TCardDesign;
procedure SaveDesign(AData: TManotData; const D: TCardDesign);
procedure DeleteDesign(AData: TManotData; const AName: String);
function DesignFileName(AData: TManotData; const AName: String): String;
function CustomCSSFileName(AData: TManotData; const AName: String): String;
function LoadCustomCSS(AData: TManotData; const AName: String): String;
procedure SaveCustomCSS(AData: TManotData; const AName, ACSS: String);
// Copies AFile into designs/ (renaming if a different file has its name)
// and returns the name to store in TCardDesign.BgImage.
function ImportBackground(AData: TManotData; const AFile: String): String;

function CardsAcross(const D: TCardDesign): Integer;
function CardsDown(const D: TCardDesign): Integer;
function CardWidthIn(const D: TCardDesign): Double;
function CardHeightIn(const D: TCardDesign): Double;

// {SYNAGOGUE}, {YEAR}, {HEBYEAR}, {HEBYEARH}, {RECIPIENT}, {ROUTE}, {COUNT}, {ID},
// {DIET} (the recipient's diets: "gluten-free and nut-free")
function ExpandCardText(const AText: String; ASeason: TSeason; const C: TSeasonCard): String;
function HebrewNumeral(N: Integer): String; // 787 -> תשפ״ז

// The whole HTML document for ACards in AMode, ready to save in AOutDir
// (background images are copied into AOutDir/images). DXmm/DYmm are the
// printer offsets.
function CardDocumentHTML(AData: TManotData; ASeason: TSeason; const D: TCardDesign;
  const ACards: TSeasonCardArray; AMode: TCardRenderMode; const AOutDir: String;
  DXmm: Double = 0; DYmm: Double = 0): String;
// The parts uArchive embeds in the master document.
function CardsCSS(AData: TManotData; const D: TCardDesign; AMode: TCardRenderMode;
  DXmm, DYmm: Double): String;
procedure AddCardsMarkup(H: THtmlOut; AData: TManotData; ASeason: TSeason;
  const D: TCardDesign; const ACards: TSeasonCardArray; const AOutDir: String);
function CardsScriptConfig(const D: TCardDesign; AMode: TCardRenderMode): String;

// Reads the fit report out of a --dump-dom file.
function ParseFitReport(const ADomFile: String): TFitResultArray;
function FitSummary(const AFits: TFitResultArray; const D: TCardDesign;
  ASeason: TSeason): TStringList; // caller frees

// CARDLOG
function NextPrintBatch(AData: TManotData): Integer;
procedure RecordCardsPrinted(AData: TManotData; const ACards: TSeasonCardArray;
  ABatch: Integer);
// Cards whose contents differ from the last final print (or never printed).
function ChangedCards(AData: TManotData; const ACards: TSeasonCardArray): TSeasonCardArray;

implementation

uses
  LazUTF8, Math, Dbf, uDBF, fpjson, jsonparser, uDiet;

function BaseDesign: TCardDesign;
begin
  Result := Default(TCardDesign);
  Result.Name := 'Classic';
  Result.Paper := ppLetter;
  Result.Layout := 4;
  Result.BgFit := 'cover';
  Result.BgColor := '#fffdf7';
  Result.InkColor := '#222222';
  Result.AccentColor := '#b08d3c';
  Result.Border := 'frame';
  Result.WinTop := 0.55;
  Result.WinRight := 0.5;
  Result.WinBottom := 0.55;
  Result.WinLeft := 0.5;
  Result.Headline := 'פורים שמח' + LineEnding + 'Happy Purim!';
  Result.HeadFont := 'Frank Ruhl Libre';
  Result.HeadSize := 22;
  Result.HeadColor := '#1f3a68';
  Result.ShowTo := True;
  Result.ToLabel := 'To:';
  Result.RcptFont := 'Frank Ruhl Libre';
  Result.RcptSize := 15;
  Result.RcptColor := '#1f3a68';
  Result.Intro := 'Sent with love by:';
  Result.BodyFont := 'Heebo';
  Result.BodySize := 10;
  Result.NamesFont := 'Frank Ruhl Libre';
  Result.NamesMax := 13;
  Result.NamesMin := 7;
  Result.NamesColor := '#222222';
  Result.NamesFlow := False;
  Result.MaxCols := 3;
  Result.NameOrder := ORDER_GROUPS;
  Result.Overflow := 'C';
  Result.MoreText := '…and {N} more families';
  Result.ContText := 'continued on the next card…';
  Result.ContFrom := 'Sent with love by (continued):';
  Result.Footer := '{SYNAGOGUE} · פורים {HEBYEARH}';
  Result.Align := 'center';
  Result.ShowRoute := True;
  Result.ShowQR := False;
  Result.CutLines := True;
  Result.QRText := '';
end;

function BoolStr(b: Boolean): String;
begin
  if b then Result := 'Y' else Result := 'N';
end;

function BuiltInDesign(const AName: String): TCardDesign;
begin
  Result := BaseDesign;
  if UTF8CompareText(AName, 'Modern') = 0 then
  begin
    Result.Name := 'Modern';
    Result.BgColor := '#ffffff';
    Result.InkColor := '#1f2933';
    Result.AccentColor := '#0f766e';
    Result.Border := 'line';
    Result.Headline := 'פורים שמח' + LineEnding + 'Happy Purim';
    Result.HeadFont := 'Rubik';
    Result.HeadSize := 20;
    Result.HeadColor := '#0f766e';
    Result.RcptFont := 'Rubik';
    Result.RcptSize := 14;
    Result.RcptColor := '#1f2933';
    Result.BodyFont := 'Heebo';
    Result.NamesFont := 'Heebo';
    Result.NamesMax := 12;
    Result.NamesMin := 7;
    Result.NamesColor := '#1f2933';
    Result.NameOrder := ORDER_ALPHA;
    Result.Footer := '{SYNAGOGUE}';
  end
  else if UTF8CompareText(AName, 'Festive') = 0 then
  begin
    Result.Name := 'Festive';
    Result.BgColor := '#fffaf0';
    Result.InkColor := '#2d1b3d';
    Result.AccentColor := '#7c2d8f';
    Result.Border := 'stripes';
    Result.WinTop := 0.6;
    Result.WinRight := 0.55;
    Result.WinBottom := 0.6;
    Result.WinLeft := 0.55;
    Result.Headline := 'פורים שמח!' + LineEnding + 'Happy Purim!';
    Result.HeadFont := 'Suez One';
    Result.HeadSize := 24;
    Result.HeadColor := '#7c2d8f';
    Result.RcptFont := 'Suez One';
    Result.RcptSize := 14;
    Result.RcptColor := '#b45309';
    Result.Intro := 'Sent with love by:';
    Result.BodyFont := 'Amatic SC';
    Result.BodySize := 16;
    Result.NamesFont := 'Rubik';
    Result.NamesMax := 12;
    Result.NamesMin := 7;
    Result.NamesColor := '#2d1b3d';
    Result.NameOrder := ORDER_GROUPS;
    Result.Footer := 'From all of us at {SYNAGOGUE} · חג שמח';
  end
  else if UTF8CompareText(AName, 'Pre-printed stock') = 0 then
  begin
    // For card stock that already has artwork printed on it, or for a
    // background image from Canva: no border, no headline, a text window
    // in the lower part of the card.
    Result.Name := 'Pre-printed stock';
    Result.BgColor := 'transparent';
    Result.InkColor := '#111111';
    Result.Border := 'none';
    Result.WinTop := 2.1;
    Result.WinRight := 0.55;
    Result.WinBottom := 0.5;
    Result.WinLeft := 0.55;
    Result.Headline := '';
    Result.HeadFont := 'Noto Serif Hebrew';
    Result.RcptFont := 'Noto Serif Hebrew';
    Result.RcptSize := 13;
    Result.RcptColor := '#111111';
    Result.BodyFont := 'Noto Serif Hebrew';
    Result.NamesFont := 'Noto Serif Hebrew';
    Result.NamesMax := 11;
    Result.NamesMin := 6.5;
    Result.NamesColor := '#111111';
    Result.NameOrder := ORDER_ALPHA;
    Result.Footer := '';
    Result.CutLines := False;
  end;
end;

function CardsAcross(const D: TCardDesign): Integer;
begin
  if D.Layout = 4 then Result := 2 else Result := 1;
end;

function CardsDown(const D: TCardDesign): Integer;
begin
  if D.Layout = 1 then Result := 1 else Result := 2;
end;

procedure CopyAFile(const ASrc, ADest: String);
var
  S, D: TFileStream;
begin
  S := TFileStream.Create(ASrc, fmOpenRead or fmShareDenyNone);
  try
    D := TFileStream.Create(ADest, fmCreate);
    try
      D.CopyFrom(S, S.Size);
    finally
      D.Free;
    end;
  finally
    S.Free;
  end;
end;

function CustomCSSFileName(AData: TManotData; const AName: String): String;
begin
  Result := CombinePath(DesignsDir(AData), SafeFileName(AName) + '.css');
end;

function DecodeLines(const s: String): String;
var
  i: Integer;
begin
  Result := '';
  i := 1;
  while i <= Length(s) do
  begin
    if (s[i] = '\') and (i < Length(s)) then
    begin
      if s[i + 1] = 'n' then Result := Result + LineEnding
      else Result := Result + s[i + 1];
      Inc(i, 2);
    end
    else
    begin
      Result := Result + s[i];
      Inc(i);
    end;
  end;
end;

procedure DeleteDesign(AData: TManotData; const AName: String);
begin
  if FileExists(DesignFileName(AData, AName)) then DeleteFile(DesignFileName(AData, AName));
  if FileExists(CustomCSSFileName(AData, AName)) then DeleteFile(CustomCSSFileName(AData, AName));
end;

function DesignFileName(AData: TManotData; const AName: String): String;
begin
  Result := CombinePath(DesignsDir(AData), SafeFileName(AName) + '.design');
end;

{ ---------------------------------------------------------------------------
  Designs
  --------------------------------------------------------------------------- }

function DesignsDir(AData: TManotData): String;
begin
  Result := CombinePath(AData.Dir, 'designs');
end;

function EncodeLines(const s: String): String;
begin
  Result := StringReplace(s, '\', '\\', [rfReplaceAll]);
  Result := StringReplace(Result, #13#10, '\n', [rfReplaceAll]);
  Result := StringReplace(Result, #10, '\n', [rfReplaceAll]);
  Result := StringReplace(Result, #13, '\n', [rfReplaceAll]);
end;

procedure EnsureDesigns(AData: TManotData);
var
  SR: TSearchRec;
  Found: Boolean;
  s: String;
begin
  ForceDirectories(DesignsDir(AData));
  Found := FindFirst(CombinePath(DesignsDir(AData), '*.design'), faAnyFile, SR) = 0;
  if Found then FindClose(SR);
  if Found then Exit;
  for s in BUILTIN_DESIGNS do SaveDesign(AData, BuiltInDesign(s));
end;

function ExpandCardText(const AText: String; ASeason: TSeason; const C: TSeasonCard): String;
begin
  Result := AText;
  if Pos('{', Result) = 0 then Exit;
  Result := StringReplace(Result, '{SYNAGOGUE}', ASeason.Synagogue, [rfReplaceAll, rfIgnoreCase]);
  Result := StringReplace(Result, '{YEAR}', IntToStr(ASeason.Year), [rfReplaceAll, rfIgnoreCase]);
  Result := StringReplace(Result, '{HEBYEARH}', HebrewNumeral(ASeason.HebYear), [rfReplaceAll, rfIgnoreCase]);
  Result := StringReplace(Result, '{HEBYEAR}', IntToStr(ASeason.HebYear), [rfReplaceAll, rfIgnoreCase]);
  Result := StringReplace(Result, '{RECIPIENT}', C.Recipient, [rfReplaceAll, rfIgnoreCase]);
  Result := StringReplace(Result, '{ROUTE}', C.RouteCode, [rfReplaceAll, rfIgnoreCase]);
  Result := StringReplace(Result, '{COUNT}', IntToStr(Length(C.Senders)), [rfReplaceAll, rfIgnoreCase]);
  Result := StringReplace(Result, '{DIET}', DietWords(C.Diet), [rfReplaceAll, rfIgnoreCase]);
  if C.RcptHH > 0 then
    Result := StringReplace(Result, '{ID}', IntToStr(C.RcptHH), [rfReplaceAll, rfIgnoreCase])
  else
    Result := StringReplace(Result, '{ID}', 'G' + IntToStr(C.RcptGroup), [rfReplaceAll, rfIgnoreCase]);
end;

{ ---------------------------------------------------------------------------
  Hebrew year
  --------------------------------------------------------------------------- }

function HebrewNumeral(N: Integer): String;
const
  ONES: array[1..9] of String = ('א', 'ב', 'ג', 'ד', 'ה', 'ו', 'ז', 'ח', 'ט');
  TENS: array[1..9] of String = ('י', 'כ', 'ל', 'מ', 'נ', 'ס', 'ע', 'פ', 'צ');
  HUNDREDS: array[1..4] of String = ('ק', 'ר', 'ש', 'ת');
var
  Letters: TStringList;
  k: Integer;
begin
  Result := '';
  N := N mod 1000;
  if N <= 0 then Exit;
  Letters := TStringList.Create;
  try
    while N >= 400 do
    begin
      Letters.Add('ת');
      Dec(N, 400);
    end;
    if N >= 100 then
    begin
      Letters.Add(HUNDREDS[N div 100]);
      N := N mod 100;
    end;
    if N = 15 then
    begin
      Letters.Add('ט');
      Letters.Add('ו');
      N := 0;
    end
    else if N = 16 then
    begin
      Letters.Add('ט');
      Letters.Add('ז');
      N := 0;
    end;
    if N >= 10 then
    begin
      Letters.Add(TENS[N div 10]);
      N := N mod 10;
    end;
    if N > 0 then Letters.Add(ONES[N]);
    if Letters.Count = 1 then
      Result := Letters[0] + '׳'
    else
    begin
      for k := 0 to Letters.Count - 2 do Result := Result + Letters[k];
      Result := Result + '״' + Letters[Letters.Count - 1];
    end;
  finally
    Letters.Free;
  end;
end;

function IsBuiltInName(const AName: String): Boolean;
var
  s: String;
begin
  for s in BUILTIN_DESIGNS do
    if UTF8CompareText(s, AName) = 0 then Exit(True);
  Result := False;
end;

function ListDesigns(AData: TManotData): TStringList;
var
  SR: TSearchRec;
  L: TStringList;
begin
  Result := TStringList.Create;
  Result.Sorted := True;
  Result.Duplicates := dupIgnore;
  if FindFirst(CombinePath(DesignsDir(AData), '*.design'), faAnyFile, SR) = 0 then
    try
      repeat
        L := TStringList.Create;
        try
          L.LoadFromFile(CombinePath(DesignsDir(AData), SR.Name));
          if L.Values['Name'] <> '' then Result.Add(L.Values['Name'])
          else Result.Add(ChangeFileExt(SR.Name, ''));
        finally
          L.Free;
        end;
      until FindNext(SR) <> 0;
    finally
      FindClose(SR);
    end;
end;

function LoadCustomCSS(AData: TManotData; const AName: String): String;
var
  L: TStringList;
begin
  Result := '';
  if not FileExists(CustomCSSFileName(AData, AName)) then Exit;
  L := TStringList.Create;
  try
    L.LoadFromFile(CustomCSSFileName(AData, AName));
    Result := StripUTF8BOM(L.Text);
  finally
    L.Free;
  end;
end;

function NumOf(const s: String; ADefault: Double): Double;
var
  FS: TFormatSettings;
begin
  FS := DefaultFormatSettings;
  FS.DecimalSeparator := '.';
  Result := StrToFloatDef(StringReplace(Trim(s), ',', '.', []), ADefault, FS);
end;

function LoadDesign(AData: TManotData; const AName: String): TCardDesign;
var
  L: TStringList;
  F, s: String;
begin
  Result := BuiltInDesign(AName);
  F := DesignFileName(AData, AName);
  if not FileExists(F) then
  begin
    if not IsBuiltInName(AName) then Result := BaseDesign;
    Exit;
  end;
  L := TStringList.Create;
  try
    L.LoadFromFile(F);
    if L.Count > 0 then L[0] := StripUTF8BOM(L[0]);
    with Result do
    begin
      Name := AName;
      if L.Values['Name'] <> '' then Name := L.Values['Name'];
      if UpperCase(L.Values['Paper']) = 'A4' then Paper := ppA4 else Paper := ppLetter;
      Layout := StrToIntDef(L.Values['Layout'], Layout);
      if not (Layout in [1, 2, 4]) then Layout := 4;
      BgImage := L.Values['BgImage'];
      if L.Values['BgFit'] <> '' then BgFit := L.Values['BgFit'];
      if L.Values['BgColor'] <> '' then BgColor := L.Values['BgColor'];
      if L.Values['InkColor'] <> '' then InkColor := L.Values['InkColor'];
      if L.Values['AccentColor'] <> '' then AccentColor := L.Values['AccentColor'];
      if L.Values['Border'] <> '' then Border := L.Values['Border'];
      WinTop := NumOf(L.Values['WinTop'], WinTop);
      WinRight := NumOf(L.Values['WinRight'], WinRight);
      WinBottom := NumOf(L.Values['WinBottom'], WinBottom);
      WinLeft := NumOf(L.Values['WinLeft'], WinLeft);
      if L.IndexOfName('Headline') >= 0 then Headline := DecodeLines(L.Values['Headline']);
      if L.Values['HeadFont'] <> '' then HeadFont := L.Values['HeadFont'];
      HeadSize := NumOf(L.Values['HeadSize'], HeadSize);
      if L.Values['HeadColor'] <> '' then HeadColor := L.Values['HeadColor'];
      if L.Values['ShowTo'] <> '' then ShowTo := L.Values['ShowTo'] = 'Y';
      if L.IndexOfName('ToLabel') >= 0 then ToLabel := DecodeLines(L.Values['ToLabel']);
      if L.Values['RcptFont'] <> '' then RcptFont := L.Values['RcptFont'];
      RcptSize := NumOf(L.Values['RcptSize'], RcptSize);
      if L.Values['RcptColor'] <> '' then RcptColor := L.Values['RcptColor'];
      if L.IndexOfName('Intro') >= 0 then Intro := DecodeLines(L.Values['Intro']);
      if L.Values['BodyFont'] <> '' then BodyFont := L.Values['BodyFont'];
      BodySize := NumOf(L.Values['BodySize'], BodySize);
      if L.Values['NamesFont'] <> '' then NamesFont := L.Values['NamesFont'];
      NamesMax := NumOf(L.Values['NamesMax'], NamesMax);
      NamesMin := NumOf(L.Values['NamesMin'], NamesMin);
      if L.Values['NamesColor'] <> '' then NamesColor := L.Values['NamesColor'];
      if L.Values['NamesFlow'] <> '' then NamesFlow := L.Values['NamesFlow'] = 'Y';
      MaxCols := StrToIntDef(L.Values['MaxCols'], MaxCols);
      s := L.Values['NameOrder'];
      if (s <> '') and (s[1] in [ORDER_ALPHA, ORDER_RECEIVED, ORDER_GROUPS]) then NameOrder := s[1];
      s := L.Values['Overflow'];
      if (s <> '') and (s[1] in ['C', 'M']) then Overflow := s[1];
      if L.IndexOfName('MoreText') >= 0 then MoreText := DecodeLines(L.Values['MoreText']);
      if L.IndexOfName('ContText') >= 0 then ContText := DecodeLines(L.Values['ContText']);
      if L.IndexOfName('ContFrom') >= 0 then ContFrom := DecodeLines(L.Values['ContFrom']);
      if L.IndexOfName('Footer') >= 0 then Footer := DecodeLines(L.Values['Footer']);
      if L.Values['Align'] <> '' then Align := L.Values['Align'];
      if L.Values['ShowRoute'] <> '' then ShowRoute := L.Values['ShowRoute'] = 'Y';
      if L.Values['ShowQR'] <> '' then ShowQR := L.Values['ShowQR'] = 'Y';
      if L.Values['CutLines'] <> '' then CutLines := L.Values['CutLines'] = 'Y';
      if L.IndexOfName('QRText') >= 0 then QRText := DecodeLines(L.Values['QRText']);
    end;
  finally
    L.Free;
  end;
  if Result.MaxCols < 1 then Result.MaxCols := 1;
  if Result.MaxCols > 4 then Result.MaxCols := 4;
  if Result.NamesMin < 4 then Result.NamesMin := 4;
  if Result.NamesMax < Result.NamesMin then Result.NamesMax := Result.NamesMin;
end;

function SameFileContents(const A, B: String): Boolean;
var
  FA, FB: TFileStream;
  BufA, BufB: array[0..8191] of Byte;
  n, m: Integer;
begin
  Result := False;
  if FileBytes(A) <> FileBytes(B) then Exit;
  FA := TFileStream.Create(A, fmOpenRead or fmShareDenyNone);
  try
    FB := TFileStream.Create(B, fmOpenRead or fmShareDenyNone);
    try
      repeat
        n := FA.Read(BufA, SizeOf(BufA));
        m := FB.Read(BufB, SizeOf(BufB));
        if (n <> m) or not CompareMem(@BufA, @BufB, n) then Exit;
      until n = 0;
      Result := True;
    finally
      FB.Free;
    end;
  finally
    FA.Free;
  end;
end;

function ImportBackground(AData: TManotData; const AFile: String): String;
var
  Base, Ext, Dest: String;
  n: Integer;
begin
  ForceDirectories(DesignsDir(AData));
  Ext := LowerCase(ExtractFileExt(AFile));
  Base := SafeFileName(ChangeFileExt(ExtractFileName(AFile), ''));
  Result := Base + Ext;
  Dest := CombinePath(DesignsDir(AData), Result);
  n := 1;
  while FileExists(Dest) and not SameFileContents(AFile, Dest) do
  begin
    Inc(n);
    Result := Base + '-' + IntToStr(n) + Ext;
    Dest := CombinePath(DesignsDir(AData), Result);
  end;
  if not FileExists(Dest) then CopyAFile(AFile, Dest);
end;

procedure SaveCustomCSS(AData: TManotData; const AName, ACSS: String);
var
  L: TStringList;
begin
  if Trim(ACSS) = '' then
  begin
    if FileExists(CustomCSSFileName(AData, AName)) then
      DeleteFile(CustomCSSFileName(AData, AName));
    Exit;
  end;
  ForceDirectories(DesignsDir(AData));
  L := TStringList.Create;
  try
    L.Text := ACSS;
    L.SaveToFile(CustomCSSFileName(AData, AName));
  finally
    L.Free;
  end;
end;

procedure SaveDesign(AData: TManotData; const D: TCardDesign);
var
  L: TStringList;
begin
  ForceDirectories(DesignsDir(AData));
  L := TStringList.Create;
  try
    L.Add('# manot card design (UTF-8). Edit in the Cards tab, or here with care.');
    L.Add('Name=' + D.Name);
    if D.Paper = ppA4 then L.Add('Paper=A4') else L.Add('Paper=Letter');
    L.Add('Layout=' + IntToStr(D.Layout));
    L.Add('BgImage=' + D.BgImage);
    L.Add('BgFit=' + D.BgFit);
    L.Add('BgColor=' + D.BgColor);
    L.Add('InkColor=' + D.InkColor);
    L.Add('AccentColor=' + D.AccentColor);
    L.Add('Border=' + D.Border);
    L.Add('WinTop=' + CssNum(D.WinTop));
    L.Add('WinRight=' + CssNum(D.WinRight));
    L.Add('WinBottom=' + CssNum(D.WinBottom));
    L.Add('WinLeft=' + CssNum(D.WinLeft));
    L.Add('Headline=' + EncodeLines(D.Headline));
    L.Add('HeadFont=' + D.HeadFont);
    L.Add('HeadSize=' + CssNum(D.HeadSize));
    L.Add('HeadColor=' + D.HeadColor);
    L.Add('ShowTo=' + BoolStr(D.ShowTo));
    L.Add('ToLabel=' + EncodeLines(D.ToLabel));
    L.Add('RcptFont=' + D.RcptFont);
    L.Add('RcptSize=' + CssNum(D.RcptSize));
    L.Add('RcptColor=' + D.RcptColor);
    L.Add('Intro=' + EncodeLines(D.Intro));
    L.Add('BodyFont=' + D.BodyFont);
    L.Add('BodySize=' + CssNum(D.BodySize));
    L.Add('NamesFont=' + D.NamesFont);
    L.Add('NamesMax=' + CssNum(D.NamesMax));
    L.Add('NamesMin=' + CssNum(D.NamesMin));
    L.Add('NamesColor=' + D.NamesColor);
    L.Add('NamesFlow=' + BoolStr(D.NamesFlow));
    L.Add('MaxCols=' + IntToStr(D.MaxCols));
    L.Add('NameOrder=' + D.NameOrder);
    L.Add('Overflow=' + D.Overflow);
    L.Add('MoreText=' + EncodeLines(D.MoreText));
    L.Add('ContText=' + EncodeLines(D.ContText));
    L.Add('ContFrom=' + EncodeLines(D.ContFrom));
    L.Add('Footer=' + EncodeLines(D.Footer));
    L.Add('Align=' + D.Align);
    L.Add('ShowRoute=' + BoolStr(D.ShowRoute));
    L.Add('ShowQR=' + BoolStr(D.ShowQR));
    L.Add('CutLines=' + BoolStr(D.CutLines));
    L.Add('QRText=' + EncodeLines(D.QRText));
    L.SaveToFile(DesignFileName(AData, D.Name));
  finally
    L.Free;
  end;
end;

function SheetHeightIn(const D: TCardDesign): Double;
begin
  Result := PaperHeightMM(D.Paper) / 25.4;
end;

function CardHeightIn(const D: TCardDesign): Double;
begin
  Result := SheetHeightIn(D) / CardsDown(D);
end;

{ ---------------------------------------------------------------------------
  Geometry
  --------------------------------------------------------------------------- }

function SheetWidthIn(const D: TCardDesign): Double;
begin
  Result := PaperWidthMM(D.Paper) / 25.4;
end;

function CardWidthIn(const D: TCardDesign): Double;
begin
  Result := SheetWidthIn(D) / CardsAcross(D);
end;

{ ---------------------------------------------------------------------------
  CSS
  --------------------------------------------------------------------------- }

{ ---------------------------------------------------------------------------
  Markup
  --------------------------------------------------------------------------- }

procedure AddLines(H: THtmlOut; const AText: String);
var
  L: TStringList;
  k: Integer;
begin
  L := TStringList.Create;
  try
    L.Text := AText;
    for k := 0 to L.Count - 1 do
    begin
      H.Add('<div dir="auto">');
      if Trim(L[k]) = '' then H.Add('&nbsp;') else H.Esc(L[k]);
      H.Add('</div>');
    end;
  finally
    L.Free;
  end;
end;

procedure AddCardsMarkup(H: THtmlOut; AData: TManotData; ASeason: TSeason;
  const D: TCardDesign; const ACards: TSeasonCardArray; const AOutDir: String);
var
  k, s: Integer;
  C: TSeasonCard;
  Names: TCardSenderArray;
  BgSrc, ImgDir: String;
begin
  BgSrc := '';
  if (D.BgImage <> '') and FileExists(CombinePath(DesignsDir(AData), D.BgImage)) then
  begin
    ImgDir := CombinePath(AOutDir, 'images');
    ForceDirectories(ImgDir);
    if not FileExists(CombinePath(ImgDir, D.BgImage)) or
      not SameFileContents(CombinePath(DesignsDir(AData), D.BgImage), CombinePath(ImgDir, D.BgImage)) then
      CopyAFile(CombinePath(DesignsDir(AData), D.BgImage), CombinePath(ImgDir, D.BgImage));
    BgSrc := 'images/' + D.BgImage;
  end;
  for k := 0 to High(ACards) do
  begin
    C := ACards[k];
    H.Add('<div class="card" id="card-' + C.Key + '" data-k="' + C.Key + '" data-route="' +
      HtmlEsc(C.RouteCode) + '" data-rcpt="' + HtmlEsc(C.Recipient) + '"');
    if D.ShowQR and (Trim(D.QRText) <> '') then
      H.Add(' data-qr="' + HtmlEsc(ExpandCardText(D.QRText, ASeason, C)) + '"');
    H.Line('>');
    if BgSrc <> '' then H.Line('<img class="bgimg" src="' + HtmlEsc(BgSrc) + '" alt="">');
    H.Line('<div class="frame"></div><div class="win">');
    if Trim(D.Headline) <> '' then
    begin
      H.Add('<div class="headline">');
      AddLines(H, ExpandCardText(D.Headline, ASeason, C));
      H.Line('</div>');
    end;
    if D.ShowTo then
    begin
      H.Add('<div class="to" dir="auto">');
      if Trim(D.ToLabel) <> '' then
      begin
        H.Add('<span class="tolabel">');
        H.Esc(ExpandCardText(D.ToLabel, ASeason, C));
        H.Add('</span> ');
      end;
      H.Add('<bdi class="rcpt">');
      H.Esc(C.Recipient);
      H.Line('</bdi></div>');
    end;
    if Trim(D.Intro) <> '' then
    begin
      H.Add('<div class="intro" dir="auto">');
      H.Esc(ExpandCardText(D.Intro, ASeason, C));
      H.Line('</div>');
    end;
    if D.NamesFlow then H.Add('<div class="names flow"><ul>') else H.Add('<div class="names"><ul>');
    Names := ASeason.SortedSenders(C, D.NameOrder);
    if Length(Names) = 0 then
      H.Add('<li dir="auto">Anonymous</li>');
    for s := 0 to High(Names) do
    begin
      if Names[s].GroupID > 0 then H.Add('<li class="grp" dir="auto">') else H.Add('<li dir="auto">');
      H.Esc(Names[s].Name);
      if Names[s].InMemory <> '' then
      begin
        H.Add('<span class="mem" dir="auto">');
        H.Esc(Names[s].InMemory);
        H.Add('</span>');
      end;
      H.Add('</li>');
    end;
    H.Line('</ul></div>');
    // the diet note, when a basket goes with the card to a household with a
    // diet code (not a card by email, nor a basket donated in its name)
    if (ASeason.DietNote <> '') and (C.Diet <> '') and
      not (C.Delivery in [DLV_EMAIL, DLV_DONATE]) then
    begin
      H.Add('<div class="dietnote" dir="auto">');
      H.Esc(ExpandCardText(ASeason.DietNote, ASeason, C));
      H.Line('</div>');
    end;
    if Trim(D.Footer) <> '' then
    begin
      H.Add('<div class="footer" dir="auto">');
      H.Esc(ExpandCardText(D.Footer, ASeason, C));
      H.Line('</div>');
    end;
    H.Line('</div>');
    if D.ShowRoute then
      H.Line('<div class="route">' + HtmlEsc(C.RouteCode) + '</div>');
    if D.ShowQR and (Trim(D.QRText) <> '') then H.Line('<div class="qr"></div>');
    H.Line('</div>');
  end;
end;

function CardDocumentHTML(AData: TManotData; ASeason: TSeason; const D: TCardDesign;
  const ACards: TSeasonCardArray; AMode: TCardRenderMode; const AOutDir: String;
  DXmm, DYmm: Double): String;
const
  BODYCLASS: array[TCardRenderMode] of String = ('m-print', 'm-preview', 'm-single',
    'm-archive', 'm-calibration');
var
  H: THtmlOut;
  W, Hh: Double;
  x, y: Integer;
begin
  H := THtmlOut.Create;
  try
    H.Line('<!DOCTYPE html>');
    H.Line('<html lang="en"><head><meta charset="utf-8">');
    H.Add('<title>');
    H.Esc(sb(['manot cards · ', ASeason.Synagogue, ' · Purim ', ASeason.Year, ' · ', D.Name]));
    H.Line('</title>');
    H.Line('<link rel="stylesheet" href="fonts/manot-fonts.css">');
    H.Line('<style>');
    H.Add(CardsCSS(AData, D, AMode, DXmm, DYmm));
    H.Line('</style>');
    H.Line('<script>' + CardsScriptConfig(D, AMode) + '</script>');
    H.Line('<script src="assets/qrcode.js"></script>');
    H.Line('<script src="assets/qrcode_UTF8.js"></script>');
    H.Line('<script src="assets/manot-cards.js"></script>');
    H.Line('</head>');
    H.Line('<body class="' + BODYCLASS[AMode] + '">');
    if AMode in [crmPrint, crmCalibration] then
      H.Line('<div class="toolbar">Print this page at <b>Actual size (100%)</b>, ' +
        'single-sided, no "fit to page". <button onclick="window.print()">Print…</button></div>');
    if AMode = crmCalibration then
    begin
      W := SheetWidthIn(D);
      Hh := SheetHeightIn(D);
      H.Line('<div class="sheet"><div class="calib">');
      // lines exactly 1 inch in from each edge
      H.Line('<div class="v" style="left:1in"></div><div class="lbl" style="left:1.05in;top:1.6in">' +
        'This line should be exactly 1 in (25.4 mm) from the LEFT edge of the paper</div>');
      H.Line('<div class="v" style="left:' + CssNum(W - 1) + 'in"></div>');
      H.Line('<div class="h" style="top:1in"></div><div class="lbl" style="top:1.05in;left:2.2in">' +
        'This line should be exactly 1 in (25.4 mm) from the TOP edge of the paper</div>');
      H.Line('<div class="h" style="top:' + CssNum(Hh - 1) + 'in"></div>');
      // card outlines
      for y := 0 to CardsDown(D) - 1 do
        for x := 0 to CardsAcross(D) - 1 do
          H.Line('<div class="box" style="left:' + CssNum(x * CardWidthIn(D)) + 'in;top:' +
            CssNum(y * CardHeightIn(D)) + 'in;width:' + CssNum(CardWidthIn(D)) + 'in;height:' +
            CssNum(CardHeightIn(D)) + 'in"></div>');
      H.Line('<div class="cross" style="left:' + CssNum(W / 2 - 0.25) + 'in;top:' +
        CssNum(Hh / 2 - 0.25) + 'in"></div>');
      H.Add('<div class="note"><h2>Printer calibration</h2>');
      H.Add('<div>Print this page at <b>Actual size / 100%</b> on plain paper. ' +
        'Measure from the <b>left</b> edge of the paper to the vertical line, and from the ' +
        '<b>top</b> edge to the horizontal line. Each should be 25.4 mm (1 inch).</div>');
      H.Add('<div style="margin-top:6pt">If the left line measures 26.5 mm, enter <b>-1.1</b> mm ' +
        'across; if the top line measures 24.0 mm, enter <b>+1.4</b> mm down. Enter the ' +
        'numbers in manot (Print tab, Calibration), print this page again, and check.</div>');
      H.Add('<div style="margin-top:6pt">The thin boxes are where the cards are cut. ' +
        'Most printers cannot print in the outer 4-5 mm of the paper, so keep text and ' +
        'important artwork away from the outer edges. Page 2 is the biggest and smallest ' +
        'card of the season, printed as they will be.</div>');
      H.Add('<div style="margin-top:6pt;font-size:8pt;color:#555">');
      H.Esc(sb(['Current offsets: ', CssNum(DXmm), ' mm across, ', CssNum(DYmm),
        ' mm down · design "', D.Name, '" · ', IntToStr(D.Layout), ' per sheet']));
      H.Line('</div></div>');
      H.Line('</div></div>');
    end;
    H.Line('<div id="pool">');
    AddCardsMarkup(H, AData, ASeason, D, ACards, AOutDir);
    H.Line('</div>');
    H.Line('<div id="sheets"></div>');
    H.Line('<pre id="fitreport"></pre>');
    H.Line('</body></html>');
    Result := H.Text;
  finally
    H.Free;
  end;
end;

function FitSummary(const AFits: TFitResultArray; const D: TCardDesign;
  ASeason: TSeason): TStringList;
var
  k, Full, Smaller, Continued, Truncated, Sheets, Cards, ci: Integer;
  Smallest: Double;
  SmallKey, Name: String;
begin
  Result := TStringList.Create;
  Full := 0; Smaller := 0; Continued := 0; Truncated := 0; Cards := 0;
  Smallest := 1000;
  SmallKey := '';
  for k := 0 to High(AFits) do
  begin
    Inc(Cards, AFits[k].Parts);
    if AFits[k].Parts > 1 then Inc(Continued);
    if AFits[k].Hidden > 0 then Inc(Truncated);
    if AFits[k].Size >= D.NamesMax - 0.01 then Inc(Full) else Inc(Smaller);
    if AFits[k].Size < Smallest then
    begin
      Smallest := AFits[k].Size;
      SmallKey := AFits[k].Key;
    end;
  end;
  Sheets := (Cards + D.Layout - 1) div D.Layout;
  Result.Add(sb([Length(AFits), ' recipients, ', Cards, ' cards on ', Sheets, ' sheets (',
    D.Layout, ' per sheet).']));
  Result.Add(sb([Full, ' cards have names at full size (', CssNum(D.NamesMax), ' pt); ',
    Smaller, ' needed more columns or smaller type.']));
  if SmallKey <> '' then
  begin
    ci := ASeason.CardIndex(SmallKey);
    if ci >= 0 then Name := ASeason.Cards[ci].Recipient else Name := SmallKey;
    Result.Add(sb(['Smallest type: ', CssNum(Smallest), ' pt, on the card for ', Name,
      ' (', Length(ASeason.Cards[Max(ci, 0)].Senders), ' names).']));
  end;
  if Continued > 0 then
    Result.Add(sb([Continued, ' recipients need a second card ("continued").']));
  if Truncated > 0 then
    Result.Add(sb([Truncated, ' cards end with "and N more" because the names do not fit.']));
  for k := 0 to High(AFits) do
    if (AFits[k].Parts > 1) or (AFits[k].Hidden > 0) then
    begin
      ci := ASeason.CardIndex(AFits[k].Key);
      if ci < 0 then Continue;
      if AFits[k].Parts > 1 then
        Result.Add(sb(['  ', ASeason.Cards[ci].RouteCode, '  ', ASeason.Cards[ci].Recipient,
          ': ', AFits[k].Names, ' names on ', AFits[k].Parts, ' cards']))
      else
        Result.Add(sb(['  ', ASeason.Cards[ci].RouteCode, '  ', ASeason.Cards[ci].Recipient,
          ': ', AFits[k].Hidden, ' of ', AFits[k].Names, ' names left off']));
    end;
end;

function FontStack(const AFont: String): String;
begin
  if (AFont = '') or (AFont = 'serif') then
    Result := '"Frank Ruhl Libre", "Noto Serif Hebrew", serif'
  else if AFont = 'sans-serif' then
    Result := '"Heebo", "Rubik", sans-serif'
  else
    Result := CssStr(AFont) + ', "Heebo", "Frank Ruhl Libre", sans-serif';
end;

function JsStr(const s: String): String;
var
  i: Integer;
begin
  Result := '"';
  for i := 1 to Length(s) do
    case s[i] of
      '"': Result := Result + '\"';
      '\': Result := Result + '\\';
      '<': Result := Result + '<';
      #10: Result := Result + '\n';
      #13: ;
    else
      Result := Result + s[i];
    end;
  Result := Result + '"';
end;

function CardsScriptConfig(const D: TCardDesign; AMode: TCardRenderMode): String;
const
  MODES: array[TCardRenderMode] of String = ('print', 'preview', 'single', 'archive', 'calibration');
var
  MaxCols: Integer;
begin
  if D.NamesFlow then MaxCols := 1 else MaxCols := D.MaxCols;
  Result := 'window.MANOT_CFG = {mode: ' + JsStr(MODES[AMode]) +
    ', across: ' + IntToStr(CardsAcross(D)) + ', down: ' + IntToStr(CardsDown(D)) +
    ', cardW: ' + CssNum(CardWidthIn(D)) + ', cardH: ' + CssNum(CardHeightIn(D)) +
    ', namesMax: ' + CssNum(D.NamesMax) + ', namesMin: ' + CssNum(D.NamesMin) +
    ', step: 0.5, maxCols: ' + IntToStr(MaxCols) +
    ', overflow: ' + JsStr(D.Overflow) + ', moreText: ' + JsStr(D.MoreText) +
    ', contText: ' + JsStr(D.ContText) + ', contFrom: ' + JsStr(D.ContFrom) + '};';
end;

{ ---------------------------------------------------------------------------
  Fit report
  --------------------------------------------------------------------------- }

function ParseFitReport(const ADomFile: String): TFitResultArray;
var
  L: TStringList;
  s, js: String;
  p1, p2, k: Integer;
  J: TJSONData;
  A: TJSONArray;
  O: TJSONObject;
begin
  Result := nil;
  L := TStringList.Create;
  try
    L.LoadFromFile(ADomFile);
    s := L.Text;
  finally
    L.Free;
  end;
  p1 := Pos('<pre id="fitreport">', s);
  if p1 = 0 then Exit;
  Inc(p1, Length('<pre id="fitreport">'));
  p2 := Pos('</pre>', s, p1);
  if p2 = 0 then Exit;
  js := Copy(s, p1, p2 - p1);
  js := StringReplace(js, '&quot;', '"', [rfReplaceAll]);
  js := StringReplace(js, '&lt;', '<', [rfReplaceAll]);
  js := StringReplace(js, '&gt;', '>', [rfReplaceAll]);
  js := StringReplace(js, '&amp;', '&', [rfReplaceAll]);
  if Trim(js) = '' then Exit;
  J := GetJSON(js);
  try
    if not (J is TJSONArray) then Exit;
    A := TJSONArray(J);
    SetLength(Result, A.Count);
    for k := 0 to A.Count - 1 do
    begin
      O := A.Objects[k];
      Result[k].Key := O.Get('k', '');
      Result[k].Names := O.Get('n', 0);
      Result[k].Size := O.Get('size', 0.0);
      Result[k].Cols := O.Get('cols', 1);
      Result[k].Parts := O.Get('parts', 1);
      Result[k].Hidden := O.Get('hidden', 0);
    end;
  finally
    J.Free;
  end;
end;

function SafeColor(const s, ADefault: String): String;
var
  i: Integer;
begin
  // Only colour names, #hex and "transparent" get through to the CSS.
  Result := Trim(s);
  if Result = '' then Exit(ADefault);
  for i := 1 to Length(Result) do
    if not (Result[i] in ['#', '0'..'9', 'a'..'z', 'A'..'Z']) then Exit(ADefault);
end;

function CardsCSS(AData: TManotData; const D: TCardDesign; AMode: TCardRenderMode;
  DXmm, DYmm: Double): String;
var
  H: THtmlOut;
  Accent: String;
begin
  Accent := SafeColor(D.AccentColor, '#b08d3c');
  H := THtmlOut.Create;
  try
    H.Line(':root {');
    H.Line('  --cw: ' + CssNum(CardWidthIn(D)) + 'in; --ch: ' + CssNum(CardHeightIn(D)) + 'in;');
    H.Line('  --sw: ' + CssNum(SheetWidthIn(D)) + 'in; --sh: ' + CssNum(SheetHeightIn(D)) + 'in;');
    H.Line('  --dx: ' + CssNum(DXmm) + 'mm; --dy: ' + CssNum(DYmm) + 'mm;');
    H.Line('  --accent: ' + Accent + ';');
    H.Line('}');
    H.Line('* { box-sizing: border-box; }');
    H.Line('html, body { margin: 0; padding: 0; -webkit-print-color-adjust: exact; print-color-adjust: exact; }');
    case AMode of
      crmPrint, crmCalibration:
        H.Line('@page { size: ' + PaperCSSName(D.Paper) + '; margin: 0; }');
      crmSingle, crmPreview:
        H.Line('@page { size: ' + CssNum(CardWidthIn(D)) + 'in ' + CssNum(CardHeightIn(D)) +
          'in; margin: 0; }');
      crmArchive: ; // the archive's own @page rules apply
    end;
    // Sheets (print and calibration)
    H.Line('.sheet { width: var(--sw); height: var(--sh); position: relative; overflow: hidden;');
    H.Line('  break-after: page; page-break-after: always; background: white; }');
    H.Line('.sheet:last-child { break-after: auto; page-break-after: auto; }');
    H.Line('.sheet .grid { position: absolute; left: 0; top: 0; display: grid;');
    H.Line('  grid-template-columns: repeat(' + IntToStr(CardsAcross(D)) + ', var(--cw));');
    H.Line('  grid-template-rows: repeat(' + IntToStr(CardsDown(D)) + ', var(--ch));');
    H.Line('  transform: translate(var(--dx), var(--dy)); }');
    if D.CutLines then
      H.Line('.sheet .slot { outline: 0.3pt dashed #b8b8b8; outline-offset: -0.15pt; }');
    // The card
    H.Line('.card { position: relative; width: var(--cw); height: var(--ch); overflow: hidden;');
    H.Line('  contain: strict; background: ' + SafeColor(D.BgColor, 'white') + '; color: ' +
      SafeColor(D.InkColor, '#222') + '; }');
    H.Line('.card .bgimg { position: absolute; left: 0; top: 0; width: 100%; height: 100%; object-fit: ' +
      StringReplace(D.BgFit, 'stretch', 'fill', []) + '; }');
    if D.Border = 'line' then
      H.Line('.card .frame { position: absolute; inset: 0.3in; border: 1.5pt solid var(--accent); border-radius: 8pt; }')
    else if D.Border = 'double' then
      H.Line('.card .frame { position: absolute; inset: 0.28in; border: 4.5pt double var(--accent); }')
    else if D.Border = 'frame' then
    begin
      H.Line('.card .frame { position: absolute; inset: 0.26in; border: 2pt solid var(--accent); }');
      H.Line('.card .frame::after { content: ""; position: absolute; inset: 3.5pt; border: 0.6pt solid var(--accent); }');
    end
    else if D.Border = 'stripes' then
      H.Line('.card .frame { position: absolute; inset: 0.26in; border: 0.12in solid transparent;' +
        ' border-image: repeating-linear-gradient(45deg, var(--accent) 0 6pt, #f2b705 6pt 12pt,' +
        ' #2a9d8f 12pt 18pt, #e76f51 18pt 24pt) 12; }')
    else
      H.Line('.card .frame { display: none; }');
    H.Line('.card .win { position: absolute; top: ' + CssNum(D.WinTop) + 'in; right: ' +
      CssNum(D.WinRight) + 'in; bottom: ' + CssNum(D.WinBottom) + 'in; left: ' +
      CssNum(D.WinLeft) + 'in;');
    H.Line('  display: flex; flex-direction: column; text-align: ' + D.Align + '; }');
    H.Line('.card .headline { font-family: ' + FontStack(D.HeadFont) + '; font-size: ' +
      CssNum(D.HeadSize) + 'pt; color: ' + SafeColor(D.HeadColor, 'inherit') +
      '; line-height: 1.12; font-weight: 700; margin-bottom: 0.06in; }');
    H.Line('.card .to { font-family: ' + FontStack(D.BodyFont) + '; font-size: ' +
      CssNum(D.BodySize) + 'pt; margin-top: 0.04in; }');
    H.Line('.card .rcpt { font-family: ' + FontStack(D.RcptFont) + '; font-size: ' +
      CssNum(D.RcptSize) + 'pt; color: ' + SafeColor(D.RcptColor, 'inherit') + '; font-weight: 700; }');
    H.Line('.card .intro { font-family: ' + FontStack(D.BodyFont) + '; font-size: ' +
      CssNum(D.BodySize) + 'pt; margin: 0.08in 0 0.05in; opacity: 0.9; }');
    H.Line('.card .names { flex: 1 1 auto; min-height: 0; overflow: hidden; position: relative; }');
    H.Line('.card .names ul { list-style: none; margin: 0; padding: 0; column-gap: 0.16in;');
    H.Line('  font-family: ' + FontStack(D.NamesFont) + '; font-size: ' + CssNum(D.NamesMax) +
      'pt; color: ' + SafeColor(D.NamesColor, 'inherit') + '; line-height: 1.2; }');
    H.Line('.card .names li { break-inside: avoid; padding: 0.3pt 0; }');
    H.Line('.card .names ul.nowrap li { white-space: nowrap; overflow: hidden; }');
    H.Line('.card .names li.grp { font-weight: 700; }');
    H.Line('.card .names li.more { font-style: italic; opacity: 0.85; }');
    H.Line('.card .names.flow li { display: inline; }');
    H.Line('.card .names.flow li + li::before { content: " · "; }');
    // a household's "In memory of" line: under its name, or in brackets after it
    H.Line('.card .names li .mem { display: block; font-size: 0.85em; font-style: italic; }');
    H.Line('.card .names.flow li .mem { display: inline; }');
    H.Line('.card .names.flow li .mem::before { content: " ("; }');
    H.Line('.card .names.flow li .mem::after { content: ")"; }');
    H.Line('.card .footer { font-family: ' + FontStack(D.BodyFont) + '; font-size: ' +
      CssNum(Max(6, D.BodySize - 2)) + 'pt; margin-top: 0.06in; opacity: 0.8; }');
    H.Line('.card .dietnote { font-family: ' + FontStack(D.BodyFont) + '; font-size: ' +
      CssNum(Max(5.5, D.BodySize - 3)) + 'pt; font-style: italic; line-height: 1.2; ' +
      'margin-top: 0.05in; opacity: 0.85; }');
    H.Line('.card .route { position: absolute; right: 0.3in; bottom: 0.12in; font-family: "Heebo", sans-serif;');
    H.Line('  font-size: 7pt; color: #666; letter-spacing: 0.02em; }');
    H.Line('.card .qr { position: absolute; left: 0.3in; bottom: 0.1in; width: 0.55in; height: 0.55in; }');
    H.Line('.card .qr svg { width: 100%; height: 100%; display: block; }');
    H.Line('#fitreport { display: none; }');
    // On screen (the HTML opened in a browser without manot's help)
    H.Line('@media screen {');
    H.Line('  body.m-print, body.m-calibration { background: #8a8a8a; }');
    H.Line('  body.m-print .sheet, body.m-calibration .sheet { margin: 14px auto; box-shadow: 0 2px 10px rgba(0,0,0,.35); }');
    H.Line('  .toolbar { font: 14px "Heebo", sans-serif; background: #1f3a68; color: white; padding: 10px 16px; position: sticky; top: 0; z-index: 9; }');
    H.Line('  .toolbar button { font: inherit; margin-left: 12px; }');
    H.Line('}');
    H.Line('@media print { .toolbar { display: none; } }');
    // Calibration marks
    H.Line('.calib { position: absolute; inset: 0; transform: translate(var(--dx), var(--dy)); font: 9pt "Heebo", sans-serif; color: #222; }');
    H.Line('.calib .v { position: absolute; top: 0.6in; bottom: 0.6in; border-left: 0.5pt solid #000; }');
    H.Line('.calib .h { position: absolute; left: 0.6in; right: 0.6in; border-top: 0.5pt solid #000; }');
    H.Line('.calib .lbl { position: absolute; font-size: 8pt; background: white; padding: 1pt 3pt; }');
    H.Line('.calib .box { position: absolute; border: 0.5pt solid #555; }');
    H.Line('.calib .note { position: absolute; left: 1.4in; right: 1.4in; top: 3.4in; border: 1pt solid #1f3a68; padding: 0.18in 0.22in; background: #f7f9fc; line-height: 1.4; }');
    H.Line('.calib .note h2 { margin: 0 0 6pt; font-size: 13pt; color: #1f3a68; }');
    H.Line('.calib .cross { position: absolute; width: 0.5in; height: 0.5in; }');
    H.Line('.calib .cross::before { content: ""; position: absolute; left: 50%; top: 0; bottom: 0; border-left: 0.5pt solid #000; }');
    H.Line('.calib .cross::after { content: ""; position: absolute; top: 50%; left: 0; right: 0; border-top: 0.5pt solid #000; }');
    // Archive pages
    H.Line('.cards-page { break-after: page; page-break-after: always; display: grid;');
    H.Line('  grid-template-columns: 1fr 1fr; grid-template-rows: 1fr 1fr; gap: 0.12in 0.2in; height: 9.55in; }');
    H.Line('.aslot { display: flex; flex-direction: column; align-items: center; justify-content: flex-start; overflow: hidden; }');
    H.Line('.ascale { transform-origin: top left; }');
    H.Line('.ascale .card { outline: 0.4pt solid #999; }');
    H.Line('.acap { font: 7.5pt "Heebo", sans-serif; color: #444; margin-top: 3pt; text-align: center; }');
    Result := H.Text;
  finally
    H.Free;
  end;
  Result := Result + LoadCustomCSS(AData, D.Name);
end;

{ ---------------------------------------------------------------------------
  CARDLOG
  --------------------------------------------------------------------------- }

function ChangedCards(AData: TManotData; const ACards: TSeasonCardArray): TSeasonCardArray;
var
  Keys: TStringList;           // sorted card keys; Objects = index into the arrays
  LastBatch: array of Integer; // the latest final print of each card...
  LastPrint: array of String;  // ...and its fingerprint
  D: TDbf;
  k, n, i, b: Integer;
  Key: String;
begin
  Result := nil;
  LastBatch := nil;
  LastPrint := nil;
  Keys := TStringList.Create;
  try
    Keys.Sorted := True;
    D := AData.OpenReader(tbCardLog);
    try
      while not D.EOF do
      begin
        if D.FieldByName('YEAR').AsInteger = AData.Year then
        begin
          Key := D.FieldByName('CARDKEY').AsString;
          b := D.FieldByName('BATCH').AsInteger;
          if Keys.Find(Key, i) then
            i := PtrInt(Keys.Objects[i])
          else
          begin
            i := Length(LastBatch);
            SetLength(LastBatch, i + 1);
            SetLength(LastPrint, i + 1);
            LastBatch[i] := -1;
            Keys.AddObject(Key, TObject(PtrInt(i)));
          end;
          if b >= LastBatch[i] then
          begin
            LastBatch[i] := b;
            LastPrint[i] := D.FieldByName('FPRINT').AsString;
          end;
        end;
        D.Next;
      end;
    finally
      D.Free;
    end;
    SetLength(Result, Length(ACards));
    n := 0;
    for k := 0 to High(ACards) do
    begin
      if Keys.Find(ACards[k].Key, i) and
        (LastPrint[PtrInt(Keys.Objects[i])] = ACards[k].Fingerprint) then Continue;
      Result[n] := ACards[k];
      Inc(n);
    end;
    SetLength(Result, n);
  finally
    Keys.Free;
  end;
end;

function NextPrintBatch(AData: TManotData): Integer;
var
  D: TDbf;
begin
  Result := 1;
  D := AData.OpenReader(tbCardLog);
  try
    while not D.EOF do
    begin
      if (D.FieldByName('YEAR').AsInteger = AData.Year) and
        (D.FieldByName('BATCH').AsInteger >= Result) then
        Result := D.FieldByName('BATCH').AsInteger + 1;
      D.Next;
    end;
  finally
    D.Free;
  end;
end;

procedure RecordCardsPrinted(AData: TManotData; const ACards: TSeasonCardArray;
  ABatch: Integer);
var
  T: TDbf;
  k: Integer;
  When: TDateTime;
begin
  T := AData.Table(tbCardLog);
  When := Now;
  AData.BeginBulk;
  try
    for k := 0 to High(ACards) do
    begin
      T.Append;
      T.FieldByName('YEAR').AsInteger := AData.Year;
      T.FieldByName('CARDKEY').AsString := ACards[k].Key;
      T.FieldByName('PRINTED').AsDateTime := When;
      AData.SetStr(T.FieldByName('PRINTEDBY'), AData.User);
      T.FieldByName('BATCH').AsInteger := ABatch;
      T.FieldByName('FPRINT').AsString := ACards[k].Fingerprint;
      T.FieldByName('SENDERS').AsInteger := Length(ACards[k].Senders);
      AData.SetStr(T.FieldByName('ROUTECODE'), ACards[k].RouteCode);
      AData.SetStr(T.FieldByName('RECIPIENT'), ACards[k].Recipient);
      T.Post;
    end;
  finally
    AData.EndBulk;
  end;
  AData.LogChange(tbCardLog, ABatch, sb(['Printed ', Length(ACards), ' cards as final (batch ',
    ABatch, ')']));
end;

end.
