{ manot - uPrint.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

{ ==============================================================================
   uPrint

   The printing pipeline every print-out shares (design plan, "Printing"):

     manot writes HTML + CSS  ->  a headless browser prints it to PDF
                               ->  the volunteer prints the PDF

   Why a browser: it already does everything hard about Hebrew and English
   together (the Unicode bidi algorithm, Hebrew shaping and line breaking),
   loads the bundled fonts from @font-face, runs the small auto-fit script
   on the cards, and writes a searchable PDF with the fonts embedded.

   * FindBrowser looks for Microsoft Edge (present on every Windows 10/11
     PC), then Google Chrome, then Chromium; on Linux Chrome/Chromium/Edge
     on the PATH. The BROWSER setting or MANOT_BROWSER environment variable
     overrides the search.
   * RenderHTML runs it headless with a private profile (so it never
     touches, or is handed off to, a browser window the volunteer has open)
     and waits, calling back so the window stays responsive.
   * When no browser is found the HTML is still written next to its fonts,
     so it can be opened and printed from any browser (Ctrl+P), on this PC
     or another one.
   * Every output folder gets its own copy of fonts/ and assets/, so a
     folder of print-outs can be copied elsewhere and still looks the same.

   THtmlOut is a TStringBuilder with HTML escaping, used for every page.
============================================================================== }

unit uPrint;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, uMUtils;

type
  TRenderKind = (rkPDF, rkPNG, rkDOM);
  TWaitCallback = procedure of object;

  { THtmlOut }

  THtmlOut = class
  private
    FSB: TStringBuilder;

  public
    constructor Create;
    procedure Add(const s: String);
    procedure Esc(const s: String);       // escaped text
    procedure Line(const s: String);
    procedure SaveToFile(const AFileName: String);
    procedure Tag(const ATag, AText: String; const AAttrs: String = '');
    function Text: String;
    destructor Destroy; override;
  end;

  TPaper = (ppLetter, ppA4);

  TPrinterOffset = record
    Name: String;
    DXmm, DYmm: Double;
  end;
  TPrinterOffsetArray = array of TPrinterOffset;

function HtmlEsc(const s: String): String;
// A file:// URL for a local path (UTF-8, percent-encoded).
function FileURL(const APath: String): String;
function CssStr(const s: String): String; // a quoted CSS string

// The folder holding fonts/ and assets/ (next to the program, one or two
// levels above it, share/manot beside its bin folder, or /usr/share/manot).
// '' when it cannot be found.
function ResourceDir: String;
// Creates ADir and copies fonts/ and assets/ into it (only files that are
// missing or a different size).
procedure PrepareOutputDir(const ADir: String);

// The browser to print with, or '' (see the unit header). AOverride is the
// BROWSER setting.
function FindBrowser(const AOverride: String = ''): String;
function BrowserDisplayName(const AExe: String): String;

// Renders AHtmlFile. rkPDF: a PDF at AOutFile. rkPNG: a screenshot of
// AWidthPx x AHeightPx CSS pixels at AScale. rkDOM: the page's HTML after its
// scripts have run, written to AOutFile. False with AError on failure.
function RenderHTML(const ABrowser, AHtmlFile, AOutFile: String; AKind: TRenderKind;
  out AError: String; AWidthPx: Integer = 816; AHeightPx: Integer = 1056;
  AScale: Double = 1; ATimeoutSec: Integer = 180; AOnWait: TWaitCallback = nil): Boolean;

// Runs AExe with AArgs, keeping its output; waits up to ATimeoutSec,
// calling AOnWait meanwhile. Result: the exit code, or -1 when it could not
// start or timed out (AErr says which).
function RunCapture(const AExe: String; const AArgs: array of String; out AStdOut,
  AStdErr: String; out AErr: String; ATimeoutSec: Integer = 120;
  AOnWait: TWaitCallback = nil): Integer;

function PaperCSSName(APaper: TPaper): String;
function PaperWidthMM(APaper: TPaper): Double;
function PaperHeightMM(APaper: TPaper): Double;

// The PRINTERS setting: "Office HP|0.8|-0.5;Library|0|1.2" (millimetres).
function ParsePrinterOffsets(const ASetting: String): TPrinterOffsetArray;
function FormatPrinterOffsets(const A: TPrinterOffsetArray): String;
function FindPrinterOffset(const A: TPrinterOffsetArray; const AName: String;
  out DX, DY: Double): Boolean;

// The stamp printed at the foot of every report page:
// "manot · Purim 5787 · Draft · generated 2027-03-01 14:02".
function ReportStamp(AHebYear: Integer; const AStatus: String): String;
// Writes <!DOCTYPE> ... <body> for a report page: bundled fonts, the
// shared report stylesheet, @page with the stamp and "page N of M" in the
// margin, AExtraCSS, and the card script when AWithScript.
procedure ReportHead(H: THtmlOut; const ATitle, AStamp: String; APaper: TPaper;
  const AExtraCSS: String = ''; AWithScript: Boolean = False; const AScriptCfg: String = '');
procedure ReportFoot(H: THtmlOut);
// Percent-encodes s for a URL query (UTF-8).
function URLEncode(const s: String): String;

// Locale-independent decimal for CSS ('1.25').
function CssNum(const AValue: Double): String;
// The same with six decimals (map coordinates: about 10 cm).
function CssNum6(const AValue: Double): String;
// A name safe for a file: letters (any script), digits, space, - and _.
function SafeFileName(const s: String): String;

implementation

uses
  process, pipes, Math, LazUTF8{$IFDEF UNIX}, BaseUnix{$ENDIF};

{ THtmlOut }

constructor THtmlOut.Create;
begin
  inherited Create;
  FSB := TStringBuilder.Create(64 * 1024);
end;

procedure THtmlOut.Add(const s: String);
begin
  FSB.Append(s);
end;

procedure THtmlOut.Esc(const s: String);
begin
  FSB.Append(HtmlEsc(s));
end;

procedure THtmlOut.Line(const s: String);
begin
  FSB.Append(s);
  FSB.Append(#10);
end;

procedure THtmlOut.SaveToFile(const AFileName: String);
var
  FS: TFileStream;
  s: String;
begin
  s := FSB.ToString;
  FS := TFileStream.Create(AFileName, fmCreate);
  try
    if s <> '' then FS.WriteBuffer(s[1], Length(s));
  finally
    FS.Free;
  end;
end;

procedure THtmlOut.Tag(const ATag, AText: String; const AAttrs: String);
begin
  FSB.Append('<').Append(ATag);
  if AAttrs <> '' then FSB.Append(' ').Append(AAttrs);
  FSB.Append('>').Append(HtmlEsc(AText)).Append('</').Append(ATag).Append('>');
end;

function THtmlOut.Text: String;
begin
  Result := FSB.ToString;
end;

destructor THtmlOut.Destroy;
begin
  FSB.Free;
  inherited Destroy;
end;

function BrowserDisplayName(const AExe: String): String;
var
  s: String;
begin
  s := LowerCase(ExtractFileName(AExe));
  if Pos('edge', s) > 0 then Result := 'Microsoft Edge'
  else if Pos('chromium', LowerCase(AExe)) > 0 then Result := 'Chromium'
  else if Pos('chrome', s) > 0 then Result := 'Google Chrome'
  else if AExe = '' then Result := '(none found)'
  else Result := ExtractFileName(AExe);
end;

procedure CopyFileIfNeeded(const ASrc, ADest: String);
var
  Src, Dest: TFileStream;
  SrcSize: Int64;
begin
  SrcSize := FileBytes(ASrc);
  if FileExists(ADest) and (FileBytes(ADest) = SrcSize) then Exit;
  Src := TFileStream.Create(ASrc, fmOpenRead or fmShareDenyNone);
  try
    Dest := TFileStream.Create(ADest, fmCreate);
    try
      if SrcSize > 0 then Dest.CopyFrom(Src, SrcSize);
    finally
      Dest.Free;
    end;
  finally
    Src.Free;
  end;
end;

procedure CopyFolder(const ASrc, ADest: String);
var
  SR: TSearchRec;
begin
  ForceDirectories(ADest);
  if FindFirst(CombinePath(ASrc, '*'), faAnyFile, SR) = 0 then
    try
      repeat
        if (SR.Name = '.') or (SR.Name = '..') then Continue;
        if (SR.Attr and faDirectory) <> 0 then
          CopyFolder(CombinePath(ASrc, SR.Name), CombinePath(ADest, SR.Name))
        else
          CopyFileIfNeeded(CombinePath(ASrc, SR.Name), CombinePath(ADest, SR.Name));
      until FindNext(SR) <> 0;
    finally
      FindClose(SR);
    end;
end;

function CssNum(const AValue: Double): String;
var
  FS: TFormatSettings;
begin
  FS := DefaultFormatSettings;
  FS.DecimalSeparator := '.';
  FS.ThousandSeparator := #0;
  Result := FloatToStrF(AValue, ffFixed, 15, 3, FS);
  // trim trailing zeros: 1.250 -> 1.25, 2.000 -> 2
  if Pos('.', Result) > 0 then
  begin
    while (Result <> '') and (Result[Length(Result)] = '0') do
      SetLength(Result, Length(Result) - 1);
    if (Result <> '') and (Result[Length(Result)] = '.') then
      SetLength(Result, Length(Result) - 1);
  end;
  if (Result = '') or (Result = '-0') then Result := '0';
end;

function CssNum6(const AValue: Double): String;
var
  FS: TFormatSettings;
begin
  FS := DefaultFormatSettings;
  FS.DecimalSeparator := '.';
  FS.ThousandSeparator := #0;
  Result := FloatToStrF(AValue, ffFixed, 15, 6, FS);
end;

function CssStr(const s: String): String;
var
  i: Integer;
begin
  Result := '"';
  for i := 1 to Length(s) do
    case s[i] of
      '"': Result := Result + '\"';
      '\': Result := Result + '\\';
      #10: Result := Result + '\A ';
      #13: ;
    else
      Result := Result + s[i];
    end;
  Result := Result + '"';
end;

procedure Drain(AStream: TStream; AKeep: TStream);
var
  Buf: array[0..8191] of Byte;
  n: Integer;
begin
  if AStream = nil then Exit;
  while (AStream as TInputPipeStream).NumBytesAvailable > 0 do
  begin
    n := AStream.Read(Buf, SizeOf(Buf));
    if n <= 0 then Break;
    if AKeep <> nil then AKeep.WriteBuffer(Buf, n);
  end;
end;

function FileURL(const APath: String): String;
var
  Full: String;
  i: Integer;
  SB: TStringBuilder;
begin
  Full := ExpandFileName(APath);
  {$IFDEF WINDOWS}
  Full := StringReplace(Full, '\', '/', [rfReplaceAll]);
  {$ENDIF}
  SB := TStringBuilder.Create;
  try
    SB.Append('file://');
    if (Full <> '') and (Full[1] <> '/') then SB.Append('/');
    for i := 1 to Length(Full) do
      if Full[i] in ['A'..'Z', 'a'..'z', '0'..'9', '/', '-', '_', '.', '~', ':'] then
        SB.Append(Full[i])
      else
        SB.Append('%').Append(IntToHex(Ord(Full[i]), 2));
    Result := SB.ToString;
  finally
    SB.Free;
  end;
end;

{ ---------------------------------------------------------------------------
  Browser discovery
  --------------------------------------------------------------------------- }

function FindBrowser(const AOverride: String): String;
var
  Candidates: TStringList;
  s: String;
  {$IFDEF WINDOWS}
  Roots: array[0..2] of String;
  k: Integer;
  {$ENDIF}
begin
  Result := '';
  if (AOverride <> '') and FileExists(AOverride) then Exit(AOverride);
  s := GetEnvironmentVariable('MANOT_BROWSER');
  if (s <> '') and FileExists(s) then Exit(s);
  Candidates := TStringList.Create;
  try
    {$IFDEF WINDOWS}
    Roots[0] := GetEnvironmentVariable('ProgramFiles(x86)');
    Roots[1] := GetEnvironmentVariable('ProgramFiles');
    Roots[2] := GetEnvironmentVariable('LocalAppData');
    for k := 0 to 2 do
      if Roots[k] <> '' then
        Candidates.Add(CombinePath(CombinePath(CombinePath(CombinePath(Roots[k],
          'Microsoft'), 'Edge'), 'Application'), 'msedge.exe'));
    for k := 0 to 2 do
      if Roots[k] <> '' then
        Candidates.Add(CombinePath(CombinePath(CombinePath(CombinePath(Roots[k],
          'Google'), 'Chrome'), 'Application'), 'chrome.exe'));
    for k := 0 to 2 do
      if Roots[k] <> '' then
        Candidates.Add(CombinePath(CombinePath(CombinePath(Roots[k],
          'Chromium'), 'Application'), 'chrome.exe'));
    for s in Candidates do
      if FileExists(s) then Exit(s);
    {$ELSE}
    Candidates.CommaText := 'microsoft-edge,microsoft-edge-stable,google-chrome,' +
      'google-chrome-stable,chromium,chromium-browser';
    for s in Candidates do
    begin
      Result := ExeSearch(s, GetEnvironmentVariable('PATH'));
      if Result <> '' then Exit;
    end;
    if FileExists('/snap/bin/chromium') then Exit('/snap/bin/chromium');
    {$ENDIF}
  finally
    Candidates.Free;
  end;
end;

function FindPrinterOffset(const A: TPrinterOffsetArray; const AName: String;
  out DX, DY: Double): Boolean;
var
  k: Integer;
begin
  DX := 0;
  DY := 0;
  for k := 0 to High(A) do
    if UTF8CompareText(A[k].Name, AName) = 0 then
    begin
      DX := A[k].DXmm;
      DY := A[k].DYmm;
      Exit(True);
    end;
  Result := False;
end;

function FormatPrinterOffsets(const A: TPrinterOffsetArray): String;
var
  k: Integer;
begin
  Result := '';
  for k := 0 to High(A) do
  begin
    if Result <> '' then Result := Result + ';';
    Result := Result + StringReplace(StringReplace(A[k].Name, ';', ',', [rfReplaceAll]),
      '|', '/', [rfReplaceAll]) + '|' + CssNum(A[k].DXmm) + '|' + CssNum(A[k].DYmm);
  end;
end;

{ ---------------------------------------------------------------------------
  Resources and output folders
  --------------------------------------------------------------------------- }

function HasResources(const ADir: String): Boolean;
begin
  Result := FileExists(CombinePath(CombinePath(ADir, 'fonts'), 'manot-fonts.css')) and
    DirectoryExists(CombinePath(ADir, 'assets'));
end;

function HtmlEsc(const s: String): String;
var
  i: Integer;
  SB: TStringBuilder;
begin
  // Quick path: nothing to escape (the usual case for names).
  i := 1;
  while (i <= Length(s)) and not (s[i] in ['&', '<', '>', '"', '''']) do Inc(i);
  if i > Length(s) then Exit(s);
  SB := TStringBuilder.Create(Length(s) + 16);
  try
    for i := 1 to Length(s) do
      case s[i] of
        '&': SB.Append('&amp;');
        '<': SB.Append('&lt;');
        '>': SB.Append('&gt;');
        '"': SB.Append('&quot;');
        '''': SB.Append('&#39;');
      else
        SB.Append(s[i]);
      end;
    Result := SB.ToString;
  finally
    SB.Free;
  end;
end;

{ ---------------------------------------------------------------------------
  Paper and printer offsets
  --------------------------------------------------------------------------- }

function PaperCSSName(APaper: TPaper): String;
begin
  if APaper = ppA4 then Result := 'A4' else Result := 'letter';
end;

function PaperHeightMM(APaper: TPaper): Double;
begin
  if APaper = ppA4 then Result := 297 else Result := 279.4;
end;

function PaperWidthMM(APaper: TPaper): Double;
begin
  if APaper = ppA4 then Result := 210 else Result := 215.9;
end;

function ParseNum(const s: String): Double;
var
  FS: TFormatSettings;
begin
  FS := DefaultFormatSettings;
  FS.DecimalSeparator := '.';
  Result := StrToFloatDef(StringReplace(Trim(s), ',', '.', []), 0, FS);
end;

function ParsePrinterOffsets(const ASetting: String): TPrinterOffsetArray;
var
  Items, Parts: TStringList;
  k, n: Integer;
begin
  Result := nil;
  Items := TStringList.Create;
  Parts := TStringList.Create;
  try
    Items.StrictDelimiter := True;
    Items.Delimiter := ';';
    Items.DelimitedText := ASetting;
    Parts.StrictDelimiter := True;
    Parts.Delimiter := '|';
    for k := 0 to Items.Count - 1 do
    begin
      Parts.DelimitedText := Items[k];
      if (Parts.Count < 1) or (Trim(Parts[0]) = '') then Continue;
      n := Length(Result);
      SetLength(Result, n + 1);
      Result[n].Name := Trim(Parts[0]);
      Result[n].DXmm := 0;
      Result[n].DYmm := 0;
      if Parts.Count > 1 then Result[n].DXmm := ParseNum(Parts[1]);
      if Parts.Count > 2 then Result[n].DYmm := ParseNum(Parts[2]);
    end;
  finally
    Items.Free;
    Parts.Free;
  end;
end;

procedure PrepareOutputDir(const ADir: String);
var
  R: String;
begin
  ForceDirectories(ADir);
  R := ResourceDir;
  if R = '' then
    raise Exception.Create('The fonts and assets folders were not found next to the program.' +
      ' Reinstall manot, or set MANOT_RESOURCES to the folder that holds them.');
  CopyFolder(CombinePath(R, 'fonts'), CombinePath(ADir, 'fonts'));
  CopyFolder(CombinePath(R, 'assets'), CombinePath(ADir, 'assets'));
end;

{ ---------------------------------------------------------------------------
  Running it
  --------------------------------------------------------------------------- }

function ProfileDir: String;
begin
  Result := CombinePath(GetTempDir(False), 'manot-browser-' + IntToStr(GetProcessID));
end;

function RenderHTML(const ABrowser, AHtmlFile, AOutFile: String; AKind: TRenderKind;
  out AError: String; AWidthPx, AHeightPx: Integer; AScale: Double;
  ATimeoutSec: Integer; AOnWait: TWaitCallback): Boolean;
var
  P: TProcess;
  OutKeep, ErrKeep: TMemoryStream;
  Started: QWord;
  s: String;
begin
  Result := False;
  AError := '';
  if ABrowser = '' then
  begin
    AError := 'No browser for printing was found (Microsoft Edge, Google Chrome or Chromium).';
    Exit;
  end;
  if FileExists(AOutFile) then DeleteFile(AOutFile);
  OutKeep := TMemoryStream.Create;
  ErrKeep := TMemoryStream.Create;
  P := TProcess.Create(nil);
  try
    P.Executable := ABrowser;
    P.Parameters.Add('--headless');
    P.Parameters.Add('--disable-gpu');
    P.Parameters.Add('--no-first-run');
    P.Parameters.Add('--no-default-browser-check');
    P.Parameters.Add('--disable-extensions');
    P.Parameters.Add('--disable-sync');
    P.Parameters.Add('--mute-audio');
    P.Parameters.Add('--hide-scrollbars');
    P.Parameters.Add('--allow-file-access-from-files');
    P.Parameters.Add('--run-all-compositor-stages-before-draw');
    P.Parameters.Add('--virtual-time-budget=20000');
    P.Parameters.Add('--user-data-dir=' + ProfileDir);
    {$IFDEF UNIX}
    // The sandbox refuses to start as root (containers, some kiosks).
    if fpgeteuid = 0 then P.Parameters.Add('--no-sandbox');
    {$ENDIF}
    case AKind of
      rkPDF:
        begin
          // Tagged-PDF structure (one object per table cell) made the
          // master record 32 MB instead of 3; links still work without it.
          P.Parameters.Add('--disable-pdf-tagging');
          P.Parameters.Add('--no-pdf-header-footer');
          P.Parameters.Add('--print-to-pdf-no-header'); // older versions' name
          P.Parameters.Add('--print-to-pdf=' + AOutFile);
        end;
      rkPNG:
        begin
          P.Parameters.Add('--screenshot=' + AOutFile);
          P.Parameters.Add(sb(['--window-size=', AWidthPx, ',', AHeightPx]));
          P.Parameters.Add('--force-device-scale-factor=' + CssNum(AScale));
        end;
      rkDOM:
        P.Parameters.Add('--dump-dom');
    end;
    P.Parameters.Add(FileURL(AHtmlFile));
    P.Options := [poUsePipes, poNoConsole];
    try
      P.Execute;
    except
      on E: Exception do
      begin
        AError := 'The browser could not be started (' + ABrowser + '): ' + E.Message;
        Exit;
      end;
    end;
    Started := GetTickCount64;
    while P.Running do
    begin
      Drain(P.Output, OutKeep);
      Drain(P.Stderr, ErrKeep);
      if GetTickCount64 - Started > QWord(ATimeoutSec) * 1000 then
      begin
        P.Terminate(1);
        AError := sb(['The browser did not finish within ', ATimeoutSec, ' seconds.']);
        Exit;
      end;
      if Assigned(AOnWait) then AOnWait;
      Sleep(20);
    end;
    Drain(P.Output, OutKeep);
    Drain(P.Stderr, ErrKeep);
    if AKind = rkDOM then
    begin
      OutKeep.SaveToFile(AOutFile);
      Result := OutKeep.Size > 0;
    end
    else
      Result := FileExists(AOutFile) and (FileBytes(AOutFile) > 0);
    if not Result then
    begin
      SetLength(s, Min(ErrKeep.Size, 600));
      if s <> '' then
      begin
        ErrKeep.Position := Max(0, ErrKeep.Size - Length(s));
        ErrKeep.ReadBuffer(s[1], Length(s));
      end;
      AError := sb(['The browser finished (exit code ', P.ExitStatus,
        ') without writing ', ExtractFileName(AOutFile), '. ', Trim(s)]);
    end;
  finally
    P.Free;
    OutKeep.Free;
    ErrKeep.Free;
  end;
end;

procedure ReportFoot(H: THtmlOut);
begin
  H.Line('</body></html>');
end;

procedure ReportHead(H: THtmlOut; const ATitle, AStamp: String; APaper: TPaper;
  const AExtraCSS: String; AWithScript: Boolean; const AScriptCfg: String);
begin
  H.Line('<!DOCTYPE html>');
  H.Line('<html lang="en"><head><meta charset="utf-8">');
  H.Add('<title>');
  H.Esc(ATitle);
  H.Line('</title>');
  H.Line('<link rel="stylesheet" href="fonts/manot-fonts.css">');
  H.Line('<style>');
  H.Line('@page { size: ' + PaperCSSName(APaper) + '; margin: 0.55in 0.5in 0.65in;');
  H.Line('  @bottom-left { content: ' + CssStr(AStamp) +
    '; font: 7pt "Heebo", sans-serif; color: #666; }');
  H.Line('  @bottom-right { content: "page " counter(page) " of " counter(pages);' +
    ' font: 7pt "Heebo", sans-serif; color: #666; } }');
  H.Line('@page wide { size: ' + PaperCSSName(APaper) + ' landscape; }');
  H.Line('* { box-sizing: border-box; }');
  H.Line('html, body { margin: 0; padding: 0; -webkit-print-color-adjust: exact; print-color-adjust: exact; }');
  H.Line('body { font: 9.5pt/1.35 "Heebo", "Frank Ruhl Libre", sans-serif; color: #111; }');
  H.Line('h1 { font: 700 17pt/1.2 "Rubik", "Heebo", sans-serif; color: #1f3a68; margin: 0 0 3pt; }');
  H.Line('h2 { font: 600 12.5pt/1.25 "Rubik", "Heebo", sans-serif; color: #1f3a68; margin: 12pt 0 4pt; }');
  H.Line('h3 { font: 600 10.5pt/1.25 "Rubik", "Heebo", sans-serif; margin: 8pt 0 3pt; }');
  H.Line('.sub { color: #555; margin: 0 0 8pt; }');
  H.Line('table.list { width: 100%; border-collapse: collapse; margin: 4pt 0 8pt; }');
  H.Line('table.list th, table.list td { border-bottom: 0.4pt solid #c4c9d0; padding: 2.5pt 4pt; text-align: start; vertical-align: top; }');
  H.Line('table.list th { background: #eef2f7; font-weight: 600; font-size: 8.5pt; }');
  H.Line('table.list td.num, table.list th.num { text-align: end; white-space: nowrap; font-variant-numeric: tabular-nums; }');
  H.Line('table.list thead { display: table-header-group; }');
  H.Line('table.list tr { break-inside: avoid; }');
  H.Line('table.small { font-size: 7.5pt; } table.tiny { font-size: 6.5pt; } table.tiny td, table.tiny th { padding: 1pt 2.5pt; }');
  H.Line('tr.deleted td { color: #999; text-decoration: line-through; }');
  H.Line('.tick { display: inline-block; width: 10pt; height: 10pt; border: 0.8pt solid #333; vertical-align: middle; }');
  H.Line('.badge { display: inline-block; font-size: 7pt; font-weight: 700; border: 0.6pt solid #a33; color: #a33; border-radius: 3pt; padding: 0 3pt; margin-inline-start: 3pt; }');
  H.Line('.pagebreak { break-before: page; page-break-before: always; }');
  H.Line('.keep { break-inside: avoid; }');
  H.Line('.totals td { font-weight: 700; border-top: 0.8pt solid #333; }');
  H.Line('.muted { color: #666; }');
  H.Line('.qrcode { width: 1.35in; height: 1.35in; }');
  H.Line('.qrcode svg { width: 100%; height: 100%; display: block; }');
  H.Line('.qrrow { display: flex; flex-wrap: wrap; gap: 10pt; margin: 6pt 0; }');
  H.Line('.qrrow figure { margin: 0; text-align: center; font-size: 7pt; color: #444; }');
  H.Line('.toolbar { display: none; }');
  H.Line('@media screen { body { max-width: 8in; margin: 16px auto; } }');
  if AExtraCSS <> '' then H.Line(AExtraCSS);
  H.Line('</style>');
  if AWithScript then
  begin
    if AScriptCfg <> '' then H.Line('<script>' + AScriptCfg + '</script>');
    H.Line('<script src="assets/qrcode.js"></script>');
    H.Line('<script src="assets/qrcode_UTF8.js"></script>');
    H.Line('<script src="assets/manot-cards.js"></script>');
  end;
  H.Line('</head>');
  H.Line('<body>');
end;

{ ---------------------------------------------------------------------------
  Reports
  --------------------------------------------------------------------------- }

function ReportStamp(AHebYear: Integer; const AStatus: String): String;
begin
  Result := sb(['manot · Purim ', AHebYear, ' · ', AStatus, ' · generated ',
    FormatDateTime('yyyy-mm-dd hh:nn', Now)]);
end;

function ResourceDir: String;
var
  Exe, D: String;
  k: Integer;
begin
  Exe := ExtractFileDir(ExpandFileName(ParamStr(0)));
  D := Exe;
  for k := 0 to 3 do
  begin
    if HasResources(D) then Exit(D);
    D := ExtractFileDir(D);
    if D = '' then Break;
  end;
  // <prefix>/bin/manot with <prefix>/share/manot: the AppImage's layout.
  D := CombinePath(CombinePath(ExtractFileDir(Exe), 'share'), 'manot');
  if HasResources(D) then Exit(D);
  if HasResources(CombinePath(CombinePath('/usr', 'share'), 'manot')) then
    Exit(CombinePath(CombinePath('/usr', 'share'), 'manot'));
  D := GetEnvironmentVariable('MANOT_RESOURCES');
  if (D <> '') and HasResources(D) then Exit(D);
  Result := '';
end;

function RunCapture(const AExe: String; const AArgs: array of String; out AStdOut,
  AStdErr: String; out AErr: String; ATimeoutSec: Integer; AOnWait: TWaitCallback): Integer;
var
  P: TProcess;
  OutKeep, ErrKeep: TMemoryStream;
  Started: QWord;
  a: String;
begin
  Result := -1;
  AStdOut := '';
  AStdErr := '';
  AErr := '';
  OutKeep := TMemoryStream.Create;
  ErrKeep := TMemoryStream.Create;
  P := TProcess.Create(nil);
  try
    P.Executable := AExe;
    for a in AArgs do P.Parameters.Add(a);
    P.Options := [poUsePipes, poNoConsole];
    try
      P.Execute;
    except
      on E: Exception do
      begin
        AErr := AExe + ' could not be started: ' + E.Message;
        Exit;
      end;
    end;
    Started := GetTickCount64;
    while P.Running do
    begin
      Drain(P.Output, OutKeep);
      Drain(P.Stderr, ErrKeep);
      if GetTickCount64 - Started > QWord(ATimeoutSec) * 1000 then
      begin
        P.Terminate(1);
        AErr := sb([ExtractFileName(AExe), ' did not finish within ', ATimeoutSec, ' seconds.']);
        Exit;
      end;
      if Assigned(AOnWait) then AOnWait;
      Sleep(20);
    end;
    Drain(P.Output, OutKeep);
    Drain(P.Stderr, ErrKeep);
    SetLength(AStdOut, OutKeep.Size);
    if OutKeep.Size > 0 then Move(OutKeep.Memory^, AStdOut[1], OutKeep.Size);
    SetLength(AStdErr, ErrKeep.Size);
    if ErrKeep.Size > 0 then Move(ErrKeep.Memory^, AStdErr[1], ErrKeep.Size);
    Result := P.ExitStatus;
  finally
    P.Free;
    OutKeep.Free;
    ErrKeep.Free;
  end;
end;

function SafeFileName(const s: String): String;
var
  i: Integer;
begin
  Result := '';
  for i := 1 to Length(s) do
    if (Ord(s[i]) >= $80) or (s[i] in ['A'..'Z', 'a'..'z', '0'..'9', ' ', '-', '_']) then
      Result := Result + s[i]
    else if s[i] in ['&', ',', '.', '(', ')'] then
      Result := Result + ' ';
  Result := Trim(StringReplace(Result, '  ', ' ', [rfReplaceAll]));
  Result := TruncateUTF8Bytes(Result, 60);
  if Result = '' then Result := 'untitled';
end;

function URLEncode(const s: String): String;
var
  i: Integer;
begin
  Result := '';
  for i := 1 to Length(s) do
    if s[i] in ['A'..'Z', 'a'..'z', '0'..'9', '-', '_', '.', '~'] then
      Result := Result + s[i]
    else if s[i] = ' ' then
      Result := Result + '+'
    else
      Result := Result + '%' + IntToHex(Ord(s[i]), 2);
end;

end.
