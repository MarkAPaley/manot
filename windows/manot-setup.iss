; Inno Setup script for the manot Windows installer.
;
; Built by bundleme.sh (Inno Setup's ISCC.exe under Wine), which passes:
;   /DManotVersion=<version>   manot.lpi's version
;   /DManotArch=win64|win32    which build this installer is for
;   /DManotBin=<folder>        bin\<target>, holding manot.exe
;   /DManotRoot=<folder>       src: fonts\, assets\, license.txt, manot.ico
; and /O, /F for the output folder and file name.
;
; Installs for the current user by default (no administrator rights needed);
; the first page offers installing for all users instead. manot keeps its
; settings in %LOCALAPPDATA%\manot and its data in a folder the user
; chooses (manot-data in the user's folder at first); uninstalling leaves
; both alone.

#ifndef ManotVersion
  #error ManotVersion is not defined (run this through bundleme.sh)
#endif
#ifndef ManotArch
  #define ManotArch "win64"
#endif
#ifndef ManotBin
  #error ManotBin is not defined (run this through bundleme.sh)
#endif
#ifndef ManotRoot
  #error ManotRoot is not defined (run this through bundleme.sh)
#endif

[Setup]
; Never change AppId: it is how a newer installer finds the older install.
AppId={{BAEC753F-812C-4A2A-8A0A-60B1EABEEAD2}
AppName=manot
AppVersion={#ManotVersion}
AppVerName=manot {#ManotVersion}
AppPublisher=Mark A Paley Software
VersionInfoVersion={#ManotVersion}
VersionInfoProductName=manot
VersionInfoDescription=manot setup
DefaultDirName={autopf}\manot
DefaultGroupName=manot
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
LicenseFile={#ManotRoot}\license.txt
SetupIconFile={#ManotRoot}\manot.ico
UninstallDisplayIcon={app}\manot.exe
UninstallDisplayName=manot {#ManotVersion}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
#if ManotArch == "win64"
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
#endif

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
; The same files as the zip; manot needs fonts\ and assets\ beside it.
Source: "{#ManotBin}\manot.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#ManotRoot}\fonts\*"; DestDir: "{app}\fonts"; Flags: ignoreversion recursesubdirs
Source: "{#ManotRoot}\assets\*"; DestDir: "{app}\assets"; Flags: ignoreversion recursesubdirs
Source: "{#ManotRoot}\license.txt"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\manot"; Filename: "{app}\manot.exe"
Name: "{autodesktop}\manot"; Filename: "{app}\manot.exe"; Tasks: desktopicon; Check: NoShortcutOnOtherDesktop

[Run]
Filename: "{app}\manot.exe"; Description: "{cm:LaunchProgram,manot}"; Flags: nowait postinstall skipifsilent

[Code]
{ The desktop shortcut goes on the desktop of this kind of install: the
  user's own, or the one every user shares (installing for everyone).
  Windows shows the two desktops as one, so a manot shortcut already on the
  other one (made by manot itself, or by an install of the other kind) would
  show twice; then none is made. One on the same desktop is simply
  replaced. }
function NoShortcutOnOtherDesktop: Boolean;
var
  Other: string;
begin
  if IsAdminInstallMode then
    Other := ExpandConstant('{userdesktop}')
  else
    Other := ExpandConstant('{commondesktop}');
  Result := not FileExists(AddBackslash(Other) + 'manot.lnk');
end;
