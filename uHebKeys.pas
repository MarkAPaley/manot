{ manot - Mishloach Manot fundraiser manager

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

{ ==============================================================================
   uHebKeys

   Typing Hebrew without a Hebrew keyboard set up on the computer:
     - HebrewKey: the Hebrew letter a key gives on an Israeli keyboard
       (SI-1452: T gives Alef, C Bet, ...). The People grid's Hebrew name
       column passes every key typed through it, so the field types Hebrew
       whatever keyboard the computer has. A Hebrew letter (the computer's
       keyboard already set to Hebrew) and any other key come through as
       they are.
     - ShowHebrewKeyboard (Tools > Hebrew keyboard): a small window of
       Hebrew letters, laid out as on an Israeli keyboard, that stays on top
       and types into whichever text box or grid cell was last in use in
       another window. Clicking a letter puts the focus back there.
============================================================================== }

unit uHebKeys;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, Buttons, ExtCtrls,
  Grids, db, DBCtrls, DBGrids, uMUtils;

// The Hebrew letter AKey gives on an Israeli keyboard, or AKey itself.
function HebrewKey(const AKey: String): String;

// Shows the Hebrew keyboard window (made the first time).
procedure ShowHebrewKeyboard;

implementation

const
  // the keys of an Israeli keyboard that give letters, and the letters
  LATIN_KEYS = 'abcdefghijklmnopqrstuvwxyz,.;';
  HEBREW_LETTERS: array[1..29] of String = (
    'ש', 'נ', 'ב', 'ג', 'ק', 'כ', 'ע', 'י', 'ן', 'ח',
    'ל', 'ך', 'צ', 'מ', 'ם',
    'פ', '/', 'ר', 'ד', 'א', 'ו', 'ה', '''', 'ס', 'ט',
    'ז', 'ת', 'ץ', 'ף');
  // the keyboard window's rows, as on an Israeli keyboard (right to left)
  // (left to right, as the keys are; Q and W give no letters), each row
  // set in from the left as on the keyboard
  ROWS: array[0..2] of String = ('ertyuiop', 'asdfghjkl;', 'zxcvbnm,.');
  INDENTS: array[0..2] of Integer = (88, 11, 33);
  KEY_SIZE = 44;

function HebrewKey(const AKey: String): String;
var
  p: Integer;
begin
  Result := AKey;
  if Length(AKey) <> 1 then Exit;
  p := Pos(LowerCase(AKey), LATIN_KEYS);
  if p > 0 then Result := HEBREW_LETTERS[p];
end;

type
  TGridAccess = class(TCustomGrid);  // a grid's cell editor

  THebrewKeyboard = class(TForm)
  private
    FTarget: TWinControl;   // the text box or grid typed into
    procedure ActiveControlChanged(Sender: TObject; LastControl: TControl);
    procedure KeyClick(Sender: TObject);
    procedure Notification(AComponent: TComponent;
      Operation: TOperation); override;
    procedure SetTarget(AControl: TWinControl);
    procedure TypeText(const AText: String; ABackspace: Boolean);
  public
    constructor CreateKeyboard(AOwner: TComponent);
    destructor Destroy; override;
  end;

var
  Keyboard: THebrewKeyboard = nil;

constructor THebrewKeyboard.CreateKeyboard(AOwner: TComponent);
var
  r, k: Integer;
  Row: TPanel;
  B: TSpeedButton;
  Key: String;

  function AddKey(AParent: TWinControl; const ACaption, AHint: String;
    AWidth, ATag: Integer): TSpeedButton;
  begin
    Result := TSpeedButton.Create(Self);
    Result.Parent := AParent;
    Result.Align := alLeft;
    Result.Width := AWidth;
    // after the keys already there; equal positions would reverse them
    Result.Left := PLACE_LAST + AParent.ControlCount;
    Result.Caption := ACaption;
    Result.Hint := AHint;
    Result.ShowHint := True;
    Result.Tag := ATag;
    Result.OnClick := @KeyClick;
    Result.Font.Size := 16;
  end;

  function AddRow(AIndent: Integer): TPanel;
  begin
    Result := TPanel.Create(Self);
    Result.Parent := Self;
    Result.Align := alTop;
    Result.Height := KEY_SIZE;
    Result.BevelOuter := bvNone;
    Result.BorderSpacing.Left := AIndent;
    // below the rows already there; equal positions would reverse them
    Result.Top := PLACE_LAST + ControlCount;
  end;

begin
  CreateNew(AOwner);
  Caption := 'Hebrew keyboard';
  BorderStyle := bsToolWindow;
  FormStyle := fsStayOnTop;
  ShowInTaskBar := stNever;
  Position := poMainFormCenter;
  BorderWidth := 6;
  // the keys, each with the key of an ordinary keyboard that types it in
  // the Hebrew name
  for r := 0 to High(ROWS) do
  begin
    Row := AddRow(INDENTS[r]);
    for k := 1 to Length(ROWS[r]) do
    begin
      Key := ROWS[r][k];
      AddKey(Row, HebrewKey(Key), 'The ' + UpperCase(Key) +
        ' key types this in the Hebrew name.', KEY_SIZE, 0);
    end;
  end;
  // gershayim and geresh (in abbreviations), a hyphen, space and Backspace,
  // set in so that the row ends at the right edge
  Row := AddRow(49);
  AddKey(Row, '״', 'Gershayim.', KEY_SIZE, 0);
  AddKey(Row, '׳', 'Geresh.', KEY_SIZE, 0);
  AddKey(Row, '-', 'A hyphen.', KEY_SIZE, 0);
  B := AddKey(Row, 'Space', 'A space.', 200, 0);
  B.Font.Size := 11;
  AddKey(Row, '⌫', 'Delete the letter before the cursor (Backspace).',
    70, 1);
  ClientWidth := 10 * KEY_SIZE + INDENTS[1] + 2 * BorderWidth;
  ClientHeight := 4 * KEY_SIZE + 2 * BorderWidth;
  Screen.AddHandlerActiveControlChanged(@ActiveControlChanged);
  ActiveControlChanged(nil, nil);
end;

procedure THebrewKeyboard.ActiveControlChanged(Sender: TObject;
  LastControl: TControl);
var
  C: TWinControl;
begin
  // the text box or grid in use in another window is the one typed into
  C := Screen.ActiveControl;
  if (C = nil) or (GetParentForm(C) = Self) then Exit;
  if (C is TCustomEdit) or (C is TCustomComboBox) or (C is TCustomGrid) then
    SetTarget(C);
end;

procedure THebrewKeyboard.KeyClick(Sender: TObject);
var
  B: TSpeedButton;
begin
  B := TSpeedButton(Sender);
  if B.Caption = 'Space' then TypeText(' ', False)
  else TypeText(B.Caption, B.Tag = 1);
end;

procedure THebrewKeyboard.Notification(AComponent: TComponent;
  Operation: TOperation);
begin
  inherited Notification(AComponent, Operation);
  if (Operation = opRemove) and (AComponent = FTarget) then FTarget := nil;
end;

procedure THebrewKeyboard.SetTarget(AControl: TWinControl);
begin
  if FTarget = AControl then Exit;
  if FTarget <> nil then FTarget.RemoveFreeNotification(Self);
  FTarget := AControl;
  if FTarget <> nil then FTarget.FreeNotification(Self);
end;

destructor THebrewKeyboard.Destroy;
begin
  Screen.RemoveHandlerActiveControlChanged(@ActiveControlChanged);
  if Keyboard = Self then Keyboard := nil;
  inherited Destroy;
end;

// The record of ASource in edit, as a key typed would put it; False (and a
// beep) when it cannot be.
function StartEdit(ASource: TDataSource): Boolean;
begin
  Result := True;
  if (ASource = nil) or (ASource.DataSet = nil) then Exit;
  if not (ASource.DataSet.State in dsEditModes) then try
    ASource.Edit;
  except
  end;
  Result := ASource.DataSet.State in dsEditModes;
  if not Result then Beep;
end;

procedure THebrewKeyboard.TypeText(const AText: String; ABackspace: Boolean);
var
  T: TWinControl;
  F: TCustomForm;
  G: TCustomDBGrid;
  E: TCustomEdit;
begin
  T := FTarget;
  if (T = nil) or not T.CanFocus then
  begin
    Beep;
    Exit;
  end;
  F := GetParentForm(T);
  if F <> nil then F.BringToFront;
  T.SetFocus;
  // a grid: its cell editor, opened as typing would
  if T is TCustomGrid then
  begin
    if T is TCustomDBGrid then
    begin
      G := TCustomDBGrid(T);
      if TDBGrid(G).ReadOnly or (G.SelectedField = nil) or
        G.SelectedField.ReadOnly then
      begin
        Beep;
        Exit;
      end;
      if not StartEdit(TDBGrid(G).DataSource) then Exit;
    end;
    TGridAccess(T).EditorMode := True;
    T := TGridAccess(T).Editor;
    if (T = nil) or not T.Visible then Exit;
    T.SetFocus;
  end;
  if T is TCustomEdit then
  begin
    E := TCustomEdit(T);
    if E.ReadOnly then
    begin
      Beep;
      Exit;
    end;
    // a data-aware box starts its record's edit, as a key typed would
    if (E is TDBEdit) and not StartEdit(TDBEdit(E).DataSource) then Exit;
    if ABackspace then
    begin
      if (E.SelLength = 0) and (E.SelStart > 0) then
      begin
        E.SelStart := E.SelStart - 1;
        E.SelLength := 1;
      end;
      E.SelText := '';
    end
    else
      E.SelText := AText;
  end
  else if T is TCustomComboBox then
  begin
    if ABackspace then
    begin
      if (TCustomComboBox(T).SelLength = 0) and
        (TCustomComboBox(T).SelStart > 0) then
      begin
        TCustomComboBox(T).SelStart := TCustomComboBox(T).SelStart - 1;
        TCustomComboBox(T).SelLength := 1;
      end;
      TCustomComboBox(T).SelText := '';
    end
    else
      TCustomComboBox(T).SelText := AText;
  end;
end;

procedure ShowHebrewKeyboard;
begin
  if Keyboard = nil then Keyboard :=
      THebrewKeyboard.CreateKeyboard(Application);
  Keyboard.ShowOnTop;
end;

end.
