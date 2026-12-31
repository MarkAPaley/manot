{ manot - Mishloach Manot fundraiser manager

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

{ ==============================================================================
   uDesktop

   A desktop icon for manot (adapted from filey's uDesktopIntegration):
     - Linux: manot.desktop on the desktop (executable, and marked trusted
       with gio where that exists, or GNOME will not start it) and the same
       file in ~/.local/share/applications, for the applications menu. Its
       icon is the program's own (the one compiled into it), saved as
       ~/.local/share/icons/manot.png. Run from an AppImage, the launcher
       starts the .AppImage file ($APPIMAGE), not the copy of manot inside
       it, which is only there while it runs;
     - Windows: manot.lnk on the user's desktop, unless the installer put
       one on the desktop all users share. Not in a Microsoft Store
       (MSIX) install: Windows gives a Store app its own Start menu entry,
       and a shortcut to manot.exe inside the protected WindowsApps folder
       could not start it;
     - Windows build under Wine (ported from OpenWP's DesktopShortcut): a
       Windows shortcut on Wine's own desktop would never be seen, so a
       Linux launcher, manot-Wine.desktop, goes on the Linux desktop and in
       the applications menu instead. It starts this copy of manot.exe
       through Wine (in this Wine prefix), and so can sit beside the Linux
       build's own manot.desktop. Several copies (a build folder, an
       installed one) share the name: only a launcher on the desktop that
       starts this very copy counts as there, and making one replaces any
       other.
   A launcher that is already there and still starts a program that exists
   is left alone (the user may have edited it); a dead one is replaced.
============================================================================== }

unit uDesktop;

{$mode objfpc}{$H+}

interface

// False where there is nothing to make (a Store install, an unknown system).
function CanCreateDesktopIcon: Boolean;
// True if a working desktop icon for manot is already there (on Linux with
// no desktop folder, a working applications-menu entry).
function DesktopIconExists: Boolean;
// Makes the desktop icon (and on Linux the menu entry). False with AError
// if it could not; AWhere is the icon's file either way.
function CreateDesktopIcon(out AWhere, AError: String): Boolean;
// True when this copy was installed from the Microsoft Store (any MSIX
// package). Always False outside Windows.
function RunningAsStoreApp: Boolean;
// True when the Windows build runs under Wine.
function RunningUnderWine: Boolean;
// What making the desktop icon does besides putting it on the desktop, for
// the question that offers it; '' when there is nothing more to say.
function DesktopIconNote: String;

implementation

uses
  {$IFDEF WINDOWS}Windows, ActiveX, ComObj, ShlObj,{$ENDIF}
  {$IFDEF UNIX}BaseUnix,{$ENDIF}
  Classes, SysUtils, Types, Process, Graphics, Forms, uMUtils;

  {$IFDEF WINDOWS}
type
  TGetCurrentPackageFullName = function(var ALength: uint32;
    AName: pwidechar): LONG; stdcall;
  {$ENDIF}

function RunningAsStoreApp: Boolean;
{$IFDEF WINDOWS}
const
  APPMODEL_ERROR_NO_PACKAGE = 15700;
var
  GetName: TGetCurrentPackageFullName;
  Len: uint32;
begin
  // A packaged process answers ERROR_INSUFFICIENT_BUFFER, any other
  // APPMODEL_ERROR_NO_PACKAGE (Wine too); Windows 7 has no such function.
  Pointer(GetName) := GetProcAddress(GetModuleHandle('kernel32.dll'),
    'GetCurrentPackageFullName');
  if not Assigned(GetName) then Exit(False);
  Len := 0;
  Result := GetName(Len, nil) <> APPMODEL_ERROR_NO_PACKAGE;
end;
{$ELSE}
begin
  Result := False;
end;
{$ENDIF}

// A Desktop Entry Exec= argument: quoted if it holds a reserved character,
// with " ` $ \ escaped inside the quotes; then \ and % escaped again for
// the key's own syntax.
function DesktopExecQuote(const AArg: String): String;
const
  RESERVED = [' ', #9, #10, '"', '''', '\', '>', '<', '~', '|',
    '&', ';', '$', '*', '?', '#', '(', ')', '`'];
var
  c: char;
  Quote: Boolean;
begin
  Quote := False;
  for c in AArg do if c in RESERVED then Quote := True;
  if Quote then
  begin
    Result := '"';
    for c in AArg do
    begin
      if c in ['"', '`', '$', '\'] then Result := Result + '\';
      Result := Result + c;
    end;
    Result := Result + '"';
  end
  else
    Result := AArg;
  Result := StringReplace(Result, '\', '\\', [rfReplaceAll]);
  Result := StringReplace(Result, '%', '%%', [rfReplaceAll]);
end;

// The program's icon, its largest image, saved as the PNG ALocalFile.
function SavePngIcon(const ALocalFile: String): Boolean;
var
  Png: TPortableNetworkGraphic;
  PngOwner: specialize TOwned<TPortableNetworkGraphic>;
  Ico: TIcon;
  IcoOwner: specialize TOwned<TIcon>;
begin
  Result := False;
  if Application.Icon = nil then Exit;
  Ico := IcoOwner.Own(TIcon.Create);
  Png := PngOwner.Own(TPortableNetworkGraphic.Create);
  try
    Ico.Assign(Application.Icon);
    if Ico.Count = 0 then Exit;
    Ico.Current := Ico.GetBestIndexForSize(TSize.Create(256, 256));
    Png.Assign(Ico);
    ForceDirectories(ExtractFileDir(ALocalFile));
    Png.SaveToFile(ALocalFile);
    Result := True;
  except
    on E: Exception do LogError('Saving the desktop icon picture', E);
  end;
end;

{$IFDEF UNIX}
// The program the launcher starts: the .AppImage when run from one.
function LauncherTarget: String;
begin
  Result := GetEnvironmentVariable('APPIMAGE');
  if (Result = '') or not FileExists(Result) then
    Result := ExpandFileName(ParamStr(0));
end;

// The user's desktop folder: not always ~/Desktop, it follows the language
// the account was set up in, and xdg-user-dir knows which.
function LinuxDesktopDir: String;
var
  s, Home: String;
begin
  Home := ExcludeTrailingPathDelimiter(GetUserDir);
  Result := '';
  if RunCommand('xdg-user-dir', ['DESKTOP'], s, [poNoConsole]) then
    Result := ExcludeTrailingPathDelimiter(Trim(s));
  if (Result = '') or (Result = Home) then
    Result := CombinePath(Home, 'Desktop');
end;

function XdgDataHome: String;
begin
  Result := Trim(GetEnvironmentVariable('XDG_DATA_HOME'));
  // A relative XDG_DATA_HOME is invalid and must be ignored (the spec).
  if (Result = '') or (Result[1] <> '/') then
    Result := CombinePath(CombinePath(GetUserDir, '.local'), 'share');
end;

// True if launcher AFileName exists and its TryExec= program still does.
function LauncherWorks(const AFileName: String): Boolean;
var
  L: TStringList;
  LOwner: specialize TOwned<TStringList>;
  k: Integer;
  s: String;
begin
  Result := False;
  if not FileExists(AFileName) then Exit;
  L := LOwner.Own(TStringList.Create);
  try
    L.LoadFromFile(AFileName);
  except
    Exit;
  end;
  for k := 0 to L.Count - 1 do
  begin
    s := Trim(L[k]);
    if Copy(s, 1, 8) = 'TryExec=' then
    begin
      s := StringReplace(Copy(s, 9, MaxInt), '\\', '\', [rfReplaceAll]);
      Exit(FileExists(s));
    end;
  end;
end;

function IconFileName: String;
begin
  Result := CombinePath(CombinePath(XdgDataHome, 'icons'), 'manot.png');
end;

function SaveIcon: Boolean;
begin
  Result := SavePngIcon(IconFileName);
end;

function BuildEntry(const AExe: String): String;
var
  Esc: String;
begin
  Esc := StringReplace(AExe, '\', '\\', [rfReplaceAll]);
  Result :=
    '[Desktop Entry]' + LineEnding + 'Version=1.0' + LineEnding +
    'Type=Application' + LineEnding + 'Name=manot' + LineEnding +
    'GenericName=Mishloach Manot fundraiser manager' + LineEnding +
    'Comment=Run a synagogue''s Mishloach Manot fundraiser' +
    LineEnding + 'Icon=' + StringReplace(IconFileName, '\',
    '\\', [rfReplaceAll]) + LineEnding + 'TryExec=' + Esc +
    LineEnding + 'Exec=' + DesktopExecQuote(AExe) + LineEnding +
    'Terminal=false' + LineEnding + 'Categories=Office;' +
    LineEnding + 'Keywords=Purim;mishloach;manot;synagogue;fundraiser;' +
    LineEnding;
end;

function WriteEntry(const AFileName, AExe: String;
  out AError: String): Boolean;
var
  L: TStringList;
  LOwner: specialize TOwned<TStringList>;
begin
  AError := '';
  if LauncherWorks(AFileName) then Exit(True);
  L := LOwner.Own(TStringList.Create);
  L.Text := BuildEntry(AExe);
  try
    ForceDirectories(ExtractFileDir(AFileName));
    L.SaveToFile(AFileName);
    Result := True;
  except
    on E: Exception do
    begin
      AError := E.Message;
      Result := False;
    end;
  end;
end;

function DesktopFile: String;
begin
  Result := CombinePath(LinuxDesktopDir, 'manot.desktop');
end;
{$ENDIF}

{$IFDEF WINDOWS}
// ---- Wine ------------------------------------------------------------------
// Paths named "Unix" are Linux paths ("/home/..."), always with "/";
// LocalName turns one into the Z:\... name this program can open.

type
  TWineUnixName = function(ADos: pwidechar): pansichar; cdecl;
  TWineDosName = function(AUnix: pansichar): pwidechar; cdecl;

var
  WineChecked: Boolean = False;
  WineFound: Boolean = False;
  WineUnixName: TWineUnixName = nil;
  WineDosName: TWineDosName = nil;
  ZIsRoot: Integer = -1;    // -1 unknown, 0 no, 1 yes

procedure CheckWine;
var
  k: HMODULE;
begin
  if WineChecked then Exit;
  WineChecked := True;
  k := GetModuleHandle('ntdll.dll');
  if (k = 0) or (GetProcAddress(k, 'wine_get_version') = nil) then Exit;
  k := GetModuleHandle('kernel32.dll');
  Pointer(WineUnixName) := GetProcAddress(k, 'wine_get_unix_file_name');
  Pointer(WineDosName) := GetProcAddress(k, 'wine_get_dos_file_name');
  WineFound := Assigned(WineUnixName) and Assigned(WineDosName);
end;

// The Windows name of a Linux path; '' when Wine cannot map it.
function LocalName(const AUnix: String): String;
var
  W: pwidechar;
begin
  Result := '';
  CheckWine;
  if not WineFound or (AUnix = '') then Exit;
  W := WineDosName(pansichar(AUnix));
  if W = nil then Exit;
  Result := UTF8Encode(unicodestring(W));
  HeapFree(GetProcessHeap, 0, W);
end;

// Wine reaches the Linux root through the prefix's dosdevices/z: link, so
// its Linux names look like "~/.wine/dosdevices/z:/home/...". When Z: is
// the root (Wine's default) the plain Linux name is used instead, which is
// what a launcher should hold.
function PlainUnixPath(const AUnix: String): String;
const
  LINK = '/dosdevices/z:';
var
  P: Integer;
begin
  Result := AUnix;
  if ZIsRoot < 0 then if SameText(LocalName('/'), 'Z:\') then
      ZIsRoot := 1 else ZIsRoot := 0;
  if ZIsRoot = 0 then Exit;
  P := Pos(LINK, LowerCase(AUnix));
  if P = 0 then Exit;
  Result := Copy(AUnix, P + Length(LINK), MaxInt);
  if Result = '' then Result := '/';
end;

// The Linux name of a Windows path; '' when Wine cannot map it.
function UnixName(const ADos: String): String;
var
  P: pansichar;
begin
  Result := '';
  CheckWine;
  if not WineFound or (ADos = '') then Exit;
  P := WineUnixName(pwidechar(unicodestring(UTF8Decode(ADos))));
  if P = nil then Exit;
  Result := PlainUnixPath(string(P));
  HeapFree(GetProcessHeap, 0, P);
end;

// The Linux path in one of the variables Wine sets, such as WINEHOMEDIR:
// an NT path, "\??\Z:\home\me" or "\??\unix\home\me".
function WineVariablePath(const AName: String): String;
var
  s: String;
begin
  s := GetEnvironmentVariable(AName);
  if Copy(s, 1, 4) = '\??\' then Delete(s, 1, 4);
  if SameText(Copy(s, 1, 5), 'unix\') or SameText(Copy(s, 1, 5), 'unix/') then
    Result := StringReplace(Copy(s, 5, MaxInt), '\', '/', [rfReplaceAll])
  else
    Result := UnixName(s);
end;

function UnixHome: String;
begin
  Result := WineVariablePath('WINEHOMEDIR');
  while (Length(Result) > 1) and (Result[Length(Result)] = '/') do
    Delete(Result, Length(Result), 1);
end;

// An XDG folder from the Linux environment (which Wine passes on), or
// ADefault under the home folder; a relative value is ignored (the spec).
function UnixXdgFolder(const AVariable, ADefault: String): String;
begin
  Result := GetEnvironmentVariable(AVariable);
  if (Result = '') or (Result[1] <> '/') then Result := UnixHome + ADefault;
  while (Length(Result) > 1) and (Result[Length(Result)] = '/') do
    Delete(Result, Length(Result), 1);
end;

function ReadLocalText(const ALocalFile: String): String;
var
  F: TFileStream;
begin
  Result := '';
  if (ALocalFile = '') or not FileExists(ALocalFile) then Exit;
  try
    F := TFileStream.Create(ALocalFile, fmOpenRead or fmShareDenyNone);
    try
      SetLength(Result, F.Size);
      if Result <> '' then F.ReadBuffer(Result[1], Length(Result));
    finally
      F.Free;
    end;
  except
    Result := '';
  end;
end;

// Like ForceDirectories, which fails under Wine when the root of drive Z:
// itself cannot be examined, although the folders below it can.
function MakeFolder(const ADir: String): Boolean;
var
  Dir, Parent: String;
begin
  if (ADir = '') or DirectoryExists(ADir) then Exit(True);
  Dir := ExcludeTrailingPathDelimiter(ADir);
  Parent := ExtractFileDir(Dir);
  if (Parent = '') or (Parent = Dir) then Exit(True);  // a drive or the root
  if not MakeFolder(Parent) then Exit(False);
  Result := CreateDir(Dir) or DirectoryExists(Dir);
end;

// Writes a launcher with LF line ends (a Linux file).
function WriteUnixText(const AUnixFile, AText: String;
  out AError: String): Boolean;
var
  F: TFileStream;
  Local: String;
begin
  AError := '';
  Local := LocalName(AUnixFile);
  try
    if Local = '' then raise Exception.Create('Wine cannot reach this folder');
    if not MakeFolder(ExtractFileDir(Local)) then
      raise Exception.Create('the folder could not be made');
    F := TFileStream.Create(Local, fmCreate);
    try
      if AText <> '' then F.WriteBuffer(AText[1], Length(AText));
    finally
      F.Free;
    end;
    Result := True;
  except
    on E: Exception do
    begin
      AError := AUnixFile + ': ' + E.Message;
      Result := False;
    end;
  end;
end;

const
  WINE_ENTRY = 'manot-Wine.desktop';
  // The program a launcher starts, written into the launchers made here.
  PROGRAM_KEY = 'X-manot-Program';

function WineMenuFile: String;
begin
  Result := UnixXdgFolder('XDG_DATA_HOME', '/.local/share') +
    '/applications/' + WINE_ENTRY;
end;

function WineIconFile: String;
begin
  Result := UnixXdgFolder('XDG_DATA_HOME', '/.local/share') +
    '/icons/manot.png';
end;

// The Linux desktop folder, from XDG_DESKTOP_DIR in user-dirs.dirs (it
// follows the language the account was set up in); '' when there is none.
function WineDesktopFolder: String;
var
  Line, V, Home: String;
  P: Integer;
begin
  Home := UnixHome;
  if Home = '' then Exit('');
  Result := Home + '/Desktop';
  for Line in StringReplace(ReadLocalText(LocalName(
      UnixXdgFolder('XDG_CONFIG_HOME', '/.config') + '/user-dirs.dirs')),
      #13, '', [rfReplaceAll]).Split([#10]) do
  begin
    P := Pos('=', Line);
    if (P = 0) or (Trim(Copy(Line, 1, P - 1)) <> 'XDG_DESKTOP_DIR') then
      Continue;
    V := Trim(Copy(Line, P + 1, MaxInt));
    if (Length(V) >= 2) and (V[1] = '"') and (V[Length(V)] = '"') then
      V := Copy(V, 2, Length(V) - 2);
    if Copy(V, 1, 5) = '$HOME' then V := Home + Copy(V, 6, MaxInt);
    while (Length(V) > 1) and (V[Length(V)] = '/') do Delete(V, Length(V), 1);
    if V = Home then Result := ''      // "$HOME/": no desktop
    else if (V <> '') and (V[1] = '/') then Result := V;
    Break;
  end;
  if (Result <> '') and not DirectoryExists(LocalName(Result)) then
    Result := '';
end;

// The value of AKey in a launcher's text, with "\\" unescaped; '' if missing.
function EntryKey(const AText, AKey: String): String;
var
  Line: String;
  P: Integer;
begin
  Result := '';
  for Line in StringReplace(AText, #13, '', [rfReplaceAll]).Split([#10]) do
  begin
    P := Pos('=', Line);
    if (P > 1) and (Trim(Copy(Line, 1, P - 1)) = AKey) then
      Exit(StringReplace(Trim(Copy(Line, P + 1, MaxInt)), '\\', '\',
        [rfReplaceAll]));
  end;
end;

// True when the launcher exists and starts this very copy of manot.
function WineLauncherIsMine(const AUnixFile: String): Boolean;
var
  Me: String;
begin
  Me := UnixName(ExpandFileName(ParamStr(0)));
  Result := (AUnixFile <> '') and (Me <> '') and
    (EntryKey(ReadLocalText(LocalName(AUnixFile)), PROGRAM_KEY) = Me);
end;

function WineLauncherExists: Boolean;
var
  Desk: String;
begin
  if UnixHome = '' then Exit(False);
  Desk := WineDesktopFolder;
  if Desk = '' then Result := WineLauncherIsMine(WineMenuFile)
  else Result := WineLauncherIsMine(Desk + '/' + WINE_ENTRY);
end;

// Runs a Linux program, given by its Linux path, and waits; failures are
// ignored. Its output is not piped: Wine would then never see the pipe close.
procedure RunUnix(const AUnixProgram: String; const AArgs: array of String);
var
  P: TProcess;
  POwner: specialize TOwned<TProcess>;
  Exe, A: String;
begin
  Exe := LocalName(AUnixProgram);
  if (Exe = '') or not FileExists(Exe) then Exit;
  P := POwner.Own(TProcess.Create(nil));
  P.Executable := Exe;
  for A in AArgs do P.Parameters.Add(A);
  P.Options := [poWaitOnExit, poNoConsole];
  try
    P.Execute;
  except
    // not run: the launcher still works from the menu
  end;
end;

function UnixTool(const AName: String): String;
const
  PLACES: array[0..2] of String = ('/usr/bin/', '/bin/', '/usr/local/bin/');
var
  D: String;
begin
  for D in PLACES do if FileExists(LocalName(D + AName)) then Exit(D + AName);
  Result := '';
end;

// Desktop icons, unlike menu entries, must be executable, and GNOME (and
// others using gio) only starts one marked trusted.
procedure MakeLaunchable(const AUnixFile: String);
var
  Tool: String;
begin
  Tool := UnixTool('chmod');
  if Tool <> '' then RunUnix(Tool, ['755', AUnixFile]);
  Tool := UnixTool('gio');
  if Tool <> '' then RunUnix(Tool, ['set', AUnixFile,
      'metadata::trusted', 'true']);
end;

function EntryEscape(const s: String): String;
begin
  Result := StringReplace(s, '\', '\\', [rfReplaceAll]);
end;

function BuildWineEntry(const AUnixProgram, AUnixIcon: String): String;
var
  Prefix, Loader, Exec: String;
begin
  Prefix := WineVariablePath('WINECONFIGDIR');
  Loader := WineVariablePath('WINELOADER');
  if Loader = '' then Loader := 'wine';
  // DesktopExecQuote also escapes for the key's own syntax.
  Exec := DesktopExecQuote(Loader) + ' ' + DesktopExecQuote(AUnixProgram);
  if Prefix <> '' then Exec :=
      'env ' + DesktopExecQuote('WINEPREFIX=' + Prefix) + ' ' + Exec;
  Result :=
    '[Desktop Entry]' + #10 + 'Version=1.0' + #10 + 'Type=Application' +
    #10 + 'Name=manot (Wine)' + #10 +
    'GenericName=Mishloach Manot fundraiser manager (Windows build, via Wine)'
    +
    #10 + 'Comment=Run a synagogue''s Mishloach Manot fundraiser' + #10;
  if AUnixIcon <> '' then Result :=
      Result + 'Icon=' + EntryEscape(AUnixIcon) + #10;
  Result := Result + 'Path=' +
    EntryEscape(Copy(AUnixProgram, 1, LastDelimiter('/', AUnixProgram) - 1)) +
    #10 + 'TryExec=' + EntryEscape(Loader) + #10 + 'Exec=' +
    Exec + #10 + 'Terminal=false' + #10 + 'StartupWMClass=' +
    LowerCase(Copy(AUnixProgram, LastDelimiter('/', AUnixProgram) +
    1, MaxInt)) + #10 + 'Categories=Office;' + #10 +
    'Keywords=Purim;mishloach;manot;synagogue;fundraiser;wine;' +
    #10 + PROGRAM_KEY + '=' + EntryEscape(AUnixProgram) + #10;
end;

function CreateWineLauncher(out AWhere, AError: String): Boolean;
var
  Prog, Icon, Text, Desk, MenuError: String;
begin
  AWhere := '';
  AError := '';
  Result := False;
  if UnixHome = '' then
  begin
    AError := 'the Linux home folder could not be found';
    Exit;
  end;
  Prog := UnixName(ExpandFileName(ParamStr(0)));
  if Prog = '' then
  begin
    AError := 'Wine could not give the Linux name of ' + ParamStr(0);
    Exit;
  end;
  Icon := WineIconFile;
  // MakeFolder first: SavePngIcon's ForceDirectories can fail under Wine.
  if not (MakeFolder(ExtractFileDir(LocalName(Icon))) and
    SavePngIcon(LocalName(Icon))) then Icon := '';
  Text := BuildWineEntry(Prog, Icon);
  Desk := WineDesktopFolder;
  if Desk <> '' then
  begin
    AWhere := Desk + '/' + WINE_ENTRY;
    Result := WriteUnixText(AWhere, Text, AError);
    if Result then MakeLaunchable(AWhere);
  end;
  // The applications-menu entry, under the same name (its desktop file ID).
  if WriteUnixText(WineMenuFile, Text, MenuError) then
  begin
    if Desk = '' then
    begin
      AWhere := WineMenuFile;
      Result := True;
    end;
  end
  else if Desk = '' then AError := MenuError
  else
    LogError('Writing the applications-menu entry: ' + MenuError);
  if Result then LogInfo('Desktop icon (Wine): ' + AWhere + ' -> ' + Prog)
  else LogError('Desktop icon (Wine) not made: ' + AError);
end;

// manot.lnk in the desktop folder ACSIDL; '' if there is no such folder.
function ShortcutIn(ACSIDL: LongInt): String;
var
  Buf: array[0..MAX_PATH] of widechar;
begin
  Buf[0] := #0;
  SHGetSpecialFolderPathW(0, @Buf[0], ACSIDL, False);
  Result := UTF8Encode(unicodestring(pwidechar(@Buf[0])));
  if Result <> '' then Result := CombinePath(Result, 'manot.lnk');
end;

// The desktop shortcut's file. Windows shows the user's own desktop and the
// one all users share as one, so a shortcut already on the shared one (from
// the installer, installing for all users) counts; a new one goes on the
// user's own.
function DesktopFile: String;
var
  Shared: String;
begin
  Result := ShortcutIn(CSIDL_DESKTOPDIRECTORY);
  if FileExists(Result) then Exit;
  Shared := ShortcutIn(CSIDL_COMMON_DESKTOPDIRECTORY);
  if (Shared <> '') and FileExists(Shared) then Result := Shared;
end;

function SaveShortcut(const ALink, ATarget: String;
  out AError: String): Boolean;
const
  LOCAL_RPC_E_CHANGED_MODE = HResult($80010106);
var
  HR: HResult;
  Owned: Boolean;
  Obj: IUnknown;
  LINK: IShellLinkW;
  F: IPersistFile;
begin
  Result := False;
  AError := '';
  // COM must be initialized on this thread first; Wine in particular does
  // not forgive a missing CoInitialize.
  HR := CoInitializeEx(nil, COINIT_APARTMENTTHREADED or
    COINIT_DISABLE_OLE1DDE);
  Owned := (HR = S_OK) or (HR = S_FALSE);
  if not (Owned or (HR = LOCAL_RPC_E_CHANGED_MODE)) then
  begin
    AError := 'COM could not be started (0x' + IntToHex(HR, 8) + ')';
    Exit;
  end;
  try
    try
      Obj := CreateComObject(CLSID_ShellLink);
      LINK := Obj as IShellLinkW;
      F := Obj as IPersistFile;
      LINK.SetPath(pwidechar(unicodestring(UTF8Decode(ATarget))));
      LINK.SetWorkingDirectory(
        pwidechar(unicodestring(UTF8Decode(ExtractFileDir(ATarget)))));
      LINK.SetDescription('Mishloach Manot fundraiser manager');
      Result := Succeeded(F.Save(
        pwidechar(unicodestring(UTF8Decode(ALink))), True));
      if not Result then AError := 'the shortcut could not be saved';
    except
      on E: Exception do AError := E.Message;
    end;
  finally
    F := nil;
    LINK := nil;
    Obj := nil;
    if Owned then CoUninitialize;
  end;
end;
{$ENDIF}

function RunningUnderWine: Boolean;
begin
  {$IFDEF WINDOWS}
  CheckWine;
  Result := WineFound;
  {$ELSE}
  Result := False;
  {$ENDIF}
end;

function DesktopIconNote: String;
begin
  {$IFDEF UNIX}
  Result := 'This also puts manot in your applications menu.';
  {$ELSE}
  if RunningUnderWine then
    Result := 'manot is running under Wine, so this makes a Linux desktop icon ' +
      '(and an entry in your applications menu) that starts this Windows copy ' +
      'of manot through Wine.'
  else
    Result := '';
  {$ENDIF}
end;

function CanCreateDesktopIcon: Boolean;
begin
  {$IF DEFINED(WINDOWS) or DEFINED(UNIX)}
  Result := not RunningAsStoreApp;
  {$ELSE}
  Result := False;
  {$ENDIF}
end;

function DesktopIconExists: Boolean;
begin
  {$IFDEF UNIX}
  // With no desktop folder there is only the applications-menu entry to
  // make; once that works there is nothing more to offer.
  if DirectoryExists(ExtractFileDir(DesktopFile)) then
    Result := LauncherWorks(DesktopFile)
  else
    Result := LauncherWorks(CombinePath(CombinePath(XdgDataHome,
      'applications'), 'manot.desktop'));
  {$ELSE}
  {$IFDEF WINDOWS}
  if RunningUnderWine then Result := WineLauncherExists
  else Result := FileExists(DesktopFile);
  {$ELSE}
  Result := False;
  {$ENDIF}
  {$ENDIF}
end;

function CreateDesktopIcon(out AWhere, AError: String): Boolean;
{$IFDEF UNIX}
var
  Exe, MenuError, s: String;
begin
  AError := '';
  AWhere := DesktopFile;
  Exe := LauncherTarget;
  SaveIcon;
  if not DirectoryExists(ExtractFileDir(AWhere)) then
  begin
    AError := 'there is no desktop folder (' + ExtractFileDir(AWhere) + ')';
    Result := False;
  end
  else
  begin
    Result := WriteEntry(AWhere, Exe, AError);
    if Result then
    begin
      // Desktop icons, unlike menu entries, must be executable, and GNOME
      // (and others using gio) only starts one marked trusted.
      FpChmod(AWhere, &755);
      RunCommand('gio', ['set', AWhere, 'metadata::trusted', 'true'],
        s, [poNoConsole]);
    end;
  end;
  // The applications-menu entry, under the same name (its desktop file ID).
  if not WriteEntry(CombinePath(CombinePath(XdgDataHome, 'applications'),
    'manot.desktop'), Exe, MenuError) then
    LogError('Writing the applications-menu entry: ' + MenuError);
  if Result then LogInfo('Desktop icon: ' + AWhere + ' -> ' + Exe)
  else LogError('Desktop icon not made: ' + AError);
end;
{$ELSE}
{$IFDEF WINDOWS}
begin
  if RunningUnderWine then Exit(CreateWineLauncher(AWhere, AError));
  AWhere := DesktopFile;
  AError := '';
  if RunningAsStoreApp then
  begin
    AError := 'manot from the Microsoft Store is started from the Start menu';
    Exit(False);
  end;
  if FileExists(AWhere) then Exit(True);
  Result := SaveShortcut(AWhere, ExpandFileName(ParamStr(0)), AError);
  if Result then LogInfo('Desktop icon: ' + AWhere)
  else LogError('Desktop icon not made: ' + AError);
end;
{$ELSE}
begin
  AWhere := '';
  AError := 'not available on this system';
  Result := False;
end;
{$ENDIF}
{$ENDIF}

end.
