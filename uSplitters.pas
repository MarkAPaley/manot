{ manot - uSplitters.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

{ ==============================================================================
   uSplitters

   Every splitter remembers where it was left, from one session to the
   next: a volunteer who spends several evenings on one task (entering
   households one at a time, say) arranges the panes once.

   What is kept is the size of the pane the splitter resizes (the width of
   the pane beside an alLeft or alRight splitter, the height beside an
   alTop or alBottom one), in manot.ini's [Splitters] section under the
   splitter's name, so a different window size next time still leaves the
   pane as it was. The size is written each time the splitter is moved,
   and put back, kept inside its parent, when RememberSplitters is called.

   The One household tab's caption divider is not a TSplitter and keeps its
   own setting (HHCaptionWidth).
============================================================================== }

unit uSplitters;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Controls, ExtCtrls;

// Every TSplitter in ARoot (at any depth): its pane is given the size it
// was left at, and each later move is saved. Each splitter needs a Name.
procedure RememberSplitters(ARoot: TWinControl);

implementation

uses
  Math, uSettings;

const
  INI_SPLITTERS = 'Splitters';

type
  // Receives the splitters' OnMoved (an event must be a method).
  TSplitterSaver = class(TComponent)
  public
    procedure Moved(Sender: TObject);
  end;

var
  Saver: TSplitterSaver = nil;

function KeyOf(ASplit: TSplitter): String;
begin
  Result := ASplit.Name;
  if (ASplit.Owner <> nil) and (ASplit.Owner.Name <> '') then
    Result := ASplit.Owner.Name + '.' + Result;
end;

// The pane ASplit resizes: its neighbour on the side it is aligned to.
function PaneOf(ASplit: TSplitter): TControl;
var
  P: TWinControl;
  C: TControl;
  k: Integer;
begin
  Result := nil;
  P := ASplit.Parent;
  if P = nil then Exit;
  for k := 0 to P.ControlCount - 1 do
  begin
    C := P.Controls[k];
    if (C = ASplit) or not C.Visible or (C.Align <> ASplit.Align) then
      Continue;
    case ASplit.Align of
      alLeft: if Abs(C.Left + C.Width - ASplit.Left) <= 2 then Result := C;
      alRight: if Abs(ASplit.Left + ASplit.Width - C.Left) <= 2 then
          Result := C;
      alTop: if Abs(C.Top + C.Height - ASplit.Top) <= 2 then Result := C;
      alBottom: if Abs(ASplit.Top + ASplit.Height - C.Top) <= 2 then
          Result := C;
    end;
    if Result <> nil then Exit;
  end;
end;

procedure TSplitterSaver.Moved(Sender: TObject);
var
  S: TSplitter;
  Pane: TControl;
begin
  S := TSplitter(Sender);
  Pane := PaneOf(S);
  if Pane = nil then Exit;
  if S.Align in [alLeft, alRight] then
    Settings.WriteInteger(INI_SPLITTERS, KeyOf(S), Pane.Width)
  else
    Settings.WriteInteger(INI_SPLITTERS, KeyOf(S), Pane.Height);
end;

procedure Restore(ASplit: TSplitter);
var
  Pane: TControl;
  Size, Room: Integer;
begin
  if ASplit.Name = '' then Exit;
  if not Assigned(ASplit.OnMoved) then ASplit.OnMoved := @Saver.Moved;
  Size := Settings.ReadInteger(INI_SPLITTERS, KeyOf(ASplit), 0);
  if Size <= 0 then Exit;
  Pane := PaneOf(ASplit);
  if Pane = nil then Exit;
  // keep it inside the parent, leaving room for the panes beside it
  if ASplit.Align in [alLeft, alRight] then
  begin
    Room := ASplit.Parent.ClientWidth - ASplit.Width - ASplit.MinSize;
    if Room > ASplit.MinSize then Size := Min(Size, Room);
    Pane.Width := Max(Size, ASplit.MinSize);
  end
  else
  begin
    Room := ASplit.Parent.ClientHeight - ASplit.Height - ASplit.MinSize;
    if Room > ASplit.MinSize then Size := Min(Size, Room);
    Pane.Height := Max(Size, ASplit.MinSize);
  end;
end;

procedure RememberSplitters(ARoot: TWinControl);
var
  k: Integer;
begin
  if Saver = nil then Saver := TSplitterSaver.Create(nil);
  for k := 0 to ARoot.ControlCount - 1 do
  begin
    if ARoot.Controls[k] is TSplitter then
      Restore(TSplitter(ARoot.Controls[k]));
    if ARoot.Controls[k] is TWinControl then
      RememberSplitters(TWinControl(ARoot.Controls[k]));
  end;
end;

finalization
  Saver.Free;
end.
