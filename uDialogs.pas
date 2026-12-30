{ manot - uDialogs.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

{ ==============================================================================
   uDialogs

   The smaller data-entry windows, built in code:

   * TOrderDlg   - key in one order form: a sender (a household, or a
                   sending group such as the Sisterhood), any number of
                   recipient families, and any groups. Shows the running
                   total and the next multiple of 18 (chai).
   * TPaymentDlg - record a payment against a household.
   * TImportDlg  - review a Tally CSV before importing: column mapping,
                   matched / unmatched / already-imported / replacement rows,
                   and what to do with each.
   * TNamesDlg   - the families' names people typed on those forms: which
                   household each means, the doubtful ones first.
   * TVCardDlg   - review contact cards (.vcf) before importing: which
                   household each matches, and update / new / skip.
============================================================================== }

unit uDialogs;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, Grids, CheckLst,
  EditBtn, Dialogs, Graphics, uData, uSearch, uImport, uVCard,
  uMUtils, uGridAlign;

type
  { TOrderDlg }

  TOrderDlg = class(TForm)
  private
    btnSender: TButton;
    cbSendGroup: TComboBox;
    clbGroups: TCheckListBox;
    FData: TManotData;
    FGroupIDs: TIntArray;
    FGroupPrices: array of currency;
    FIndex: TSearchIndex;
    FSendGroupIDs: TIntArray;
    lblSender, lblTotal: TLabel;
    lbRecipients: TListBox;
    procedure AddClick(Sender: TObject);
    procedure OKClick(Sender: TObject);
    procedure Recalc(Sender: TObject);
    procedure RemoveClick(Sender: TObject);
    procedure SenderClick(Sender: TObject);

  public
    chkLate: TCheckBox;
    Groups: TIntArray;
    Recipients: TIntArray;
    SenderID: Integer;
    SendGroupID: Integer;
    constructor CreateDlg(AOwner: TComponent; AData: TManotData;
      AIndex: TSearchIndex);
    function GroupPrice(AGroupID: Integer): currency;
  end;

  { TPaymentDlg }

  TPaymentDlg = class(TForm)
  private
    FIndex: TSearchIndex;
    lblHH: TLabel;
    procedure OKClick(Sender: TObject);
    procedure PickClick(Sender: TObject);

  public
    cbMethod: TComboBox;
    dteDate: TDateEdit;
    edtAmount, edtRef: TEdit;
    HHID: Integer;
    constructor CreateDlg(AOwner: TComponent; AIndex: TSearchIndex;
      AHHID: Integer; AAmount: currency);
  end;

  { TImportDlg }

  TImportDlg = class(TForm)
  private
    FData: TManotData;
    FImp: TTallyImport;
    FIndex: TSearchIndex;
    lblSummary: TLabel;
    sgRows: TStringGrid;
    procedure AddClick(Sender: TObject);
    procedure ColumnsClick(Sender: TObject);
    procedure FillGrid;
    procedure MatchClick(Sender: TObject);
    procedure NamesClick(Sender: TObject);
    procedure NewClick(Sender: TObject);
    procedure QueryClose(Sender: TObject; var CanClose: Boolean);
    procedure ReplaceClick(Sender: TObject);
    function SelRow: Integer;
    procedure SkipClick(Sender: TObject);

  public
    chkLate: TCheckBox;
    constructor CreateDlg(AOwner: TComponent; AData: TManotData;
      AIndex: TSearchIndex; AImp: TTallyImport);
  end;

  { TNamesDlg }

  TNamesDlg = class(TForm)
  private
    FImp: TTallyImport;
    FIndex: TSearchIndex;
    FItems: array of record Row, Item: Integer;  // Rows[Row].Typed[Item]
      end;
    lblSummary: TLabel;
    sgNames: TStringGrid;
    procedure AcceptClick(Sender: TObject);
    procedure FillGrid;
    procedure LeaveOutClick(Sender: TObject);
    procedure MatchClick(Sender: TObject);
    function SelItem: Integer;
    procedure Settle(AItem: Integer; const AIDs: TIntArray;
      const AHow: String);

  public
    constructor CreateDlg(AOwner: TComponent; AIndex: TSearchIndex;
      AImp: TTallyImport);
  end;

  { TVCardDlg }

  TVCardDlg = class(TForm)
  private
    FImp: TVCardImport;
    FIndex: TSearchIndex;
    lblSummary: TLabel;
    sgRows: TStringGrid;
    procedure FillGrid;
    procedure MatchClick(Sender: TObject);
    procedure NewClick(Sender: TObject);
    function SelRows: TIntArray;
    procedure SkipClick(Sender: TObject);
    procedure UpdateClick(Sender: TObject);

  public
    constructor CreateDlg(AOwner: TComponent; AIndex: TSearchIndex;
      AImp: TVCardImport);
  end;

function ChaiCeiling(AValue: currency): currency;

implementation

uses
  uDBF, uPicker, uRowMenu, Dbf;

function ChaiCeiling(AValue: currency): currency;
var
  n: int64;
begin
  if AValue <= 0 then Exit(0);
  n := Trunc(AValue / 18);
  if n * 18 < AValue then Inc(n);
  Result := n * 18;
end;

// The form that should own (and free) a control placed on AParent.
function OwnerOf(AParent: TWinControl): TComponent;
begin
  if AParent is TCustomForm then Exit(AParent);
  Result := GetParentForm(AParent);
  if Result = nil then Result := AParent;
end;

// Places a newly aligned control AFTER its earlier siblings: below the
// earlier alTop/alBottom ones, right of the earlier alLeft ones, and left of
// the earlier alRight ones (so buttons read [Save] [Cancel]). Without this
// the LCL stacks each new control in front of the previous ones.
var
  GPlaceSeq: Integer = 0;

procedure PlaceLast(AControl: TControl);
begin
  // Strictly increasing positions; equal ones would be ordered arbitrarily.
  Inc(GPlaceSeq);
  case AControl.Align of
    alTop, alBottom: AControl.Top := 100000 + GPlaceSeq;
    alLeft: AControl.Left := 100000 + GPlaceSeq;
    alRight: AControl.Left := 50000 - GPlaceSeq;
  end;
end;

function MakeButton(AParent: TWinControl; const ACaption: String;
  AAlign: TAlign; AWidth: Integer; AOnClick: TNotifyEvent): TButton;
begin
  Result := TButton.Create(OwnerOf(AParent));
  Result.Parent := AParent;
  Result.Caption := ACaption;
  Result.Align := AAlign;
  Result.Width := AWidth;
  Result.BorderSpacing.Around := 4;
  Result.OnClick := AOnClick;
  PlaceLast(Result);
end;

function MakeLabel(AParent: TWinControl; const ACaption: String;
  AAlign: TAlign): TLabel;
begin
  Result := TLabel.Create(OwnerOf(AParent));
  Result.Parent := AParent;
  Result.Caption := ACaption;
  Result.Align := AAlign;
  Result.BorderSpacing.Around := 4;
  Result.Layout := tlCenter;
  // Names such as "Cohen, David & Sarah": show '&' as itself, not as a
  // keyboard-accelerator marker.
  Result.ShowAccelChar := False;
  PlaceLast(Result);
end;

function MakePanel(AParent: TWinControl; AAlign: TAlign;
  ASize: Integer): TPanel;
begin
  Result := TPanel.Create(OwnerOf(AParent));
  Result.Parent := AParent;
  Result.Align := AAlign;
  Result.BevelOuter := bvNone;
  if AAlign in [alTop, alBottom] then
    Result.Height := ASize else Result.Width := ASize;
  PlaceLast(Result);
end;

{ TOrderDlg }

constructor TOrderDlg.CreateDlg(AOwner: TComponent; AData: TManotData;
  AIndex: TSearchIndex);
var
  pnlSender, pnlBottom, pnlLeft, pnlRight, pnlRecButtons: TPanel;
  G: TDbf;
  GOwner: specialize TOwned<TDbf>;
  btn: TButton;
begin
  inherited CreateNew(AOwner);
  FData := AData;
  FIndex := AIndex;
  Caption := 'New order';
  Position := poOwnerFormCenter;
  Width := 900;
  Height := 560;

  pnlSender := MakePanel(Self, alTop, 40);
  MakeLabel(pnlSender, 'From:', alLeft);
  btnSender := MakeButton(pnlSender, 'Choose household...',
    alLeft, 170, @SenderClick);
  lblSender := MakeLabel(pnlSender, '(no sender yet)', alLeft);
  cbSendGroup := TComboBox.Create(Self);
  cbSendGroup.Parent := pnlSender;
  cbSendGroup.Align := alRight;
  cbSendGroup.Width := 260;
  cbSendGroup.Style := csDropDownList;
  cbSendGroup.BorderSpacing.Around := 6;
  cbSendGroup.OnChange := @Recalc;
  PlaceLast(cbSendGroup);
  MakeLabel(pnlSender, 'or a group sends:', alRight);

  pnlBottom := MakePanel(Self, alBottom, 48);
  btn := MakeButton(pnlBottom, 'Cancel', alRight, 90, nil);
  btn.ModalResult := mrCancel;
  btn.Cancel := True;
  btn := MakeButton(pnlBottom, 'Save order', alRight, 110, @OKClick);
  chkLate := TCheckBox.Create(Self);
  chkLate.Parent := pnlBottom;
  chkLate.Align := alLeft;
  chkLate.Caption := 'Late order (after the deadline)';
  chkLate.BorderSpacing.Around := 8;
  PlaceLast(chkLate);
  lblTotal := MakeLabel(pnlBottom, '', alClient);
  lblTotal.Font.Style := [fsBold];

  pnlRight := MakePanel(Self, alRight, 340);
  MakeLabel(pnlRight, 'Groups:', alTop);
  clbGroups := TCheckListBox.Create(Self);
  clbGroups.Parent := pnlRight;
  clbGroups.Align := alClient;
  clbGroups.BorderSpacing.Around := 4;
  clbGroups.OnClickCheck := @Recalc;

  pnlLeft := MakePanel(Self, alClient, 0);
  MakeLabel(pnlLeft, 'To these families:', alTop);
  pnlRecButtons := MakePanel(pnlLeft, alBottom, 40);
  MakeButton(pnlRecButtons, 'Add families...', alLeft, 140, @AddClick);
  MakeButton(pnlRecButtons, 'Remove', alLeft, 100, @RemoveClick);
  lbRecipients := TListBox.Create(Self);
  lbRecipients.Parent := pnlLeft;
  lbRecipients.Align := alClient;
  lbRecipients.BorderSpacing.Around := 4;
  TRowMenu.CreateFor(lbRecipients).AddCommand('Remove', @RemoveClick);

  // Groups: receiving groups go in the list; sending groups in the combo.
  FGroupIDs := nil;
  FSendGroupIDs := nil;
  cbSendGroup.Items.Add('(none)');
  IntArrayAdd(FSendGroupIDs, 0);
  G := GOwner.Own(FData.OpenReader(tbGroups));
  while not G.EOF do
  begin
    IntArrayAdd(FGroupIDs, G.FieldByName('ID').AsInteger);
    SetLength(FGroupPrices, Length(FGroupIDs));
    FGroupPrices[High(FGroupPrices)] :=
      RoundCents(G.FieldByName('PRICE').AsFloat);
    clbGroups.Items.Add(G.FieldByName('NAME').AsString + ' (' +
      MoneyStr(FGroupPrices[High(FGroupPrices)], FData.CurrencySymbol) + ')');
    if G.FieldByName('CANSEND').AsBoolean then
    begin
      cbSendGroup.Items.Add(G.FieldByName('NAME').AsString);
      IntArrayAdd(FSendGroupIDs, G.FieldByName('ID').AsInteger);
    end;
    G.Next;
  end;
  cbSendGroup.ItemIndex := 0;
  Recalc(nil);
end;

procedure TOrderDlg.AddClick(Sender: TObject);
var
  Picked: TIntArray;
  k: Integer;
begin
  Picked := PickHouseholds(FIndex, 'Send to which families?');
  for k := 0 to High(Picked) do
    if not IntArrayContains(Recipients, Picked[k]) and
      (Picked[k] <> SenderID) then
    begin
      IntArrayAdd(Recipients, Picked[k]);
      lbRecipients.Items.Add(FIndex.DisplayOf(Picked[k]));
    end;
  Recalc(nil);
end;

function TOrderDlg.GroupPrice(AGroupID: Integer): currency;
var
  k: Integer;
begin
  for k := 0 to High(FGroupIDs) do if FGroupIDs[k] = AGroupID then
      Exit(FGroupPrices[k]);
  Result := 0;
end;

procedure TOrderDlg.OKClick(Sender: TObject);
var
  k: Integer;
begin
  if (SenderID = 0) and (SendGroupID = 0) then
  begin
    MessageDlg('Choose who is sending first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  Groups := nil;
  for k := 0 to clbGroups.Count - 1 do if clbGroups.Checked[k] then
      IntArrayAdd(Groups, FGroupIDs[k]);
  if (Length(Recipients) = 0) and (Length(Groups) = 0) then
  begin
    MessageDlg('Add at least one family or group.', mtInformation, [mbOK], 0);
    Exit;
  end;
  ModalResult := mrOk;
end;

procedure TOrderDlg.Recalc(Sender: TObject);
var
  Total: currency;
  k: Integer;
  Sym: String;
begin
  if cbSendGroup.ItemIndex > 0 then
  begin
    SendGroupID := FSendGroupIDs[cbSendGroup.ItemIndex];
    SenderID := 0;
    lblSender.Caption := '(sent by the group)';
  end
  else
    SendGroupID := 0;
  Sym := FData.CurrencySymbol;
  Total := Length(Recipients) * FData.GetMoney('PRICEEACH');
  for k := 0 to clbGroups.Count - 1 do if clbGroups.Checked[k] then
      Total := Total + FGroupPrices[k];
  if SendGroupID <> 0 then lblTotal.Caption :=
      Format('%d families, group-sent (no charge)', [Length(Recipients)])
  else if FData.GetBool('ROUNDCHAI') and (Total > 0) and
    (ChaiCeiling(Total) <> Total) then
    lblTotal.Caption := Format('%d families: %s   (next multiple of 18: %s)',
      [Length(Recipients), MoneyStr(Total, Sym),
      MoneyStr(ChaiCeiling(Total), Sym)])
  else
    lblTotal.Caption := Format('%d families: %s',
      [Length(Recipients), MoneyStr(Total, Sym)]);
end;

procedure TOrderDlg.RemoveClick(Sender: TObject);
var
  i, k: Integer;
begin
  i := lbRecipients.ItemIndex;
  if i < 0 then Exit;
  lbRecipients.Items.Delete(i);
  for k := i to High(Recipients) - 1 do Recipients[k] := Recipients[k + 1];
  SetLength(Recipients, Length(Recipients) - 1);
  Recalc(nil);
end;

procedure TOrderDlg.SenderClick(Sender: TObject);
var
  id: Integer;
begin
  id := PickHousehold(FIndex, 'Who is sending?');
  if id = 0 then Exit;
  SenderID := id;
  lblSender.Caption := FIndex.DisplayOf(id);
  cbSendGroup.ItemIndex := 0;
  Recalc(nil);
end;

{ TPaymentDlg }

constructor TPaymentDlg.CreateDlg(AOwner: TComponent;
  AIndex: TSearchIndex; AHHID: Integer; AAmount: currency);
var
  pnl: TPanel;
  btn: TButton;

  function Row(const ACaption: String): TPanel;
  begin
    Result := MakePanel(Self, alTop, 36);
    MakeLabel(Result, ACaption, alLeft).Width := 110;
  end;

begin
  inherited CreateNew(AOwner);
  FIndex := AIndex;
  HHID := AHHID;
  Caption := 'Record a payment';
  Position := poOwnerFormCenter;
  Width := 560;
  Height := 260;
  BorderIcons := [biSystemMenu];

  pnl := Row('Household:');
  MakeButton(pnl, 'Choose...', alRight, 100, @PickClick);
  lblHH := MakeLabel(pnl, '', alClient);
  if HHID <> 0 then lblHH.Caption :=
      FIndex.DisplayOf(HHID) else lblHH.Caption := '(choose)';

  pnl := Row('Amount:');
  edtAmount := TEdit.Create(Self);
  edtAmount.Parent := pnl;
  edtAmount.Align := alLeft;
  edtAmount.Width := 120;
  edtAmount.BorderSpacing.Around := 4;
  PlaceLast(edtAmount);
  if AAmount > 0 then edtAmount.Text := FormatFloat('0.00', AAmount);

  pnl := Row('Method:');
  cbMethod := TComboBox.Create(Self);
  cbMethod.Parent := pnl;
  cbMethod.Align := alLeft;
  cbMethod.Width := 200;
  cbMethod.BorderSpacing.Around := 4;
  PlaceLast(cbMethod);
  cbMethod.Items.CommaText :=
    'Check,Cash,Zelle,PayPal,"Card (synagogue site)",Venmo,Other';
  cbMethod.ItemIndex := 0;

  pnl := Row('Check # / ref:');
  edtRef := TEdit.Create(Self);
  edtRef.Parent := pnl;
  edtRef.Align := alClient;
  edtRef.BorderSpacing.Around := 4;

  pnl := Row('Date:');
  dteDate := TDateEdit.Create(Self);
  dteDate.Parent := pnl;
  dteDate.Align := alLeft;
  dteDate.Width := 150;
  dteDate.BorderSpacing.Around := 4;
  PlaceLast(dteDate);
  dteDate.Date := Date;

  pnl := MakePanel(Self, alBottom, 44);
  btn := MakeButton(pnl, 'Cancel', alRight, 90, nil);
  btn.ModalResult := mrCancel;
  btn.Cancel := True;
  btn := MakeButton(pnl, 'Save', alRight, 90, @OKClick);
  btn.Default := True;
end;

procedure TPaymentDlg.OKClick(Sender: TObject);
begin
  if HHID = 0 then
  begin
    MessageDlg('Choose the household first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  if ParseMoney(edtAmount.Text, 0) = 0 then
  begin
    MessageDlg('Enter the amount.', mtInformation, [mbOK], 0);
    Exit;
  end;
  ModalResult := mrOk;
end;

procedure TPaymentDlg.PickClick(Sender: TObject);
var
  id: Integer;
begin
  id := PickHousehold(FIndex, 'Payment from which household?');
  if id = 0 then Exit;
  HHID := id;
  lblHH.Caption := FIndex.DisplayOf(id);
end;

{ TImportDlg }

function ActionCaption(A: char): String;
begin
  case A of
    'A': Result := 'Add';
    'R': Result := 'Replace';
    'N': Result := 'New + add';
    else
      Result := 'Skip';
  end;
end;

constructor TImportDlg.CreateDlg(AOwner: TComponent; AData: TManotData;
  AIndex: TSearchIndex; AImp: TTallyImport);
var
  pnlTop, pnlBottom, pnlButtons: TPanel;
  btn: TButton;
  RowMenu: TRowMenu;
begin
  inherited CreateNew(AOwner);
  FData := AData;
  FIndex := AIndex;
  FImp := AImp;
  Caption := 'Import order forms: ' + ExtractFileName(AImp.FileName);
  Position := poOwnerFormCenter;
  Width := 1100;
  Height := 620;

  pnlTop := MakePanel(Self, alTop, 40);
  MakeButton(pnlTop, 'Columns...', alRight, 110, @ColumnsClick);
  lblSummary := MakeLabel(pnlTop, '', alClient);

  pnlButtons := MakePanel(Self, alBottom, 40);
  MakeButton(pnlButtons, 'Match household...', alLeft, 160, @MatchClick);
  MakeButton(pnlButtons, 'New household', alLeft, 130, @NewClick);
  MakeButton(pnlButtons, 'Add', alLeft, 70, @AddClick);
  MakeButton(pnlButtons, 'Replace earlier', alLeft, 130, @ReplaceClick);
  MakeButton(pnlButtons, 'Skip', alLeft, 70, @SkipClick);
  MakeButton(pnlButtons, 'Typed names...', alLeft, 150, @NamesClick);
  OnCloseQuery := @QueryClose;

  pnlBottom := MakePanel(Self, alBottom, 48);
  btn := MakeButton(pnlBottom, 'Cancel', alRight, 90, nil);
  btn.ModalResult := mrCancel;
  btn.Cancel := True;
  btn := MakeButton(pnlBottom, 'Import', alRight, 100, nil);
  btn.ModalResult := mrOk;
  chkLate := TCheckBox.Create(Self);
  chkLate.Parent := pnlBottom;
  chkLate.Align := alLeft;
  chkLate.Caption := 'Mark these as late orders';
  chkLate.BorderSpacing.Around := 8;
  PlaceLast(chkLate);

  sgRows := TStringGrid.Create(Self);
  sgRows.Parent := Self;
  sgRows.Align := alClient;
  sgRows.BorderSpacing.Around := 4;
  sgRows.FixedCols := 0;
  sgRows.ColCount := 9;
  sgRows.Options := sgRows.Options + [goRowSelect, goColSizing];
  sgRows.Cells[0, 0] := 'Row';
  sgRows.Cells[1, 0] := 'Status';
  sgRows.Cells[2, 0] := 'Will';
  sgRows.Cells[3, 0] := 'Household';
  sgRows.Cells[4, 0] := 'Name on form';
  sgRows.Cells[5, 0] := 'Families';
  sgRows.Cells[6, 0] := 'Groups';
  sgRows.Cells[7, 0] := 'Submitted';
  sgRows.Cells[8, 0] := 'Notes';
  sgRows.ColWidths[0] := 45;
  AlignNumberCells(sgRows, [0]);  // the row number on the right
  sgRows.ColWidths[1] := 120;
  sgRows.ColWidths[2] := 70;
  sgRows.ColWidths[3] := 230;
  sgRows.ColWidths[4] := 160;
  sgRows.ColWidths[5] := 65;
  sgRows.ColWidths[6] := 60;
  sgRows.ColWidths[7] := 130;
  sgRows.ColWidths[8] := 300;
  RowMenu := TRowMenu.CreateFor(sgRows);
  RowMenu.AddCommand('Match household...', @MatchClick);
  RowMenu.AddCommand('New household', @NewClick);
  RowMenu.AddCommand('Add', @AddClick);
  RowMenu.AddCommand('Replace earlier', @ReplaceClick);
  RowMenu.AddCommand('Skip', @SkipClick);
  RowMenu.AddCommand('Typed names...', @NamesClick);
  RowMenu.DoubleClick(@MatchClick);
  FillGrid;
end;

procedure TImportDlg.AddClick(Sender: TObject);
var
  r: Integer;
begin
  r := SelRow;
  if r < 0 then Exit;
  if FImp.Rows[r].SenderID = 0 then
  begin
    MessageDlg('Match the household first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  FImp.Rows[r].Action := 'A';
  FillGrid;
end;

procedure TImportDlg.ColumnsClick(Sender: TObject);
var
  Dlg: TForm;
  DlgOwner: specialize TOwned<TForm>;
  Combos: array[TImportField] of TComboBox;
  f: TImportField;
  pnl: TPanel;
  btn: TButton;
begin
  Dlg := DlgOwner.Own(TForm.CreateNew(Self));
  Dlg.Caption := 'Which column holds what?';
  Dlg.Position := poOwnerFormCenter;
  Dlg.Width := 640;
  Dlg.Height := 470;
  for f := Low(TImportField) to High(TImportField) do
  begin
    pnl := MakePanel(Dlg, alTop, 36);
    MakeLabel(pnl, IMPORT_FIELD_CAPTIONS[f], alLeft).Width := 240;
    Combos[f] := TComboBox.Create(Dlg);
    Combos[f].Parent := pnl;
    Combos[f].Align := alClient;
    Combos[f].Style := csDropDownList;
    Combos[f].BorderSpacing.Around := 4;
    PlaceLast(Combos[f]);
    Combos[f].Items.Add('(not on the form)');
    Combos[f].Items.AddStrings(FImp.Headers);
    Combos[f].ItemIndex := FImp.Map[f] + 1;
  end;
  pnl := MakePanel(Dlg, alBottom, 44);
  btn := MakeButton(pnl, 'Cancel', alRight, 90, nil);
  btn.ModalResult := mrCancel;
  btn := MakeButton(pnl, 'OK', alRight, 90, nil);
  btn.ModalResult := mrOk;
  if Dlg.ShowModal = mrOk then
  begin
    for f := Low(TImportField) to High(TImportField) do
      FImp.Map[f] := Combos[f].ItemIndex - 1;
    FImp.SaveMap;
    FImp.Analyze;
    FillGrid;
  end;
end;

procedure TImportDlg.FillGrid;
var
  k, nAct: Integer;
  s: String;
begin
  sgRows.RowCount := Length(FImp.Rows) + 1;
  nAct := 0;
  for k := 0 to High(FImp.Rows) do with FImp.Rows[k] do
    begin
      sgRows.Cells[0, k + 1] := IntToStr(Row);
      sgRows.Cells[1, k + 1] := IMPORT_STATUS_CAPTIONS[Status];
      sgRows.Cells[2, k + 1] := ActionCaption(Action);
      if Action = 'N' then sgRows.Cells[3, k + 1] := '(new) ' + Name
      else if SenderID <> 0 then sgRows.Cells[3, k + 1] :=
          FIndex.DisplayOf(SenderID)
      else
        sgRows.Cells[3, k + 1] := '';
      sgRows.Cells[4, k + 1] := Name;
      sgRows.Cells[5, k + 1] := IntToStr(Length(FImp.AllRecipients(k)));
      sgRows.Cells[6, k + 1] := IntToStr(Length(Groups));
      if Submitted <> 0 then sgRows.Cells[7, k + 1] :=
          FormatDateTime('yyyy-mm-dd hh:nn', Submitted)
      else
        sgRows.Cells[7, k + 1] := '';
      sgRows.Cells[8, k + 1] := Note;
      if (FImp.Unsettled(k) > 0) and (Status <> isDuplicate) then
      begin
        s := Plural(FImp.Unsettled(k), 'typed name', 'typed names') +
          ' to check';
        if Note <> '' then s := s + '; ' + Note;
        sgRows.Cells[8, k + 1] := s;
      end;
      if Action in ['A', 'R', 'N'] then Inc(nAct);
    end;
  lblSummary.Caption := Format('%d form(s) in the file; %d will be imported. '
    + 'Select a row and use the buttons below to change what happens to it.',
    [Length(FImp.Rows), nAct]);
  if FImp.UnsettledInAll > 0 then lblSummary.Caption :=
      Format('%d form(s) in the file; %d will be ' +
      'imported. %s to check first: use "Typed names...".',
      [Length(FImp.Rows), nAct, Plural(FImp.UnsettledInAll,
      'typed name', 'typed names')]);
end;

procedure TImportDlg.MatchClick(Sender: TObject);
var
  r, id: Integer;
  IsNew: Boolean;
begin
  r := SelRow;
  if r < 0 then Exit;
  id := PickHouseholdOrNew(FIndex, 'Which household sent this form?',
    FImp.Rows[r].Name, IsNew);
  if IsNew then
  begin
    FImp.Rows[r].SenderID := 0;
    FImp.Rows[r].Action := 'N';
  end
  else if id <> 0 then
  begin
    FImp.Rows[r].SenderID := id;
    FImp.Rows[r].MatchHow := 'by volunteer';
    if FImp.Rows[r].Status = isReplacement then FImp.Rows[r].Action := 'R'
    else
    begin
      FImp.Rows[r].Action := 'A';
      if FImp.Rows[r].Status = isUnmatched then
        FImp.Rows[r].Status := isMatched;
    end;
  end;
  FillGrid;
end;

procedure TImportDlg.NamesClick(Sender: TObject);
var
  Dlg: TNamesDlg;
  DlgOwner: specialize TOwned<TNamesDlg>;
begin
  Dlg := DlgOwner.Own(TNamesDlg.CreateDlg(Self, FIndex, FImp));
  if Length(Dlg.FItems) = 0 then
    MessageDlg('Nobody typed a family''s name on these forms.',
      mtInformation, [mbOK], 0)
  else
    Dlg.ShowModal;
  FillGrid;
end;

procedure TImportDlg.NewClick(Sender: TObject);
var
  r: Integer;
begin
  r := SelRow;
  if r < 0 then Exit;
  if FImp.Rows[r].Name = '' then
  begin
    MessageDlg('This form has no name to create a household from.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  FImp.Rows[r].Action := 'N';
  FillGrid;
end;

// A form is imported only once, so a name left behind would be easy to miss.
procedure TImportDlg.QueryClose(Sender: TObject; var CanClose: Boolean);
begin
  if (ModalResult <> mrOk) or (FImp.UnsettledInAll = 0) then Exit;
  CanClose := MessageDlg(Plural(FImp.UnsettledInAll, 'typed name is',
    'typed names are') + ' not matched to a family yet. No order will be ' +
    'added for them.' + LineEnding + LineEnding + 'Import without them?',
    mtWarning, [mbYes, mbNo], 0, mbNo) = mrYes;
  if not CanClose then ModalResult := mrNone;
end;

procedure TImportDlg.ReplaceClick(Sender: TObject);
var
  r: Integer;
begin
  r := SelRow;
  if r < 0 then Exit;
  if FImp.Rows[r].SenderID = 0 then
  begin
    MessageDlg('Match the household first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  if FImp.Rows[r].RespID = '' then
  begin
    MessageDlg('This form has no Respondent ID, so there is no earlier form to replace.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  FImp.Rows[r].Action := 'R';
  FillGrid;
end;

function TImportDlg.SelRow: Integer;
begin
  Result := sgRows.Row - 1;
  if (Result < 0) or (Result > High(FImp.Rows)) then Result := -1;
end;

procedure TImportDlg.SkipClick(Sender: TObject);
var
  r: Integer;
begin
  r := SelRow;
  if r < 0 then Exit;
  FImp.Rows[r].Action := 'S';
  FillGrid;
end;

{ ---------------------------------------------------------------------------
  TNamesDlg
  --------------------------------------------------------------------------- }

constructor TNamesDlg.CreateDlg(AOwner: TComponent; AIndex: TSearchIndex;
  AImp: TTallyImport);
var
  pnlTop, pnlBottom: TPanel;
  btn: TButton;
  r, k: Integer;
  Pass: Boolean;
  RowMenu: TRowMenu;
const
  HEADS: array[0..4] of String =
    ('Row', 'From', 'Typed on the form', 'Household', 'Notes');
  WIDTHS: array[0..4] of Integer = (45, 150, 210, 340, 300);
begin
  inherited CreateNew(AOwner);
  FIndex := AIndex;
  FImp := AImp;
  Caption := 'Families'' names typed on the forms';
  Position := poOwnerFormCenter;
  Width := 1080;
  Height := 560;

  pnlTop := MakePanel(Self, alTop, 52);
  lblSummary := MakeLabel(pnlTop, '', alClient);
  lblSummary.WordWrap := True;

  pnlBottom := MakePanel(Self, alBottom, 44);
  MakeButton(pnlBottom, 'Yes, that family', alLeft, 160, @AcceptClick);
  MakeButton(pnlBottom, 'Choose...', alLeft, 110, @MatchClick);
  MakeButton(pnlBottom, 'Leave out', alLeft, 110, @LeaveOutClick);
  btn := MakeButton(pnlBottom, 'Close', alRight, 90, nil);
  btn.ModalResult := mrOk;
  btn.Cancel := True;

  sgNames := TStringGrid.Create(Self);
  sgNames.Parent := Self;
  sgNames.Align := alClient;
  sgNames.BorderSpacing.Around := 4;
  sgNames.FixedCols := 0;
  sgNames.ColCount := Length(HEADS);
  sgNames.Options := sgNames.Options + [goRowSelect, goColSizing];
  for k := 0 to High(HEADS) do
  begin
    sgNames.Cells[k, 0] := HEADS[k];
    sgNames.ColWidths[k] := WIDTHS[k];
  end;
  AlignNumberCells(sgNames, [0]);  // the row number on the right
  RowMenu := TRowMenu.CreateFor(sgNames);
  RowMenu.AddCommand('Yes, that family', @AcceptClick);
  RowMenu.AddCommand('Choose...', @MatchClick);
  RowMenu.AddCommand('Leave out', @LeaveOutClick);
  RowMenu.DoubleClick(@MatchClick);

  // Those to check first. The order then stays, so nothing moves about.
  for Pass in boolean do for r := 0 to High(FImp.Rows) do
      if FImp.Rows[r].Status <> isDuplicate then
        for k := 0 to High(FImp.Rows[r].Typed) do
          if FImp.Rows[r].Typed[k].Settled = Pass then
          begin
            SetLength(FItems, Length(FItems) + 1);
            FItems[High(FItems)].Row := r;
            FItems[High(FItems)].Item := k;
          end;
  FillGrid;
end;

procedure TNamesDlg.AcceptClick(Sender: TObject);
var
  i, id: Integer;
  IDs: TIntArray;
begin
  i := SelItem;
  if i < 0 then Exit;
  with FImp.Rows[FItems[i].Row].Typed[FItems[i].Item] do
  begin
    if Settled then Exit;
    id := Suggest;
  end;
  if id = 0 then
  begin
    MessageDlg('No one family is suggested for this name. Use Choose... to pick it.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  IDs := nil;
  IntArrayAdd(IDs, id);
  Settle(i, IDs, 'confirmed');
end;

procedure TNamesDlg.FillGrid;
var
  i, k, n: Integer;
  s: String;
begin
  sgNames.RowCount := Length(FItems) + 1;
  n := 0;
  for i := 0 to High(FItems) do
    with FImp.Rows[FItems[i].Row].Typed[FItems[i].Item] do
    begin
      sgNames.Cells[0, i + 1] := IntToStr(FImp.Rows[FItems[i].Row].Row);
      sgNames.Cells[1, i + 1] := FImp.Rows[FItems[i].Row].Name;
      sgNames.Cells[2, i + 1] := Text;
      s := '';
      if Settled then
      begin
        for k := 0 to High(IDs) do
        begin
          if k > 0 then s := s + '; ';
          s := s + FIndex.DisplayOf(IDs[k]);
        end;
        if s = '' then s := '(left out)';
      end
      else
      begin
        Inc(n);
        if Suggest <> 0 then s := FIndex.DisplayOf(Suggest) + ' ?'
        else
          s := '?';
      end;
      sgNames.Cells[3, i + 1] := s;
      sgNames.Cells[4, i + 1] := How;
    end;
  if n = 0 then lblSummary.Caption :=
      'Every name is settled. Choose... changes one.'
  else
    lblSummary.Caption := Plural(n, 'name', 'names') +
      ' to check, marked with a "?". Accept the family shown, if any, ' +
      'or choose; where someone typed several families on one line, choose ' +
      'them all.';
end;

procedure TNamesDlg.LeaveOutClick(Sender: TObject);
begin
  if SelItem >= 0 then Settle(SelItem, nil, 'left out');
end;

procedure TNamesDlg.MatchClick(Sender: TObject);
var
  i: Integer;
  Picked: TIntArray;
begin
  i := SelItem;
  if i < 0 then Exit;
  with FImp.Rows[FItems[i].Row].Typed[FItems[i].Item] do
    Picked := PickHouseholds(FIndex, 'Who is "' + Text + '"?', Query);
  if Length(Picked) > 0 then Settle(i, Picked, 'by volunteer');
end;

function TNamesDlg.SelItem: Integer;
begin
  Result := sgNames.Row - 1;
  if (Result < 0) or (Result > High(FItems)) then Result := -1;
end;

// Then moves on to the next name to check.
procedure TNamesDlg.Settle(AItem: Integer; const AIDs: TIntArray;
  const AHow: String);
var
  i, k: Integer;
begin
  with FImp.Rows[FItems[AItem].Row].Typed[FItems[AItem].Item] do
  begin
    IDs := AIDs;
    How := AHow;
    Settled := True;
  end;
  FillGrid;
  for k := 1 to High(FItems) do
  begin
    i := (AItem + k) mod Length(FItems);
    if not FImp.Rows[FItems[i].Row].Typed[FItems[i].Item].Settled then
    begin
      sgNames.Row := i + 1;
      Exit;
    end;
  end;
end;

function VCardActionCaption(A: char): String;
begin
  case A of
    'U': Result := 'Update';
    'N': Result := 'New';
    else
      Result := 'Skip';
  end;
end;

{ ---------------------------------------------------------------------------
  TVCardDlg
  --------------------------------------------------------------------------- }

constructor TVCardDlg.CreateDlg(AOwner: TComponent; AIndex: TSearchIndex;
  AImp: TVCardImport);
var
  pnlTop, pnlBottom, pnlButtons: TPanel;
  btn: TButton;
  k: Integer;
  RowMenu: TRowMenu;
const
  HEADS: array[0..7] of String =
    ('#', 'Status', 'Will', 'Household', 'Contact', 'Email',
    'Phone', 'Notes');
  WIDTHS: array[0..7] of Integer = (35, 70, 70, 220, 200, 190, 120, 330);
begin
  inherited CreateNew(AOwner);
  FIndex := AIndex;
  FImp := AImp;
  Caption := 'Import contacts: ' + ExtractFileName(AImp.FileName);
  Position := poOwnerFormCenter;
  Width := 1180;
  Height := 600;

  pnlTop := MakePanel(Self, alTop, 52);
  lblSummary := MakeLabel(pnlTop, '', alClient);
  lblSummary.WordWrap := True;

  pnlButtons := MakePanel(Self, alBottom, 40);
  MakeButton(pnlButtons, 'Match household...', alLeft, 160, @MatchClick);
  MakeButton(pnlButtons, 'New household', alLeft, 130, @NewClick);
  MakeButton(pnlButtons, 'Update', alLeft, 90, @UpdateClick);
  MakeButton(pnlButtons, 'Skip', alLeft, 70, @SkipClick);

  pnlBottom := MakePanel(Self, alBottom, 48);
  btn := MakeButton(pnlBottom, 'Cancel', alRight, 90, nil);
  btn.ModalResult := mrCancel;
  btn.Cancel := True;
  btn := MakeButton(pnlBottom, 'Import', alRight, 100, nil);
  btn.ModalResult := mrOk;
  MakeLabel(pnlBottom,
    'Update only adds what a household is missing; nothing is overwritten.',
    alClient).Font.Color := clGrayText;

  sgRows := TStringGrid.Create(Self);
  sgRows.Parent := Self;
  sgRows.Align := alClient;
  sgRows.BorderSpacing.Around := 4;
  sgRows.FixedCols := 0;
  sgRows.ColCount := Length(HEADS);
  sgRows.Options := sgRows.Options + [goRowSelect, goColSizing, goRangeSelect];
  RowMenu := TRowMenu.CreateFor(sgRows);
  RowMenu.AddCommand('Match household...', @MatchClick);
  RowMenu.AddCommand('New household', @NewClick);
  RowMenu.AddCommand('Update', @UpdateClick);
  RowMenu.AddCommand('Skip', @SkipClick);
  RowMenu.DoubleClick(@MatchClick);
  for k := 0 to High(HEADS) do
  begin
    sgRows.Cells[k, 0] := HEADS[k];
    sgRows.ColWidths[k] := WIDTHS[k];
  end;
  AlignNumberCells(sgRows, [0]);  // the row number on the right
  FillGrid;
end;

procedure TVCardDlg.FillGrid;
var
  k, nU, nN, nS: Integer;
  C: TVCard;
begin
  sgRows.RowCount := Length(FImp.Rows) + 1;
  nU := 0;
  nN := 0;
  nS := 0;
  for k := 0 to High(FImp.Rows) do
  begin
    C := FImp.Rows[k].Card;
    sgRows.Cells[0, k + 1] := IntToStr(k + 1);
    sgRows.Cells[1, k + 1] := VCARD_STATUS_CAPTIONS[FImp.Rows[k].Status];
    sgRows.Cells[2, k + 1] := VCardActionCaption(FImp.Rows[k].Action);
    if FImp.Rows[k].HHID > 0 then sgRows.Cells[3, k + 1] :=
        FIndex.DisplayOf(FImp.Rows[k].HHID) + ' (by ' +
        FImp.Rows[k].MatchHow + ')'
    else
      sgRows.Cells[3, k + 1] := '';
    sgRows.Cells[4, k + 1] := DisplayName(C);
    if Length(C.Emails) > 0 then sgRows.Cells[5, k + 1] :=
        C.Emails[0] else sgRows.Cells[5, k + 1] := '';
    if Length(C.Tels) > 0 then sgRows.Cells[6, k + 1] :=
        C.Tels[0].Number else sgRows.Cells[6, k + 1] := '';
    sgRows.Cells[7, k + 1] := FImp.Rows[k].Notes;
    case FImp.Rows[k].Action of
      'U': Inc(nU);
      'N': Inc(nN);
      else
        Inc(nS);
    end;
  end;
  lblSummary.Caption := Plural(Length(FImp.Rows), 'contact', 'contacts') +
    ': ' + Plural(nU, 'will update a household', 'will update households') +
    ', ' + Plural(nN, 'will become a new household',
    'will become new households') + ', ' + IntToStr(nS) +
    ' will be skipped. Select rows (Shift/Ctrl for several) and use the ' +
    'buttons below to change what happens.';
end;

procedure TVCardDlg.MatchClick(Sender: TObject);
var
  Rows: TIntArray;
  id: Integer;
begin
  Rows := SelRows;
  if Length(Rows) = 0 then Exit;
  id := PickHousehold(FIndex, 'Which household is "' +
    DisplayName(FImp.Rows[Rows[0]].Card) + '"?',
    DisplayName(FImp.Rows[Rows[0]].Card));
  if id = 0 then Exit;
  FImp.Rows[Rows[0]].HHID := id;
  FImp.Rows[Rows[0]].MatchHow := 'you';
  FImp.Rows[Rows[0]].Status := vsMatched;
  FImp.Rows[Rows[0]].Action := 'U';
  FImp.Rows[Rows[0]].Notes := FImp.PreviewUpdate(Rows[0]);
  if FImp.Rows[Rows[0]].Notes = '' then
    FImp.Rows[Rows[0]].Notes := 'nothing new';
  FillGrid;
end;

procedure TVCardDlg.NewClick(Sender: TObject);
var
  r: Integer;
begin
  for r in SelRows do
  begin
    FImp.Rows[r].Action := 'N';
    FImp.Rows[r].Notes := 'will be a new household';
  end;
  FillGrid;
end;

function TVCardDlg.SelRows: TIntArray;
var
  r: Integer;
begin
  Result := nil;
  for r := sgRows.Selection.Top to sgRows.Selection.Bottom do
    if (r >= 1) and (r <= Length(FImp.Rows)) then IntArrayAdd(Result, r - 1);
end;

procedure TVCardDlg.SkipClick(Sender: TObject);
var
  r: Integer;
begin
  for r in SelRows do FImp.Rows[r].Action := 'S';
  FillGrid;
end;

procedure TVCardDlg.UpdateClick(Sender: TObject);
var
  r: Integer;
begin
  for r in SelRows do if FImp.Rows[r].HHID > 0 then
    begin
      FImp.Rows[r].Action := 'U';
      FImp.Rows[r].Notes := FImp.PreviewUpdate(r);
      if FImp.Rows[r].Notes = '' then FImp.Rows[r].Notes := 'nothing new';
    end;
  FillGrid;
end;

end.
