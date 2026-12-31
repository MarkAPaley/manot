{ manot - Mishloach Manot fundraiser manager

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

{ ==============================================================================
   uBroom

   The Clear button (a broom) at the right of a search or filter box: the
   main window's search box and the household picker's ("Who is sending?",
   "Send to which families?"). Emptying a box by backspacing is not obvious
   to everyone. The picture is images/edit-clear.png, built in as a
   resource, scaled to the button so it grows with the fonts.
============================================================================== }

unit uBroom;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Math, Controls, Graphics, StdCtrls, ExtCtrls,
  Buttons, LCLType;

type
  TBroomButton = class(TSpeedButton)
  protected
    procedure Paint; override;
  end;

// Puts AEdit in a panel of its own (where AEdit was, aligned to the top)
// with a Clear button at its right, which calls AOnClick.
function AddClearButton(AEdit: TCustomEdit; const AHint: String;
  AOnClick: TNotifyEvent): TBroomButton;

implementation

var
  BroomPng: TPortableNetworkGraphic = nil;

// The broom picture, loaded once from the program's resources.
function BroomPicture: TPortableNetworkGraphic;
var
  RS: TResourceStream;
begin
  if BroomPng = nil then
  begin
    BroomPng := TPortableNetworkGraphic.Create;
    try
      RS := TResourceStream.Create(HInstance, 'EDITCLEAR', RT_RCDATA);
      try
        BroomPng.LoadFromStream(RS);
      finally
        RS.Free;
      end;
    except
      BroomPng.Clear;
    end;
  end;
  Result := BroomPng;
end;

procedure TBroomButton.Paint;
var
  R: TRect;
  S: Integer;
begin
  inherited Paint;
  if BroomPicture.Empty then Exit;
  R := ClientRect;
  S := Min(32, Round(Min(R.Width, R.Height) * 0.9));
  R.Left := R.Left + (R.Width - S) div 2;
  R.Top := R.Top + (R.Height - S) div 2;
  if FState = bsDown then
  begin Inc(R.Left); Inc(R.Top); end;
  R.Right := R.Left + S;
  R.Bottom := R.Top + S;
  Canvas.StretchDraw(R, BroomPicture);
end;

function AddClearButton(AEdit: TCustomEdit; const AHint: String;
  AOnClick: TNotifyEvent): TBroomButton;
var
  Box: TPanel;
begin
  Box := TPanel.Create(AEdit.Owner);
  Box.BevelOuter := bvNone;
  Box.Align := alTop;
  Box.AutoSize := True;
  Box.Top := AEdit.Top;
  Box.BorderSpacing.Left := 6;
  Box.BorderSpacing.Right := 6;
  Box.Parent := AEdit.Parent;
  AEdit.BorderSpacing.Left := 0;
  AEdit.BorderSpacing.Right := 0;
  AEdit.Parent := Box;
  AEdit.Align := alClient;
  Result := TBroomButton.Create(AEdit.Owner);
  Result.Parent := Box;
  Result.Align := alRight;
  Result.Width := AEdit.Height + 6;
  Result.BorderSpacing.Left := 4;
  Result.Flat := False;
  Result.Hint := AHint;
  Result.ShowHint := True;
  Result.OnClick := AOnClick;
end;

finalization
  BroomPng.Free;

end.
