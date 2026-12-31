{ manot - Mishloach Manot fundraiser manager

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

{ ==============================================================================
   uSettings

   manot.ini, the program's own settings (not the congregation's, which live
   in the data folder's tables). It is kept in the per-user configuration
   folder, GetAppConfigDir(False):
     Linux    ~/.config/manot/manot.ini
     Windows  %LOCALAPPDATA%\manot\manot.ini (an MSIX install gets its own
              private copy of that folder)

   Sections:
     [Main]    DataDir, WatchDir, OfferDesktopIcon (False once the
               desktop icon was declined)
     [Window]  Left, Top, Width, Height, Maximized (the main window)
     [Fonts]   Screen* and Button* (see uFonts)

   Older versions kept DataDir and WatchDir in manot.cfg, as key=value lines,
   in the same folder. The first time manot.ini is opened, and it does not
   exist yet, those two values are copied over; manot.cfg itself is left
   where it is (an older manot can still read it).

   Settings opens the file on first use and keeps it in memory; every Write*
   goes to that copy, and SaveSettings writes it to disk.
============================================================================== }

unit uSettings;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, IniFiles, Forms;

const
  INI_MAIN = 'Main';
  INI_WINDOW = 'Window';
  INI_FONTS = 'Fonts';

function SettingsFileName: String;
// The settings, read from manot.ini on first use (see the unit header).
function Settings: TMemIniFile;
// Writes the settings to manot.ini. False (and the error logged) if it could
// not be written.
function SaveSettings: Boolean;
// Saves and frees the settings; for the end of the program.
procedure CloseSettings;

// The main window's position and size, in [Window]. Restore keeps the window
// where it is when nothing was saved yet, or when the saved rectangle is no
// longer on any monitor (a second monitor unplugged, say).
procedure SaveFormBounds(AForm: TForm);
procedure RestoreFormBounds(AForm: TForm);

implementation

uses
  Types, uMUtils;

var
  FSettings: TMemIniFile = nil;

procedure CloseSettings;
begin
  if FSettings = nil then Exit;
  SaveSettings;
  FreeAndNil(FSettings);
end;

// DataDir and WatchDir from manot.cfg, the settings file before manot.ini.
procedure MigrateOldConfig(AIni: TMemIniFile);
var
  L: TStringList;
  LOwner: specialize TOwned<TStringList>;
  OldName: String;
begin
  OldName := CombinePath(GetAppConfigDir(False), 'manot.cfg');
  if not FileExists(OldName) then Exit;
  L := LOwner.Own(TStringList.Create);
  try
    L.LoadFromFile(OldName);
    if L.Values['DataDir'] <> '' then
      AIni.WriteString(INI_MAIN, 'DataDir', L.Values['DataDir']);
    if L.Values['WatchDir'] <> '' then
      AIni.WriteString(INI_MAIN, 'WatchDir', L.Values['WatchDir']);
    LogInfo('Settings: copied DataDir and WatchDir from ' + OldName);
  except
    on E: Exception do LogError('Reading the old settings file ' + OldName, E);
  end;
end;

procedure RestoreFormBounds(AForm: TForm);
var
  L, T, W, H, k: Integer;
  Work, Overlap: TRect;
  Visible: Boolean;
begin
  if not Settings.SectionExists(INI_WINDOW) then Exit;
  L := Settings.ReadInteger(INI_WINDOW, 'Left', AForm.Left);
  T := Settings.ReadInteger(INI_WINDOW, 'Top', AForm.Top);
  W := Settings.ReadInteger(INI_WINDOW, 'Width', AForm.Width);
  H := Settings.ReadInteger(INI_WINDOW, 'Height', AForm.Height);
  if (W < 200) or (H < 150) then Exit;
  // At least a 100 x 50 corner of the title bar must be on some monitor,
  // or the window could not be reached to move it back.
  Visible := False;
  Overlap := Rect(0, 0, 0, 0);
  for k := 0 to Screen.MonitorCount - 1 do
  begin
    Work := Screen.Monitors[k].WorkareaRect;
    if IntersectRect(Overlap, Bounds(L, T, W, 50), Work) and
      (Overlap.Right - Overlap.Left >= 100) and
      (Overlap.Bottom - Overlap.Top >= 20) then
    begin
      Visible := True;
      // Not bigger than the monitor it is on.
      if W > Work.Right - Work.Left then W := Work.Right - Work.Left;
      if H > Work.Bottom - Work.Top then H := Work.Bottom - Work.Top;
      Break;
    end;
  end;
  if not Visible then Exit;
  AForm.Position := poDesigned;
  AForm.SetBounds(L, T, W, H);
  if Settings.ReadBool(INI_WINDOW, 'Maximized', False) then
    AForm.WindowState := wsMaximized;
end;

procedure SaveFormBounds(AForm: TForm);
var
  R: TRect;
begin
  // While maximized, the form's own bounds are the maximized ones; the
  // restored ones are what the window goes back to, so they are saved.
  if AForm.WindowState = wsMaximized then
    R := Bounds(AForm.RestoredLeft, AForm.RestoredTop, AForm.RestoredWidth,
      AForm.RestoredHeight)
  else
    R := AForm.BoundsRect;
  Settings.WriteInteger(INI_WINDOW, 'Left', R.Left);
  Settings.WriteInteger(INI_WINDOW, 'Top', R.Top);
  Settings.WriteInteger(INI_WINDOW, 'Width', R.Right - R.Left);
  Settings.WriteInteger(INI_WINDOW, 'Height', R.Bottom - R.Top);
  Settings.WriteBool(INI_WINDOW, 'Maximized', AForm.WindowState = wsMaximized);
end;

function SaveSettings: Boolean;
begin
  Result := False;
  if FSettings = nil then Exit(True);
  try
    ForceDirectories(GetAppConfigDir(False));
    FSettings.UpdateFile;
    Result := True;
  except
    on E: Exception do LogError('Saving the settings file ' +
        SettingsFileName, E);
  end;
end;

function Settings: TMemIniFile;
var
  IsNew: Boolean;
begin
  if FSettings = nil then
  begin
    IsNew := not FileExists(SettingsFileName);
    try
      FSettings := TMemIniFile.Create(SettingsFileName);
    except
      on E: Exception do
      begin
        // An unreadable file: start from nothing rather than not at all.
        LogError('Reading the settings file ' + SettingsFileName, E);
        FSettings := TMemIniFile.Create('');
        FSettings.Rename(SettingsFileName, False);
      end;
    end;
    if IsNew then
    begin
      MigrateOldConfig(FSettings);
      SaveSettings;
    end;
  end;
  Result := FSettings;
end;

function SettingsFileName: String;
begin
  Result := CombinePath(GetAppConfigDir(False), 'manot.ini');
end;

finalization
  FreeAndNil(FSettings);
end.
