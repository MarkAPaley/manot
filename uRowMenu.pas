{ manot - uRowMenu.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

{ ==============================================================================
   uRowMenu

   A right-click menu for a list or grid whose commands work on its selected
   row, so everything the buttons (or Enter) do can be done with the mouse
   alone.

   It acts on the row under the mouse: a right-click selects that row first,
   and shows no menu off the rows. A right-click inside a selection of several
   rows keeps them all. From the keyboard's menu key, which has no mouse
   position, it is the selected row. DoubleClick works only on a row too, not
   on the headings or the empty space below.
============================================================================== }

unit uRowMenu;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Controls, StdCtrls, Grids, Menus;

type
  { TRowMenu }

  TRowMenu = class(TPopupMenu)
  private
    FDouble: TNotifyEvent;
    FGrid: TStringGrid;
    FList: TListBox;
    procedure ContextPopup(Sender: TObject; MousePos: TPoint;
      var Handled: Boolean);
    procedure GridDblClick(Sender: TObject);

  public
    // The control owns the menu.
    constructor CreateFor(AGrid: TStringGrid);
    constructor CreateFor(AList: TListBox);
    procedure AddCommand(const ACaption: String; AOnClick: TNotifyEvent);
    // Runs AOnClick when a row of the grid is double-clicked.
    procedure DoubleClick(AOnClick: TNotifyEvent);
  end;

// The grid's data row at client position X, Y; 0 = the headings, or below
// the last row.
function GridRowAt(AGrid: TStringGrid; X, Y: Integer): Integer;

implementation

function GridRowAt(AGrid: TStringGrid; X, Y: Integer): Integer;
var
  c, r: Integer;
begin
  Result := 0;
  AGrid.MouseToCell(X, Y, c, r);
  // below the last row, MouseToCell may still answer with the last one
  if (r >= AGrid.FixedRows) and (r < AGrid.RowCount) and
    (Y < AGrid.CellRect(0, r).Bottom) then Result := r;
end;

constructor TRowMenu.CreateFor(AGrid: TStringGrid);
begin
  inherited Create(AGrid);
  FGrid := AGrid;
  FGrid.PopupMenu := Self;
  FGrid.OnContextPopup := @ContextPopup;
end;

constructor TRowMenu.CreateFor(AList: TListBox);
begin
  inherited Create(AList);
  FList := AList;
  FList.PopupMenu := Self;
  FList.OnContextPopup := @ContextPopup;
end;

procedure TRowMenu.AddCommand(const ACaption: String; AOnClick: TNotifyEvent);
var
  Item: TMenuItem;
begin
  Item := TMenuItem.Create(Self);
  Item.Caption := ACaption;
  Item.OnClick := AOnClick;
  Items.Add(Item);
end;

procedure TRowMenu.ContextPopup(Sender: TObject; MousePos: TPoint;
  var Handled: Boolean);
var
  r: Integer;
begin
  if Assigned(FGrid) then
  begin
    if MousePos.Y >= 0 then
    begin
      r := GridRowAt(FGrid, MousePos.X, MousePos.Y);
      if (r > 0) and ((r < FGrid.Selection.Top) or
        (r > FGrid.Selection.Bottom)) then FGrid.Row := r;
    end
    else
      r := FGrid.Row;
    Handled := (r < FGrid.FixedRows) or (FGrid.RowCount <= FGrid.FixedRows);
  end
  else
  begin
    if MousePos.Y >= 0 then
    begin
      r := FList.ItemAtPos(MousePos, True);
      if r >= 0 then FList.ItemIndex := r;
    end
    else
      r := FList.ItemIndex;
    Handled := r < 0;
  end;
end;

procedure TRowMenu.DoubleClick(AOnClick: TNotifyEvent);
begin
  FDouble := AOnClick;
  FGrid.OnDblClick := @GridDblClick;
end;

procedure TRowMenu.GridDblClick(Sender: TObject);
var
  P: TPoint;
begin
  P := FGrid.ScreenToClient(Mouse.CursorPos);
  if GridRowAt(FGrid, P.X, P.Y) > 0 then FDouble(Sender);
end;

end.
