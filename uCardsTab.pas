{ manot - uCardsTab.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

{ ==============================================================================
   uCardsTab

   The Cards tab of the main window: the card designer. Designs (Classic,
   Modern, Festive, Pre-printed stock, and any the synagogue adds), every
   setting of the design in four sub-tabs, a live preview of the biggest,
   smallest or any household's card (drag on it to draw the text window),
   "Check fit" over every card, and printing: all cards, only cards changed
   since the last final print, one household's card, and the emailed cards.

   Built in code like the other print tabs; what it shares with them
   (TPrintEnv and the small control helpers) lives in uPrintTabs.
============================================================================== }

unit uCardsTab;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls, ExtCtrls,
  ComCtrls, Spin, Buttons,
  uData, uSearch, uSeason, uCards, uPrint, uMUtils, uPrintTabs;

type

  { TCardsPage }

  TCardsPage = class(TPanel)
  private
    cbAlign: TComboBox;
    cbDesign: TComboBox;
    cbHeadFont, cbRcptFont, cbBodyFont: TComboBox;
    // names
    cbNamesFont, cbNamesStyle, cbOrder, cbOverflow: TComboBox;
    // layout
    cbPaper, cbLayout, cbBgFit, cbBorder: TComboBox;
    // preview and printing
    cbPreview: TComboBox;
    chkAuto: TCheckBox;
    chkFinal: TCheckBox;
    // extras
    chkRoute, chkQR, chkCut: TCheckBox;
    chkShowTo: TCheckBox;
    edBgImage, edBgColor, edAccent, edInk: TEdit;
    edHeadColor, edRcptColor: TEdit;
    edNamesColor, edMore, edCont, edContFrom: TEdit;
    edQR: TEdit;
    edToLabel, edIntro, edFooter: TEdit;
    FBusy: Boolean;
    FDesign: TCardDesign;
    FDragging: Boolean;
    FDragStart, FDragNow: TPoint;
    FEnv: TPrintEnv;
    FLoading: Boolean;
    FPreview: TPicture;
    FPreviewKey: String;
    lblPreviewNote: TLabel;
    lblSeasonDesign: TLabel;
    mmCSS: TMemo;
    // text
    mmHeadline: TMemo;
    mmStatus: TMemo;
    pbPreview: TPaintBox;
    pcEdit: TPageControl;
    seHeadSize, seRcptSize, seBodySize: TFloatSpinEdit;
    seMaxCols: TSpinEdit;
    seNamesMax, seNamesMin: TFloatSpinEdit;
    seTop, seRight, seBottom, seLeft: TFloatSpinEdit;
    tmrAuto: TTimer;
    procedure AddRow(AForm: TScrollBox; const ACaption: String;
      AControl: TControl);
    procedure AutoTimer(Sender: TObject);
    procedure BgChooseClick(Sender: TObject);
    procedure BgClearClick(Sender: TObject);
    procedure BuildUI;
    procedure Changed(Sender: TObject);
    procedure CheckFitClick(Sender: TObject);
    procedure ColorButtonClick(Sender: TObject);
    procedure ControlsToDesign;
    procedure DeleteDesignClick(Sender: TObject);
    procedure DesignSelect(Sender: TObject);
    procedure DesignToControls;
    procedure EmailCardsClick(Sender: TObject);
    procedure LoadDesignList;
    function NewCheck(AForm: TScrollBox; const ACaption: String): TCheckBox;
    function NewColor(AForm: TScrollBox; const ACaption: String): TEdit;
    function NewCombo(AForm: TScrollBox; const ACaption: String;
      const AItems: array of String): TComboBox;
    procedure NewDesignClick(Sender: TObject);
    function NewEdit(AForm: TScrollBox; const ACaption: String): TEdit;
    function NewFloat(AForm: TScrollBox; const ACaption: String;
      AMin, AMax, AInc: double): TFloatSpinEdit;
    function NewForm(AParent: TWinControl): TScrollBox;
    procedure OpenHtmlClick(Sender: TObject);
    function PreviewCards(ASeason: TSeason): TSeasonCardArray;
    procedure PreviewMouseDown(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure PreviewMouseMove(Sender: TObject; Shift: TShiftState;
      X, Y: Integer);
    procedure PreviewMouseUp(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure PreviewPaint(Sender: TObject);
    function PreviewRect: TRect;
    procedure PreviewSelect(Sender: TObject);
    procedure PrintAllClick(Sender: TObject);
    procedure PrintCards(const ACards: TSeasonCardArray;
      ASeason: TSeason; const ABase: String; AFinal: Boolean);
    procedure PrintChangedClick(Sender: TObject);
    procedure PrintOneClick(Sender: TObject);
    procedure RefreshClick(Sender: TObject);
    procedure RenderPreview;
    procedure ResetDesignClick(Sender: TObject);
    procedure SaveCurrent;
    procedure SetBusy(ABusy: Boolean; const AMessage: String = '');
    procedure Status(const s: String);

  public
    constructor CreatePage(AOwner: TComponent; AEnv: TPrintEnv);
    procedure Activated;
    procedure DataOpened;
    destructor Destroy; override;
  end;

implementation

uses
  LCLIntf, LCLType, LazUTF8, Math, uPicker, uPrintouts;

const
  LAYOUT_ITEMS: array[0..2] of String = ('1 card per sheet (8.5 x 11)',
    '2 cards per sheet (8.5 x 5.5 each)',
    '4 cards per sheet (4.25 x 5.5 each)');
  ORDER_ITEMS: array[0..2] of String =
    ('Sending groups first, then by surname', 'By surname',
    'In the order the gifts were ordered');
  OVERFLOW_ITEMS: array[0..1] of String =
    ('Continue on another card', 'End with "...and N more"');

function LayoutIndex(ALayout: Integer): Integer;
begin
  case ALayout of
    1: Result := 0;
    2: Result := 1;
    else
      Result := 2;
  end;
end;

procedure SetCombo(C: TComboBox; const AValue: String);
var
  i: Integer;
begin
  i := C.Items.IndexOf(AValue);
  if i < 0 then
  begin
    C.Items.Add(AValue);
    i := C.Items.Count - 1;
  end;
  C.ItemIndex := i;
end;

procedure TCardsPage.AutoTimer(Sender: TObject);
begin
  tmrAuto.Enabled := False;
  if FBusy then
  begin
    tmrAuto.Enabled := True;
    Exit;
  end;
  SaveCurrent;
  if chkAuto.Checked then RenderPreview;
end;

procedure TCardsPage.BgChooseClick(Sender: TObject);
var
  Dlg: TOpenDialog;
  DlgOwner: specialize TOwned<TOpenDialog>;
begin
  Dlg := DlgOwner.Own(TOpenDialog.Create(nil));
  Dlg.Title := 'Background image for the card (PNG or JPG, card-shaped)';
  Dlg.Filter := 'Images (*.png;*.jpg;*.jpeg;*.webp)|*.png;*.jpg;*.jpeg;*.webp|All files|*';
  if Dlg.Execute then
  begin
    edBgImage.Text := ImportBackground(FEnv.Data, Dlg.FileName);
    if (cbBorder.Text <> 'none') and
      (MessageDlg('Turn the drawn border off, so only your image shows?',
      mtConfirmation, [mbYes, mbNo], 0) = mrYes) then
      SetCombo(cbBorder, 'none');
    Changed(nil);
  end;
end;

procedure TCardsPage.BgClearClick(Sender: TObject);
begin
  edBgImage.Text := '';
  Changed(nil);
end;

procedure TCardsPage.Changed(Sender: TObject);
begin
  if FLoading then Exit;
  tmrAuto.Enabled := False;
  tmrAuto.Enabled := True; // restart: save (and preview) once typing pauses
end;

procedure TCardsPage.ColorButtonClick(Sender: TObject);
var
  E: TEdit;
  Dlg: TColorDialog;
  DlgOwner: specialize TOwned<TColorDialog>;
  C: TColor;
  s: String;
begin
  E := TEdit(PtrInt((Sender as TButton).Tag));
  Dlg := DlgOwner.Own(TColorDialog.Create(nil));
  s := Trim(E.Text);
  if (Length(s) = 7) and (s[1] = '#') then
    Dlg.Color := RGBToColor(StrToIntDef('$' + Copy(s, 2, 2), 0),
      StrToIntDef('$' + Copy(s, 4, 2), 0), StrToIntDef('$' +
      Copy(s, 6, 2), 0));
  if Dlg.Execute then
  begin
    C := ColorToRGB(Dlg.Color);
    E.Text := '#' + LowerCase(IntToHex(Red(C), 2) + IntToHex(Green(C), 2) +
      IntToHex(Blue(C), 2));
  end;
end;

procedure TCardsPage.ControlsToDesign;
var
  D: TCardDesign;
begin
  D := FDesign;
  if cbPaper.ItemIndex = 1 then D.Paper := ppA4 else D.Paper := ppLetter;
  case cbLayout.ItemIndex of
    0: D.Layout := 1;
    1: D.Layout := 2;
    else
      D.Layout := 4;
  end;
  D.BgImage := edBgImage.Text;
  D.BgFit := cbBgFit.Text;
  D.BgColor := Trim(edBgColor.Text);
  D.InkColor := Trim(edInk.Text);
  D.Border := cbBorder.Text;
  D.AccentColor := Trim(edAccent.Text);
  D.WinTop := seTop.Value;
  D.WinRight := seRight.Value;
  D.WinBottom := seBottom.Value;
  D.WinLeft := seLeft.Value;
  D.Headline := TrimRight(mmHeadline.Lines.Text);
  D.HeadFont := cbHeadFont.Text;
  D.HeadSize := seHeadSize.Value;
  D.HeadColor := Trim(edHeadColor.Text);
  D.ShowTo := chkShowTo.Checked;
  D.ToLabel := edToLabel.Text;
  D.RcptFont := cbRcptFont.Text;
  D.RcptSize := seRcptSize.Value;
  D.RcptColor := Trim(edRcptColor.Text);
  D.Intro := edIntro.Text;
  D.Footer := edFooter.Text;
  D.BodyFont := cbBodyFont.Text;
  D.BodySize := seBodySize.Value;
  D.Align := cbAlign.Text;
  D.NamesFont := cbNamesFont.Text;
  D.NamesMax := seNamesMax.Value;
  D.NamesMin := Min(seNamesMin.Value, seNamesMax.Value);
  D.NamesColor := Trim(edNamesColor.Text);
  D.NamesFlow := cbNamesStyle.ItemIndex = 1;
  D.MaxCols := seMaxCols.Value;
  case cbOrder.ItemIndex of
    1: D.NameOrder := ORDER_ALPHA;
    2: D.NameOrder := ORDER_RECEIVED;
    else
      D.NameOrder := ORDER_GROUPS;
  end;
  if cbOverflow.ItemIndex = 1 then D.Overflow := 'M' else D.Overflow := 'C';
  D.ContText := edCont.Text;
  D.ContFrom := edContFrom.Text;
  D.MoreText := edMore.Text;
  D.ShowRoute := chkRoute.Checked;
  D.CutLines := chkCut.Checked;
  D.ShowQR := chkQR.Checked;
  D.QRText := edQR.Text;
  FDesign := D;
end;

procedure TCardsPage.DeleteDesignClick(Sender: TObject);
begin
  if cbDesign.Items.Count <= 1 then
  begin
    MessageDlg('This is the only design; make another one before deleting it.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  if MessageDlg('Delete the design "' + FDesign.Name +
    '"? Its background image stays in ' + 'the designs folder.',
    mtConfirmation, [mbYes, mbNo], 0) <> mrYes then Exit;
  tmrAuto.Enabled := False;
  DeleteDesign(FEnv.Data, FDesign.Name);
  cbDesign.Items.Delete(cbDesign.ItemIndex);
  FEnv.Data.SetSetting('CARDDESIGN', cbDesign.Items[0]);
  LoadDesignList;
  RenderPreview;
end;

procedure TCardsPage.DesignSelect(Sender: TObject);
begin
  if tmrAuto.Enabled then
  begin
    tmrAuto.Enabled := False;
    SaveCurrent;
  end;
  FDesign := LoadDesign(FEnv.Data, cbDesign.Text);
  FEnv.Data.SetSetting('CARDDESIGN', FDesign.Name);
  DesignToControls;
  RenderPreview;
end;

procedure TCardsPage.DesignToControls;
var
  D: TCardDesign;
begin
  D := FDesign;
  FLoading := True;
  try
    if D.Paper = ppA4 then cbPaper.ItemIndex := 1 else cbPaper.ItemIndex := 0;
    cbLayout.ItemIndex := LayoutIndex(D.Layout);
    edBgImage.Text := D.BgImage;
    SetCombo(cbBgFit, D.BgFit);
    edBgColor.Text := D.BgColor;
    edInk.Text := D.InkColor;
    SetCombo(cbBorder, D.Border);
    edAccent.Text := D.AccentColor;
    seTop.Value := D.WinTop;
    seRight.Value := D.WinRight;
    seBottom.Value := D.WinBottom;
    seLeft.Value := D.WinLeft;
    mmHeadline.Lines.Text := D.Headline;
    SetCombo(cbHeadFont, D.HeadFont);
    seHeadSize.Value := D.HeadSize;
    edHeadColor.Text := D.HeadColor;
    chkShowTo.Checked := D.ShowTo;
    edToLabel.Text := D.ToLabel;
    SetCombo(cbRcptFont, D.RcptFont);
    seRcptSize.Value := D.RcptSize;
    edRcptColor.Text := D.RcptColor;
    edIntro.Text := D.Intro;
    edFooter.Text := D.Footer;
    SetCombo(cbBodyFont, D.BodyFont);
    seBodySize.Value := D.BodySize;
    SetCombo(cbAlign, D.Align);
    SetCombo(cbNamesFont, D.NamesFont);
    seNamesMax.Value := D.NamesMax;
    seNamesMin.Value := D.NamesMin;
    edNamesColor.Text := D.NamesColor;
    if D.NamesFlow then cbNamesStyle.ItemIndex :=
        1 else cbNamesStyle.ItemIndex := 0;
    seMaxCols.Value := D.MaxCols;
    case D.NameOrder of
      ORDER_ALPHA: cbOrder.ItemIndex := 1;
      ORDER_RECEIVED: cbOrder.ItemIndex := 2;
      else
        cbOrder.ItemIndex := 0;
    end;
    if D.Overflow = 'M' then cbOverflow.ItemIndex :=
        1 else cbOverflow.ItemIndex := 0;
    edCont.Text := D.ContText;
    edContFrom.Text := D.ContFrom;
    edMore.Text := D.MoreText;
    chkRoute.Checked := D.ShowRoute;
    chkCut.Checked := D.CutLines;
    chkQR.Checked := D.ShowQR;
    edQR.Text := D.QRText;
    mmCSS.Lines.Text := LoadCustomCSS(FEnv.Data, D.Name);
  finally
    FLoading := False;
  end;
end;

procedure TCardsPage.NewDesignClick(Sender: TObject);
var
  NewName: String;
  CSS: String;
begin
  NewName := '';
  if not InputQuery('New card design',
    'NewName for the new design (it starts as a copy of "' +
    FDesign.Name + '"):', NewName) then Exit;
  NewName := Trim(NewName);
  if NewName = '' then Exit;
  if cbDesign.Items.IndexOf(NewName) >= 0 then
  begin
    MessageDlg('There is already a design called "' + NewName +
      '".', mtInformation, [mbOK], 0);
    Exit;
  end;
  SaveCurrent;
  CSS := mmCSS.Lines.Text;
  FDesign.Name := NewName;
  SaveDesign(FEnv.Data, FDesign);
  SaveCustomCSS(FEnv.Data, NewName, CSS);
  FEnv.Data.SetSetting('CARDDESIGN', NewName);
  LoadDesignList;
  RenderPreview;
end;

procedure TCardsPage.ResetDesignClick(Sender: TObject);
begin
  if not IsBuiltInName(FDesign.Name) then
  begin
    MessageDlg('"' + FDesign.Name +
      '" is your own design; only the four built-in designs ' +
      '(Classic, Modern, Festive, Pre-printed stock) can be reset.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  if MessageDlg('Put "' + FDesign.Name + '" back the way manot first made it?',
    mtConfirmation, [mbYes, mbNo], 0) <> mrYes then Exit;
  tmrAuto.Enabled := False;
  FDesign := BuiltInDesign(FDesign.Name);
  SaveDesign(FEnv.Data, FDesign);
  SaveCustomCSS(FEnv.Data, FDesign.Name, '');
  DesignToControls;
  RenderPreview;
end;

procedure TCardsPage.SaveCurrent;
begin
  ControlsToDesign;
  SaveDesign(FEnv.Data, FDesign);
  SaveCustomCSS(FEnv.Data, FDesign.Name, mmCSS.Lines.Text);
end;

{ Preview }

{ ---------------------------------------------------------------------------
  TCardsPage
  --------------------------------------------------------------------------- }

constructor TCardsPage.CreatePage(AOwner: TComponent; AEnv: TPrintEnv);
begin
  inherited Create(AOwner);
  FEnv := AEnv;
  BevelOuter := bvNone;
  FPreview := TPicture.Create;
  BuildUI;
end;

procedure TCardsPage.Activated;
begin
  if (FPreview.Graphic = nil) or (FPreview.Width = 0) then RenderPreview;
end;

procedure TCardsPage.AddRow(AForm: TScrollBox; const ACaption: String;
  AControl: TControl);
var
  L: TLabel;
begin
  L := TLabel.Create(Self);
  L.Caption := ACaption;
  L.ShowAccelChar := False;
  L.Layout := tlCenter;
  L.Parent := AForm;
  AControl.Parent := AForm;
  AControl.Constraints.MinWidth := 190;
end;

procedure TCardsPage.BuildUI;
var
  PTop, PrintBar, PrevBar: TFlowPanel;
  PLeft, PRight, BgP: TPanel;
  Split: TSplitter;
  ts: TTabSheet;
  F: TScrollBox;
  B: TButton;
  L: TLabel;
begin
  // top: design choice
  PTop := FlowPanel(Self);
  MakeLabel(PTop, 'Design for this season:');
  cbDesign := TComboBox.Create(Self);
  cbDesign.Parent := PTop;
  cbDesign.Style := csDropDownList;
  cbDesign.Constraints.MinWidth := 220;
  cbDesign.OnSelect := @DesignSelect;
  MakeButton(PTop, 'New design...', @NewDesignClick);
  MakeButton(PTop, 'Delete', @DeleteDesignClick);
  MakeButton(PTop, 'Reset to built-in', @ResetDesignClick);
  lblSeasonDesign := MakeLabel(PTop, '');
  lblSeasonDesign.Font.Color := clGrayText;

  // left: the editor
  PLeft := TPanel.Create(Self);
  PLeft.Parent := Self;
  PLeft.Align := alLeft;
  PLeft.Width := 470;
  PLeft.BevelOuter := bvNone;
  Split := TSplitter.Create(Self);
  Split.Name := 'splCards';  // remembered between sessions (uSplitters)
  Split.Parent := Self;
  Split.Align := alLeft;
  Split.Left := PLACE_LAST;

  pcEdit := TPageControl.Create(Self);
  pcEdit.Parent := PLeft;
  pcEdit.Align := alClient;

  ts := pcEdit.AddTabSheet;
  ts.Caption := 'Paper and look';
  F := NewForm(ts);
  cbPaper := NewCombo(F, 'Paper', ['Letter (8.5 x 11 in)',
    'A4 (210 x 297 mm)']);
  cbLayout := NewCombo(F, 'Cards per sheet', LAYOUT_ITEMS);
  BgP := TPanel.Create(Self);
  BgP.BevelOuter := bvNone;
  BgP.Height := 28;
  AddRow(F, 'Background image', BgP);
  B := TButton.Create(Self);
  B.Parent := BgP;
  B.Align := alRight;
  B.Caption := 'None';
  B.Width := 52;
  B.OnClick := @BgClearClick;
  B := TButton.Create(Self);
  B.Parent := BgP;
  B.Align := alRight;
  B.Caption := 'Choose...';
  B.Width := 72;
  B.OnClick := @BgChooseClick;
  edBgImage := TEdit.Create(Self);
  edBgImage.Parent := BgP;
  edBgImage.Align := alClient;
  edBgImage.ReadOnly := True;
  cbBgFit := NewCombo(F, 'Image fit', ['cover', 'contain', 'fill']);
  edBgColor := NewColor(F, 'Card colour');
  edInk := NewColor(F, 'Text colour');
  cbBorder := NewCombo(F, 'Border', BORDER_CHOICES);
  edAccent := NewColor(F, 'Border colour');
  seTop := NewFloat(F, 'Text window: top (in)', 0, 10, 0.05);
  seRight := NewFloat(F, 'Text window: right (in)', 0, 8, 0.05);
  seBottom := NewFloat(F, 'Text window: bottom (in)', 0, 10, 0.05);
  seLeft := NewFloat(F, 'Text window: left (in)', 0, 8, 0.05);
  L := TLabel.Create(Self);
  L.Caption := '';
  L.Parent := F;
  L := TLabel.Create(Self);
  L.Caption := 'Tip: drag a rectangle on the preview to set the text window.';
  L.WordWrap := True;
  L.Font.Color := clGrayText;
  L.Parent := F;

  ts := pcEdit.AddTabSheet;
  ts.Caption := 'Words';
  F := NewForm(ts);
  mmHeadline := TMemo.Create(Self);
  mmHeadline.Height := 58;
  mmHeadline.ScrollBars := ssAutoVertical;
  mmHeadline.OnChange := @Changed;
  AddRow(F, 'Headline (one line each)', mmHeadline);
  cbHeadFont := NewCombo(F, 'Headline font', FONT_CHOICES);
  seHeadSize := NewFloat(F, 'Headline size (pt)', 6, 72, 1);
  edHeadColor := NewColor(F, 'Headline colour');
  chkShowTo := NewCheck(F, 'Show the recipient');
  edToLabel := NewEdit(F, 'Before the name');
  cbRcptFont := NewCombo(F, 'Recipient font', FONT_CHOICES);
  seRcptSize := NewFloat(F, 'Recipient size (pt)', 6, 48, 0.5);
  edRcptColor := NewColor(F, 'Recipient colour');
  edIntro := NewEdit(F, 'Line before the names');
  edFooter := NewEdit(F, 'Footer');
  cbBodyFont := NewCombo(F, 'Font for these lines', FONT_CHOICES);
  seBodySize := NewFloat(F, 'Their size (pt)', 5, 36, 0.5);
  cbAlign := NewCombo(F, 'Alignment', ['center', 'start']);
  L := TLabel.Create(Self);
  L.Caption := '';
  L.Parent := F;
  L := TLabel.Create(Self);
  L.Caption := 'In any of these: {SYNAGOGUE} {YEAR} {HEBYEAR} {HEBYEARH} (תשפ״ז) ' + '{RECIPIENT} {ROUTE} {COUNT} {DIET}';
  L.WordWrap := True;
  L.Font.Color := clGrayText;
  L.ShowAccelChar := False;
  L.Parent := F;

  ts := pcEdit.AddTabSheet;
  ts.Caption := 'Names';
  F := NewForm(ts);
  cbNamesFont := NewCombo(F, 'Font', FONT_CHOICES);
  seNamesMax := NewFloat(F, 'Full size (pt)', 5, 36, 0.5);
  seNamesMin := NewFloat(F, 'Smallest allowed (pt)', 4, 36, 0.5);
  edNamesColor := NewColor(F, 'Colour');
  cbNamesStyle := NewCombo(F, 'Arrangement',
    ['One name per line, in columns', 'Run on, separated by dots']);
  seMaxCols := TSpinEdit.Create(Self);
  seMaxCols.MinValue := 1;
  seMaxCols.MaxValue := 4;
  seMaxCols.OnChange := @Changed;
  AddRow(F, 'Most columns', seMaxCols);
  cbOrder := NewCombo(F, 'Order', ORDER_ITEMS);
  cbOverflow := NewCombo(F, 'When the names do not fit', OVERFLOW_ITEMS);
  edCont := NewEdit(F, '"Continued" note');
  edContFrom := NewEdit(F, 'On the next card');
  edMore := NewEdit(F, '"And more" text ({N})');

  ts := pcEdit.AddTabSheet;
  ts.Caption := 'Extras';
  F := NewForm(ts);
  chkRoute := NewCheck(F, 'Route code in the corner');
  chkCut := NewCheck(F, 'Dashed cut lines');
  chkQR := NewCheck(F, 'QR code');
  edQR := NewEdit(F, 'QR code text');
  L := TLabel.Create(Self);
  L.Caption := '';
  L.Parent := F;
  L := TLabel.Create(Self);
  L.Caption := 'E.g. your donation page, or {ID} {ROUTE} for check-off by phone.';
  L.WordWrap := True;
  L.Font.Color := clGrayText;
  L.ShowAccelChar := False;
  L.Parent := F;
  mmCSS := TMemo.Create(Self);
  mmCSS.Height := 220;
  mmCSS.ScrollBars := ssAutoBoth;
  mmCSS.WordWrap := False;
  mmCSS.OnChange := @Changed;
  {$IFDEF WINDOWS}
  mmCSS.Font.Name := 'Consolas';
  {$ELSE}
  mmCSS.Font.Name := 'Monospace';
  {$ENDIF}
  AddRow(F, 'Extra CSS (experts)', mmCSS);
  L := TLabel.Create(Self);
  L.Caption := '';
  L.Parent := F;
  L := TLabel.Create(Self);
  L.Caption := 'Applied after manot''s own styles. Classes: .card .bgimg .frame .win '
    + '.headline .to .rcpt .intro .names .footer .route .qr';
  L.WordWrap := True;
  L.Font.Color := clGrayText;
  L.ShowAccelChar := False;
  L.Parent := F;

  // right: preview and printing
  PRight := TPanel.Create(Self);
  PRight.Parent := Self;
  PRight.Align := alClient;
  PRight.BevelOuter := bvNone;

  PrevBar := FlowPanel(PRight);
  MakeLabel(PrevBar, 'Preview:');
  cbPreview := TComboBox.Create(Self);
  cbPreview.Parent := PrevBar;
  cbPreview.Style := csDropDownList;
  cbPreview.Constraints.MinWidth := 250;
  cbPreview.Items.Add('The card with the most names');
  cbPreview.Items.Add('The card with the fewest names');
  cbPreview.Items.Add('A sample card');
  cbPreview.Items.Add('A household''s card...');
  cbPreview.ItemIndex := 0;
  cbPreview.OnSelect := @PreviewSelect;
  MakeButton(PrevBar, 'Refresh', @RefreshClick);
  chkAuto := TCheckBox.Create(Self);
  chkAuto.Parent := PrevBar;
  chkAuto.Caption := 'Refresh as I type';
  chkAuto.Checked := True;
  MakeButton(PrevBar, 'Check fit of every card', @CheckFitClick);
  MakeButton(PrevBar, 'Open in browser', @OpenHtmlClick);

  PrintBar := FlowPanel(PRight, alBottom);
  MakeButton(PrintBar, 'Print all cards...', @PrintAllClick);
  MakeButton(PrintBar, 'Print changed cards...', @PrintChangedClick);
  MakeButton(PrintBar, 'Print one household''s card...', @PrintOneClick);
  MakeButton(PrintBar, 'Email cards...', @EmailCardsClick);
  chkFinal := TCheckBox.Create(Self);
  chkFinal.Parent := PrintBar;
  chkFinal.Caption := 'Final print (remember what was printed)';

  mmStatus := TMemo.Create(Self);
  mmStatus.Parent := PRight;
  mmStatus.Align := alBottom;
  mmStatus.Height := 110;
  mmStatus.ReadOnly := True;
  mmStatus.ScrollBars := ssAutoVertical;

  lblPreviewNote := MakeLabel(PRight, '');
  lblPreviewNote.Align := alBottom;
  lblPreviewNote.Font.Color := clGrayText;

  pbPreview := TPaintBox.Create(Self);
  pbPreview.Parent := PRight;
  pbPreview.Align := alClient;
  pbPreview.OnPaint := @PreviewPaint;
  pbPreview.OnMouseDown := @PreviewMouseDown;
  pbPreview.OnMouseMove := @PreviewMouseMove;
  pbPreview.OnMouseUp := @PreviewMouseUp;
  pbPreview.Cursor := crCross;

  tmrAuto := TTimer.Create(Self);
  tmrAuto.Enabled := False;
  tmrAuto.Interval := 900;
  tmrAuto.OnTimer := @AutoTimer;
end;

procedure TCardsPage.CheckFitClick(Sender: TObject);
var
  Season: TSeason;
  Dir, HtmlFile, DomFile, Err, Br: String;
  L, Sum: TStringList;
  LOwner, SumOwner: specialize TOwned<TStringList>;
  Fits: TFitResultArray;
begin
  if FBusy then Exit;
  SaveCurrent;
  Br := FEnv.Browser;
  if Br = '' then
  begin
    MessageDlg('Checking the fit needs Microsoft Edge, Google Chrome or Chromium.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  SetBusy(True, 'Laying out every card...');
  try
    Season := TSeason.Create(FEnv.Data);
    try
      if Length(Season.PrintedCards) = 0 then
      begin
        Status('There are no cards yet: add orders (and Compute) first.');
        Exit;
      end;
      Dir := FEnv.OutDir;
      HtmlFile := CombinePath(Dir, 'card-fitcheck.html');
      DomFile := CombinePath(Dir, 'card-fitcheck.dom.html');
      L := LOwner.Own(TStringList.Create);
      L.Text := CardDocumentHTML(FEnv.Data, Season, FDesign,
        Season.PrintedCards, crmPrint, Dir);
      L.SaveToFile(HtmlFile);
      if not RenderHTML(Br, HtmlFile, DomFile, rkDOM, Err, 816,
        1056, 1, 300, @FEnv.Wait) then
      begin
        Status('The check could not run: ' + Err);
        Exit;
      end;
      Fits := ParseFitReport(DomFile);
      Sum := SumOwner.Own(FitSummary(Fits, FDesign, Season));
      mmStatus.Lines.Assign(Sum);
      DeleteFile(DomFile);
    finally
      Season.Free;
    end;
  finally
    SetBusy(False);
  end;
end;

procedure TCardsPage.DataOpened;
begin
  FPreview.Clear;
  FPreviewKey := '';
  if FEnv.Data.IsOpen then LoadDesignList;
  pbPreview.Invalidate;
end;

procedure TCardsPage.EmailCardsClick(Sender: TObject);
var
  Season: TSeason;
  SeasonOwner: specialize TOwned<TSeason>;
  Cards, One: TSeasonCardArray;
  Dir, Html, Pdf, Err, Br: String;
  Files: TStringList;
  FilesOwner: specialize TOwned<TStringList>;
  L: TStringList;
  LOwner: specialize TOwned<TStringList>;
  k, Done: Integer;
begin
  if FBusy then Exit;
  SaveCurrent;
  Br := FEnv.Browser;
  if Br = '' then
  begin
    MessageDlg('Making the emailed cards needs Microsoft Edge, Google Chrome or Chromium.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  Season := SeasonOwner.Own(TSeason.Create(FEnv.Data));
  Files := FilesOwner.Own(TStringList.Create);
  L := LOwner.Own(TStringList.Create);
  Cards := Season.EmailCards;
  if Length(Cards) = 0 then
  begin
    MessageDlg('No card goes by email this season (members away at Purim who chose '
      + '"card only").', mtInformation, [mbOK], 0);
    Exit;
  end;
  Dir := CombinePath(FEnv.OutDir, 'email');
  PrepareOutputDir(Dir);
  SetBusy(True);
  try
    Done := 0;
    SetLength(One, 1);
    for k := 0 to High(Cards) do
    begin
      Status(sb(['Making emailed card ', k + 1, ' of ',
        Length(Cards), ': ', Cards[k].Recipient]));
      One[0] := Cards[k];
      Html := CombinePath(Dir, 'card.html');
      L.Text := CardDocumentHTML(FEnv.Data, Season, FDesign,
        One, crmSingle, Dir);
      L.SaveToFile(Html);
      Pdf := sb([Cards[k].RcptHH, ' ', SafeFileName(
        Cards[k].LegalName), '.pdf']);
      if RenderHTML(Br, Html, CombinePath(Dir, Pdf), rkPDF,
        Err, 816, 1056, 1, 60, @FEnv.Wait) then Inc(Done)
      else
        Pdf := '(failed: ' + Err + ')';
      Files.Add(Pdf);
    end;
    DeleteFile(CombinePath(Dir, 'card.html'));
    uPrintouts.WriteEmailListCSV(Season, Cards, Files,
      CombinePath(Dir, 'email-list.csv'));
    Status(sb([Done, ' of ', Length(Cards), ' cards made in ',
      Dir, LineEnding,
      'email-list.csv there has each household''s email address and card file, for a mail merge.']));
  finally
    SetBusy(False);
  end;
  FEnv.OpenFile(Dir);
end;

procedure TCardsPage.LoadDesignList;
var
  L: TStringList;
  LOwner: specialize TOwned<TStringList>;
  Cur: String;
begin
  EnsureDesigns(FEnv.Data);
  Cur := FEnv.Data.GetSetting('CARDDESIGN');
  L := LOwner.Own(ListDesigns(FEnv.Data));
  if L.IndexOf(Cur) < 0 then
  begin
    if L.Count > 0 then Cur := L[0] else Cur := 'Classic';
  end;
  cbDesign.Items.Assign(L);
  if cbDesign.Items.IndexOf(Cur) < 0 then cbDesign.Items.Add(Cur);
  cbDesign.ItemIndex := cbDesign.Items.IndexOf(Cur);
  FDesign := LoadDesign(FEnv.Data, Cur);
  lblSeasonDesign.Caption :=
    sb(['(used for Purim ', FEnv.Data.Year, '; changes are saved as you go)']);
  DesignToControls;
end;

function TCardsPage.NewCheck(AForm: TScrollBox;
  const ACaption: String): TCheckBox;
begin
  Result := TCheckBox.Create(Self);
  Result.Caption := '';
  Result.OnChange := @Changed;
  AddRow(AForm, ACaption, Result);
end;

function TCardsPage.NewColor(AForm: TScrollBox; const ACaption: String): TEdit;
var
  P: TPanel;
  B: TButton;
begin
  P := TPanel.Create(Self);
  P.BevelOuter := bvNone;
  P.Height := 28;
  AddRow(AForm, ACaption, P);
  B := TButton.Create(Self);
  B.Parent := P;
  B.Align := alRight;
  B.Caption := '...';
  B.Width := 32;
  B.OnClick := @ColorButtonClick;
  Result := TEdit.Create(Self);
  Result.Parent := P;
  Result.Align := alClient;
  Result.OnChange := @Changed;
  B.Tag := PtrInt(Result);
end;

function TCardsPage.NewCombo(AForm: TScrollBox; const ACaption: String;
  const AItems: array of String): TComboBox;
var
  s: String;
begin
  Result := TComboBox.Create(Self);
  Result.Style := csDropDownList;
  for s in AItems do Result.Items.Add(s);
  Result.OnChange := @Changed;
  AddRow(AForm, ACaption, Result);
end;

function TCardsPage.NewEdit(AForm: TScrollBox; const ACaption: String): TEdit;
begin
  Result := TEdit.Create(Self);
  Result.OnChange := @Changed;
  AddRow(AForm, ACaption, Result);
end;

function TCardsPage.NewFloat(AForm: TScrollBox; const ACaption: String;
  AMin, AMax, AInc: double): TFloatSpinEdit;
begin
  Result := TFloatSpinEdit.Create(Self);
  Result.MinValue := AMin;
  Result.MaxValue := AMax;
  Result.Increment := AInc;
  Result.DecimalPlaces := 2;
  Result.OnChange := @Changed;
  AddRow(AForm, ACaption, Result);
end;

function TCardsPage.NewForm(AParent: TWinControl): TScrollBox;
begin
  Result := TScrollBox.Create(Self);
  Result.Parent := AParent;
  Result.Align := alClient;
  Result.BorderStyle := bsNone;
  Result.HorzScrollBar.Visible := False;
  Result.VertScrollBar.Tracking := True;
  Result.ChildSizing.Layout := cclLeftToRightThenTopToBottom;
  Result.ChildSizing.ControlsPerLine := 2;
  Result.ChildSizing.EnlargeHorizontal := crsHomogenousSpaceResize;
  Result.ChildSizing.HorizontalSpacing := 6;
  Result.ChildSizing.VerticalSpacing := 4;
  Result.ChildSizing.LeftRightSpacing := 6;
  Result.ChildSizing.TopBottomSpacing := 6;
end;

procedure TCardsPage.OpenHtmlClick(Sender: TObject);
var
  F: String;
begin
  F := CombinePath(FEnv.OutDir, 'card-preview.html');
  if not FileExists(F) then RenderPreview;
  if FileExists(F) then FEnv.OpenFile(F);
end;

function TCardsPage.PreviewCards(ASeason: TSeason): TSeasonCardArray;
var
  Keys: TStringArray;
  i: Integer;
begin
  Result := nil;
  SetLength(Result, 1);
  case cbPreview.ItemIndex of
    0, 1:
    begin
      Keys := ASeason.WorstCaseKeys;
      i := -1;
      if Length(Keys) > 0 then
      begin
        if (cbPreview.ItemIndex = 1) and (Length(Keys) > 1) then
          i := ASeason.CardIndex(Keys[1])
        else
          i := ASeason.CardIndex(Keys[0]);
      end;
      if i >= 0 then Result[0] := ASeason.Cards[i]
      else Result[0] := SampleCard(ASeason);
    end;
    3:
    begin
      i := ASeason.CardIndex(FPreviewKey);
      if i >= 0 then Result[0] := ASeason.Cards[i]
      else Result[0] := SampleCard(ASeason);
    end;
    else
      Result[0] := SampleCard(ASeason);
  end;
end;

procedure TCardsPage.PreviewMouseDown(Sender: TObject;
  Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  if (Button <> mbLeft) or (PreviewRect.Right <= PreviewRect.Left) then Exit;
  FDragging := True;
  FDragStart := Point(X, Y);
  FDragNow := FDragStart;
end;

procedure TCardsPage.PreviewMouseMove(Sender: TObject;
  Shift: TShiftState; X, Y: Integer);
begin
  if not FDragging then Exit;
  FDragNow := Point(X, Y);
  pbPreview.Invalidate;
end;

procedure TCardsPage.PreviewMouseUp(Sender: TObject;
  Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  R: TRect;
  sx, sy: double;
  L, T, Rr, B: Integer;
begin
  if not FDragging then Exit;
  FDragging := False;
  R := PreviewRect;
  if (Abs(X - FDragStart.X) < 12) or (Abs(Y - FDragStart.Y) < 12) then
  begin
    pbPreview.Invalidate; // a click, not a drag
    Exit;
  end;
  sx := (R.Right - R.Left) / CardWidthIn(FDesign);
  sy := (R.Bottom - R.Top) / CardHeightIn(FDesign);
  L := Max(R.Left, Min(FDragStart.X, X));
  Rr := Min(R.Right, Max(FDragStart.X, X));
  T := Max(R.Top, Min(FDragStart.Y, Y));
  B := Min(R.Bottom, Max(FDragStart.Y, Y));
  FLoading := True;
  try
    seLeft.Value := Round((L - R.Left) / sx * 20) / 20;
    seRight.Value := Round((R.Right - Rr) / sx * 20) / 20;
    seTop.Value := Round((T - R.Top) / sy * 20) / 20;
    seBottom.Value := Round((R.Bottom - B) / sy * 20) / 20;
  finally
    FLoading := False;
  end;
  ControlsToDesign;
  pbPreview.Invalidate;
  Changed(nil);
end;

procedure TCardsPage.PreviewPaint(Sender: TObject);
var
  R, Win: TRect;
  C: TCanvas;
  sx, sy: double;
begin
  C := pbPreview.Canvas;
  C.Brush.Color := clBtnShadow;
  C.FillRect(0, 0, pbPreview.Width, pbPreview.Height);
  R := PreviewRect;
  if R.Right <= R.Left then
  begin
    C.Font.Color := clWhite;
    C.TextOut(12, 12, 'The preview appears here.');
    Exit;
  end;
  C.StretchDraw(R, FPreview.Graphic);
  sx := (R.Right - R.Left) / CardWidthIn(FDesign);
  sy := (R.Bottom - R.Top) / CardHeightIn(FDesign);
  C.Brush.Style := bsClear;
  C.Pen.Color := clHighlight;
  C.Pen.Style := psDot;
  if FDragging then Win := Rect(Min(FDragStart.X, FDragNow.X),
      Min(FDragStart.Y, FDragNow.Y), Max(FDragStart.X, FDragNow.X),
      Max(FDragStart.Y, FDragNow.Y))
  else
    Win := Rect(R.Left + Round(FDesign.WinLeft * sx), R.Top +
      Round(FDesign.WinTop * sy), R.Right - Round(FDesign.WinRight * sx),
      R.Bottom - Round(FDesign.WinBottom * sy));
  C.Rectangle(Win);
  C.Pen.Style := psSolid;
  C.Brush.Style := bsSolid;
end;

function TCardsPage.PreviewRect: TRect;
var
  s: double;
  w, h: Integer;
begin
  if (FPreview.Graphic = nil) or (FPreview.Width = 0) then
    Exit(Rect(0, 0, 0, 0));
  s := Min((pbPreview.Width - 16) / FPreview.Width,
    (pbPreview.Height - 16) / FPreview.Height);
  w := Round(FPreview.Width * s);
  h := Round(FPreview.Height * s);
  Result.Left := (pbPreview.Width - w) div 2;
  Result.Top := (pbPreview.Height - h) div 2;
  Result.Right := Result.Left + w;
  Result.Bottom := Result.Top + h;
end;

procedure TCardsPage.PreviewSelect(Sender: TObject);
var
  ID: Integer;
begin
  if cbPreview.ItemIndex = 3 then
  begin
    ID := PickHousehold(FEnv.Index, 'Preview the card for which household?');
    if ID = 0 then Exit;
    FPreviewKey := 'h' + IntToStr(ID);
  end;
  RenderPreview;
end;

procedure TCardsPage.PrintAllClick(Sender: TObject);
var
  Season: TSeason;
  SeasonOwner: specialize TOwned<TSeason>;
begin
  if FBusy then Exit;
  SaveCurrent;
  Season := SeasonOwner.Own(TSeason.Create(FEnv.Data));
  if Length(Season.PrintedCards) = 0 then
  begin
    MessageDlg('There are no cards to print yet.', mtInformation, [mbOK], 0);
    Exit;
  end;
  if FEnv.Data.Stage < stComputed then
    if MessageDlg('The season has not reached "Computed" yet, so orders may still change. ' + 'Print anyway?', mtConfirmation, [mbYes, mbNo], 0) <> mrYes then Exit;
  PrintCards(Season.PrintedCards, Season, 'cards-all', chkFinal.Checked);
end;

procedure TCardsPage.PrintCards(const ACards: TSeasonCardArray;
  ASeason: TSeason; const ABase: String; AFinal: Boolean);
var
  DX, DY: double;
  Pdf: String;
  Batch: Integer;
begin
  FEnv.Offsets(DX, DY);
  SetBusy(True, sb(['Printing ', Length(ACards), ' cards to PDF...']));
  try
    // the PDF opens only after the print has been recorded
    if not FEnv.MakePDF(CardDocumentHTML(FEnv.Data, ASeason,
      FDesign, ACards, crmPrint, FEnv.OutDir, DX, DY),
      Stamped(ABase), Pdf, False) then Exit;
    if AFinal then
    begin
      Batch := NextPrintBatch(FEnv.Data);
      RecordCardsPrinted(FEnv.Data, ACards, Batch);
      Status(sb(['Printed ', Length(ACards), ' cards as final batch ',
        Batch, ': ', Pdf]));
    end
    else
      Status(sb(['Printed ', Length(ACards),
        ' cards (not marked final): ', Pdf]));
  finally
    SetBusy(False);
  end;
  FEnv.OpenFile(Pdf);
  if AFinal and (FEnv.Data.Stage < stPrinted) then
    if MessageDlg('Move the season''s stage to "Printed"?',
      mtConfirmation, [mbYes, mbNo], 0) = mrYes then
      FEnv.Data.Stage := stPrinted;
end;

procedure TCardsPage.PrintChangedClick(Sender: TObject);
var
  Season: TSeason;
  SeasonOwner: specialize TOwned<TSeason>;
  ChangedList: TSeasonCardArray;
begin
  if FBusy then Exit;
  SaveCurrent;
  Season := SeasonOwner.Own(TSeason.Create(FEnv.Data));
  ChangedList := ChangedCards(FEnv.Data, Season.PrintedCards);
  if Length(ChangedList) = 0 then
  begin
    MessageDlg('Every card matches the last cards printed as final. Nothing to reprint.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  if MessageDlg(sb([Length(ChangedList),
    ' cards are new or differ from the last final print ',
    '(a name, sender or route changed). Print them now, as final?']),
    mtConfirmation, [mbYes, mbNo], 0) <> mrYes then Exit;
  PrintCards(ChangedList, Season, 'cards-changed', True);
end;

procedure TCardsPage.PrintOneClick(Sender: TObject);
var
  ID, i: Integer;
  Season: TSeason;
  SeasonOwner: specialize TOwned<TSeason>;
  One: TSeasonCardArray;
begin
  if FBusy then Exit;
  ID := PickHousehold(FEnv.Index, 'Print the card for which household?');
  if ID = 0 then Exit;
  SaveCurrent;
  Season := SeasonOwner.Own(TSeason.Create(FEnv.Data));
  i := Season.CardIndex('h' + IntToStr(ID));
  if i < 0 then
  begin
    MessageDlg('Nobody has sent this household a gift this season, so it has no card.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  SetLength(One, 1);
  One[0] := Season.Cards[i];
  PrintCards(One, Season, 'card-' + IntToStr(ID), chkFinal.Checked);
end;

procedure TCardsPage.RefreshClick(Sender: TObject);
begin
  SaveCurrent;
  RenderPreview;
end;

procedure TCardsPage.RenderPreview;
var
  Season: TSeason;
  Cards: TSeasonCardArray;
  Dir, HtmlFile, PngFile, Err, Br: String;
  L: TStringList;
  LOwner: specialize TOwned<TStringList>;
  w, h: Integer;
  Png: TPortableNetworkGraphic;
  PngOwner: specialize TOwned<TPortableNetworkGraphic>;
  Bmp: TBitmap;
  BmpOwner: specialize TOwned<TBitmap>;
begin
  if FBusy or not FEnv.Data.IsOpen then Exit;
  ControlsToDesign;
  SetBusy(True);
  try
    Season := TSeason.Create(FEnv.Data);
    try
      Cards := PreviewCards(Season);
      Dir := FEnv.OutDir;
      HtmlFile := CombinePath(Dir, 'card-preview.html');
      PngFile := CombinePath(Dir, 'card-preview.png');
      L := LOwner.Own(TStringList.Create);
      L.Text := CardDocumentHTML(FEnv.Data, Season, FDesign,
        Cards, crmPreview, Dir);
      L.SaveToFile(HtmlFile);
      lblPreviewNote.Caption :=
        sb([Cards[0].Recipient, ' · ', Length(Cards[0].Senders),
        ' names · ', CssNum(CardWidthIn(FDesign)), ' x ',
        CssNum(CardHeightIn(FDesign)), ' in']);
    finally
      Season.Free;
    end;
    Br := FEnv.Browser;
    if Br = '' then
    begin
      FPreview.Clear;
      Status('The preview needs Microsoft Edge, Google Chrome or Chromium, which were not '
        + 'found. "Open in browser" shows the card in your web browser instead.');
      pbPreview.Invalidate;
      Exit;
    end;
    w := Round(CardWidthIn(FDesign) * 96);
    h := Round(CardHeightIn(FDesign) * 96);
    // Headless Chrome/Edge make the viewport shorter than the window (by the
    // height of the toolbar it does not draw) and at least 500 px wide, so
    // ask for a taller window and keep only the card, top left.
    if RenderHTML(Br, HtmlFile, PngFile, rkPNG, Err, w, h +
      160, 2, 60, @FEnv.Wait) then
    begin
      Png := PngOwner.Own(TPortableNetworkGraphic.Create);
      Bmp := BmpOwner.Own(TBitmap.Create);
      Png.LoadFromFile(PngFile);
      Bmp.SetSize(Min(Png.Width, w * 2), Min(Png.Height, h * 2));
      Bmp.Canvas.Draw(0, 0, Png);
      FPreview.Assign(Bmp);
      Status('');
    end
    else
      Status('The preview could not be made: ' + Err);
    pbPreview.Invalidate;
  finally
    SetBusy(False);
  end;
end;

procedure TCardsPage.SetBusy(ABusy: Boolean; const AMessage: String);
begin
  FBusy := ABusy;
  if ABusy then
  begin
    Screen.Cursor := crHourGlass;
    if AMessage <> '' then Status(AMessage);
  end
  else
    Screen.Cursor := crDefault;
  Application.ProcessMessages;
end;

procedure TCardsPage.Status(const s: String);
begin
  mmStatus.Lines.Text := s;
end;

destructor TCardsPage.Destroy;
begin
  FPreview.Free;
  inherited Destroy;
end;

end.
