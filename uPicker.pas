{ manot - uPicker.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

{ ==============================================================================
   uPicker

   The household picker: the search box in a small dialog. Used wherever a
   volunteer has to say "which family?" - a sender, recipients, group
   members, a payment, an unmatched import row.

   Single mode: double-click or Enter on a result chooses it. Multi mode:
   double-click or Enter adds the result to the "Chosen" list on the right,
   so several families can be picked with the keyboard alone.

   Built in code (no .lfm) because it is small and entirely generic.
============================================================================== }

unit uPicker;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, Grids, LCLType,
  uSearch, uMUtils, uGridAlign, uBroom, uSplitters;

type
  { TPickerDlg }

  TPickerDlg = class(TForm)
  private
    btnOK, btnCancel, btnNew, btnRemove: TButton;
    edtSearch: TEdit;
    FHits: TSearchHitArray;
    FIndex: TSearchIndex;
    FMulti: Boolean;
    lbChosen: TListBox;
    lblHint: TLabel;
    sgHits: TStringGrid;
    procedure AddCurrent;
    procedure ClearClick(Sender: TObject);
    function CurrentID: Integer;
    procedure DlgShow(Sender: TObject);
    procedure DoSearch(Sender: TObject);
    procedure HitsDblClick(Sender: TObject);
    procedure HitsKeyDown(Sender: TObject; var Key: word; Shift: TShiftState);
    procedure RemoveClick(Sender: TObject);
    procedure SearchKeyDown(Sender: TObject; var Key: word;
      Shift: TShiftState);

  public
    Chosen: TIntArray;
    WantsNew: Boolean;
    constructor CreatePicker(AOwner: TComponent; AIndex: TSearchIndex;
      const ATitle, AInitial: String; AMulti, AAllowNew: Boolean);
  end;

// 0 when cancelled. With AAllowNew, ANew = True means "create a new
// household instead" (and the result is 0).
function PickHousehold(AIndex: TSearchIndex; const ATitle: String;
  const AInitial: String = ''): Integer;
function PickHouseholdOrNew(AIndex: TSearchIndex;
  const ATitle, AInitial: String; out ANew: Boolean): Integer;
function PickHouseholds(AIndex: TSearchIndex; const ATitle: String): TIntArray;

implementation

constructor TPickerDlg.CreatePicker(AOwner: TComponent;
  AIndex: TSearchIndex; const ATitle, AInitial: String;
  AMulti, AAllowNew: Boolean);
var
  pnlBottom, pnlRight: TPanel;
  lblChosen: TLabel;
  Split: TSplitter;
begin
  inherited CreateNew(AOwner);
  FIndex := AIndex;
  FMulti := AMulti;
  Chosen := nil;
  Caption := ATitle;
  Position := poOwnerFormCenter;
  if AMulti then Width := 860 else Width := 620;
  Height := 480;
  BorderIcons := [biSystemMenu];

  lblHint := TLabel.Create(Self);
  lblHint.Parent := Self;
  lblHint.Align := alTop;
  lblHint.BorderSpacing.Around := 6;
  lblHint.WordWrap := True;
  lblHint.ShowAccelChar := False;
  if AMulti then lblHint.Caption :=
      'Type any part of a name, street, phone, email or #ID. ' +
      'Double-click or press Enter to add a family to the list on the right.'
  else
    lblHint.Caption := 'Type any part of a name, street, phone, email or #ID. '
      + 'Double-click or press Enter to choose.';

  edtSearch := TEdit.Create(Self);
  edtSearch.Parent := Self;
  edtSearch.Align := alTop;
  edtSearch.BorderSpacing.Left := 6;
  edtSearch.BorderSpacing.Right := 6;
  edtSearch.OnChange := @DoSearch;
  edtSearch.OnKeyDown := @SearchKeyDown;
  edtSearch.Top := 100000; // below the hint
  // a Clear button (a broom) at its right, as by the main window's search box
  AddClearButton(edtSearch, 'Clear the box, to look for another household.',
    @ClearClick);

  pnlBottom := TPanel.Create(Self);
  pnlBottom.Parent := Self;
  pnlBottom.Align := alBottom;
  pnlBottom.Height := 44;
  pnlBottom.BevelOuter := bvNone;

  btnCancel := TButton.Create(Self);
  btnCancel.Parent := pnlBottom;
  btnCancel.Caption := 'Cancel';
  btnCancel.ModalResult := mrCancel;
  btnCancel.Cancel := True;
  btnCancel.Align := alRight;
  btnCancel.BorderSpacing.Around := 8;
  btnCancel.Width := 90;

  btnOK := TButton.Create(Self);
  btnOK.Parent := pnlBottom;
  btnOK.Caption := 'OK';
  btnOK.ModalResult := mrOk;
  btnOK.Default := False;
  btnOK.Align := alRight;
  btnOK.BorderSpacing.Around := 8;
  btnOK.Width := 90;
  btnOK.Left := 0; // [OK] [Cancel]

  if AAllowNew then
  begin
    btnNew := TButton.Create(Self);
    btnNew.Parent := pnlBottom;
    btnNew.Caption := 'New household';
    btnNew.ModalResult := mrYes;
    btnNew.Align := alLeft;
    btnNew.BorderSpacing.Around := 8;
    btnNew.Width := 140;
  end;

  if AMulti then
  begin
    pnlRight := TPanel.Create(Self);
    pnlRight.Parent := Self;
    pnlRight.Align := alRight;
    pnlRight.Width := 280;
    pnlRight.BevelOuter := bvNone;
    lblChosen := TLabel.Create(Self);
    lblChosen.Parent := pnlRight;
    lblChosen.Align := alTop;
    lblChosen.Caption := 'Chosen:';
    lblChosen.BorderSpacing.Around := 4;
    btnRemove := TButton.Create(Self);
    btnRemove.Parent := pnlRight;
    btnRemove.Align := alBottom;
    btnRemove.Caption := 'Remove from list';
    btnRemove.BorderSpacing.Around := 4;
    btnRemove.OnClick := @RemoveClick;
    lbChosen := TListBox.Create(Self);
    lbChosen.Parent := pnlRight;
    lbChosen.Align := alClient;
    lbChosen.BorderSpacing.Around := 4;
    // a divider between the matches and the chosen list, left where it
    // was last time (uSplitters, under this name)
    Name := 'dlgPickHouseholds';
    Caption := ATitle;  // naming the form set it to the name
    Split := TSplitter.Create(Self);
    Split.Name := 'splChosen';
    Split.Parent := Self;
    Split.Align := alRight;
    Split.Left := pnlRight.Left - Split.Width;  // left of the chosen list
    Split.ResizeStyle := rsUpdate;
    Split.MinSize := 120;
    OnShow := @DlgShow;
  end;

  sgHits := TStringGrid.Create(Self);
  sgHits.Parent := Self;
  sgHits.Align := alClient;
  sgHits.BorderSpacing.Around := 6;
  sgHits.FixedCols := 0;
  sgHits.ColCount := 3;
  sgHits.RowCount := 1;
  sgHits.Options := sgHits.Options + [goRowSelect, goColSizing] -
    [goRangeSelect];
  sgHits.Cells[0, 0] := 'ID';
  sgHits.Cells[1, 0] := 'Household';
  sgHits.Cells[2, 0] := 'Matched on';
  sgHits.ColWidths[0] := 50;
  sgHits.ColWidths[1] := 330;
  sgHits.ColWidths[2] := 160;
  sgHits.OnDblClick := @HitsDblClick;
  AlignNumberCells(sgHits, [0]);  // the ID on the right
  sgHits.OnKeyDown := @HitsKeyDown;

  ActiveControl := edtSearch;
  edtSearch.Text := AInitial;
  if AInitial <> '' then DoSearch(nil);
end;

procedure TPickerDlg.AddCurrent;
var
  id: Integer;
begin
  id := CurrentID;
  if id = 0 then Exit;
  if FMulti then
  begin
    if not IntArrayContains(Chosen, id) then
    begin
      IntArrayAdd(Chosen, id);
      lbChosen.Items.Add(FIndex.DisplayOf(id));
    end;
    edtSearch.SelectAll;
    edtSearch.SetFocus;
  end
  else
  begin
    Chosen := nil;
    IntArrayAdd(Chosen, id);
    ModalResult := mrOk;
  end;
end;

procedure TPickerDlg.ClearClick(Sender: TObject);
begin
  edtSearch.Clear;  // OnChange shows every household again
  edtSearch.SetFocus;
end;

function TPickerDlg.CurrentID: Integer;
begin
  if (sgHits.Row >= 1) and (sgHits.Row <= Length(FHits)) then
    Result := FHits[sgHits.Row - 1].id
  else
    Result := 0;
end;

procedure TPickerDlg.DlgShow(Sender: TObject);
begin
  RememberSplitters(Self);  // the panes are laid out by now
end;

procedure TPickerDlg.DoSearch(Sender: TObject);
var
  k: Integer;
begin
  FHits := FIndex.Search(edtSearch.Text, 100);
  sgHits.RowCount := Length(FHits) + 1;
  for k := 0 to High(FHits) do
  begin
    sgHits.Cells[0, k + 1] := IntToStr(FHits[k].id);
    sgHits.Cells[1, k + 1] := FHits[k].Display;
    sgHits.Cells[2, k + 1] := FHits[k].Why;
  end;
  if Length(FHits) > 0 then sgHits.Row := 1;
end;

procedure TPickerDlg.HitsDblClick(Sender: TObject);
begin
  AddCurrent;
end;

procedure TPickerDlg.HitsKeyDown(Sender: TObject; var Key: word;
  Shift: TShiftState);
begin
  if Key = VK_RETURN then
  begin
    AddCurrent;
    Key := 0;
  end;
end;

procedure TPickerDlg.RemoveClick(Sender: TObject);
var
  i, k: Integer;
begin
  i := lbChosen.ItemIndex;
  if i < 0 then Exit;
  lbChosen.Items.Delete(i);
  for k := i to High(Chosen) - 1 do Chosen[k] := Chosen[k + 1];
  SetLength(Chosen, Length(Chosen) - 1);
end;

procedure TPickerDlg.SearchKeyDown(Sender: TObject; var Key: word;
  Shift: TShiftState);
begin
  case Key of
    VK_RETURN:
    begin
      AddCurrent;
      Key := 0;
    end;
    VK_DOWN:
    begin
      if sgHits.RowCount > 1 then sgHits.SetFocus;
      Key := 0;
    end;
  end;
end;

function PickHousehold(AIndex: TSearchIndex;
  const ATitle, AInitial: String): Integer;
var
  Dlg: TPickerDlg;
  DlgOwner: specialize TOwned<TPickerDlg>;
begin
  Result := 0;
  Dlg := DlgOwner.Own(TPickerDlg.CreatePicker(Application.MainForm,
    AIndex, ATitle, AInitial, False, False));
  if Dlg.ShowModal = mrOk then
  begin
    if Length(Dlg.Chosen) = 0 then Dlg.AddCurrent;
    if Length(Dlg.Chosen) > 0 then Result := Dlg.Chosen[0];
  end;
end;

function PickHouseholdOrNew(AIndex: TSearchIndex;
  const ATitle, AInitial: String; out ANew: Boolean): Integer;
var
  Dlg: TPickerDlg;
  DlgOwner: specialize TOwned<TPickerDlg>;
  MR: TModalResult;
begin
  Result := 0;
  ANew := False;
  Dlg := DlgOwner.Own(TPickerDlg.CreatePicker(Application.MainForm,
    AIndex, ATitle, AInitial, False, True));
  MR := Dlg.ShowModal;
  if MR = mrYes then ANew := True
  else if MR = mrOk then
  begin
    if Length(Dlg.Chosen) = 0 then Dlg.AddCurrent;
    if Length(Dlg.Chosen) > 0 then Result := Dlg.Chosen[0];
  end;
end;

function PickHouseholds(AIndex: TSearchIndex; const ATitle: String): TIntArray;
var
  Dlg: TPickerDlg;
  DlgOwner: specialize TOwned<TPickerDlg>;
begin
  Result := nil;
  Dlg := DlgOwner.Own(TPickerDlg.CreatePicker(Application.MainForm,
    AIndex, ATitle, '', True, False));
  if Dlg.ShowModal = mrOk then Result := Dlg.Chosen;
end;

end.
