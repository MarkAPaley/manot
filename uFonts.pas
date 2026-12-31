{ manot - Mishloach Manot fundraiser manager

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

{ ==============================================================================
   uFonts

   The two fonts the user can choose (Tools > Screen font, Tools > Button and
   menu font), kept in manot.ini's [Fonts] section:
     - the screen font: every window, and everything in it that has no font
       of its own -- grids, lists, edit boxes, labels, tabs, the status bar.
       A control with a font of its own keeps its typeface when that is a
       fixed-width one (the report memos), but takes the size; any other
       keeps its style (bold) and takes the typeface and size;
     - the button and menu font: every button, and the menus. When it is
       the desktop's font, buttons follow the screen font and menus the
       desktop's.
   Until the user chooses, both are manot's standard fonts (StandardScreen
   Font, StandardButtonFont): a serif for the screen and a bold sans for
   buttons and menus, picked for readability -- DejaVu Serif 12 and DejaVu
   Sans 11 bold on Linux, Georgia 12 and Segoe UI 11 bold on Windows. One
   that is not installed is the desktop's font instead. Tools > Default
   fonts goes back to them.

   Every form gets them, not just the main window: InstallFontHooks has the
   screen font put on each form as it is created (so its layout is worked out
   with it), and both fonts applied to its controls when it is first shown.

   Menus are drawn by the desktop, not the LCL, so the menu font is passed
   on in each widgetset's own way:
     - GTK2 (Linux): a GTK resource style for menu items;
     - Qt6 (Linux, the AppImage): not done -- the menus keep the desktop's
       font. A font on the menus' Qt actions and widgets does show, but Qt
       then sizes the menus too narrow and cuts long captions short
       ("Button and...enu font"), with any style; and the LCL keeps the
       menu bar in the window's font.
     - Windows: the LCL already draws each menu item itself (owner-draw);
       handlers on the main menu draw them in the chosen font.
   On other widgetsets menus keep the desktop's font.

   Zoom. Ctrl+mouse wheel, Ctrl+NumPad+ and Ctrl+NumPad- (or Ctrl+= and
   Ctrl+-) make both fonts a point larger or smaller, everywhere, in any
   window, as in filey; the sizes are saved like a choice made in Tools.
   The wheel is caught on each control as fonts are applied to it (before
   a grid or list scrolls with it), the keys by the application before any
   control sees them.

   Widths. The program's grid columns, buttons, text boxes and caption
   labels are given widths in pixels for Ubuntu 11 (GNOME's default font,
   REFERENCE_SAMPLE_WIDTH below). When fonts are
   applied, each of them is widened (or narrowed) by how much wider the
   chosen font's text is than that font's (FontScale: the screen font for
   most, the button font for buttons), and a button is made at least as
   wide as its caption, a pick-only combo box as wide as its longest
   choice. Minimum widths are scaled with the widths, and so is a scroll
   box docked at one side (the Print tab's column of controls). Each control remembers the scale it was sized for,
   so a later change rescales only by the difference. A grid whose columns
   are set again after its window is up (SetColumns, when a data folder
   opens) calls WidthsSet to be scaled at once.
============================================================================== }

unit uFonts;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Menus;

type
  TFontSpec = record
    Name: String;        // '' = the desktop's default typeface
    Size: Integer;       // points; 0 = the default size
    Style: TFontStyles;  // only fsBold and fsItalic are kept
  end;

var
  ScreenFont: TFontSpec;
  ButtonFont: TFontSpec;

procedure LoadFontSettings;
procedure SaveFontSettings;
function IsDefaultFont(const ASpec: TFontSpec): Boolean;
function DefaultFontSpec: TFontSpec;  // the desktop's font
// manot's standard fonts (see the unit header).
function StandardScreenFont: TFontSpec;
function StandardButtonFont: TFontSpec;
function SameFontSpec(const A, B: TFontSpec): Boolean;
// "Noto Sans 11, bold", or "the desktop's default font".
function FontSpecText(const ASpec: TFontSpec): String;

// A font dialog for ASpec. True, with ASpec changed, if the user chose one.
function ChooseFontSpec(const ATitle: String; var ASpec: TFontSpec): Boolean;

// Puts ScreenFont and ButtonFont on AForm and all its controls.
procedure ApplyFonts(AForm: TCustomForm);
// ApplyFonts for every open form, and ApplyMenuFont for AMenu; after a change.
procedure ApplyFontsEverywhere(AMenu: TMainMenu);
// ButtonFont on the menus (see the unit header).
procedure ApplyMenuFont(AMenu: TMainMenu);
// Has every form created from now on get the fonts (see the unit header).
procedure InstallFontHooks;
// Both fonts ADelta points larger (or smaller), saved and applied to every
// window; OnFontsZoomed then runs (the main window refits its columns).
procedure ZoomFonts(ADelta: Integer);

var
  // the menu ApplyFontsEverywhere was last given, for ZoomFonts
  ZoomMenu: TMainMenu = nil;
  OnFontsZoomed: TNotifyEvent = nil;

// How much wider the screen font's (or, ForButtons, the button font's) text
// is than the desktop font's: the factor for widths set in pixels.
function FontScale(ForButtons: Boolean = False): double;
// To call after setting a control's widths (a grid's columns) in pixels
// for the desktop's font, once its window may already have the fonts:
// scales them for the current ones now (see the unit header).
procedure WidthsSet(AControl: TControl);

implementation

uses
  {$IFDEF LCLGTK2}gtk2, glib2,{$ENDIF}
  {$IFDEF LCLWIN32}LCLIntf, LCLProc,{$ENDIF}
  LCLType,
  Math, Generics.Collections, Dialogs, StdCtrls, Grids, DBGrids,
  uSettings, uMUtils;

type
  TControlAccess = class(TControl);
  TGridAccess = class(TCustomGrid);
  TComboAccess = class(TCustomComboBox);
  TDBGridAccess = class(TCustomDBGrid);

  // The scale each sized control's widths are for (see "Widths" in the
  // unit header); a control leaves the table when it is freed.
  TWidthScales = specialize TDictionary<TControl, double>;
  TWidthWatch = class(TComponent)
  protected
    procedure Notification(AComponent: TComponent;
      Operation: TOperation); override;
  end;

  // Receives the Screen notifications (they must be methods) and, on
  // Windows, draws the menus.
  TFontHooks = class(TComponent)
  public
    procedure FormAdded(Sender: TObject; Form: TCustomForm);
    procedure ActiveFormChanged(Sender: TObject; Form: TCustomForm);
    procedure KeyDownBefore(Sender: TObject; var Key: word;
      Shift: TShiftState);
    procedure ZoomWheel(Sender: TObject; Shift: TShiftState;
      WheelDelta: Integer; MousePos: TPoint; var Handled: Boolean);
    {$IFDEF LCLWIN32}
    procedure MeasureMenuItem(Sender: TObject; ACanvas: TCanvas;
      var AWidth, AHeight: Integer);
    procedure DrawMenuItem(Sender: TObject; ACanvas: TCanvas; ARect: TRect;
      AState: TOwnerDrawState);
    {$ENDIF}
  end;

const
  // The hidden component a form is marked with once it has the fonts of
  // FGeneration; Tag holds that generation.
  MARKER_NAME = 'manotFontMarker';

var
  FHooks: TFontHooks = nil;
  FGeneration: Integer = 1;
  FWidthScales: TWidthScales = nil;
  FWidthWatch: TWidthWatch = nil;
  FScalesValid: Boolean = False;
  FScreenScale: double = 1;
  FButtonScale: double = 1;

function DefaultFontSpec: TFontSpec;
begin
  Result.Name := '';
  Result.Size := 0;
  Result.Style := [];
end;

// AName at ASize points in AStyle, or the desktop's font if AName is not
// installed.
function InstalledSpec(const AName: String; ASize: Integer;
  AStyle: TFontStyles): TFontSpec;
begin
  if Screen.Fonts.IndexOf(AName) < 0 then Exit(DefaultFontSpec);
  Result.Name := AName;
  Result.Size := ASize;
  Result.Style := AStyle;
end;

function StandardScreenFont: TFontSpec;
begin
  {$IFDEF WINDOWS}
  Result := InstalledSpec('Georgia', 12, []);
  {$ELSE}
  Result := InstalledSpec('DejaVu Serif', 12, []);
  {$ENDIF}
end;

function StandardButtonFont: TFontSpec;
begin
  {$IFDEF WINDOWS}
  Result := InstalledSpec('Segoe UI', 11, [fsBold]);
  {$ELSE}
  Result := InstalledSpec('DejaVu Sans', 11, [fsBold]);
  {$ENDIF}
end;

function SameFontSpec(const A, B: TFontSpec): Boolean;
begin
  Result := SameText(A.Name, B.Name) and (A.Size = B.Size) and
    (A.Style = B.Style);
end;

function IsDefaultFont(const ASpec: TFontSpec): Boolean;
begin
  Result := (ASpec.Name = '') and (ASpec.Size = 0) and (ASpec.Style = []);
end;

function FontSpecText(const ASpec: TFontSpec): String;
begin
  if IsDefaultFont(ASpec) then Exit('the desktop''s default font');
  if ASpec.Name = '' then Result := 'Default' else Result := ASpec.Name;
  if ASpec.Size > 0 then Result := Result + ' ' + IntToStr(ASpec.Size);
  if fsBold in ASpec.Style then Result := Result + ', bold';
  if fsItalic in ASpec.Style then Result := Result + ', italic';
end;

// The font saved under APrefix, or AStandard if none has been chosen yet.
function ReadSpec(const APrefix: String;
  const AStandard: TFontSpec): TFontSpec;
begin
  if not Settings.ValueExists(INI_FONTS, APrefix + 'Name') then
    Exit(AStandard);
  Result.Name := Trim(Settings.ReadString(INI_FONTS, APrefix + 'Name', ''));
  Result.Size := Settings.ReadInteger(INI_FONTS, APrefix + 'Size', 0);
  if (Result.Size < 0) or (Result.Size > 72) then Result.Size := 0;
  Result.Style := [];
  if Settings.ReadBool(INI_FONTS, APrefix + 'Bold', False) then
    Include(Result.Style, fsBold);
  if Settings.ReadBool(INI_FONTS, APrefix + 'Italic', False) then
    Include(Result.Style, fsItalic);
end;

procedure WriteSpec(const APrefix: String; const ASpec: TFontSpec);
begin
  Settings.WriteString(INI_FONTS, APrefix + 'Name', ASpec.Name);
  Settings.WriteInteger(INI_FONTS, APrefix + 'Size', ASpec.Size);
  Settings.WriteBool(INI_FONTS, APrefix + 'Bold', fsBold in ASpec.Style);
  Settings.WriteBool(INI_FONTS, APrefix + 'Italic', fsItalic in ASpec.Style);
end;

procedure LoadFontSettings;
begin
  ScreenFont := ReadSpec('Screen', StandardScreenFont);
  ButtonFont := ReadSpec('Button', StandardButtonFont);
  FScalesValid := False;
end;

procedure SaveFontSettings;
begin
  WriteSpec('Screen', ScreenFont);
  WriteSpec('Button', ButtonFont);
  SaveSettings;
end;

procedure SpecToFont(const ASpec: TFontSpec; AFont: TFont);
begin
  if ASpec.Name = '' then AFont.Name := 'default' else AFont.Name :=
      ASpec.Name;
  AFont.Size := ASpec.Size;
  AFont.Style := ASpec.Style;
end;

function FontToSpec(AFont: TFont): TFontSpec;
begin
  Result.Name := AFont.Name;
  if SameText(Result.Name, 'default') then Result.Name := '';
  Result.Size := AFont.Size;
  if Result.Size < 0 then Result.Size := 0;
  Result.Style := AFont.Style * [fsBold, fsItalic];
end;

function IsFixedWidth(const AName: String): Boolean;
var
  s: String;
begin
  s := LowerCase(AName);
  Result := (s = 'consolas') or (s = 'monospace') or
    (Pos('mono', s) > 0) or (Pos('courier', s) > 0) or (s = 'fixed');
end;

function ChooseFontSpec(const ATitle: String; var ASpec: TFontSpec): Boolean;
var
  D: TFontDialog;
  DOwner: specialize TOwned<TFontDialog>;
begin
  D := DOwner.Own(TFontDialog.Create(nil));
  D.Title := ATitle;
  D.Options := D.Options - [fdEffects];
  SpecToFont(ASpec, D.Font);
  Result := D.Execute;
  if Result then ASpec := FontToSpec(D.Font);
end;

// The width of AText in AFont, in pixels.
function TextWidthIn(AFont: TFont; const AText: String): Integer;
var
  B: TBitmap;
  BOwner: specialize TOwned<TBitmap>;
begin
  B := BOwner.Own(TBitmap.Create);
  B.SetSize(4, 4);
  B.Canvas.Font.Assign(AFont);
  Result := B.Canvas.TextWidth(AText);
end;

// The width of a sample of ordinary text in ASpec's font, in pixels.
// SampleWidth's text in the font the program's pixel widths were chosen
// for (Ubuntu 11, GNOME's default, at 96 pixels per inch). Not the desktop's
// own font: Windows' (Segoe UI, at whatever size its text-size setting
// gives) can be wider or narrower than that, and the widths would then be
// scaled for fonts they were never chosen for.
const
  REFERENCE_SAMPLE_WIDTH = 489;

function SampleWidth(const ASpec: TFontSpec): Integer;
const
  SAMPLE = 'The Rosenbaum Family, 11 Maple Ave: Matched, adds phone 973-555-0101';
var
  B: TBitmap;
  BOwner: specialize TOwned<TBitmap>;
begin
  B := BOwner.Own(TBitmap.Create);
  B.SetSize(4, 4);
  SpecToFont(ASpec, B.Canvas.Font);
  Result := B.Canvas.TextWidth(SAMPLE);
end;

function FontScale(ForButtons: Boolean): double;
var
  Base: Integer;
  BtnSpec: TFontSpec;
begin
  if not FScalesValid then
  begin
    FScreenScale := 1;
    FButtonScale := 1;
    // what the program's widths were chosen for, at this screen's PPI
    Base := Round(REFERENCE_SAMPLE_WIDTH * Screen.PixelsPerInch / 96);
    if Base > 0 then
    begin
      FScreenScale := SampleWidth(ScreenFont) / Base;
      if IsDefaultFont(ButtonFont) then
        BtnSpec := ScreenFont else BtnSpec := ButtonFont;
      FButtonScale := SampleWidth(BtnSpec) / Base;
    end;
    // never wildly off, whatever a font reports
    FScreenScale := EnsureRange(FScreenScale, 0.6, 2.5);
    FButtonScale := EnsureRange(FButtonScale, 0.6, 2.5);
    FScalesValid := True;
  end;
  if ForButtons then Result := FButtonScale else Result := FScreenScale;
end;

procedure TWidthWatch.Notification(AComponent: TComponent;
  Operation: TOperation);
begin
  inherited Notification(AComponent, Operation);
  if (Operation = opRemove) and (FWidthScales <> nil) and
    (AComponent is TControl) then FWidthScales.Remove(TControl(AComponent));
end;

// True for the controls whose widths are scaled: grids, and fixed-width
// buttons, text boxes, combo boxes and labels whose width is their own (not
// stretched by their alignment or anchors).
function HasOwnWidth(AControl: TControl): Boolean;
begin
  if AControl is TCustomGrid then Exit(True);
  // a column of controls docked at one side (the Print tab's)
  if (AControl is TScrollBox) and (AControl.Align in [alLeft, alRight]) then
    Exit(True);
  if not ((AControl is TCustomButton) or (AControl is TCustomEdit) or
    (AControl is TCustomComboBox) or (AControl is TCustomLabel)) then
    Exit(False);
  // a button or label that sizes itself already fits its font (for edits
  // and combo boxes AutoSize is only their height)
  if ((AControl is TCustomButton) or (AControl is TCustomLabel)) and
    TControlAccess(AControl).AutoSize then Exit(False);
  if AControl.Align in [alTop, alBottom, alClient] then Exit(False);
  Result := not ([akLeft, akRight] <= AControl.Anchors) or
    (AControl.Align in [alLeft, alRight]);
end;

// Scales AControl's widths from the scale they were set for (the desktop
// font's, 1, when it has none on record) to the current one.
procedure ScaleWidths(AControl: TControl);
var
  Want, Have, R: double;
  k, Need: Integer;
  G: TGridAccess;
  DG: TDBGridAccess;
  C: TControlAccess;
begin
  if not HasOwnWidth(AControl) then Exit;
  Want := FontScale(AControl is TCustomButton);
  if (FWidthScales = nil) or not FWidthScales.TryGetValue(AControl, Have) then
    Have := 1;
  R := Want / Have;
  if Abs(R - 1) >= 0.02 then
  begin
    if AControl is TCustomDBGrid then
    begin
      DG := TDBGridAccess(AControl);
      for k := 0 to DG.Columns.Count - 1 do
        DG.Columns[k].Width := Round(DG.Columns[k].Width * R);
    end
    else if AControl is TCustomGrid then
    begin
      G := TGridAccess(AControl);
      for k := 0 to G.ColCount - 1 do
        G.ColWidths[k] := Round(G.ColWidths[k] * R);
    end
    else
    begin
      if AControl.Constraints.MinWidth > 0 then
        AControl.Constraints.MinWidth := Round(AControl.Constraints.MinWidth * R);
      AControl.Width := Round(AControl.Width * R);
    end;
  end;
  // a pick-only combo box at least as wide as its longest choice, with room
  // for the arrow
  if (AControl is TCustomComboBox) and
    (TComboAccess(AControl).Style = csDropDownList) then
  begin
    Need := 0;
    for k := 0 to TComboAccess(AControl).Items.Count - 1 do
      Need := Max(Need, TextWidthIn(AControl.Font,
        TComboAccess(AControl).Items[k]));
    if Need > 0 then
    begin
      Need := Need + AControl.Scale96ToFont(40);
      if AControl.Width < Need then AControl.Width := Need;
    end;
  end;
  // a button at least as wide as its caption, with room either side
  C := TControlAccess(AControl);
  if (AControl is TCustomButton) and (C.Caption <> '') then
  begin
    Need := TextWidthIn(C.Font, StringReplace(C.Caption, '&', '', [])) +
      AControl.Scale96ToFont(24);
    if AControl.Width < Need then AControl.Width := Need;
  end;
  if FWidthScales = nil then
  begin
    FWidthScales := TWidthScales.Create;
    FWidthWatch := TWidthWatch.Create(nil);
  end;
  if not FWidthScales.ContainsKey(AControl) then
    AControl.FreeNotification(FWidthWatch);
  FWidthScales.AddOrSetValue(AControl, Want);
end;

procedure WidthsSet(AControl: TControl);
begin
  if FWidthScales <> nil then FWidthScales.Remove(AControl);
  ScaleWidths(AControl);
end;

procedure ApplyToControl(AControl: TControl);
var
  C: TControlAccess;
  k: Integer;
begin
  C := TControlAccess(AControl);
  if AControl is TCustomButton then
  begin
    if IsDefaultFont(ButtonFont) then C.ParentFont := True
    else SpecToFont(ButtonFont, C.Font);
  end
  else if not C.ParentFont then
  begin
    if IsFixedWidth(C.Font.Name) then C.Font.Size := ScreenFont.Size
    else
    begin
      if ScreenFont.Name = '' then
        C.Font.Name := 'default' else C.Font.Name := ScreenFont.Name;
      C.Font.Size := ScreenFont.Size;
    end;
  end;
  ScaleWidths(AControl);
  // Ctrl+wheel zooms wherever the mouse is (before a grid scrolls with it);
  // adding it again moves it, never doubles it
  if FHooks <> nil then AControl.AddHandlerOnMouseWheel(
      @FHooks.ZoomWheel, False);
  if AControl is TWinControl then
    for k := 0 to TWinControl(AControl).ControlCount - 1 do
      ApplyToControl(TWinControl(AControl).Controls[k]);
end;

procedure MarkForm(AForm: TCustomForm);
var
  M: TComponent;
begin
  M := AForm.FindComponent(MARKER_NAME);
  if M = nil then
  begin
    M := TComponent.Create(AForm);
    M.Name := MARKER_NAME;
  end;
  M.Tag := FGeneration;
end;

procedure ApplyFonts(AForm: TCustomForm);
var
  k: Integer;
begin
  AForm.DisableAutoSizing;
  try
    SpecToFont(ScreenFont, AForm.Font);
    for k := 0 to AForm.ControlCount - 1 do ApplyToControl(AForm.Controls[k]);
  finally
    AForm.EnableAutoSizing;
  end;
  MarkForm(AForm);
end;

{$IFDEF LCLGTK2}
// The desktop's own font, as GTK has it ("Ubuntu 11"), for going back to it.
function GtkDefaultFontName: String;
var
  P: PGChar;
begin
  Result := '';
  P := nil;
  g_object_get(gtk_settings_get_default, 'gtk-font-name', [@P, nil]);
  if P <> nil then
  begin
    Result := StrPas(P);
    g_free(P);
  end;
  if Result = '' then Result := 'Sans 10';
end;

// The trailing size of a Pango font name ("Ubuntu 11" -> 11), or 10.
function PangoSize(const AName: String): Integer;
var
  k: Integer;
begin
  k := Length(AName);
  while (k > 0) and (AName[k] in ['0'..'9', '.']) do Dec(k);
  Result := Round(StrToFloatDef(Copy(AName, k + 1, MaxInt), 10,
    DefaultFormatSettings));
  if Result <= 0 then Result := 10;
end;

var
  FGtkDefault: String = '';

procedure ApplyGtkMenuFont;
var
  Desc, Family: String;
  Size: Integer;
begin
  if FGtkDefault = '' then FGtkDefault := GtkDefaultFontName;
  if IsDefaultFont(ButtonFont) then
    Desc := FGtkDefault
  else
  begin
    Family := ButtonFont.Name;
    if Family = '' then
      Family := Trim(Copy(FGtkDefault, 1, Length(FGtkDefault) -
        Length(IntToStr(PangoSize(FGtkDefault)))));
    Size := ButtonFont.Size;
    if Size <= 0 then Size := PangoSize(FGtkDefault);
    Desc := Family;
    if fsBold in ButtonFont.Style then Desc := Desc + ' Bold';
    if fsItalic in ButtonFont.Style then Desc := Desc + ' Italic';
    Desc := Desc + ' ' + IntToStr(Size);
  end;
  Desc := StringReplace(Desc, '\', '\\', [rfReplaceAll]);
  Desc := StringReplace(Desc, '"', '\"', [rfReplaceAll]);
  // Each call adds a style of the same name, which replaces the last one.
  gtk_rc_parse_string(PChar('style "manot-menu-font" { font_name = "' + Desc + '" }' +
    LineEnding + 'widget_class "*<GtkMenuItem>*" style "manot-menu-font"'));
  gtk_rc_reset_styles(gtk_settings_get_default);
end;
{$ENDIF}

{$IFDEF LCLWIN32}
const
  DT_HIDEPREFIX = $00100000;

function MenuText(const ACaption: String): String;
begin
  // The caption as shown: "&&" is a literal "&", a single "&" marks the
  // access key and is not shown.
  Result := StringReplace(ACaption, '&&', #1, [rfReplaceAll]);
  Result := StringReplace(Result, '&', '', [rfReplaceAll]);
  Result := StringReplace(Result, #1, '&', [rfReplaceAll]);
end;

procedure TFontHooks.MeasureMenuItem(Sender: TObject; ACanvas: TCanvas;
  var AWidth, AHeight: Integer);
var
  Item: TMenuItem;
  TH, W: Integer;
begin
  Item := Sender as TMenuItem;
  SpecToFont(ButtonFont, ACanvas.Font);
  TH := ACanvas.TextHeight('Wg');
  if Item.IsLine then
  begin
    AHeight := Max(5, TH div 2);
    Exit;
  end;
  W := ACanvas.TextWidth(MenuText(Item.Caption));
  if Item.IsInMenuBar then
  begin
    AWidth := W + TH;
    AHeight := TH + TH div 2;
  end
  else
  begin
    // A gutter for the check mark on the left, room for the submenu arrow
    // on the right, the shortcut between.
    AWidth := 2 * TH + W + 2 * TH;
    if Item.ShortCut <> 0 then
      AWidth := AWidth + TH + ACanvas.TextWidth(ShortCutToText(Item.ShortCut));
    AHeight := TH + TH div 2;
  end;
end;

procedure TFontHooks.DrawMenuItem(Sender: TObject; ACanvas: TCanvas;
  ARect: TRect; AState: TOwnerDrawState);
var
  Item: TMenuItem;
  R: TRect;
  Flags: Cardinal;
  TH, cx, cy: Integer;
  s: String;
begin
  Item := Sender as TMenuItem;
  SpecToFont(ButtonFont, ACanvas.Font);
  TH := ACanvas.TextHeight('Wg');
  if odSelected in AState then
  begin
    ACanvas.Brush.Color := clHighlight;
    ACanvas.Font.Color := clHighlightText;
  end
  else
  begin
    if Item.IsInMenuBar then ACanvas.Brush.Color := clMenuBar
    else ACanvas.Brush.Color := clMenu;
    ACanvas.Font.Color := clMenuText;
  end;
  if (odDisabled in AState) or (odGrayed in AState) or not Item.Enabled then
    ACanvas.Font.Color := clGrayText;
  ACanvas.Brush.Style := bsSolid;
  ACanvas.FillRect(ARect);
  if Item.IsLine then
  begin
    // A separator: Windows hands these to the handler too.
    cy := (ARect.Top + ARect.Bottom) div 2;
    ACanvas.Pen.Width := 1;
    ACanvas.Pen.Color := clBtnShadow;
    ACanvas.Line(ARect.Left + 4, cy, ARect.Right - 4, cy);
    ACanvas.Pen.Color := clBtnHighlight;
    ACanvas.Line(ARect.Left + 4, cy + 1, ARect.Right - 4, cy + 1);
    Exit;
  end;
  ACanvas.Brush.Style := bsClear;
  Flags := DT_SINGLELINE or DT_VCENTER;
  if odNoAccel in AState then Flags := Flags or DT_HIDEPREFIX;
  R := ARect;
  s := Item.Caption;
  if Item.IsInMenuBar then
    LCLIntf.DrawText(ACanvas.Handle, PChar(s), Length(s), R, Flags or DT_CENTER)
  else
  begin
    if Item.Checked then
    begin
      // A tick in the gutter.
      ACanvas.Pen.Color := ACanvas.Font.Color;
      ACanvas.Pen.Width := Max(1, TH div 8);
      cx := R.Left + TH;
      cy := (R.Top + R.Bottom) div 2;
      ACanvas.Line(cx - TH div 3, cy, cx - TH div 10, cy + TH div 4);
      ACanvas.Line(cx - TH div 10, cy + TH div 4, cx + TH div 3, cy - TH div 4);
    end;
    R.Left := R.Left + 2 * TH;
    R.Right := R.Right - 2 * TH;
    LCLIntf.DrawText(ACanvas.Handle, PChar(s), Length(s), R, Flags or DT_LEFT);
    if Item.ShortCut <> 0 then
    begin
      s := ShortCutToText(Item.ShortCut);
      LCLIntf.DrawText(ACanvas.Handle, PChar(s), Length(s), R,
        DT_SINGLELINE or DT_VCENTER or DT_RIGHT or DT_NOPREFIX);
    end;
  end;
end;

// Windows works out a menu item's size once; changing its caption makes it
// ask again.
procedure RemeasureItems(AItem: TMenuItem);
var
  k: Integer;
  s: String;
begin
  for k := 0 to AItem.Count - 1 do
  begin
    if not AItem[k].IsLine then
    begin
      s := AItem[k].Caption;
      AItem[k].Caption := s + ' ';
      AItem[k].Caption := s;
    end;
    RemeasureItems(AItem[k]);
  end;
end;
{$ENDIF}

procedure ApplyMenuFont(AMenu: TMainMenu);
begin
  {$IFDEF LCLGTK2}
  ApplyGtkMenuFont;
  {$ENDIF}
  {$IFDEF LCLWIN32}
  if AMenu = nil then Exit;
  if FHooks = nil then FHooks := TFontHooks.Create(nil);
  if IsDefaultFont(ButtonFont) then
  begin
    AMenu.OnMeasureItem := nil;
    AMenu.OnDrawItem := nil;
  end
  else
  begin
    AMenu.OnMeasureItem := @FHooks.MeasureMenuItem;
    AMenu.OnDrawItem := @FHooks.DrawMenuItem;
  end;
  RemeasureItems(AMenu.Items);
  {$ENDIF}
end;

procedure ApplyFontsEverywhere(AMenu: TMainMenu);
var
  k: Integer;
begin
  if AMenu <> nil then ZoomMenu := AMenu;
  Inc(FGeneration);
  FScalesValid := False;
  for k := 0 to Screen.CustomFormCount - 1 do
    ApplyFonts(Screen.CustomForms[k]);
  ApplyMenuFont(AMenu);
end;

procedure TFontHooks.FormAdded(Sender: TObject; Form: TCustomForm);
begin
  // Before any of the form's controls exist: those that take their font
  // from it are made with this one, and so laid out for it.
  SpecToFont(ScreenFont, Form.Font);
end;

procedure TFontHooks.ActiveFormChanged(Sender: TObject; Form: TCustomForm);
var
  M: TComponent;
begin
  if Form = nil then Exit;
  M := Form.FindComponent(MARKER_NAME);
  if (M = nil) or (M.Tag <> FGeneration) then ApplyFonts(Form);
end;

procedure TFontHooks.KeyDownBefore(Sender: TObject; var Key: word;
  Shift: TShiftState);
begin
  if Shift * [ssCtrl, ssAlt, ssShift] <> [ssCtrl] then Exit;
  case Key of
    VK_ADD, VK_OEM_PLUS: ZoomFonts(1);
    VK_SUBTRACT, VK_OEM_MINUS: ZoomFonts(-1);
    else
      Exit;
  end;
  Key := 0;
end;

procedure TFontHooks.ZoomWheel(Sender: TObject; Shift: TShiftState;
  WheelDelta: Integer; MousePos: TPoint; var Handled: Boolean);
begin
  if Handled or (Shift * [ssCtrl, ssAlt, ssShift] <> [ssCtrl]) or
    (WheelDelta = 0) then Exit;
  if WheelDelta > 0 then ZoomFonts(1) else ZoomFonts(-1);
  Handled := True;
end;

function ZoomedSpec(const ASpec: TFontSpec; ADelta: Integer): TFontSpec;
begin
  Result := ASpec;
  if Result.Size <= 0 then Result.Size := Max(Screen.SystemFont.Size, 10);
  Result.Size := EnsureRange(Result.Size + ADelta, 7, 40);
end;

procedure ZoomFonts(ADelta: Integer);
begin
  if ADelta = 0 then Exit;
  ScreenFont := ZoomedSpec(ScreenFont, ADelta);
  // a button font that follows the screen font follows it here too
  if not IsDefaultFont(ButtonFont) then
    ButtonFont := ZoomedSpec(ButtonFont, ADelta);
  SaveFontSettings;
  ApplyFontsEverywhere(ZoomMenu);
  if Assigned(OnFontsZoomed) then OnFontsZoomed(nil);
end;

procedure InstallFontHooks;
begin
  if FHooks = nil then FHooks := TFontHooks.Create(nil);
  Screen.AddHandlerFormAdded(@FHooks.FormAdded);
  Screen.AddHandlerActiveFormChanged(@FHooks.ActiveFormChanged);
  Application.AddOnKeyDownBeforeHandler(@FHooks.KeyDownBefore);
end;

initialization
  ScreenFont := DefaultFontSpec;
  ButtonFont := DefaultFontSpec;

finalization
  if FHooks <> nil then
  begin
    Screen.RemoveHandlerFormAdded(@FHooks.FormAdded);
    Screen.RemoveHandlerActiveFormChanged(@FHooks.ActiveFormChanged);
    if Application <> nil then
      Application.RemoveOnKeyDownBeforeHandler(@FHooks.KeyDownBefore);
    FreeAndNil(FHooks);
  end;
  FreeAndNil(FWidthScales);
  FreeAndNil(FWidthWatch);
end.
