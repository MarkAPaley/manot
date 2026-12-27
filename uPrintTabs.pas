{ manot - uPrintTabs.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

{ ==============================================================================
   uPrintTabs

   The Print and Archive tabs of the main window, built in code (like the
   picker) so uMain only has to create them, and what they share with the
   Cards tab (uCardsTab): TPrintEnv, the small control helpers and the
   sample card.

   Print    route numbers, labels, packing lists, driver sheets,
            statements, the shipping CSV, and printer calibration.
   Archive  the season's master PDF, snapshot and public summary
            (uArchive), with a password for the office copy, and a checker
            that tells whether a file is the one that was archived.

   All print-outs go to the data folder's print/<year>/ folder as PDFs and
   open in the PDF viewer, where the volunteer prints them at actual size.
   If no browser for printing is found, the HTML opens in the default
   browser instead, to be printed from there.
============================================================================== }

unit uPrintTabs;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls, ExtCtrls,
  ComCtrls, Spin, Buttons,
  uData, uSearch, uSeason, uCards, uPrint, uMUtils;

type

  { TPrintEnv: what the tabs share }

  TPrintEnv = class
  private
    FData: TManotData;
    FIndex: TSearchIndex;
    FWarnedNoBrowser: Boolean;

  public
    constructor Create(AData: TManotData; AIndex: TSearchIndex);
    function Browser: String;
    // Saves AHtml as <OutDir>/<ABase>.html and prints it to <ABase>.pdf,
    // then opens the PDF (or, with no browser, the HTML). APdf receives
    // the file that was opened. False on failure (message already shown).
    function MakePDF(const AHtml, ABase: String; out APdf: String;
      AOpen: Boolean = True; ATimeoutSec: Integer = 300): Boolean;
    procedure Offsets(out DX, DY: double);
    procedure OpenFile(const AFileName: String);
    function OutDir: String;            // print/<year>, ready for HTML
    procedure Wait;
    property Data: TManotData read FData;
    property Index: TSearchIndex read FIndex;
  end;

  { TPrintPage }

  TPrintPage = class(TPanel)
  private
    cbLabels: TComboBox;
    cbRouteHow: TComboBox;
    edDepot: TEdit;
    edPrinter: TComboBox;
    FBusy: Boolean;
    FEnv: TPrintEnv;
    lblBrowser, lblWarn: TLabel;
    lblMap: TLabel;
    mmLog: TMemo;
    rbBasketLabels, rbShipLabels: TRadioButton;
    seDX, seDY: TFloatSpinEdit;
    seStart: TSpinEdit;
    seStops: TSpinEdit;
    procedure BuildUI;
    procedure CalibrationClick(Sender: TObject);
    procedure ChooseBrowserClick(Sender: TObject);
    procedure DepotExit(Sender: TObject);
    procedure DoStatements(ADueOnly: Boolean);
    procedure DriversClick(Sender: TObject);
    procedure GeoProgress(const AMessage: String);
    procedure LabelsClick(Sender: TObject);
    procedure LabelTypeChange(Sender: TObject);
    procedure LoadPrinters;
    procedure LocateClick(Sender: TObject);
    procedure Log(const s: String);
    procedure OpenFolderClick(Sender: TObject);
    procedure PackingClick(Sender: TObject);
    procedure PrinterChange(Sender: TObject);
    procedure RouteMapClick(Sender: TObject);
    procedure RoutesClick(Sender: TObject);
    procedure SaveOffsetsClick(Sender: TObject);
    procedure SetBusy(ABusy: Boolean);
    procedure ShippingCSVClick(Sender: TObject);
    procedure ShowMapStatus;
    procedure StatementsClick(Sender: TObject);
    procedure StatementsDueClick(Sender: TObject);

  public
    constructor CreatePage(AOwner: TComponent; AEnv: TPrintEnv);
    procedure Activated;
    procedure DataOpened;
  end;

  { TArchivePage }

  TArchivePage = class(TPanel)
  private
    btnMake: TButton;
    chkTables, chkKeep: TCheckBox;
    edPwd, edPwd2: TEdit;
    FBusy: Boolean;
    FEnv: TPrintEnv;
    lblLast: TLabel;
    mmLog: TMemo;
    rbFinal, rbDraft: TRadioButton;
    procedure BuildUI;
    procedure Log(const s: String);
    procedure MakeClick(Sender: TObject);
    procedure OpenFolderClick(Sender: TObject);
    procedure ShowLast;
    procedure VerifyClick(Sender: TObject);

  public
    OnArchived: TNotifyEvent;
    constructor CreatePage(AOwner: TComponent; AEnv: TPrintEnv);
    procedure Activated;
    procedure DataOpened;
  end;

  { Shared with uCardsTab }

// ABase with a date-time stamp, so each print-out gets its own file.
function Stamped(const ABase: String): String;
function MakeButton(AParent: TWinControl; const ACaption: String;
  AOnClick: TNotifyEvent; AWidth: Integer = 0): TButton;
function MakeLabel(AParent: TWinControl; const ACaption: String): TLabel;
function FlowPanel(AParent: TWinControl; AAlign: TAlign = alTop): TFlowPanel;
// A sample card with a spread of names, for the preview and calibration.
function SampleCard(ASeason: TSeason): TSeasonCard;

implementation

uses
  LCLIntf, LCLType, LazUTF8, Math, uPrintouts, uArchive, uCrypt, uGeo;

{ ---------------------------------------------------------------------------
  TPrintEnv
  --------------------------------------------------------------------------- }

constructor TPrintEnv.Create(AData: TManotData; AIndex: TSearchIndex);
begin
  inherited Create;
  FData := AData;
  FIndex := AIndex;
end;

function TPrintEnv.Browser: String;
begin
  Result := FindBrowser(FData.GetSetting('BROWSER'));
end;

function TPrintEnv.MakePDF(const AHtml, ABase: String;
  out APdf: String; AOpen: Boolean; ATimeoutSec: Integer): Boolean;
var
  Dir, HtmlFile, Err, Br: String;
  L: TStringList;
  LOwner: specialize TOwned<TStringList>;
begin
  Result := False;
  APdf := '';
  Dir := OutDir;
  HtmlFile := CombinePath(Dir, ABase + '.html');
  L := LOwner.Own(TStringList.Create);
  L.Text := AHtml;
  L.SaveToFile(HtmlFile);
  Br := Browser;
  if Br = '' then
  begin
    if not FWarnedNoBrowser then
      MessageDlg('No browser for printing PDFs was found (Microsoft Edge, Google Chrome or '
        + 'Chromium). The page will open in your web browser instead: print it from there '
        + 'with Ctrl+P, at 100% / actual size, with "Background graphics" turned on.'
        + LineEnding + LineEnding +
        'Settings > "Browser used for printing" can point manot ' +
        'to a browser it did not find.', mtInformation, [mbOK], 0);
    FWarnedNoBrowser := True;
    APdf := HtmlFile;
    if AOpen then OpenFile(HtmlFile);
    Exit(True);
  end;
  APdf := CombinePath(Dir, ABase + '.pdf');
  if not RenderHTML(Br, HtmlFile, APdf, rkPDF, Err, 816, 1056,
    1, ATimeoutSec, @Wait) then
  begin
    MessageDlg('The PDF could not be made:' + LineEnding + Err +
      LineEnding + LineEnding +
      'The page itself was saved and can be printed from a browser:' +
      LineEnding + HtmlFile,
      mtError, [mbOK], 0);
    LogError('Printing ' + ABase + ': ' + Err);
    APdf := '';
    Exit;
  end;
  LogInfo('Printed ' + APdf);
  if AOpen then OpenFile(APdf);
  Result := True;
end;

procedure TPrintEnv.Offsets(out DX, DY: double);
begin
  FindPrinterOffset(ParsePrinterOffsets(FData.GetSetting('PRINTERS')),
    FData.GetSetting('PRINTER'), DX, DY);
end;

procedure TPrintEnv.OpenFile(const AFileName: String);
begin
  if not OpenDocument(AFileName) then
    MessageDlg('The file is ready but could not be opened automatically:' +
      LineEnding + AFileName, mtInformation, [mbOK], 0);
end;

function TPrintEnv.OutDir: String;
begin
  Result := CombinePath(CombinePath(FData.Dir, 'print'), IntToStr(FData.Year));
  PrepareOutputDir(Result);
end;

procedure TPrintEnv.Wait;
begin
  Application.ProcessMessages;
end;

function FlowPanel(AParent: TWinControl; AAlign: TAlign = alTop): TFlowPanel;
begin
  // wraps its buttons onto a second line when the window is narrow
  Result := TFlowPanel.Create(AParent.Owner);
  Result.Parent := AParent;
  Result.Align := AAlign;
  Result.BevelOuter := bvNone;
  Result.AutoWrap := True;
  Result.AutoSize := True;
  Result.BorderSpacing.Around := 2;
  Result.Top := 100000;
end;

function MakeButton(AParent: TWinControl; const ACaption: String;
  AOnClick: TNotifyEvent; AWidth: Integer = 0): TButton;
begin
  Result := TButton.Create(AParent.Owner);
  Result.Parent := AParent;
  Result.Caption := ACaption;
  Result.OnClick := AOnClick;
  Result.AutoSize := AWidth = 0;
  if AWidth > 0 then Result.Width := AWidth;
  Result.BorderSpacing.Around := 3;
end;

function MakeLabel(AParent: TWinControl; const ACaption: String): TLabel;
begin
  Result := TLabel.Create(AParent.Owner);
  Result.Parent := AParent;
  Result.Caption := ACaption;
  Result.ShowAccelChar := False;
  Result.BorderSpacing.Around := 3;
end;

function SampleCard(ASeason: TSeason): TSeasonCard;
const
  NAMES: array[0..23] of String =
    ('The Abrams Family', 'Rabbi David & Miriam Cohen',
    'משפחת לוי', 'Sarah Goldberg', 'The Friedmans and their dog Latke',
    'Eli & Hannah Rosenbaum', 'Dr. Ruth Klein',
    'The Mizrahi Family · משפחת מזרחי',
    'Josh & Tova Weiss', 'Sisterhood', 'Ben & Leah Shapiro',
    'Ari Stern', 'The Kaplan Family', 'Noam & Yael Peretz',
    'Miriam Adler', 'The Rubins', 'Cantor Avi Stern',
    'Dan & Rivka Katz', 'The Nadler Family', 'Esther Gordon',
    'Moshe & Chaya Perlman', 'The Bergers', 'Rachel Feldman',
    'משפחת פרץ');
var
  k: Integer;
begin
  Result := Default(TSeasonCard);
  Result.Key := 'sample';
  Result.Recipient := 'The Sample Family · משפחת דוגמה';
  Result.RouteCode := 'R3-14';
  Result.Delivery := DLV_DELIVER;
  SetLength(Result.Senders, Length(NAMES));
  for k := 0 to High(NAMES) do
  begin
    Result.Senders[k].Name := NAMES[k];
    Result.Senders[k].SortKey := UpperCase(NAMES[k]);
    Result.Senders[k].HHID := k + 1;
    // so a design shows where an "In memory of" line goes
    if NAMES[k] = 'Miriam Adler' then
      Result.Senders[k].InMemory := 'In memory of Jacob Adler';
    if NAMES[k] = 'Sisterhood' then
    begin
      Result.Senders[k].HHID := 0;
      Result.Senders[k].GroupID := 1;
    end;
  end;
end;

function Stamped(const ABase: String): String;
begin
  Result := ABase + '-' + FormatDateTime('yyyymmdd-hhnnss', Now);
end;

var
  PlaceSeq: Integer = 0;

// A captioned box stacked under the previous one; controls go into the
// wrapping panel it returns.
function GroupBox(AParent: TWinControl; const ACaption: String): TFlowPanel;
var
  G: TGroupBox;
begin
  G := TGroupBox.Create(AParent.Owner);
  Inc(PlaceSeq);
  G.Top := 100000 + PlaceSeq * 10; // keeps creation order under alTop
  G.Parent := AParent;
  G.Caption := ACaption;
  G.Align := alTop;
  G.AutoSize := True;
  G.BorderSpacing.Around := 6;
  Result := TFlowPanel.Create(AParent.Owner);
  Result.Parent := G;
  Result.Align := alTop;
  Result.BevelOuter := bvNone;
  Result.AutoWrap := True;
  Result.AutoSize := True;
  Result.BorderSpacing.Around := 4;
end;

{ ---------------------------------------------------------------------------
  TPrintPage
  --------------------------------------------------------------------------- }

constructor TPrintPage.CreatePage(AOwner: TComponent; AEnv: TPrintEnv);
begin
  inherited Create(AOwner);
  FEnv := AEnv;
  BevelOuter := bvNone;
  BuildUI;
end;

procedure TPrintPage.Activated;
var
  Br: String;
begin
  if not FEnv.Data.IsOpen then Exit;
  Br := FEnv.Browser;
  if Br = '' then lblBrowser.Caption :=
      'PDFs: no browser found; pages open in your web browser to print.'
  else
    lblBrowser.Caption := 'PDFs are made with ' + BrowserDisplayName(Br) + '.';
  if FEnv.Data.Stage < stComputed then lblWarn.Caption :=
      'The season is not computed yet: these lists may still change.'
  else
    lblWarn.Caption := '';
  ShowMapStatus;
end;

procedure TPrintPage.BuildUI;
var
  Box: TScrollBox;
  G: TFlowPanel;
  k: Integer;
  L: TLabel;
begin
  Box := TScrollBox.Create(Self);
  Box.Parent := Self;
  Box.Align := alLeft;
  Box.Width := 640;
  Box.BorderStyle := bsNone;
  Box.HorzScrollBar.Visible := False;

  G := GroupBox(Box, 'Printing');
  lblBrowser := MakeLabel(G, '');
  MakeButton(G, 'Choose browser...', @ChooseBrowserClick);
  MakeButton(G, 'Open print folder', @OpenFolderClick);
  lblWarn := MakeLabel(G, '');
  lblWarn.Font.Color := clRed;

  G := GroupBox(Box, 'Delivery routes');
  MakeLabel(G, 'Drivers start at:');
  edDepot := TEdit.Create(Self);
  edDepot.Parent := G;
  edDepot.Constraints.MinWidth := 330;
  edDepot.TextHint := 'the synagogue''s street address, city, state ZIP';
  edDepot.OnExit := @DepotExit;
  MakeLabel(G, 'Stops per route:');
  seStops := TSpinEdit.Create(Self);
  seStops.Parent := G;
  seStops.MinValue := 3;
  seStops.MaxValue := 60;
  seStops.Value := 15;
  cbRouteHow := TComboBox.Create(Self);
  cbRouteHow.Parent := G;
  cbRouteHow.Style := csDropDownList;
  cbRouteHow.Items.Add('By map: shortest drives');
  cbRouteHow.Items.Add('By ZIP code and street');
  cbRouteHow.ItemIndex := 0;
  cbRouteHow.Constraints.MinWidth := 200;
  MakeButton(G, 'Locate addresses...', @LocateClick);
  MakeButton(G, 'Plan routes...', @RoutesClick);
  MakeButton(G, 'Show route map', @RouteMapClick);
  lblMap := MakeLabel(G, '');
  lblMap.Font.Color := clGrayText;
  L := MakeLabel(G, 'Any route or stop can be changed by hand in the Households grid.');
  L.Font.Color := clGrayText;

  G := GroupBox(Box, 'Labels');
  cbLabels := TComboBox.Create(Self);
  cbLabels.Parent := G;
  cbLabels.Style := csDropDownList;
  cbLabels.Constraints.MinWidth := 330;
  for k := 0 to High(LABEL_SPECS) do
    cbLabels.Items.Add(LABEL_SPECS[k].Caption);
  cbLabels.OnChange := @LabelTypeChange;
  MakeLabel(G, 'Start at label:');
  seStart := TSpinEdit.Create(Self);
  seStart.Parent := G;
  seStart.MinValue := 1;
  seStart.MaxValue := 30;
  seStart.Value := 1;
  rbBasketLabels := TRadioButton.Create(Self);
  rbBasketLabels.Parent := G;
  rbBasketLabels.Caption := 'Basket labels';
  rbBasketLabels.Checked := True;
  rbShipLabels := TRadioButton.Create(Self);
  rbShipLabels.Parent := G;
  rbShipLabels.Caption := 'Mailing labels for shipped baskets';
  MakeButton(G, 'Print labels', @LabelsClick);

  G := GroupBox(Box, 'Lists');
  MakeButton(G, 'Packing list', @PackingClick);
  MakeButton(G, 'Driver sheets', @DriversClick);
  MakeButton(G, 'Statements (everyone)', @StatementsClick);
  MakeButton(G, 'Statements (balance due)', @StatementsDueClick);
  MakeButton(G, 'Shipping addresses (CSV)', @ShippingCSVClick);

  G := GroupBox(Box, 'Printer calibration');
  MakeLabel(G, 'Printer:');
  edPrinter := TComboBox.Create(Self);
  edPrinter.Parent := G;
  edPrinter.Constraints.MinWidth := 180;
  edPrinter.OnChange := @PrinterChange;
  MakeLabel(G, 'Across (mm):');
  seDX := TFloatSpinEdit.Create(Self);
  seDX.Parent := G;
  seDX.MinValue := -20;
  seDX.MaxValue := 20;
  seDX.Increment := 0.1;
  seDX.DecimalPlaces := 1;
  MakeLabel(G, 'Down (mm):');
  seDY := TFloatSpinEdit.Create(Self);
  seDY.Parent := G;
  seDY.MinValue := -20;
  seDY.MaxValue := 20;
  seDY.Increment := 0.1;
  seDY.DecimalPlaces := 1;
  MakeButton(G, 'Save', @SaveOffsetsClick);
  MakeButton(G, 'Print calibration page', @CalibrationClick);

  mmLog := TMemo.Create(Self);
  mmLog.Parent := Self;
  mmLog.Align := alClient;
  mmLog.ReadOnly := True;
  mmLog.ScrollBars := ssAutoVertical;
  mmLog.BorderSpacing.Around := 6;
  mmLog.Lines.Add('The files made here are listed below; each one also opens by itself.');
end;

procedure TPrintPage.CalibrationClick(Sender: TObject);
var
  Season: TSeason;
  D: TCardDesign;
  Cards: TSeasonCardArray;
  Keys: TStringArray;
  k, i: Integer;
  Pdf: String;
begin
  if FBusy then Exit;
  SetBusy(True);
  Season := TSeason.Create(FEnv.Data);
  try
    D := LoadDesign(FEnv.Data, FEnv.Data.GetSetting('CARDDESIGN'));
    Keys := Season.WorstCaseKeys;
    Cards := nil;
    for k := 0 to High(Keys) do
    begin
      i := Season.CardIndex(Keys[k]);
      if i >= 0 then
      begin
        SetLength(Cards, Length(Cards) + 1);
        Cards[High(Cards)] := Season.Cards[i];
      end;
    end;
    if Length(Cards) = 0 then
    begin
      SetLength(Cards, 1);
      Cards[0] := SampleCard(Season);
    end;
    if FEnv.MakePDF(CardDocumentHTML(FEnv.Data, Season, D, Cards,
      crmCalibration, FEnv.OutDir, seDX.Value, seDY.Value),
      Stamped('calibration'), Pdf) then
      Log('Calibration page (with the offsets shown above): ' + Pdf);
  finally
    Season.Free;
    SetBusy(False);
  end;
end;

procedure TPrintPage.ChooseBrowserClick(Sender: TObject);
var
  Dlg: TOpenDialog;
  DlgOwner: specialize TOwned<TOpenDialog>;
begin
  Dlg := DlgOwner.Own(TOpenDialog.Create(nil));
  Dlg.Title := 'The browser program to print with (msedge.exe, chrome.exe, chromium)';
  {$IFDEF WINDOWS}
  Dlg.Filter := 'Programs (*.exe)|*.exe';
  {$ENDIF}
  if Dlg.Execute then
  begin
    FEnv.Data.SetSetting('BROWSER', Dlg.FileName);
    Activated;
  end;
end;

procedure TPrintPage.DataOpened;
var
  k: Integer;
  Code: String;
begin
  if not FEnv.Data.IsOpen then Exit;
  seStops.Value := StrToIntDef(FEnv.Data.GetSetting('ROUTESIZE'), 15);
  edDepot.Text := FEnv.Data.GetSetting('DEPOTADDR');
  Code := FEnv.Data.GetSetting('LABELTYPE');
  cbLabels.ItemIndex := 0;
  for k := 0 to High(LABEL_SPECS) do
    if SameText(LABEL_SPECS[k].Code, Code) then cbLabels.ItemIndex := k;
  LoadPrinters;
  Activated;
end;

procedure TPrintPage.DepotExit(Sender: TObject);
begin
  if not FEnv.Data.IsOpen then Exit;
  if Trim(edDepot.Text) <> FEnv.Data.GetSetting('DEPOTADDR') then
  begin
    FEnv.Data.SetSetting('DEPOTADDR', Trim(edDepot.Text));
    ShowMapStatus;
  end;
end;

procedure TPrintPage.DoStatements(ADueOnly: Boolean);
var
  Season: TSeason;
  Pdf: String;
  n: Integer;
begin
  if FBusy then Exit;
  SetBusy(True);
  Season := TSeason.Create(FEnv.Data);
  try
    if FEnv.MakePDF(StatementsHTML(Season, ADueOnly,
      ReportStamp(Season.HebYear, 'Statement'), n), Stamped('statements'), Pdf)
    then Log(sb(['Statements for ', n, ' households: ', Pdf]));
  finally
    Season.Free;
    SetBusy(False);
  end;
end;

procedure TPrintPage.DriversClick(Sender: TObject);
var
  Season: TSeason;
  Pdf: String;
begin
  if FBusy then Exit;
  SetBusy(True);
  Season := TSeason.Create(FEnv.Data);
  try
    if FEnv.MakePDF(DriverSheetsHTML(Season,
      ReportStamp(Season.HebYear, 'Working copy')),
      Stamped('driver-sheets'), Pdf) then Log('Driver sheets: ' + Pdf);
  finally
    Season.Free;
    SetBusy(False);
  end;
end;

procedure TPrintPage.GeoProgress(const AMessage: String);
begin
  Log(AMessage);
  Application.ProcessMessages;
end;

procedure TPrintPage.LabelsClick(Sender: TObject);
var
  Season: TSeason;
  DX, DY: double;
  Pdf: String;
  Kind: TLabelKind;
begin
  if FBusy then Exit;
  if rbShipLabels.Checked then Kind := lkShipping else Kind := lkBaskets;
  FEnv.Offsets(DX, DY);
  SetBusy(True);
  Season := TSeason.Create(FEnv.Data);
  try
    if FEnv.MakePDF(LabelsHTML(Season, Season.PrintedCards,
      Kind, LABEL_SPECS[Max(0, cbLabels.ItemIndex)], seStart.Value, DX, DY),
      Stamped('labels'), Pdf) then Log('Labels: ' + Pdf);
  finally
    Season.Free;
    SetBusy(False);
  end;
end;

procedure TPrintPage.LabelTypeChange(Sender: TObject);
begin
  if cbLabels.ItemIndex >= 0 then
  begin
    FEnv.Data.SetSetting('LABELTYPE', LABEL_SPECS[cbLabels.ItemIndex].Code);
    seStart.MaxValue := LABEL_SPECS[cbLabels.ItemIndex].Cols *
      LABEL_SPECS[cbLabels.ItemIndex].Rows;
  end;
end;

procedure TPrintPage.LoadPrinters;
var
  A: TPrinterOffsetArray;
  k: Integer;
  DX, DY: double;
begin
  A := ParsePrinterOffsets(FEnv.Data.GetSetting('PRINTERS'));
  edPrinter.Items.Clear;
  for k := 0 to High(A) do edPrinter.Items.Add(A[k].Name);
  edPrinter.OnChange := nil;
  edPrinter.Text := FEnv.Data.GetSetting('PRINTER');
  edPrinter.OnChange := @PrinterChange;
  FindPrinterOffset(A, edPrinter.Text, DX, DY);
  seDX.Value := DX;
  seDY.Value := DY;
end;

procedure TPrintPage.LocateClick(Sender: TObject);
var
  Counts: TGeoCounts;
  Err: String;
  Lat, Lon: double;
  Season: TSeason;
  SeasonOwner: specialize TOwned<TSeason>;
  k, Shown: Integer;
begin
  if FBusy then Exit;
  DepotExit(nil);
  if MessageDlg('manot will send the street addresses (no names, phones or emails) that are ' + 'not yet on the map to the U.S. Census Bureau''s free geocoder over the internet, to find ' + 'where they are. Only US addresses can be found.' + LineEnding + LineEnding + 'Go ahead?', mtConfirmation, [mbYes, mbNo], 0) <> mrYes then Exit;
  SetBusy(True);
  try
    if Trim(FEnv.Data.GetSetting('DEPOTADDR')) <> '' then
      if EnsureDepotLocation(FEnv.Data, Lat, Lon, Err, @FEnv.Wait) then
        Log(sb(['Start (the synagogue): ', CssNum6(Lat), ', ', CssNum6(Lon)]))
      else
        Log('Start address: ' + Err);
    if not GeocodeAddresses(FEnv.Data, True, @FEnv.Wait,
      @GeoProgress, Counts, Err) then
    begin
      Log('Could not locate the addresses: ' + Err);
      MessageDlg(Err, mtError, [mbOK], 0);
      Exit;
    end;
    if Counts.Asked = 0 then
      Log('Every US address that can be located already is.')
    else
      Log(sb(['Located ', Counts.Exact + Counts.Approx, ' of ',
        Counts.Asked, ' addresses (', Counts.Exact, ' exactly, ',
        Counts.Approx, ' approximately); ', Counts.Ties,
        ' unclear and ', Counts.NotFound, ' not found.']));
    Season := SeasonOwner.Own(TSeason.Create(FEnv.Data));
    Shown := 0;
    for k := 0 to High(Season.Cards) do
      if (Season.Cards[k].Delivery in [DLV_DELIVER, DLV_HOMEBOUND]) and
        not Season.Cards[k].Located then
      begin
        if Shown = 0 then
          Log('Not on the map (check the spelling, or type the latitude and longitude '
            + 'from any map into the Addresses grid):');
        Inc(Shown);
        if Shown <= 40 then
          Log('    ' + Season.Cards[k].Recipient + ': ' +
            AddressOneLine(Season.Cards[k]));
      end;
    if Shown > 40 then Log(sb(['    ...and ', Shown - 40, ' more']));
  finally
    SetBusy(False);
  end;
  ShowMapStatus;
end;

procedure TPrintPage.Log(const s: String);
begin
  mmLog.Lines.Add(FormatDateTime('hh:nn', Now) + '  ' + s);
end;

procedure TPrintPage.OpenFolderClick(Sender: TObject);
begin
  FEnv.OpenFile(FEnv.OutDir);
end;

procedure TPrintPage.PackingClick(Sender: TObject);
var
  Season: TSeason;
  Pdf: String;
begin
  if FBusy then Exit;
  SetBusy(True);
  Season := TSeason.Create(FEnv.Data);
  try
    if FEnv.MakePDF(PackingListHTML(Season,
      ReportStamp(Season.HebYear, 'Working copy')), Stamped('packing-list'),
      Pdf) then Log('Packing list: ' + Pdf);
  finally
    Season.Free;
    SetBusy(False);
  end;
end;

procedure TPrintPage.PrinterChange(Sender: TObject);
var
  DX, DY: double;
begin
  FindPrinterOffset(ParsePrinterOffsets(FEnv.Data.GetSetting('PRINTERS')),
    edPrinter.Text, DX, DY);
  seDX.Value := DX;
  seDY.Value := DY;
end;

procedure TPrintPage.RouteMapClick(Sender: TObject);
var
  Season: TSeason;
  SeasonOwner: specialize TOwned<TSeason>;
  F: String;
  L: TStringList;
  LOwner: specialize TOwned<TStringList>;
begin
  Season := SeasonOwner.Own(TSeason.Create(FEnv.Data));
  L := LOwner.Own(TStringList.Create);
  F := CombinePath(FEnv.OutDir, 'route-map.html');
  L.Text := RouteMapHTML(Season);
  L.SaveToFile(F);
  Log('Route map (opens in your web browser; the streets need the internet): '
    + F);
  FEnv.OpenFile(F);
end;

procedure TPrintPage.RoutesClick(Sender: TObject);
var
  MR: TModalResult;
  n: Integer;
  ByMap: Boolean;
  Info, How: String;
  Lat, Lon: double;
begin
  DepotExit(nil);
  ByMap := cbRouteHow.ItemIndex = 0;
  if ByMap then
  begin
    How := 'by map, as slices of town starting from the synagogue, each in driving order';
    if not DepotLocation(FEnv.Data, Lat, Lon) then
      How := How + ' (the start address is not located: use "Locate addresses" first for '
        + 'routes that begin at the synagogue)';
  end
  else
    How := 'by ZIP code, street and house number';
  MR := QuestionDlg('Plan routes',
    sb(['Give delivery routes and stop numbers to this season''s basket recipients, ', seStops.Value, ' stops per route, ', How, '?', LineEnding, LineEnding, 'Pick-ups get route P and shipped baskets route S. Cards printed as final ', 'with old route codes will show up as changed.']), mtConfirmation, [mrYes, 'Only those without a route', mrNo, 'Replan everyone', mrCancel, 'Cancel'], 0);
  if MR = mrCancel then Exit;
  FEnv.Data.SetSetting('ROUTESIZE', IntToStr(seStops.Value));
  SetBusy(True);
  try
    n := AssignRoutes(FEnv.Data, seStops.Value, MR = mrYes, ByMap, Info);
  finally
    SetBusy(False);
  end;
  Log('Routes: ' + Plural(n, 'household', 'households') + ' changed. ' + Info);
end;

procedure TPrintPage.SaveOffsetsClick(Sender: TObject);
var
  A: TPrinterOffsetArray;
  k: Integer;
  Found: Boolean;
  PName: String;
begin
  PName := Trim(edPrinter.Text);
  if PName = '' then PName := 'Office printer';
  A := ParsePrinterOffsets(FEnv.Data.GetSetting('PRINTERS'));
  Found := False;
  for k := 0 to High(A) do if UTF8CompareText(A[k].Name, PName) = 0 then
    begin
      A[k].DXmm := seDX.Value;
      A[k].DYmm := seDY.Value;
      Found := True;
    end;
  if not Found then
  begin
    k := Length(A);
    SetLength(A, k + 1);
    A[k].Name := PName;
    A[k].DXmm := seDX.Value;
    A[k].DYmm := seDY.Value;
  end;
  FEnv.Data.SetSetting('PRINTERS', FormatPrinterOffsets(A));
  FEnv.Data.SetSetting('PRINTER', PName);
  LoadPrinters;
  Log(sb(['Offsets for "', PName, '": ', CssNum(seDX.Value),
    ' mm across, ', CssNum(seDY.Value),
    ' mm down. Cards and labels now print with them.']));
end;

procedure TPrintPage.SetBusy(ABusy: Boolean);
begin
  FBusy := ABusy;
  if ABusy then Screen.Cursor := crHourGlass else Screen.Cursor := crDefault;
  Application.ProcessMessages;
end;

procedure TPrintPage.ShippingCSVClick(Sender: TObject);
var
  Season: TSeason;
  SeasonOwner: specialize TOwned<TSeason>;
  F: String;
begin
  Season := SeasonOwner.Own(TSeason.Create(FEnv.Data));
  F := CombinePath(FEnv.OutDir, Stamped('shipping') + '.csv');
  WriteShippingCSV(Season, F);
  Log('Shipping addresses: ' + F);
  FEnv.OpenFile(F);
end;

procedure TPrintPage.ShowMapStatus;
var
  Season: TSeason;
  SeasonOwner: specialize TOwned<TSeason>;
  k, n, Loc: Integer;
  Lat, Lon: double;
  s: String;
begin
  if not FEnv.Data.IsOpen then Exit;
  Season := SeasonOwner.Own(TSeason.Create(FEnv.Data));
  n := 0;
  Loc := 0;
  for k := 0 to High(Season.Cards) do
    if Season.Cards[k].Delivery in [DLV_DELIVER, DLV_HOMEBOUND] then
    begin
      Inc(n);
      if Season.Cards[k].Located then Inc(Loc);
    end;
  s := sb([Loc, ' of ', n, ' delivery addresses are on the map']);
  if Trim(FEnv.Data.GetSetting('DEPOTADDR')) = '' then
    s := s + '; the start address is not set'
  else if not DepotLocation(FEnv.Data, Lat, Lon) then
    s := s + '; the start address is not located yet'
  else
    s := s + '; the start is located';
  lblMap.Caption := s + '.';
end;

procedure TPrintPage.StatementsClick(Sender: TObject);
begin
  DoStatements(False);
end;

procedure TPrintPage.StatementsDueClick(Sender: TObject);
begin
  DoStatements(True);
end;

{ ---------------------------------------------------------------------------
  TArchivePage
  --------------------------------------------------------------------------- }

constructor TArchivePage.CreatePage(AOwner: TComponent; AEnv: TPrintEnv);
begin
  inherited Create(AOwner);
  FEnv := AEnv;
  BevelOuter := bvNone;
  BuildUI;
end;

procedure TArchivePage.Activated;
begin
  if FEnv.Data.IsOpen then ShowLast;
end;

procedure TArchivePage.BuildUI;
var
  Box: TScrollBox;
  G: TFlowPanel;
  L: TLabel;
begin
  Box := TScrollBox.Create(Self);
  Box.Parent := Self;
  Box.Align := alLeft;
  Box.Width := 620;
  Box.BorderStyle := bsNone;
  Box.HorzScrollBar.Visible := False;

  L := TLabel.Create(Self);
  L.Top := 0;
  L.Parent := Box;
  L.Align := alTop;
  L.WordWrap := True;
  L.BorderSpacing.Around := 8;
  L.ShowAccelChar := False;
  L.Caption := 'The season''s permanent record: a master PDF (cover summary, every card as ' + 'printed, index by recipient, sender cross-reference, reciprocity log, changes and ' + 'reprints, and every table with every record), a snapshot of the tables (as dBase files ' + 'and CSV), a public summary for the bulletin, and SHA-256 checksums of all of it. The ' + 'office copy is one zip, encrypted with AES-256 when you give a password (open it with ' + '7-Zip, WinZip or similar).';

  G := GroupBox(Box, 'This archive');
  rbFinal := TRadioButton.Create(Self);
  rbFinal.Parent := G;
  rbFinal.Caption := 'Final';
  rbDraft := TRadioButton.Create(Self);
  rbDraft.Parent := G;
  rbDraft.Caption := 'Draft (to check before Purim)';
  rbDraft.Checked := True;
  chkTables := TCheckBox.Create(Self);
  chkTables.Parent := G;
  chkTables.Caption := 'Include every table, every record';
  chkTables.Checked := True;

  G := GroupBox(Box, 'Password for the office copy');
  MakeLabel(G, 'Password:');
  edPwd := TEdit.Create(Self);
  edPwd.Parent := G;
  edPwd.PasswordChar := '*';
  edPwd.Constraints.MinWidth := 160;
  MakeLabel(G, 'Again:');
  edPwd2 := TEdit.Create(Self);
  edPwd2.Parent := G;
  edPwd2.PasswordChar := '*';
  edPwd2.Constraints.MinWidth := 160;
  chkKeep := TCheckBox.Create(Self);
  chkKeep.Parent := G;
  chkKeep.Caption := 'Also keep unencrypted copies in the archive folder';

  G := GroupBox(Box, '');
  btnMake := MakeButton(G, 'Make the archive', @MakeClick);
  MakeButton(G, 'Open archive folder', @OpenFolderClick);
  MakeButton(G, 'Check a file against the archive...', @VerifyClick);

  lblLast := TLabel.Create(Self);
  Inc(PlaceSeq);
  lblLast.Top := 100000 + PlaceSeq * 10;
  lblLast.Parent := Box;
  lblLast.Align := alTop;
  lblLast.WordWrap := True;
  lblLast.BorderSpacing.Around := 8;
  lblLast.ShowAccelChar := False;

  mmLog := TMemo.Create(Self);
  mmLog.Parent := Self;
  mmLog.Align := alClient;
  mmLog.ReadOnly := True;
  mmLog.ScrollBars := ssAutoVertical;
  mmLog.BorderSpacing.Around := 6;
end;

procedure TArchivePage.DataOpened;
begin
  if FEnv.Data.IsOpen then ShowLast;
end;

procedure TArchivePage.Log(const s: String);
begin
  mmLog.Lines.Add(FormatDateTime('hh:nn:ss', Now) + '  ' + s);
  Application.ProcessMessages;
end;

procedure TArchivePage.MakeClick(Sender: TObject);
var
  Opt: TArchiveOptions;
  Res: TArchiveResult;
  Err, Br: String;
begin
  if FBusy then Exit;
  if edPwd.Text <> edPwd2.Text then
  begin
    MessageDlg('The two passwords are different.', mtError, [mbOK], 0);
    Exit;
  end;
  if edPwd.Text = '' then
  begin
    if MessageDlg('Without a password the office copy is not encrypted, and it holds names, ' + 'addresses, phone numbers and payments. Make it anyway?', mtWarning, [mbYes, mbNo], 0) <> mrYes then Exit;
  end
  else if Length(edPwd.Text) < 8 then
    if MessageDlg('A password of at least 8 characters is much safer. Use this one anyway?', mtWarning, [mbYes, mbNo], 0) <> mrYes then Exit;
  Br := FEnv.Browser;
  if Br = '' then
  begin
    MessageDlg('The master PDF needs Microsoft Edge, Google Chrome or Chromium, and none was '
      + 'found. Settings > "Browser used for printing" can point to one.',
      mtError, [mbOK], 0);
    Exit;
  end;
  Opt := Default(TArchiveOptions);
  Opt.Final := rbFinal.Checked;
  Opt.Password := edPwd.Text;
  Opt.KeepPlainCopies := chkKeep.Checked;
  Opt.IncludeTables := chkTables.Checked;
  FBusy := True;
  btnMake.Enabled := False;
  Screen.Cursor := crHourGlass;
  try
    mmLog.Clear;
    if BuildArchive(FEnv.Data, Br, Opt, @FEnv.Wait, @Log, Res, Err) then
    begin
      Log('Office copy: ' + Res.OfficeZip);
      if Res.Encrypted then
        Log('  encrypted with AES-256; keep the password somewhere safe')
      else Log('  NOT encrypted');
      Log('Public summary: ' + Res.PublicPDF);
      if Res.MasterPDF <> '' then Log('Master PDF: ' + Res.MasterPDF);
      if Res.SnapshotZip <> '' then Log('Snapshot: ' + Res.SnapshotZip);
      Log('Master PDF SHA-256: ' + Res.MasterSHA);
      Log('Snapshot SHA-256: ' + Res.SnapshotSHA);
      ShowLast;
      if Opt.Final and (FEnv.Data.Stage < stArchived) then
        if MessageDlg('Move the season''s stage to "Archived"?',
          mtConfirmation, [mbYes, mbNo], 0) = mrYes then
        begin
          FEnv.Data.Stage := stArchived;
          if Assigned(OnArchived) then OnArchived(Self);
        end;
    end
    else
    begin
      Log('The archive could not be made: ' + Err);
      MessageDlg('The archive could not be made:' + LineEnding +
        Err, mtError, [mbOK], 0);
    end;
  finally
    Screen.Cursor := crDefault;
    btnMake.Enabled := True;
    FBusy := False;
  end;
  edPwd.Text := '';
  edPwd2.Text := '';
end;

procedure TArchivePage.OpenFolderClick(Sender: TObject);
begin
  ForceDirectories(ArchiveFolder(FEnv.Data));
  FEnv.OpenFile(ArchiveFolder(FEnv.Data));
end;

procedure TArchivePage.ShowLast;
var
  Y: Integer;
begin
  Y := FEnv.Data.Year;
  if FEnv.Data.GetSetting('ARCHWHEN', Y) = '' then
    lblLast.Caption := sb(['No archive has been made for Purim ', Y, ' yet.'])
  else
    lblLast.Caption := sb(['Last archive for Purim ', Y, ': ',
      FEnv.Data.GetSetting('ARCHSTATUS', Y), ', ',
      FEnv.Data.GetSetting('ARCHWHEN', Y), LineEnding,
      'Master PDF SHA-256: ', FEnv.Data.GetSetting('ARCHMASTER', Y),
      LineEnding, 'Snapshot SHA-256: ', FEnv.Data.GetSetting('ARCHSNAP', Y)]);
end;

procedure TArchivePage.VerifyClick(Sender: TObject);
var
  Dlg: TOpenDialog;
  DlgOwner: specialize TOwned<TOpenDialog>;
  Sha, Master, Snap: String;
  Y: Integer;
begin
  Dlg := DlgOwner.Own(TOpenDialog.Create(nil));
  Dlg.Title := 'A master PDF or snapshot zip to check';
  Dlg.Filter := 'Archive files (*.pdf;*.zip)|*.pdf;*.zip|All files|*';
  if not Dlg.Execute then Exit;
  Screen.Cursor := crHourGlass;
  try
    Sha := SHA256FileHex(Dlg.FileName);
  finally
    Screen.Cursor := crDefault;
  end;
  Y := FEnv.Data.Year;
  Master := FEnv.Data.GetSetting('ARCHMASTER', Y);
  Snap := FEnv.Data.GetSetting('ARCHSNAP', Y);
  Log('SHA-256 of ' + ExtractFileName(Dlg.FileName) + ': ' + Sha);
  if SameText(Sha, Master) then
    MessageDlg(sb(['This is exactly the master PDF archived for Purim ', Y, '.']),
      mtInformation, [mbOK], 0)
  else if SameText(Sha, Snap) then
    MessageDlg(sb(['This is exactly the snapshot archived for Purim ', Y, '.']),
      mtInformation, [mbOK], 0)
  else
    MessageDlg(sb(['This file does not match the archive recorded for Purim ',
      Y, '. It may be from another season or a later archive, or it has been changed.']),
      mtWarning, [mbOK], 0);
end;

end.
