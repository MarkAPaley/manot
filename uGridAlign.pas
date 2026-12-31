{ manot - uGridAlign.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

{ ==============================================================================
   uGridAlign

   Numbers and sums of money on the right in the text grids (lists that
   manot fills itself: balances, orders, search results, the picker, the
   import reviews), and a "-" (a zero, see GridNumber and GridMoney) in the
   middle of its cell. The database grids do the same through their fields
   (uMain).

   AlignNumberCells(Grid) looks at every column: a cell is aligned when its
   text is a number or a sum ("12", "$1,045.00", "-$5.00"), never a date, a
   time or a name. AlignNumberCells(Grid, [0]) looks only at the columns
   named, for a grid where other columns could hold digits that are not
   amounts (a phone number typed without punctuation).
============================================================================== }

unit uGridAlign;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Graphics, Grids;

procedure AlignNumberCells(AGrid: TStringGrid;
  const AColumns: array of Integer);
procedure AlignNumberCells(AGrid: TStringGrid);
// A number or sum for a list: a zero shows as "-".
function GridMoney(const AValue: currency; const ASymbol: String): String;
function GridNumber(AValue: Integer): String;
// True for a number or a sum of money, not for a date, a time or a name.
function IsNumberText(const s: String): Boolean;

implementation

uses
  uMUtils;

type
  // Receives the grids' OnPrepareCanvas (an event must be a method). Which
  // columns a grid aligns is kept in its Tag: one bit per column 0..30, or
  // -1 for all of them.
  TGridAligner = class(TComponent)
  public
    procedure Prepare(Sender: TObject; aCol, aRow: Integer;
      aState: TGridDrawState);
  end;

var
  Aligner: TGridAligner = nil;

procedure TGridAligner.Prepare(Sender: TObject; aCol, aRow: Integer;
  aState: TGridDrawState);
var
  G: TStringGrid;
  TS: TTextStyle;
  t: String;
begin
  G := TStringGrid(Sender);
  if aCol < 0 then Exit;
  if aRow < G.FixedRows then
  begin
    // column titles centred, as in the database grids
    TS := G.Canvas.TextStyle;
    TS.Alignment := taCenter;
    G.Canvas.TextStyle := TS;
    Exit;
  end;
  if (G.Tag <> -1) and ((aCol > 30) or (G.Tag and (1 shl aCol) = 0)) then Exit;
  t := Trim(G.Cells[aCol, aRow]);
  TS := G.Canvas.TextStyle;
  if t = '-' then TS.Alignment := taCenter
  else if IsNumberText(t) then TS.Alignment := taRightJustify
  else Exit;
  G.Canvas.TextStyle := TS;
end;

function GridMoney(const AValue: currency; const ASymbol: String): String;
begin
  if AValue = 0 then Result := '-' else Result := MoneyStr(AValue, ASymbol);
end;

function GridNumber(AValue: Integer): String;
begin
  if AValue = 0 then Result := '-' else Result := IntToStr(AValue);
end;

procedure Hook(AGrid: TStringGrid);
begin
  if Aligner = nil then Aligner := TGridAligner.Create(nil);
  AGrid.OnPrepareCanvas := @Aligner.Prepare;
end;

procedure AlignNumberCells(AGrid: TStringGrid;
  const AColumns: array of Integer);
var
  k: Integer;
  Bits: PtrInt;
begin
  Bits := 0;
  for k := Low(AColumns) to High(AColumns) do
    if (AColumns[k] >= 0) and (AColumns[k] <= 30) then
      Bits := Bits or (PtrInt(1) shl AColumns[k]);
  AGrid.Tag := Bits;
  Hook(AGrid);
end;

procedure AlignNumberCells(AGrid: TStringGrid);
begin
  AGrid.Tag := -1;
  Hook(AGrid);
end;

function IsNumberText(const s: String): Boolean;
var
  i: Integer;
  Digit: Boolean;
begin
  Result := False;
  Digit := False;
  for i := 1 to Length(s) do case s[i] of
      '0'..'9': Digit := True;
      '.', ',', ' ', '$', '(', ')': ;
      '-': if i > 1 then Exit;
      else
        if Ord(s[i]) < 128 then Exit;
        // other currency signs (UTF-8 bytes) pass
    end;
  Result := Digit;
end;

finalization
  Aligner.Free;
end.
