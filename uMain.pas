{ manot - uMain.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

{ ==============================================================================
   uMain

   The main window: filey's tabbed-notebook layout, one tab per job.

   Households  search box (left), household grid with people, addresses and
               this year's orders underneath (right)
   Groups      groups and their members
   Orders      this year's orders with names; new order; Tally import
   Compute     expands groups, applies reciprocity and caps, writes the
               computed orders, and reports baskets, money, warnings and the
               biggest cards
   Payments    each household's charges, payments and balance
   Baskets     basket types, their contents and the shopping list
   Cards       card designer, preview, fit check, card printing (uCardsTab)
   Print       routes, labels, packing lists, driver sheets, statements,
               calibration (uPrintTabs)
   Archive     master PDF, snapshot, public summary (uPrintTabs, uArchive)
   (File menu) contacts in and out, and a watched folder (uWatch); .csv
               and .vcf files can also be dropped on the window
   Settings    prices and policies for the working year
   Log         every change, with who made it

   The bar across the top shows the working year, Purim's date and the
   season's stage. Moving to "Orders closed" makes new orders late orders
   (allowed, but marked and confirmed).

   The window keeps no data of its own: everything goes through TManotData
   (uData), and searches through TSearchIndex (uSearch), which is rebuilt
   shortly after any household, person or address is saved.
============================================================================== }

unit uMain;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, Menus, ExtCtrls,
  StdCtrls, ComCtrls, Grids, DBGrids, DBCtrls, ValEdit, Spin,
  db, DateTimePicker, DBDateTimePicker, Buttons, LCLType,
  uData, uSearch, uEngine, uMUtils, uPrintTabs, uCardsTab, uWatch;

type

  // The One household tab's scroll box, telling when it scrolls (by bar,
  // wheel or keys: all of them go through ScrollBy). Made in code.
  TRecordScrollBox = class(TScrollBox)
  private
    FOnScrolled: TNotifyEvent;
  public
    procedure ScrollBy(DeltaX, DeltaY: Integer); override;
    property OnScrolled: TNotifyEvent read FOnScrolled write FOnScrolled;
  end;

  // A Yes/No field never filled in shows unticked, not as the "grey"
  // third state (on Windows an alarming dash); it stays empty until clicked.
  TPlainCheckBox = class(TDBCheckBox)
  protected
    procedure DoOnChange; override;
  end;

  { TfrmMain }

  TfrmMain = class(TForm)
    btnAddMembers: TButton;
    btnCompute: TButton;
    btnDeleteOrder: TButton;
    btnImport: TButton;
    btnNewHousehold: TButton;
    btnNewOrder: TButton;
    btnNextStage: TButton;
    btnPrevStage: TButton;
    btnRecordPayment: TButton;
    btnRefreshBalances: TButton;
    btnRemoveMember: TButton;
    btnSaveSettings: TButton;
    btnSetYear: TButton;
    btnShopping: TButton;
    cbBalanceFilter: TComboBox;
    cbOrderFilter: TComboBox;
    edtSearch: TEdit;
    gridAddr: TDBGrid;
    gridBaskets: TDBGrid;
    gridBom: TDBGrid;
    gridGroups: TDBGrid;
    gridHH: TDBGrid;
    gridLog: TDBGrid;
    gridPayments: TDBGrid;
    gridPeople: TDBGrid;
    lblBalanceTotals: TLabel;
    lblComputeHint: TLabel;
    lblHHRecord: TLabel;
    lblMembers: TLabel;
    lblOrderCount: TLabel;
    lblPurim: TLabel;
    lblSearch: TLabel;
    lblSettingsHint: TLabel;
    lblStage: TLabel;
    lblSynagogue: TLabel;
    lblYear: TLabel;
    lblYearCaption: TLabel;
    lbMembers: TListBox;
    MainMenu1: TMainMenu;
    memoHHOrders: TMemo;
    memoReport: TMemo;
    memoShopping: TMemo;
    mnuAbout: TMenuItem;
    mnuCompute: TMenuItem;
    mnuDemo: TMenuItem;
    mnuExit: TMenuItem;
    mnuExportCSV: TMenuItem;
    mnuFile: TMenuItem;
    mnuHelp: TMenuItem;
    mnuHelpSep: TMenuItem;
    mnuLicense: TMenuItem;
    mnuOpen: TMenuItem;
    mnuPack: TMenuItem;
    mnuPrivacy: TMenuItem;
    mnuRebuildKeys: TMenuItem;
    mnuSep1: TMenuItem;
    mnuTools: TMenuItem;
    navAddr: TDBNavigator;
    navBaskets: TDBNavigator;
    navBom: TDBNavigator;
    navGroups: TDBNavigator;
    navHH: TDBNavigator;
    navPayments: TDBNavigator;
    navPeople: TDBNavigator;
    pcHHDetail: TPageControl;
    pcHHView: TPageControl;
    pcMain: TPageControl;
    pnlBasketsLeft: TPanel;
    pnlComputeTop: TPanel;
    pnlGroupsLeft: TPanel;
    pnlHH: TPanel;
    pnlMemberButtons: TPanel;
    pnlMembers: TPanel;
    pnlOrdersTop: TPanel;
    pnlPayTop: TPanel;
    pnlSearch: TPanel;
    pnlSearchButtons: TPanel;
    pnlSettingsTop: TPanel;
    pnlShopping: TPanel;
    pnlTop: TPanel;
    seYear: TSpinEdit;
    sgBalances: TStringGrid;
    sgHits: TStringGrid;
    sgOrders: TStringGrid;
    splBaskets: TSplitter;
    splGroups: TSplitter;
    splHH: TSplitter;
    splHHDetail: TSplitter;
    splPay: TSplitter;
    StatusBar1: TStatusBar;
    tmrIndex: TTimer;
    tmrSearch: TTimer;
    tsAddresses: TTabSheet;
    tsBaskets: TTabSheet;
    tsCompute: TTabSheet;
    tsGroups: TTabSheet;
    tsHHBrowse: TTabSheet;
    tsHHOrders: TTabSheet;
    tsHHRecord: TTabSheet;
    tsHouseholds: TTabSheet;
    tsLog: TTabSheet;
    tsOrders: TTabSheet;
    tsPayments: TTabSheet;
    tsPeople: TTabSheet;
    tsSettings: TTabSheet;
    vleSettings: TValueListEditor;
    procedure btnAddMembersClick(Sender: TObject);
    procedure btnComputeClick(Sender: TObject);
    procedure btnDeleteOrderClick(Sender: TObject);
    procedure btnImportClick(Sender: TObject);
    procedure btnNewHouseholdClick(Sender: TObject);
    procedure btnNewOrderClick(Sender: TObject);
    procedure btnNextStageClick(Sender: TObject);
    procedure btnPrevStageClick(Sender: TObject);
    procedure btnRecordPaymentClick(Sender: TObject);
    procedure btnRefreshBalancesClick(Sender: TObject);
    procedure btnRemoveMemberClick(Sender: TObject);
    procedure btnSaveSettingsClick(Sender: TObject);
    procedure btnSetYearClick(Sender: TObject);
    procedure btnShoppingClick(Sender: TObject);
    procedure cbBalanceFilterChange(Sender: TObject);
    procedure cbOrderFilterChange(Sender: TObject);
    procedure edtSearchChange(Sender: TObject);
    procedure edtSearchKeyDown(Sender: TObject; var Key: word;
      Shift: TShiftState);
    procedure FormCloseQuery(Sender: TObject; var CanClose: Boolean);
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure gridHHDblClick(Sender: TObject);
    procedure mnuAboutClick(Sender: TObject);
    procedure mnuComputeClick(Sender: TObject);
    procedure mnuDemoClick(Sender: TObject);
    procedure mnuExitClick(Sender: TObject);
    procedure mnuExportCSVClick(Sender: TObject);
    procedure mnuLicenseClick(Sender: TObject);
    procedure mnuOpenClick(Sender: TObject);
    procedure mnuPackClick(Sender: TObject);
    procedure mnuPrivacyClick(Sender: TObject);
    procedure mnuRebuildKeysClick(Sender: TObject);
    procedure OpenLinkClick(Sender: TObject);
    procedure pcHHDetailChange(Sender: TObject);
    procedure pcHHViewChanging(Sender: TObject; var AllowChange: Boolean);
    procedure pcMainChange(Sender: TObject);
    procedure sgBalancesDblClick(Sender: TObject);
    procedure sgHitsSelection(Sender: TObject; aCol, aRow: Integer);
    procedure tmrIndexTimer(Sender: TObject);
    procedure tmrSearchTimer(Sender: TObject);

  private
    FArchivePage: TArchivePage;
    FBalanceIDs: TIntArray;
    FBalances: array of record HHID: Integer;
      Charged, Held, Paid: currency;
      Gifts: Integer;
      end;
    FCardsPage: TCardsPage;
    FColHints: TStringList;
    FColTitles: TStringList;
    // grid.FIELD=title (drawn by DrawColumnTitle)     // 'gridName.FIELD=hint', from SetColumns
    FContacts: TContactsWatch;
    // phase 4: contacts, dropped files, watched folder
    FData: TManotData;
    FFitGrids: TFPList;         // the grids whose columns fit what they show
    FFitTimer: TTimer;          // fits them a moment after a change, once
    FGroupNames: TStringList;
    FHaveLast: Boolean;
    FHHBar: TPanel;             // the divider between its captions and fields
    FHHBarAuto: Boolean;
    // the divider follows the captions on screen (not dragged)
    FHHBarDragX: Integer;
    // where the divider was grabbed; -1: not dragging
    FHHFirstEdit: TWinControl;  // the first field on the One household tab
    FHits: TSearchHitArray;
    FIndex: TSearchIndex;
    FLast: TEngineResult;
    FNames: TStringArray;
    FOrderIDs: TIntArray;
    FPrintEnv: TPrintEnv;
    FPrintPage: TPrintPage;
    FSettingKeys: TStringList;
    sbHHRecord: TRecordScrollBox;
    // the One household tab's fields (FormCreate)
    tsCards, tsPrint, tsArchive: TTabSheet;
    procedure ActivateForDialog;
    procedure AddrNewRecord(DataSet: TDataSet);
    procedure AppException(Sender: TObject; E: Exception);
    procedure Archived(Sender: TObject);
    procedure AwayGetText(Sender: TField; var AText: String;
      DisplayText: Boolean);
    procedure AwaySetText(Sender: TField; const AText: String);
    procedure BasketScrolled(DataSet: TDataSet);
    procedure BindGrids;
    procedure BlankDashGetText(Sender: TField; var AText: String;
      DisplayText: Boolean);
    procedure BomNewRecord(DataSet: TDataSet);
    procedure BuildHHRecord;
    procedure ChoiceSetText(Sender: TField; const AText: String);
    procedure ClearLast;
    function ColTitle(AGrid: TDBGrid; AColumn: TColumn): String;
    function ConfirmOrdersOpen(out ALate: Boolean): Boolean;
    procedure ContactsChanged(Sender: TObject);
    procedure CreatePhase4UI;
    procedure CreatePrintTabs;
    procedure CreateSearchClear;
    procedure CreateSettingsMenu;
    function CurrentHHID: Integer;
    function CurrentHousehold(out AName: String): Integer;
    procedure DataChanged(Sender: TObject);
    procedure DateClearKey(Sender: TObject; var Key: word; Shift: TShiftState);
    procedure DBGridPrepare(Sender: TObject; DataCol: Integer;
      Column: TColumn; AState: TGridDrawState);
    procedure DietSetText(Sender: TField; const AText: String);
    procedure DrawColumnTitle(Sender: TObject; const Rect: TRect;
      DataCol: Integer; Column: TColumn; State: TGridDrawState);
    procedure FirstActivate(Sender: TObject);
    procedure FitGrid(AGrid: TDBGrid);
    procedure FitHHCaptions;
    procedure FitTimerTick(Sender: TObject);
    procedure FocusHousehold(AFirstField: Boolean = False);
    procedure FontsZoomed(Sender: TObject);
    procedure GridCheckboxState(Sender: TObject; Column: TColumn;
      var AState: TCheckboxState);
    procedure GridDataChange(Sender: TObject; Field: TField);
    procedure GridHintMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure GridResize(Sender: TObject);
    procedure GridSelectEditor(Sender: TObject; Column: TColumn;
      var Editor: TWinControl);
    procedure GridTopLeft(Sender: TObject);
    function GroupNameOf(AGroupID: Integer): String;
    procedure GroupScrolled(DataSet: TDataSet);
    procedure HebrewKeyPress(Sender: TObject; var UTF8Key: TUTF8Char);
    procedure HHBarDblClick(Sender: TObject);
    procedure HHBarMouseDown(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure HHBarMouseMove(Sender: TObject; Shift: TShiftState;
      X, Y: Integer);
    procedure HHBarMouseUp(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure HHBarPaint(Sender: TObject);
    procedure HHRecordScrolled(Sender: TObject);
    procedure HouseholdScrolled(DataSet: TDataSet);
    function ImportFile(const AFileName: String): Boolean;
    function ImportOrdersFile(const AFileName: String): Boolean;
    function LoadConfiguredDir: String;
    procedure mnuButtonFontClick(Sender: TObject);
    procedure mnuDefaultFontsClick(Sender: TObject);
    procedure mnuDesktopIconClick(Sender: TObject);
    procedure mnuHebrewKeyboardClick(Sender: TObject);
    procedure mnuScreenFontClick(Sender: TObject);
    function NameOf(AHHID: Integer): String;
    procedure NumFieldGetText(Sender: TField; var AText: String;
      DisplayText: Boolean);
    procedure OfferDesktopIcon(Data: PtrInt);
    procedure OpenData(const ADir: String);
    procedure PaymentNewRecord(DataSet: TDataSet);
    procedure PeopleNewRecord(DataSet: TDataSet);
    procedure PickListDropDown(Sender: TObject);
    procedure QueueFit;
    procedure RefreshAll;
    procedure RefreshBalances;
    procedure RefreshHouseholdOrders;
    procedure RefreshMembers;
    procedure RefreshNames;
    procedure RefreshOrders;
    procedure RefreshSettings;
    procedure RefreshStatus;
    procedure RefreshTopBar;
    function RunCompute(ASave: Boolean): Boolean;
    procedure RunSearch;
    procedure SaveConfig;
    procedure SearchClearClick(Sender: TObject);
    procedure SetColumns(AGrid: TDBGrid; const ASpec: array of String);
    procedure SetHints;
    procedure ShowHouseholdsTab(Sender: TObject);
    procedure StartupImport(Data: PtrInt);
    procedure WatchFolderChanged(Sender: TObject);
  end;

var
  frmMain: TfrmMain;

const
  MANOT_VERSION = '1.0.15';
  LE = LineEnding;

implementation

{$R *.lfm}

uses
  Math, StrUtils, Dbf, uDBF, uHebCal, uPicker, uRowMenu, uDialogs, uImport,
  uDemo, uReport, uSeason,
  {$IFDEF LCLQT6}qt6, qtwidgets,{$ENDIF}
  LCLIntf,
  uSettings, uFonts, uDesktop, uGridAlign, uSplitters, uHebKeys, uBroom, uDiet;

const
  // What kind of build this is, for the About box: WPO is defined by the
  // "... WPO Pass1/2" build modes (bundleme.sh), DEBUG by the Debug mode.
  BUILD_KIND = {$IFDEF DEBUG}'Debug build'{$ELSE}{$IFDEF WPO}'WPO build'{$ELSE}'Release build'{$ENDIF}{$ENDIF};

procedure TRecordScrollBox.ScrollBy(DeltaX, DeltaY: Integer);
begin
  inherited ScrollBy(DeltaX, DeltaY);
  if Assigned(FOnScrolled) then FOnScrolled(Self);
end;

const
  // The only values these household fields take, as LETTER=Meaning pairs:
  // the One household tab's radio buttons, the Browse grid's drop-down
  // lists, and the check on what is typed (ChoiceSetText).
  CHOICES_MEMBERTYPE = 'M=Member;N=Non-member;S=Staff';
  CHOICES_STATUS = 'A=Active;D=Deceased;M=Moved away;L=In mourning';
  CHOICES_DELIVMODE = 'D=Deliver;P=Pick up;H=Homebound;S=Ship';
  CHOICES_AWAYPOLICY = '-=Season default;C=Card only;S=Ship;D=Donate;H=Hold';
  // and these of a person and of an address
  CHOICES_ROLE = 'A=Adult;C=Child';
  CHOICES_ADDRTYPE = 'H=Home;W=Winter or seasonal home;C=College;O=Other';
  // shown centred in the grids: the codes (the Cap, an amount, is on the
  // right like the other amounts)
  CENTRED_FIELDS =
    ';MEMBERTYPE;STATUS;DELIVMODE;AWAYPOLICY;DIETFLAGS;ROLE;ADDRTYPE;';
  // a soft hyphen in a column title: where a long word may break onto the
  // next line, with a "-" (DrawColumnTitle); not shown otherwise
  TITLE_SHY = #$C2#$AD;

// ACaption wrapped into AWidth pixels, one line per line ending: at spaces,
// and within a word at a soft hyphen (TITLE_SHY), shown there as "-".
function BreakTitle(ACanvas: TCanvas; const ACaption: String;
  AWidth: Integer): String;
var
  Words, Parts: TStringArray;
  k, j: Integer;
  Line, Sep, Hy: String;
begin
  Result := '';
  Line := '';
  Words := ACaption.Split([' ']);
  for k := 0 to High(Words) do
  begin
    Parts := Words[k].Split([TITLE_SHY]);
    for j := 0 to High(Parts) do
    begin
      if j = 0 then Sep := ' ' else Sep := '';
      // room for the "-" in case the line breaks after this part
      if j < High(Parts) then Hy := '-' else Hy := '';
      if Line = '' then Line := Parts[j]
      else if ACanvas.TextWidth(Line + Sep + Parts[j] + Hy) <= AWidth then
        Line := Line + Sep + Parts[j]
      else
      begin
        if Sep = '' then Line := Line + '-';
        Result := Result + Line + LE;
        Line := Parts[j];
      end;
    end;
  end;
  Result := Result + Line;
end;

function ChoiceCaption(const AField: String): String;
begin
  case AField of
    'MEMBERTYPE': Result := 'Type';
    'STATUS': Result := 'Status';
    'DELIVMODE': Result := 'Delivery';
    'AWAYPOLICY': Result := 'If away';
    'ROLE': Result := 'A/C';
    'ADDRTYPE': Result := 'Type';
    else
      Result := AField;
  end;
end;

// The choices of a household field, or '' for a field without fixed ones.
function FieldChoices(const AField: String): String;
begin
  case AField of
    'MEMBERTYPE': Result := CHOICES_MEMBERTYPE;
    'STATUS': Result := CHOICES_STATUS;
    'DELIVMODE': Result := CHOICES_DELIVMODE;
    'AWAYPOLICY': Result := CHOICES_AWAYPOLICY;
    'ROLE': Result := CHOICES_ROLE;
    'ADDRTYPE': Result := CHOICES_ADDRTYPE;
    else
      Result := '';
  end;
end;

procedure TPlainCheckBox.DoOnChange;
begin
  if (State = cbGrayed) and Assigned(Field) and Field.IsNull then
  begin
    State := cbUnchecked;  // comes back here unticked; nothing is edited
    Exit;
  end;
  inherited DoOnChange;
end;

{ ---------------------------------------------------------------------------
  Start-up, configuration and data folder
  --------------------------------------------------------------------------- }


procedure SetGridHeaders(AGrid: TStringGrid; const ACaptions: array of String;
  const AWidths: array of Integer);
var
  k: Integer;
begin
  AGrid.FixedCols := 0;
  AGrid.ColCount := Length(ACaptions);
  AGrid.RowCount := 1;
  for k := 0 to High(ACaptions) do
  begin
    AGrid.Cells[k, 0] := ACaptions[k];
    if k <= High(AWidths) then AGrid.ColWidths[k] := AWidths[k];
  end;
  WidthsSet(AGrid);  // for the chosen fonts
end;

{ ---------------------------------------------------------------------------
  Orders
  --------------------------------------------------------------------------- }

function SourceCaption(const s: String): String;
begin
  if s = 'R' then Result := 'Reciprocal'
  else if s = 'G' then Result := 'Through group'
  else Result := 'Order';
end;

function StatusCaption(const s: String): String;
begin
  if s = 'C' then Result := 'Held: over cap'
  else if s = 'X' then Result := 'Dropped'
  else Result := '';
end;

// A drop-down list as wide as AWidth, though its box is a narrow column:
// the LCL has no property for it, so each widgetset is asked directly.
procedure WidenDropDown(ACombo: TCustomComboBox; AWidth: Integer);
{$IFDEF LCLQT6}
var
  View, Popup: QWidgetH;
{$ENDIF}
begin
  if not ACombo.HandleAllocated then Exit;
  {$IFDEF LCLQT6}
  View := QComboBox_view(QComboBoxH(TQtComboBox(ACombo.Handle).Widget));
  QWidget_setMinimumWidth(View, AWidth);
  // Qt sizes the popup window (the view's parent) to the box's width, but
  // never below that window's minimum width
  Popup := QWidget_parentWidget(View);
  if Popup <> nil then QWidget_setMinimumWidth(Popup, AWidth);
  {$ENDIF}
  {$IFDEF LCLWIN32}
  SendMessage(ACombo.Handle, $0160 {CB_SETDROPPEDWIDTH}, AWidth, 0);
  {$ENDIF}
end;

type
  TWinControlAccess = class(TWinControl);  // a grid editor's OnUTF8KeyPress

procedure TfrmMain.ActivateForDialog;
var
  Until_: QWord;
begin
  // A message box goes in the middle of the window that is active when it
  // opens. Just after another box closes no window is active for a moment
  // (seen with Qt under GNOME), and the next box then lands at the left of
  // the screen; so make the main window active again first, waiting at most
  // half a second.
  if Active then Exit;
  BringToFront;
  Until_ := GetTickCount64 + 500;
  while not Active and (GetTickCount64 < Until_) do
  begin
    Application.ProcessMessages;
    Sleep(10);
  end;
end;

procedure TfrmMain.AddrNewRecord(DataSet: TDataSet);
begin
  DataSet.FieldByName('HHID').AsInteger := CurrentHHID;
  DataSet.FieldByName('ADDRTYPE').AsString := 'H';
  DataSet.FieldByName('FORDELIV').AsBoolean := True;
  DataSet.FieldByName('FORBILL').AsBoolean := True;
end;

{ ---------------------------------------------------------------------------
  Data events
  --------------------------------------------------------------------------- }

procedure TfrmMain.AppException(Sender: TObject; E: Exception);
var
  t: TTable;
begin
  // Anything not handled where it happened: log it, undo a half-made edit,
  // and say what went wrong in plain words (instead of the LCL's
  // "ignore and risk data corruption" box).
  LogError('Unhandled', E);
  if Assigned(FData) and FData.IsOpen then
    for t := Low(TTable) to High(TTable) do
      if FData.Table(t).State in dsEditModes then try
        FData.Table(t).Cancel;
      except
      end;
  Screen.Cursor := crDefault;
  MessageDlg('Something went wrong:' + LE + LE + E.Message +
    LE + LE + 'Any unsaved change to the current row was undone. ' +
    'The details are in manot.log in the data folder.', mtError, [mbOK], 0);
end;

procedure TfrmMain.Archived(Sender: TObject);
begin
  RefreshTopBar;
end;

procedure TfrmMain.AwayGetText(Sender: TField; var AText: String;
  DisplayText: Boolean);
begin
  AText := Sender.AsString;
  if Trim(AText) = '' then AText := '-';
end;

procedure TfrmMain.AwaySetText(Sender: TField; const AText: String);
begin
  ChoiceSetText(Sender, AText);
end;

procedure TfrmMain.BasketScrolled(DataSet: TDataSet);
var
  id: Integer;
begin
  if DataSet.ControlsDisabled then Exit;
  if DataSet.IsEmpty then id := 0 else id :=
      DataSet.FieldByName('ID').AsInteger;
  FData.Table(tbBomItems).Filter := 'BASKETID = ' + IntToStr(id);
  FData.Table(tbBomItems).Filtered := True;
end;

procedure TfrmMain.BindGrids;
begin
  gridHH.DataSource := FData.Source(tbHousehold);
  navHH.DataSource := FData.Source(tbHousehold);
  // Each column: FIELD:Caption:Width:Hint (the hint shows when the mouse is
  // over the column, and on the One household tab).
  SetColumns(gridHH, [
    'ID:ID:50:The household''s number, given by manot. Type #12 in the search box to find household 12.',
    'LEGALNAME:Legal name:220:The household''s formal name, used for sorting, statements and labels, for example "Cohen, David & Sarah".', 'DONATEDBY:Name on cards:240:How the household is named on the cards it sends, for example "The Cohen Family". Blank: the legal name. Type Anonymous for an anonymous sender.', 'MEMBERTYPE:Type M/N/S:60:M member, N non-member, S staff. Only members get gifts sent to "all members".', 'STATUS:Status:55:' + STATUS_CAPTIONS + '. Deceased households get nothing; Compute warns about gifts to a household in mourning.', 'EMAIL:Email:180:The household''s email, for emailed cards and statements.', 'PHONE:Phone:110:The household''s phone number.', 'RECIPROC:Recip' + TITLE_SHY + 'rocate:80:Ticked: when someone sends to this household and it sends nothing back, Compute adds a gift back from it.', 'RECIPCAP:Cap:60:The most this household spends on gifts back, an amount like the prices (0 or blank: no limit). Past it, gifts back are held for the committee to call about, or dropped (see Settings).', 'DELIVMODE:Delivery:60:' + DELIV_CAPTIONS + '.', 'AWAYPOLICY:If away:60:If the household is away at Purim: C card only, S ship the basket, D donate it, H hold it. - (or blank): the season''s default (Settings tab).', 'DIETFLAGS:Diet:60:' + DIET_CAPTIONS + ', in any combination, for example GF NF (DF, no milk at all, ' + 'covers LF). NF gets the nut-free basket. Labels, packing lists and driver sheets show them, and the card ' + 'that goes with the basket carries the diet note (Settings). - (or blank): none.', 'LISTOPTOUT:Not listed:70:Ticked: left out of the public thank-you list of participating households.', 'ROUTE:Route:60:The delivery route (Print tab, Delivery routes, sets it).', 'STOPNO:Stop:45:The stop number on the route.', 'NOTES:Notes:200:Anything the committee should know; not printed.', 'MOURNTO:Mourning until:115:With Status L, the day mourning ends: until then Compute warns about gifts to the household; after it manot sets it back to Active and clears the date. Blank: until further notice (Delete clears it on the One household tab). This is not a yahrzeit record: manot keeps no dates of death.', 'INMEMORY:In memory of (card line):200:Printed as typed under the household''s name on this season''s cards, for example "In memory of David Cohen". Emptied when the working season moves on to the next year (Settings), so type it again each year where it is wanted.']);
  // a blank "If away" shows as "-", so it can be picked on the One household tab
  FData.Table(tbHousehold).FieldByName('AWAYPOLICY').OnGetText := @AwayGetText;
  // only the letters each of these takes (typed, or picked from the
  // Browse grid's drop-down list)
  FData.Table(tbHousehold).FieldByName('AWAYPOLICY').OnSetText :=
    @ChoiceSetText;
  FData.Table(tbHousehold).FieldByName('MEMBERTYPE').OnSetText :=
    @ChoiceSetText;
  FData.Table(tbHousehold).FieldByName('STATUS').OnSetText := @ChoiceSetText;
  FData.Table(tbHousehold).FieldByName('DELIVMODE').OnSetText :=
    @ChoiceSetText;
  // a blank Diet shows as "-", as a blank Cap does (NumFieldGetText)
  FData.Table(tbHousehold).FieldByName('DIETFLAGS').OnGetText :=
    @BlankDashGetText;
  FData.Table(tbHousehold).FieldByName('DIETFLAGS').OnSetText := @DietSetText;
  BuildHHRecord;
  gridPeople.DataSource := FData.Source(tbPeople);
  navPeople.DataSource := FData.Source(tbPeople);
  SetColumns(gridPeople, [
    'FIRSTNAME:First name:120:The person''s first name.',
    'LASTNAME:Last name:120:The person''s last name.',
    'HEBNAME:Hebrew name:140:The Hebrew name, if any; searchable. Keys type Hebrew letters here, as on an Israeli keyboard (T for Alef), whatever keyboard the computer has; Tools > Hebrew keyboard shows them.', 'ROLE:A/C:40:A adult, C child. Children are left out of exported contacts.', 'EMAIL:Email:180:This person''s email.', 'PHONE:Phone:110:This person''s phone number.']);
  FData.Table(tbPeople).FieldByName('ROLE').OnSetText := @ChoiceSetText;
  // letters typed in the Hebrew name come out as Hebrew ones, as on an
  // Israeli keyboard, without switching the computer's keyboard
  gridPeople.OnUTF8KeyPress := @HebrewKeyPress;
  gridAddr.DataSource := FData.Source(tbAddresses);
  navAddr.DataSource := FData.Source(tbAddresses);
  SetColumns(gridAddr, [
    'ADDRTYPE:Type H/W/C/O:70:H home, W winter or other seasonal home, C college, O other.',
    'ADDR1:Address:200:Street and house number.',
    'ADDR2:Address 2:100:Apartment, suite or building, if any.',
    'CITY:City:120:City or town.', 'STATE:State:50:State or province.',
    'ZIP:ZIP:70:ZIP or postal code.',
    'COUNTRY:Country:70:Country; blank (or USA) for the United States.',
    'FROMMMDD:From MMDD:75:For a seasonal address: the first day it is used, as month and day (1201 for 1 December). Blank: all year.', 'TOMMDD:To MMDD:70:For a seasonal address: the last day it is used, as month and day (0331 for 31 March).', 'FORBILL:Bills:45:Ticked: statements go to this address.', 'FORDELIV:Deliver:55:Ticked: the basket can be delivered or shipped here.', 'GEOSTAT:Map:40:Found on the map: M exactly, A roughly, T several places, N not found, H typed in by hand.', 'LAT:Latitude:85:Map latitude, set by Locate addresses (Print tab).', 'LON:Longitude:90:Map longitude, set by Locate addresses (Print tab).']);
  FData.Table(tbAddresses).FieldByName('ADDRTYPE').OnSetText := @ChoiceSetText;
  gridGroups.DataSource := FData.Source(tbGroups);
  navGroups.DataSource := FData.Source(tbGroups);
  SetColumns(gridGroups, ['ID:ID:40:The group''s number.',
    'NAME:Group:220:The group''s name, as it appears on cards and order forms.',
    'KIND:A=all, L=list:80:A: every active member household. L: the households on the list at the right.',
    'PRICE:Price:70:What a gift to this whole group costs the sender.',
    'ONEBASKET:One basket:80:Ticked: the group gets one shared basket (a teachers'' lounge) instead of one per member.', 'CANSEND:Can send:70:Ticked: the group can send gifts itself, as a sender.']);
  gridPayments.DataSource := FData.Source(tbPayments);
  navPayments.DataSource := FData.Source(tbPayments);
  SetColumns(gridPayments, ['ID:ID:50:The payment''s number.',
    'HHID:Household #:80:The number of the household that paid.',
    'AMOUNT:Amount:80:How much was paid.',
    'METHOD:Method:90:How it was paid: cash, check, card, online...',
    'REF:Reference:120:Check number or transaction reference.',
    'PAIDDATE:Date:90:The day it was paid.',
    'NOTE:Note:200:Anything else about the payment.']);
  gridBaskets.DataSource := FData.Source(tbBaskets);
  navBaskets.DataSource := FData.Source(tbBaskets);
  SetColumns(gridBaskets, ['ID:ID:40:The basket type''s number.',
    'NAME:Basket type:200:The kind of basket. A name containing "nut" is used for households with N in Diet.',
    'SHIPPABLE:Can ship:70:Ticked: this kind can be shipped to members away at Purim.',
    'NOTES:Notes:150:Anything about this kind of basket.']);
  gridBom.DataSource := FData.Source(tbBomItems);
  navBom.DataSource := FData.Source(tbBomItems);
  SetColumns(gridBom, [
    'ITEM:Item:220:One thing that goes into this kind of basket.',
    'QTY:Qty:50:How many go into each basket.',
    'UNITCOST:Unit cost:80:What one costs.']);
  gridLog.DataSource := FData.Source(tbChangeLog);
  SetColumns(gridLog, ['WHEN:When:170', 'WHO:Who:90', 'TBL:Table:80',
    'RECID:Record:60', 'CHANGE:Change:700']);
  // to the second: changes made in the same minute stay told apart
  (FData.Table(tbChangeLog).FieldByName('WHEN') as
    TDateTimeField).DisplayFormat :=
    'yyyy-mm-dd hh:nn:ss';

  FData.Table(tbHousehold).AfterScroll := @HouseholdScrolled;
  FData.Table(tbGroups).AfterScroll := @GroupScrolled;
  FData.Table(tbBaskets).AfterScroll := @BasketScrolled;
  FData.Table(tbPeople).OnNewRecord := @PeopleNewRecord;
  FData.Table(tbAddresses).OnNewRecord := @AddrNewRecord;
  FData.Table(tbBomItems).OnNewRecord := @BomNewRecord;
  FData.Table(tbPayments).OnNewRecord := @PaymentNewRecord;
  FData.Table(tbPayments).Filter := 'YEAR = ' + IntToStr(FData.Year);
  FData.Table(tbPayments).Filtered := True;
  FData.Table(tbChangeLog).Last;
  HouseholdScrolled(FData.Table(tbHousehold));
  GroupScrolled(FData.Table(tbGroups));
  BasketScrolled(FData.Table(tbBaskets));
end;

procedure TfrmMain.BlankDashGetText(Sender: TField; var AText: String;
  DisplayText: Boolean);
begin
  // shown (not edited): a blank as "-", as a zero is
  AText := Sender.AsString;
  if DisplayText and (Trim(AText) = '') then AText := '-';
end;

procedure TfrmMain.BomNewRecord(DataSet: TDataSet);
begin
  if not FData.Table(tbBaskets).IsEmpty then
    DataSet.FieldByName('BASKETID').AsInteger :=
      FData.Table(tbBaskets).FieldByName('ID').AsInteger;
  DataSet.FieldByName('QTY').AsFloat := 1;
end;

procedure TfrmMain.btnAddMembersClick(Sender: TObject);
var
  Picked: TIntArray;
  k, gid: Integer;
  M: TDataSet;
begin
  if FData.Table(tbGroups).IsEmpty then Exit;
  if FData.Table(tbGroups).State in dsEditModes then
    FData.Table(tbGroups).Post;
  gid := FData.Table(tbGroups).FieldByName('ID').AsInteger;
  Picked := PickHouseholds(FIndex, 'Add to ' +
    FData.Table(tbGroups).FieldByName('NAME').AsString);
  M := FData.Table(tbGrpMemb);
  for k := 0 to High(Picked) do
    if lbMembers.Items.IndexOfObject(TObject(PtrInt(Picked[k]))) < 0 then
    begin
      M.Append;
      M.FieldByName('GROUPID').AsInteger := gid;
      M.FieldByName('HHID').AsInteger := Picked[k];
      M.Post;
    end;
  RefreshMembers;
end;

procedure TfrmMain.btnComputeClick(Sender: TObject);
var
  Report: TStringList;
  ReportOwner: specialize TOwned<TStringList>;
begin
  if not RunCompute(True) then Exit;
  Report := ReportOwner.Own(TStringList.Create);
  BuildComputeReport(FData, FLast, Report);
  memoReport.Lines.Assign(Report);
  memoReport.SelStart := 0;
  RefreshOrders;
  if FData.Stage < stComputed then if FData.Stage >= stOrdersClosed then
      if MessageDlg('Mark the season as "Computed"?', mtConfirmation,
        [mbYes, mbNo], 0) = mrYes then
      begin
        FData.Stage := stComputed;
        RefreshTopBar;
      end;
end;

procedure TfrmMain.btnDeleteOrderClick(Sender: TObject);
var
  r, id: Integer;
  O: TDataSet;
begin
  r := sgOrders.Row - 1;
  if (r < 0) or (r > High(FOrderIDs)) then Exit;
  id := FOrderIDs[r];
  O := FData.Table(tbOrders);
  if not O.Locate('ID', id, []) then Exit;
  if (O.FieldByName('SOURCE').AsString = 'R') or
    (O.FieldByName('SOURCE').AsString = 'G') then
  begin
    MessageDlg('Reciprocal and group gifts are worked out by Compute. To ' +
      'remove one, change the order or setting it came from and compute again.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  if MessageDlg(Format('Delete order %d (%s to %s)?',
    [id, sgOrders.Cells[1, r + 1], sgOrders.Cells[2, r + 1]]),
    mtConfirmation, [mbYes, mbNo], 0) <> mrYes then Exit;
  O.Delete;
  RefreshOrders;
end;

procedure TfrmMain.btnImportClick(Sender: TObject);
var
  OD: TOpenDialog;
  FileName: String;
begin
  OD := TOpenDialog.Create(Self);
  try
    OD.Title := 'Choose the CSV file exported from the order form';
    OD.Filter := 'CSV files (*.csv)|*.csv;*.CSV|All files|*';
    if not OD.Execute then Exit;
    FileName := OD.FileName;
  finally
    OD.Free;
  end;
  ImportFile(FileName);
end;

procedure TfrmMain.btnNewHouseholdClick(Sender: TObject);
var
  H: TDataSet;
begin
  H := FData.Table(tbHousehold);
  H.Append;
  H.FieldByName('MEMBERTYPE').AsString := 'M';
  H.FieldByName('STATUS').AsString := 'A';
  H.FieldByName('DELIVMODE').AsString := 'D';
  gridHH.SelectedIndex := 1;
  // a new household is typed in on the One household tab, a field per line
  pcHHView.ActivePage := tsHHRecord;
  FocusHousehold(True);
end;

procedure TfrmMain.btnNewOrderClick(Sender: TObject);
var
  Dlg: TOrderDlg;
  DlgOwner: specialize TOwned<TOrderDlg>;
  k: Integer;
  Late: Boolean;
  Price: currency;
begin
  if not ConfirmOrdersOpen(Late) then Exit;
  Dlg := DlgOwner.Own(TOrderDlg.CreateDlg(Self, FData, FIndex));
  Dlg.chkLate.Checked := Late;
  if Dlg.ShowModal <> mrOk then Exit;
  Late := Dlg.chkLate.Checked;
  if Dlg.SendGroupID <> 0 then Price := 0 else Price :=
      FData.GetMoney('PRICEEACH');
  for k := 0 to High(Dlg.Recipients) do
    FData.AddOrder(Dlg.SenderID, Dlg.SendGroupID, Dlg.Recipients[k], 0, Price,
      '', Late, Now);
  for k := 0 to High(Dlg.Groups) do if Dlg.SendGroupID <> 0 then
      FData.AddOrder(0, Dlg.SendGroupID, 0, Dlg.Groups[k], 0, '', Late, Now)
    else
      FData.AddOrder(Dlg.SenderID, 0, 0, Dlg.Groups[k],
        Dlg.GroupPrice(Dlg.Groups[k]),
        '', Late, Now);
  RefreshOrders;
  RefreshHouseholdOrders;
end;

procedure TfrmMain.btnNextStageClick(Sender: TObject);
var
  St: TStage;
begin
  St := FData.Stage;
  if St >= High(TStage) then Exit;
  if MessageDlg(Format('Move the season from "%s" to "%s"?',
    [STAGE_CAPTIONS[St], STAGE_CAPTIONS[Succ(St)]]), mtConfirmation,
    [mbYes, mbNo], 0) <> mrYes then Exit;
  FData.Stage := Succ(St);
  RefreshTopBar;
end;

procedure TfrmMain.btnPrevStageClick(Sender: TObject);
var
  St: TStage;
begin
  St := FData.Stage;
  if St <= Low(TStage) then Exit;
  if MessageDlg(Format('Go back from "%s" to "%s"? (This is logged.)',
    [STAGE_CAPTIONS[St], STAGE_CAPTIONS[Pred(St)]]), mtConfirmation,
    [mbYes, mbNo], 0) <> mrYes then Exit;
  FData.Stage := Pred(St);
  RefreshTopBar;
end;

procedure TfrmMain.btnRecordPaymentClick(Sender: TObject);
var
  Dlg: TPaymentDlg;
  DlgOwner: specialize TOwned<TPaymentDlg>;
  r, id: Integer;
  Amount: currency;
begin
  id := 0;
  Amount := 0;
  r := sgBalances.Row - 1;
  if (r >= 0) and (r <= High(FBalanceIDs)) and
    (pcMain.ActivePage = tsPayments) then
  begin
    id := FBalanceIDs[r];
    Amount := ParseMoney(sgBalances.Cells[7, r + 1], 0);
  end;
  Dlg := DlgOwner.Own(TPaymentDlg.CreateDlg(Self, FIndex, id, Amount));
  if Dlg.ShowModal <> mrOk then Exit;
  FData.AddPayment(Dlg.HHID, ParseMoney(Dlg.edtAmount.Text, 0),
    Dlg.cbMethod.Text,
    Dlg.edtRef.Text, Dlg.dteDate.Date);
  RefreshBalances;
end;

procedure TfrmMain.btnRefreshBalancesClick(Sender: TObject);
begin
  ClearLast;
  RefreshBalances;
end;

procedure TfrmMain.btnRemoveMemberClick(Sender: TObject);
var
  gid, hh: Integer;
  M: TDataSet;
begin
  if lbMembers.ItemIndex < 0 then Exit;
  gid := FData.Table(tbGroups).FieldByName('ID').AsInteger;
  hh := PtrInt(lbMembers.Items.Objects[lbMembers.ItemIndex]);
  M := FData.Table(tbGrpMemb);
  M.First;
  while not M.EOF do if (M.FieldByName('GROUPID').AsInteger = gid) and
      (M.FieldByName('HHID').AsInteger = hh) then M.Delete
    else
      M.Next;
  RefreshMembers;
end;

procedure TfrmMain.btnSaveSettingsClick(Sender: TObject);
var
  k: Integer;
begin
  for k := 0 to FSettingKeys.Count - 1 do
    FData.SetSetting(FSettingKeys[k], vleSettings.Strings.ValueFromIndex[k]);
  ClearLast;
  RefreshTopBar;
  RefreshSettings;
  MessageDlg('Settings saved.', mtInformation, [mbOK], 0);
end;

procedure TfrmMain.btnSetYearClick(Sender: TObject);
var
  Mem: Integer;
  Cleared: TStringArray;
  Msg: String;
  k: Integer;
begin
  if seYear.Value = FData.Year then Exit;
  // Moving on to a later season empties the "In memory of" card lines:
  // each is a dedication for one season's cards. Kept from year to year
  // they would turn into a memorial list, which manot is not.
  Mem := 0;
  if seYear.Value > FData.Year then Mem := FData.InMemoryCount;
  Msg := Format('Switch the working season from %d to %d? Orders, ' +
    'payments and per-season settings are kept separately for each year.',
    [FData.Year, seYear.Value]);
  if Mem > 0 then Msg := Msg + LE + LE +
      Format('This also empties the ' +
      '"In memory of" card line of %d household(s): it is for one season''s ' +
      'cards. Type it again for %d where it is wanted. (The change log keeps '
      +
      'what each one said.)', [Mem, seYear.Value]);
  if MessageDlg(Msg, mtConfirmation, [mbYes, mbNo], 0) <> mrYes then Exit;
  Cleared := nil;
  if Mem > 0 then Cleared := FData.ClearInMemoryLines;
  FData.SetYear(seYear.Value);
  FData.Table(tbPayments).Filter := 'YEAR = ' + IntToStr(FData.Year);
  ClearLast;
  memoReport.Clear;
  RefreshAll;
  if Length(Cleared) > 0 then
  begin
    Msg := '';
    for k := 0 to Min(High(Cleared), 14) do Msg := Msg + LE + Cleared[k];
    if Length(Cleared) > 15 then
      Msg := Msg + LE + Format('... and %d more (see the Log tab)',
        [Length(Cleared) - 15]);
    MessageDlg('"In memory of" card lines emptied for:' + LE + Msg,
      mtInformation, [mbOK], 0);
  end;
end;

{ ---------------------------------------------------------------------------
  Baskets
  --------------------------------------------------------------------------- }

procedure TfrmMain.btnShoppingClick(Sender: TObject);
var
  I: TDbf;
  Types: TBasketTypeArray;
  Counts: array of record id: Integer;
    Name: String;
    N: Integer;
    end;
  Items: TStringList;
  ItemsOwner: specialize TOwned<TStringList>;
  k, Std, NutFree, ShipType, Total, Spares, Spare: Integer;
  H: TDbf;
  HOwner: specialize TOwned<TDbf>;
  Diet: String;
  Cost, Grand: currency;
  Sym, Line: String;
  Qty: double;
begin
  if not FHaveLast then RunCompute(False);
  Sym := FData.CurrencySymbol;
  Types := LoadBasketTypeList(FData);
  Counts := nil;
  SetLength(Counts, Length(Types));
  for k := 0 to High(Types) do
  begin
    Counts[k].id := Types[k].id;
    Counts[k].Name := Types[k].Name;
    Counts[k].N := 0;
  end;
  if Length(Counts) = 0 then
  begin
    memoShopping.Lines.Text :=
      'Add at least one basket type (left) with its contents first.';
    Exit;
  end;
  // The same rule the packing lists use (uSeason): shipped -> the first
  // "can ship" type; NF in the diet codes -> a type whose name contains
  // "nut"; everything else -> the first other type.
  ChooseBasketTypes(Types, Std, NutFree, ShipType);
  H := HOwner.Own(FData.OpenReader(tbHousehold));
  for k := 0 to High(FLast.BasketHouseholds) do
  begin
    Diet := '';
    if H.Locate('ID', FLast.BasketHouseholds[k], []) then
      Diet := DietFromStored(H.FieldByName('DIETFLAGS').AsString);
    Inc(Counts[BasketTypeIndexFor(Types, Std, NutFree, ShipType,
      Diet, IntArrayContains(FLast.ShippedHouseholds,
      FLast.BasketHouseholds[k]))].N);
  end;
  Inc(Counts[Std].N, Length(FLast.BasketGroups));

  Spares := StrToIntDef(FData.GetSetting('SPAREPCT'), 0);
  Items := ItemsOwner.Own(TStringList.Create);
  Total := 0;
  Grand := 0;
  Items.Add(Format('SHOPPING LIST for %d (spares: %d%%)',
    [FData.Year, Spares]));
  Items.Add('');
  for k := 0 to High(Counts) do
  begin
    Spare := Ceil(Counts[k].N * Spares / 100);
    Inc(Total, Counts[k].N + Spare);
    Items.Add(Format('%s: %d baskets + %d spare = %d',
      [Counts[k].Name, Counts[k].N, Spare, Counts[k].N + Spare]));
    Cost := 0;
    I := FData.OpenReader(tbBomItems);
    try
      while not I.EOF do
      begin
        if I.FieldByName('BASKETID').AsInteger = Counts[k].id then
        begin
          Qty := I.FieldByName('QTY').AsFloat * (Counts[k].N + Spare);
          Line := Format('    %-40s %8.0f  x %s = %s',
            [I.FieldByName('ITEM').AsString, Qty,
            MoneyStr(RoundCents(I.FieldByName('UNITCOST').AsFloat), Sym),
            MoneyStr(RoundCents(Qty * I.FieldByName(
            'UNITCOST').AsFloat), Sym)]);
          Items.Add(Line);
          Cost := Cost + RoundCents(Qty * I.FieldByName('UNITCOST').AsFloat);
        end;
        I.Next;
      end;
    finally
      I.Free;
    end;
    Items.Add(Format('    Cost: %s', [MoneyStr(Cost, Sym)]));
    Items.Add('');
    Grand := Grand + Cost;
  end;
  Items.Add(Format('TOTAL: %d baskets, %s', [Total, MoneyStr(Grand, Sym)]));
  if Total > 0 then Items.Add(
      Format('Average cost per basket: %s (the BASKETCOST setting is %s)',
      [MoneyStr(RoundCents(Grand / Total), Sym),
      MoneyStr(FData.GetMoney('BASKETCOST'), Sym)]));
  memoShopping.Lines.Assign(Items);
end;

procedure TfrmMain.BuildHHRecord;
const
  // FIELD|kind|width in characters|caption|choices (code=caption;...)
  // kinds: e edit, r shown only, c check box, g choice of codes, m memo, d date
  SPEC: array[0..17] of String = (
    'ID|r|8|Household #|',
    'LEGALNAME|e|45|Legal name|',
    'DONATEDBY|e|55|Name on cards|',
    'MEMBERTYPE|g||Type|' + CHOICES_MEMBERTYPE,
    'STATUS|g||Status|' + CHOICES_STATUS,
    'EMAIL|e|45|Email|',
    'PHONE|e|20|Phone|',
    'RECIPROC|c||Reciprocate|',
    'RECIPCAP|e|10|Cap on gifts back|',
    'DELIVMODE|g||Delivery|' + CHOICES_DELIVMODE,
    'AWAYPOLICY|g||If away at Purim|' + CHOICES_AWAYPOLICY,
    'DIETFLAGS|e|10|Diet|',
    'LISTOPTOUT|c||Not listed|',
    'ROUTE|e|10|Route|',
    'STOPNO|e|6|Stop|',
    'NOTES|m|60|Notes|',
    'MOURNTO|d||Mourning until|',
    'INMEMORY|e|55|In memory of (card line)|');
var
  k, j, CharW: Integer;
  Parts, Choices: TStringList;
  PartsOwner, ChoicesOwner: specialize TOwned<TStringList>;
  Src: TDataSource;
  Lbl: TLabel;
  Ctl, Prev: TControl;
  Hint_: String;
begin
  // The One household tab: the household on the Browse tab, one field per
  // line, like the old dBase SAY/GET screens. Made once; a data folder
  // opened later only binds it again.
  Src := FData.Source(tbHousehold);
  if sbHHRecord.ControlCount > 0 then
  begin
    for k := 0 to sbHHRecord.ControlCount - 1 do
    begin
      Ctl := sbHHRecord.Controls[k];
      if Ctl is TDBEdit then TDBEdit(Ctl).DataSource := Src
      else if Ctl is TDBText then TDBText(Ctl).DataSource := Src
      else if Ctl is TDBCheckBox then TDBCheckBox(Ctl).DataSource := Src
      else if Ctl is TDBRadioGroup then TDBRadioGroup(Ctl).DataSource := Src
      else if Ctl is TDBMemo then TDBMemo(Ctl).DataSource := Src
      else if Ctl is TDBDateTimePicker then
        TDBDateTimePicker(Ctl).DataSource := Src;
    end;
    Exit;
  end;
  CharW := Max(6, Canvas.TextWidth('0'));
  Parts := PartsOwner.Own(TStringList.Create);
  Choices := ChoicesOwner.Own(TStringList.Create);
  Parts.Delimiter := '|';
  Parts.StrictDelimiter := True;
  Choices.Delimiter := ';';
  Choices.StrictDelimiter := True;
  sbHHRecord.DisableAlign;
  try
    // The divider: the fields hang off its right edge, the captions stop at
    // its left edge. It fits the captions on screen (FitHHCaptions) until
    // dragged; a double-click makes it fit them again. 0 in manot.ini:
    // fitting.
    FHHBarDragX := -1;
    FHHBar := TPanel.Create(Self);
    FHHBar.BevelOuter := bvNone;
    FHHBar.Width := 7;
    k := Settings.ReadInteger(INI_WINDOW, 'HHCaptionWidth', 0);
    FHHBarAuto := k <= 0;
    if FHHBarAuto then FHHBar.Left := 150 else FHHBar.Left :=
        EnsureRange(k, 40, 600);
    FHHBar.Cursor := crHSplit;
    FHHBar.Hint := 'Fits the captions on screen. Drag it to place it yourself; '
      + 'double-click to have it fit the captions again.';
    FHHBar.OnPaint := @HHBarPaint;
    FHHBar.OnMouseDown := @HHBarMouseDown;
    FHHBar.OnMouseMove := @HHBarMouseMove;
    FHHBar.OnMouseUp := @HHBarMouseUp;
    FHHBar.OnDblClick := @HHBarDblClick;
    FHHBar.AnchorSide[akTop].Control := sbHHRecord;
    FHHBar.AnchorSide[akTop].Side := asrTop;
    FHHBar.Anchors := [akLeft, akTop, akBottom];
    FHHBar.Parent := sbHHRecord;
    Prev := nil;
    for k := Low(SPEC) to High(SPEC) do
    begin
      Parts.DelimitedText := SPEC[k];
      Hint_ := FColHints.Values['gridHH.' + Parts[0]];
      Lbl := TLabel.Create(Self);
      Lbl.Caption := Parts[3];
      Lbl.Hint := Hint_;
      Lbl.Layout := tlCenter;
      Lbl.AutoSize := False;
      Lbl.Parent := sbHHRecord;
      case Parts[1][1] of
        'c':
        begin
          Ctl := TPlainCheckBox.Create(Self);
          TDBCheckBox(Ctl).Caption := '';
          TDBCheckBox(Ctl).DataField := Parts[0];
          TDBCheckBox(Ctl).DataSource := Src;
        end;
        'g':
        begin
          Ctl := TDBRadioGroup.Create(Self);
          Choices.DelimitedText := Parts[4];
          for j := 0 to Choices.Count - 1 do
          begin
            TDBRadioGroup(Ctl).Items.Add(Choices.ValueFromIndex[j]);
            TDBRadioGroup(Ctl).Values.Add(Choices.Names[j]);
          end;
          TDBRadioGroup(Ctl).Columns := Choices.Count;
          // room between the choices (Windows packs them edge to edge)
          TDBRadioGroup(Ctl).ChildSizing.HorizontalSpacing := 2 * CharW;
          TDBRadioGroup(Ctl).AutoSize := True;
          TDBRadioGroup(Ctl).DataField := Parts[0];
          TDBRadioGroup(Ctl).DataSource := Src;
        end;
        'm':
        begin
          Ctl := TDBMemo.Create(Self);
          TDBMemo(Ctl).ScrollBars := ssAutoVertical;
          TDBMemo(Ctl).WordWrap := True;
          TDBMemo(Ctl).Width := StrToInt(Parts[2]) * CharW;
          TDBMemo(Ctl).Height := 4 * Canvas.TextHeight('Ag');
          TDBMemo(Ctl).DataField := Parts[0];
          TDBMemo(Ctl).DataSource := Src;
        end;
        'd':
        begin
          // blank allowed (Delete clears it): mourning until further notice
          Ctl := TDBDateTimePicker.Create(Self);
          TDBDateTimePicker(Ctl).Kind := dtkDate;
          TDBDateTimePicker(Ctl).DateMode := dmComboBox;
          TDBDateTimePicker(Ctl).NullInputAllowed := True;
          TDBDateTimePicker(Ctl).TextForNullDate := 'until further notice';
          TDBDateTimePicker(Ctl).OnKeyDown := @DateClearKey;
          TDBDateTimePicker(Ctl).AutoSize := False;
          TDBDateTimePicker(Ctl).Width :=
            Canvas.TextWidth('until further notice') + 5 * CharW;
          TDBDateTimePicker(Ctl).DataField := Parts[0];
          TDBDateTimePicker(Ctl).DataSource := Src;
        end;
        'r':
        begin
          // shown, not edited: a read-only TDBEdit put the household into
          // edit mode as soon as the tab was shown (Qt)
          Ctl := TDBText.Create(Self);
          TDBText(Ctl).DataField := Parts[0];
          TDBText(Ctl).DataSource := Src;
        end;
        else
          Ctl := TDBEdit.Create(Self);
          TDBEdit(Ctl).Width := StrToInt(Parts[2]) * CharW;
          TDBEdit(Ctl).DataField := Parts[0];
          TDBEdit(Ctl).DataSource := Src;
          if Parts[0] = 'LEGALNAME' then FHHFirstEdit := TDBEdit(Ctl);
      end;
      Ctl.Hint := Hint_;
      // each field under the one before, its left edge on the divider
      Ctl.AnchorSide[akLeft].Control := FHHBar;
      Ctl.AnchorSide[akLeft].Side := asrRight;
      if Prev = nil then
      begin
        Ctl.AnchorSide[akTop].Control := sbHHRecord;
        Ctl.AnchorSide[akTop].Side := asrTop;
        Ctl.BorderSpacing.Top := 8;
      end
      else
      begin
        Ctl.AnchorSide[akTop].Control := Prev;
        Ctl.AnchorSide[akTop].Side := asrBottom;
        Ctl.BorderSpacing.Top := 6;
      end;
      Ctl.Anchors := [akLeft, akTop];
      Ctl.Parent := sbHHRecord;
      // its caption level with it, from the left margin to the divider
      Lbl.AnchorSide[akLeft].Control := sbHHRecord;
      Lbl.AnchorSide[akLeft].Side := asrLeft;
      Lbl.BorderSpacing.Left := 10;
      Lbl.AnchorSide[akRight].Control := FHHBar;
      Lbl.AnchorSide[akRight].Side := asrLeft;
      Lbl.AnchorSide[akTop].Control := Ctl;
      Lbl.AnchorSide[akTop].Side := asrTop;
      Lbl.AnchorSide[akBottom].Control := Ctl;
      Lbl.AnchorSide[akBottom].Side := asrBottom;
      Lbl.Anchors := [akLeft, akRight, akTop, akBottom];
      if Ctl is TWinControl then Lbl.FocusControl := TWinControl(Ctl);
      Prev := Ctl;
    end;
    FHHBar.AnchorSide[akBottom].Control := Prev;
    FHHBar.AnchorSide[akBottom].Side := asrBottom;
    sbHHRecord.OnScrolled := @HHRecordScrolled;
  finally
    sbHHRecord.EnableAlign;
  end;
end;

procedure TfrmMain.cbBalanceFilterChange(Sender: TObject);
begin
  RefreshBalances;
end;

procedure TfrmMain.cbOrderFilterChange(Sender: TObject);
begin
  RefreshOrders;
end;

procedure TfrmMain.ChoiceSetText(Sender: TField; const AText: String);
var
  Choices, c: String;
begin
  // "L  In mourning" from the drop-down list, or "l" typed: the letter
  Choices := FieldChoices(Sender.FieldName);
  c := UpperCase(Copy(Trim(AText), 1, 1));
  if (c <> '') and (Choices <> '') and (Pos(c + '=', Choices) <> 1) and
    (Pos(';' + c + '=', Choices) = 0) then
  begin
    // a typo, not an error: say what fits and keep the old value (Abort is
    // silent)
    MessageDlg(Format('"%s" is not one of the choices. %s takes only:',
      [Trim(AText), ChoiceCaption(Sender.FieldName)]) + LE +
      LE + StringReplace(StringReplace(Choices, ';', LE, [rfReplaceAll]),
      '=', '  ', [rfReplaceAll]) + LE + LE +
      'Pick one from the list, or type its letter.', mtInformation, [mbOK], 0);
    Abort;
  end;
  if c = '-' then c := '';  // "If away": the season's default
  if Choices = '' then c := UpperCase(Trim(AText));
  Sender.AsString := c;
end;

procedure TfrmMain.ClearLast;
begin
  if FHaveLast then
  begin
    FLast.Warnings.Free;
    FLast := Default(TEngineResult);
    FHaveLast := False;
  end;
end;

function TfrmMain.ColTitle(AGrid: TDBGrid; AColumn: TColumn): String;
begin
  Result := FColTitles.Values[AGrid.Name + '.' + AColumn.FieldName];
  if Result = '' then Result := Trim(AColumn.Title.Caption);
end;

function TfrmMain.ConfirmOrdersOpen(out ALate: Boolean): Boolean;
begin
  ALate := FData.Stage >= stOrdersClosed;
  Result := True;
  if FData.Stage = stSetup then
    Result := MessageDlg('The season is still at "Set up". Add orders anyway?',
      mtConfirmation, [mbYes, mbNo], 0) = mrYes
  else if ALate then Result :=
      MessageDlg('Orders are closed for ' + IntToStr(FData.Year) +
      '. Add these as LATE orders?' + LE +
      '(Run Compute again afterwards so reciprocity and cards include them.)',
      mtConfirmation, [mbYes, mbNo], 0) = mrYes;
end;

procedure TfrmMain.ContactsChanged(Sender: TObject);
begin
  RefreshNames;
  RefreshStatus;
end;

{ ---------------------------------------------------------------------------
  Contacts, dropped files and the watched folder (phase 4)
  --------------------------------------------------------------------------- }

procedure TfrmMain.CreatePhase4UI;
var
  Dir: String;
begin
  Dir := Settings.ReadString(INI_MAIN, 'WatchDir', '');
  FContacts := TContactsWatch.CreateWatch(Self, FData, FIndex,
    mnuFile, mnuSep1.MenuIndex, Dir);
  FContacts.OnImportOrders := @ImportOrdersFile;
  FContacts.OnShowHouseholds := @ShowHouseholdsTab;
  FContacts.OnContactsChanged := @ContactsChanged;
  FContacts.OnWatchChanged := @WatchFolderChanged;
  FContacts.OnCurrentHousehold := @CurrentHousehold;
  AllowDropFiles := True;
  OnDropFiles := @FContacts.DropFiles;
end;

procedure TfrmMain.CreatePrintTabs;

  function AddTab(const ACaption: String; AAfter: TTabSheet): TTabSheet;
  begin
    Result := TTabSheet.Create(pcMain);
    Result.PageControl := pcMain;
    Result.Caption := ACaption;
    Result.PageIndex := AAfter.PageIndex + 1;
  end;

begin
  FPrintEnv := TPrintEnv.Create(FData, FIndex);
  tsCards := AddTab('Cards', tsBaskets);
  tsPrint := AddTab('Print', tsCards);
  tsArchive := AddTab('Archive', tsPrint);
  FCardsPage := TCardsPage.CreatePage(Self, FPrintEnv);
  FCardsPage.Parent := tsCards;
  FCardsPage.Align := alClient;
  FPrintPage := TPrintPage.CreatePage(Self, FPrintEnv);
  FPrintPage.Parent := tsPrint;
  FPrintPage.Align := alClient;
  FArchivePage := TArchivePage.CreatePage(Self, FPrintEnv);
  FArchivePage.Parent := tsArchive;
  FArchivePage.Align := alClient;
  FArchivePage.OnArchived := @Archived;
end;

procedure TfrmMain.CreateSearchClear;
var
  Btn: TBroomButton;
begin
  // The search box with a Clear button (a broom) at its right: emptying the
  // box by backspacing is not obvious to everyone. Esc clears it too.
  Btn := AddClearButton(edtSearch,
    'Clear the search box and show every household (Esc does the same).',
    @SearchClearClick);
  Btn.Name := 'btnSearchClear';
end;

{ ---------------------------------------------------------------------------
  Fonts and the desktop icon (Tools menu); settings in manot.ini
  --------------------------------------------------------------------------- }

procedure TfrmMain.CreateSettingsMenu;

  procedure Add(const ACaption: String; AHandler: TNotifyEvent);
  var
    Item: TMenuItem;
  begin
    Item := TMenuItem.Create(Self);
    Item.Caption := ACaption;
    Item.OnClick := AHandler;
    mnuTools.Add(Item);
  end;

begin
  Add('-', nil);
  Add('&Screen font...', @mnuScreenFontClick);
  Add('&Button and menu font...', @mnuButtonFontClick);
  Add('&Default fonts', @mnuDefaultFontsClick);
  Add('-', nil);
  Add('&Hebrew keyboard', @mnuHebrewKeyboardClick);
  if CanCreateDesktopIcon then
  begin
    Add('-', nil);
    Add('Create a desktop &icon', @mnuDesktopIconClick);
  end;
end;

function TfrmMain.CurrentHHID: Integer;
begin
  if FData.IsOpen and not FData.Table(tbHousehold).IsEmpty then
    Result := FData.Table(tbHousehold).FieldByName('ID').AsInteger
  else
    Result := 0;
end;

function TfrmMain.CurrentHousehold(out AName: String): Integer;
begin
  Result := CurrentHHID;
  AName := NameOf(Result);
end;

procedure TfrmMain.DataChanged(Sender: TObject);
begin
  // Something was saved: rebuild the search index shortly (once, however
  // many rows are saved in a burst).
  tmrIndex.Enabled := False;
  tmrIndex.Enabled := True;
end;

procedure TfrmMain.DateClearKey(Sender: TObject; var Key: word;
  Shift: TShiftState);
begin
  // the picker clears its date on N; Delete and Backspace are what people try
  if (Key = VK_DELETE) or (Key = VK_BACK) then Key := VK_N;
end;

procedure TfrmMain.DBGridPrepare(Sender: TObject; DataCol: Integer;
  Column: TColumn; AState: TGridDrawState);
var
  G: TDBGrid;
  F: TField;
  TS: TTextStyle;
begin
  // a zero or a blank shown as "-" (NumFieldGetText, BlankDashGetText) in
  // the middle of its cell
  G := TDBGrid(Sender);
  if (gdFixed in AState) or (Column = nil) then Exit;
  F := Column.Field;
  if (F <> nil) and (F.DisplayText = '-') then
  begin
    TS := G.Canvas.TextStyle;
    TS.Alignment := taCenter;
    G.Canvas.TextStyle := TS;
  end;
end;

procedure TfrmMain.DietSetText(Sender: TField; const AText: String);
var
  Codes: String;
begin
  // "-" typed is a blank; codes typed any way ("nf gf") are kept as "GF NF"
  if Trim(AText) = '-' then
  begin
    Sender.AsString := '';
    Exit;
  end;
  if not ParseDiet(AText, Codes) then
  begin
    // a typo, not an error: say what fits and keep the old value (Abort is
    // silent)
    MessageDlg(Format('"%s" is not a diet code. Diet takes any of these:',
      [Trim(AText)]) + LE + LE + 'GF  gluten-free' + LE +
      'LF  lactose-free' + LE +
      'DF  dairy-free (no milk at all, so it covers LF)' + LE +
      'NF  nut-free (gets the nut-free basket)' + LE + LE +
      'Type one or more, for example GF NF, or - for none.',
      mtInformation, [mbOK], 0);
    Abort;
  end;
  Sender.AsString := Codes;
end;

procedure TfrmMain.DrawColumnTitle(Sender: TObject; const Rect: TRect;
  DataCol: Integer; Column: TColumn; State: TGridDrawState);
var
  G: TDBGrid;
  TS: TTextStyle;
  r: TRect;
  Title: String;
  k, Best: Integer;
begin
  // the title, centred and wrapped at spaces (or a soft hyphen) to the column's width (FitGrid
  // makes the title row tall enough for the most-wrapped one)
  G := TDBGrid(Sender);
  r := Rect;
  InflateRect(r, -varCellPadding, -1);
  Title := ColTitle(G, Column);
  G.Canvas.Font := G.TitleFont;
  // a word with a soft hyphen breaks there, with a "-", if it does not fit
  if Pos(TITLE_SHY, Title) > 0 then
    Title := BreakTitle(G.Canvas, Title, r.Right - r.Left)
  // when the title row is two lines or more anyway, a title of two or more
  // words that would fit on one line is also on two, broken at the space
  // nearest its middle, so that "Last name" looks like "First name" beside
  // it (the narrower column's title wraps, the wider one's need not)
  else if (r.Bottom - r.Top >= 2 * G.Canvas.TextHeight('Ay')) and
    (Pos(' ', Title) > 0) and (G.Canvas.TextWidth(Title) <=
    r.Right - r.Left) then
  begin
    Best := 0;
    for k := 1 to Length(Title) do
      if (Title[k] = ' ') and ((Best = 0) or
        (Abs(2 * k - Length(Title)) < Abs(2 * Best - Length(Title)))) then
        Best := k;
    Title := Copy(Title, 1, Best - 1) + LE + Copy(Title, Best + 1, MaxInt);
  end;
  TS := G.Canvas.TextStyle;
  TS.Alignment := taCenter;
  TS.Layout := tlCenter;
  TS.SingleLine := False;
  TS.WordBreak := True;
  TS.Clipping := True;
  TS.EndEllipsis := False;
  G.Canvas.Brush.Style := bsClear;
  G.Canvas.TextRect(r, r.Left, r.Top, Title, TS);
end;

procedure TfrmMain.edtSearchChange(Sender: TObject);
begin
  // Search once typing pauses, not on every keystroke.
  tmrSearch.Enabled := False;
  tmrSearch.Enabled := True;
end;

procedure TfrmMain.edtSearchKeyDown(Sender: TObject; var Key: word;
  Shift: TShiftState);
begin
  if (Key = 27) and (edtSearch.Text <> '') then
  begin
    SearchClearClick(nil);
    Key := 0;
    Exit;
  end;
  if Key = 13 then
  begin
    tmrSearch.Enabled := False;
    RunSearch;
  end;
  if (Key = 13) and (Length(FHits) > 0) then
  begin
    FData.LocateID(tbHousehold, FHits[0].id);
    FocusHousehold;
    Key := 0;
  end
  else if (Key = 40) and (sgHits.RowCount > 1) then
  begin
    sgHits.SetFocus;
    Key := 0;
  end;
end;

// The desktop icon is offered when the main window is first activated, not
// from FormCreate: asked before the window manager had placed the window,
// Qt 6 put the question against the left edge of the screen instead of
// centring it.
procedure TfrmMain.FirstActivate(Sender: TObject);
begin
  OnActivate := nil;
  Application.QueueAsyncCall(@OfferDesktopIcon, 0);
end;

procedure TfrmMain.FitHHCaptions;
var
  k, W, BoxTop, LblTop: Integer;
  Lbl: TLabel;
begin
  // The divider just right of the widest caption on screen, as the grid
  // columns fit the rows on screen.
  if (FHHBar = nil) or not sbHHRecord.Showing then Exit;
  // A choice's caption level with its buttons, not with the top of the
  // group's frame: the caption starts where the group's inside starts.
  for k := 0 to sbHHRecord.ControlCount - 1 do
    if (sbHHRecord.Controls[k] is TLabel) and
      (TLabel(sbHHRecord.Controls[k]).FocusControl is TDBRadioGroup) then
    begin
      Lbl := TLabel(sbHHRecord.Controls[k]);
      W := Lbl.FocusControl.ClientOrigin.Y -
        Lbl.FocusControl.ControlToScreen(Point(0, 0)).Y;
      if Lbl.BorderSpacing.Top <> W then Lbl.BorderSpacing.Top := W;
    end;
  if not FHHBarAuto then Exit;
  BoxTop := sbHHRecord.ClientToScreen(Point(0, 0)).Y;
  W := 0;
  for k := 0 to sbHHRecord.ControlCount - 1 do
    if sbHHRecord.Controls[k] is TLabel then
    begin
      Lbl := TLabel(sbHHRecord.Controls[k]);
      LblTop := Lbl.ClientToScreen(Point(0, 0)).Y;
      if (LblTop + Lbl.Height > BoxTop) and (LblTop < BoxTop +
        sbHHRecord.ClientHeight) then
        W := Max(W, Lbl.Canvas.TextWidth(Lbl.Caption));
    end;
  if W = 0 then Exit;
  W := EnsureRange(10 + W + 8, 40, 600);
  if FHHBar.Left <> W then FHHBar.Left := W;
end;

procedure TfrmMain.FitTimerTick(Sender: TObject);
var
  k: Integer;
begin
  FFitTimer.Enabled := False;
  for k := 0 to FFitGrids.Count - 1 do FitGrid(TDBGrid(FFitGrids[k]));
  FitHHCaptions;
end;

procedure TfrmMain.FocusHousehold(AFirstField: Boolean);
begin
  // The household picked: the One household tab, or the grid on the Browse
  // tab. Only a new household puts the cursor in its first field: with Qt a
  // field that gets the focus starts editing the household, so showing one
  // leaves the focus in the search box until the user clicks a field.
  if pcHHView.ActivePage = tsHHRecord then
  begin
    if AFirstField and Assigned(FHHFirstEdit) and FHHFirstEdit.CanFocus then
      FHHFirstEdit.SetFocus
    else if edtSearch.CanFocus then edtSearch.SetFocus;
  end
  else
  begin
    pcHHView.ActivePage := tsHHBrowse;
    if gridHH.CanFocus then gridHH.SetFocus;
  end;
end;

procedure TfrmMain.FontsZoomed(Sender: TObject);
begin
  QueueFit;
end;

procedure TfrmMain.FormCloseQuery(Sender: TObject; var CanClose: Boolean);
var
  t: TTable;
begin
  if not FData.IsOpen then Exit;
  for t := Low(TTable) to High(TTable) do
    if FData.Table(t).State in dsEditModes then try
      FData.Table(t).Post;
    except
      on E: Exception do
      begin
        CanClose := MessageDlg('A change could not be saved:' +
          LE + E.Message + LE + 'Close anyway and lose it?',
          mtWarning, [mbYes, mbNo], 0) = mrYes;
        if CanClose then FData.Table(t).Cancel else Exit;
      end;
    end;
end;

procedure TfrmMain.FormCreate(Sender: TObject);
begin
  Caption := 'manot - Mishloach Manot';
  Application.OnException := @AppException;
  // Window position and size, and the fonts, from manot.ini.
  RestoreFormBounds(Self);
  LoadFontSettings;
  InstallFontHooks;
  FData := TManotData.Create;
  FData.OnChanged := @DataChanged;
  FIndex := TSearchIndex.Create;
  FGroupNames := TStringList.Create;
  FSettingKeys := TStringList.Create;
  FColHints := TStringList.Create;
  FColTitles := TStringList.Create;
  FFitGrids := TFPList.Create;
  FFitTimer := TTimer.Create(Self);
  FFitTimer.Enabled := False;
  FFitTimer.Interval := 150;
  FFitTimer.OnTimer := @FitTimerTick;
  sbHHRecord := TRecordScrollBox.Create(Self);
  sbHHRecord.BorderStyle := bsNone;
  sbHHRecord.Align := alClient;
  sbHHRecord.Parent := tsHHRecord;
  SetHints;
  AlignNumberCells(sgBalances);
  AlignNumberCells(sgOrders);
  AlignNumberCells(sgHits);
  TRowMenu.CreateFor(lbMembers).AddCommand('Remove', @btnRemoveMemberClick);
  cbOrderFilter.ItemIndex := 0;
  cbBalanceFilter.ItemIndex := 0;
  SetGridHeaders(sgHits, ['ID', 'Household', 'Matched on'], [45, 230, 110]);
  SetGridHeaders(sgOrders, ['ID', 'From', 'To', 'Kind', 'Status',
    'Price', 'Entered', 'By', 'Late', 'Form submission'],
    [55, 280, 280, 95, 100, 70, 150, 90, 40, 110]);
  vleSettings.ColWidths[0] := 560;
  WidthsSet(vleSettings);
  // Fixed-width text so the report's columns line up.
  {$IFDEF WINDOWS}
  memoReport.Font.Name := 'Consolas';
  memoShopping.Font.Name := 'Consolas';
  {$ELSE}
  memoReport.Font.Name := 'Monospace';
  memoShopping.Font.Name := 'Monospace';
  {$ENDIF}
  SetGridHeaders(sgBalances, ['ID', 'Household', 'Gifts',
    'Charged', 'Chai', 'Held', 'Paid', 'Balance', ''],
    [50, 280, 50, 90, 80, 80, 90, 90, 60]);
  CreatePrintTabs;
  CreatePhase4UI;
  CreateSettingsMenu;
  CreateSearchClear;
  ApplyFonts(Self);
  ApplyMenuFont(MainMenu1);
  ZoomMenu := MainMenu1;
  OnFontsZoomed := @FontsZoomed;
  // every splitter where it was left last time (after the fonts, which
  // can widen panes)
  RememberSplitters(Self);
  pcMain.ActivePage := tsHouseholds;
  try
    OpenData(LoadConfiguredDir);
    Application.QueueAsyncCall(@StartupImport, 0);
    // Offered once the window is on the screen (see FirstActivate).
    OnActivate := @FirstActivate;
  except
    on E: Exception do MessageDlg('The data folder could not be opened:' +
        LE + E.Message + LE + LE +
        'Use File > Open data folder to choose another.',
        mtError, [mbOK], 0);
  end;
end;

procedure TfrmMain.FormDestroy(Sender: TObject);
begin
  SaveFormBounds(Self);
  SaveSettings;
  ClearLast;
  FPrintEnv.Free;
  FreeAndNil(FContacts);
  FData.Free;
  FIndex.Free;
  FGroupNames.Free;
  FSettingKeys.Free;
  FColHints.Free;
  FColTitles.Free;
  FFitGrids.Free;
  CloseSettings;
end;

procedure TfrmMain.GridCheckboxState(Sender: TObject; Column: TColumn;
  var AState: TCheckboxState);
begin
  // never filled in: an empty box, not the grey third state (a dash on Windows)
  if AState = cbGrayed then AState := cbUnchecked;
end;

procedure TfrmMain.GridDataChange(Sender: TObject; Field: TField);
begin
  QueueFit;
end;

procedure TfrmMain.gridHHDblClick(Sender: TObject);
var
  Allow: Boolean;
begin
  Allow := True;
  pcHHViewChanging(pcHHView, Allow); // not called when the page is set in code
  pcHHView.ActivePage := tsHHRecord;
  FocusHousehold;
end;

procedure TfrmMain.GridHintMove(Sender: TObject; Shift: TShiftState;
  X, Y: Integer);
var
  G: TDBGrid;
  k: Integer;
  H: String;
begin
  // The hint of the column under the mouse (title or cells), from SetColumns.
  G := Sender as TDBGrid;
  k := G.MouseCoord(X, Y).X;
  if dgIndicator in G.Options then Dec(k);
  H := '';
  if (k >= 0) and (k < G.Columns.Count) then
    H := FColHints.Values[G.Name + '.' + G.Columns[k].FieldName];
  if H <> G.Hint then
  begin
    G.Hint := H;
    Application.CancelHint;
  end;
end;

procedure TfrmMain.GridResize(Sender: TObject);
begin
  QueueFit;
end;

procedure TfrmMain.GridSelectEditor(Sender: TObject; Column: TColumn;
  var Editor: TWinControl);
var
  k, W: Integer;
begin
  // the Hebrew name's editor types Hebrew letters (HebrewKeyPress); the
  // other columns share the same editor, so it is set or cleared each time
  if Editor is TCustomEdit then
    if (Column <> nil) and (Column.FieldName = 'HEBNAME') then
      TWinControlAccess(Editor).OnUTF8KeyPress := @HebrewKeyPress
    else
      TWinControlAccess(Editor).OnUTF8KeyPress := nil;
  // the drop-down list of a narrow code column wide enough for the
  // meanings, set as it drops down (the editor has no window before)
  if (Editor is TCustomComboBox) and (Column <> nil) and
    (Column.PickList.Count > 0) then
  begin
    W := 0;
    for k := 0 to Column.PickList.Count - 1 do
      W := Max(W, TDBGrid(Sender).Canvas.TextWidth(Column.PickList[k]));
    Editor.HandleNeeded;
    WidenDropDown(TCustomComboBox(Editor), W + 40);
    TComboBox(Editor).OnDropDown := @PickListDropDown;
  end;
end;

procedure TfrmMain.GridTopLeft(Sender: TObject);
begin
  QueueFit;  // other columns in view: the title row may need fewer lines
end;

function TfrmMain.GroupNameOf(AGroupID: Integer): String;
begin
  Result := FGroupNames.Values[IntToStr(AGroupID)];
  if Result = '' then Result := '(group ' + IntToStr(AGroupID) + ')';
end;

procedure TfrmMain.GroupScrolled(DataSet: TDataSet);
begin
  if DataSet.ControlsDisabled then Exit;
  RefreshMembers;
end;

procedure TfrmMain.HebrewKeyPress(Sender: TObject; var UTF8Key: TUTF8Char);
begin
  // In the People grid's Hebrew name, the Hebrew letter of the key typed,
  // as an Israeli keyboard gives (uHebKeys). Both the grid (the key that
  // opens the cell's editor) and the editor pass keys here; a Hebrew
  // letter comes back as it is, so a key is never changed twice.
  if (Sender = gridPeople) and ((gridPeople.SelectedField = nil) or
    (gridPeople.SelectedField.FieldName <> 'HEBNAME')) then Exit;
  UTF8Key := HebrewKey(UTF8Key);
end;

procedure TfrmMain.HHBarDblClick(Sender: TObject);
begin
  FHHBarDragX := -1;
  FHHBarAuto := True;
  Settings.WriteInteger(INI_WINDOW, 'HHCaptionWidth', 0);
  FitHHCaptions;
end;

procedure TfrmMain.HHBarMouseDown(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
begin
  if Button = mbLeft then FHHBarDragX := X;
end;

procedure TfrmMain.HHBarMouseMove(Sender: TObject; Shift: TShiftState;
  X, Y: Integer);
begin
  if (FHHBarDragX < 0) or not (ssLeft in Shift) then Exit;
  if X = FHHBarDragX then Exit;
  // placed by hand from now on; keep a little of the captions, and a little
  // room for the fields
  FHHBarAuto := False;
  FHHBar.Left := EnsureRange(FHHBar.Left + X - FHHBarDragX, 40,
    Max(40, sbHHRecord.ClientWidth - 120));
end;

procedure TfrmMain.HHBarMouseUp(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
begin
  if FHHBarDragX < 0 then Exit;
  FHHBarDragX := -1;
  if not FHHBarAuto then Settings.WriteInteger(INI_WINDOW,
      'HHCaptionWidth', FHHBar.Left);
end;

procedure TfrmMain.HHBarPaint(Sender: TObject);
var
  X: Integer;
begin
  // a thin line down the middle, with a grip at the top
  X := FHHBar.Width div 2;
  FHHBar.Canvas.Pen.Color := clBtnShadow;
  FHHBar.Canvas.Line(X, 0, X, FHHBar.Height);
  FHHBar.Canvas.Line(X - 2, 4, X - 2, 20);
  FHHBar.Canvas.Line(X + 2, 4, X + 2, 20);
end;

procedure TfrmMain.HHRecordScrolled(Sender: TObject);
begin
  QueueFit;
end;

procedure TfrmMain.HouseholdScrolled(DataSet: TDataSet);
var
  id: Integer;
begin
  if DataSet.ControlsDisabled then Exit;
  id := CurrentHHID;
  FData.Table(tbPeople).Filter := 'HHID = ' + IntToStr(id);
  FData.Table(tbPeople).Filtered := True;
  FData.Table(tbAddresses).Filter := 'HHID = ' + IntToStr(id);
  FData.Table(tbAddresses).Filtered := True;
  // the gifts tab's hint names the household it shows
  if id = 0 then memoHHOrders.Hint :=
      'This season''s gifts sent and received by the household picked above.'
  else
    memoHHOrders.Hint := Format('The gifts %s sends and receives in %d.',
      [NameOf(id), FData.Year]);
  tsHHOrders.Hint := memoHHOrders.Hint;
  if pcHHDetail.ActivePage = tsHHOrders then RefreshHouseholdOrders;
end;

function TfrmMain.ImportFile(const AFileName: String): Boolean;
var
  Imp: TTallyImport;
  Dlg: TImportDlg;
  Late: Boolean;
  Msg: String;
begin
  Result := False;
  if not ConfirmOrdersOpen(Late) then Exit;
  Msg := '';
  Imp := TTallyImport.Create(FData, FIndex);
  try
    Screen.Cursor := crHourGlass;
    try
      try
        Imp.LoadFile(AFileName);
        Imp.Analyze;
      except
        on E: Exception do
        begin
          Screen.Cursor := crDefault;
          MessageDlg('That file could not be read as an order-form export:' +
            LE + E.Message, mtError, [mbOK], 0);
          Exit;
        end;
      end;
    finally
      Screen.Cursor := crDefault;
    end;
    Dlg := TImportDlg.CreateDlg(Self, FData, FIndex, Imp);
    try
      Dlg.chkLate.Checked := Late;
      if Dlg.ShowModal <> mrOk then Exit;
      Screen.Cursor := crHourGlass;
      try
        Msg := Imp.Apply(Dlg.chkLate.Checked);
        Result := True;
      finally
        Screen.Cursor := crDefault;
      end;
    finally
      Dlg.Free;
    end;
  finally
    Imp.Free;
  end;
  FIndex.Build(FData);
  RefreshNames;
  RefreshOrders;
  if Msg <> '' then MessageDlg(Msg, mtInformation, [mbOK], 0);
end;

function TfrmMain.ImportOrdersFile(const AFileName: String): Boolean;
begin
  pcMain.ActivePage := tsOrders;
  RefreshOrders;
  Result := ImportFile(AFileName);
end;

function TfrmMain.LoadConfiguredDir: String;
var
  k: Integer;
begin
  for k := 1 to ParamCount do if Copy(ParamStr(k), 1, 7) = '--data=' then
      Exit(Copy(ParamStr(k), 8, MaxInt));
  Result := Settings.ReadString(INI_MAIN, 'DataDir', '');
  if Result = '' then Result := CombinePath(GetUserDir, 'manot-data');
end;

procedure TfrmMain.mnuAboutClick(Sender: TObject);
var
  Kind: String;
begin
  // The Store package holds the same manot.exe as the installer and the zip,
  // so only Windows can tell them apart.
  Kind := BUILD_KIND;
  if RunningAsStoreApp then Kind := Kind + ', Microsoft Store package';
  MessageDlg('manot ' + MANOT_VERSION + ' [' + Kind + ']' +
    LE + 'Mishloach Manot fundraiser manager.' + LE + LE +
    'Copyright (C) 2026–2027 Mark A Paley.' + LE +
    'Free software under the GNU General Public License, version 2 or later.' +
    LE + 'Built with Lazarus, FreePascal and TDbf.' + LE + LE +
    'Search uses Daitch-Mokotoff Soundex (Mokotoff and ' +
    'Daitch, 1985).' + LE + LE + 'Bundled: the fonts Frank Ruhl Libre, ' +
    'Heebo, Rubik, Suez One, Amatic SC and Noto Serif Hebrew (SIL Open Font License), and '
    + 'QR Code Generator for JavaScript by Kazuhiko Arase (MIT), and Leaflet (BSD) for the '
    + 'route map. Cards and reports are printed to PDF by Microsoft Edge, Google Chrome or '
    + 'Chromium. Addresses are located with the U.S. Census Bureau''s free geocoder; map tiles '
    + '(c) OpenStreetMap contributors.', mtInformation, [mbOK], 0);
end;

procedure TfrmMain.mnuButtonFontClick(Sender: TObject);
var
  SPEC: TFontSpec;
begin
  SPEC := ButtonFont;
  if IsDefaultFont(SPEC) then SPEC := ScreenFont;
  if not ChooseFontSpec('Button and menu font', SPEC) then Exit;
  ButtonFont := SPEC;
  SaveFontSettings;
  ApplyFontsEverywhere(MainMenu1);
  QueueFit;
end;

procedure TfrmMain.mnuComputeClick(Sender: TObject);
begin
  pcMain.ActivePage := tsCompute;
  btnComputeClick(Sender);
end;

procedure TfrmMain.mnuDefaultFontsClick(Sender: TObject);
begin
  if SameFontSpec(ScreenFont, StandardScreenFont) and
    SameFontSpec(ButtonFont, StandardButtonFont) then
  begin
    MessageDlg('manot is already using its standard fonts.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  if MessageDlg('Go back to manot''s standard fonts?' + LE +
    LE + 'Screen: ' + FontSpecText(StandardScreenFont) + LE +
    'Buttons and menus: ' + FontSpecText(StandardButtonFont),
    mtConfirmation, [mbYes, mbNo], 0) <> mrYes then Exit;
  ScreenFont := StandardScreenFont;
  ButtonFont := StandardButtonFont;
  SaveFontSettings;
  ApplyFontsEverywhere(MainMenu1);
  QueueFit;
end;

procedure TfrmMain.mnuDemoClick(Sender: TObject);
var
  SD: TSelectDirectoryDialog;
  Dir: String;
begin
  SD := TSelectDirectoryDialog.Create(Self);
  try
    SD.Title := 'Choose an EMPTY folder for the demo congregation';
    if not SD.Execute then Exit;
    Dir := SD.FileName;
  finally
    SD.Free;
  end;
  if FileExists(CombinePath(Dir, 'HOUSEHLD.DBF')) then
  begin
    MessageDlg('That folder already holds manot data. Choose an empty folder.',
      mtWarning, [mbOK], 0);
    Exit;
  end;
  Screen.Cursor := crHourGlass;
  try
    FData.Open(Dir);
    GenerateDemoData(FData, 300);
  finally
    Screen.Cursor := crDefault;
  end;
  OpenData(Dir);
  MessageDlg('A fictional sample congregation of 300 households (plus staff) is ready, '
    + 'with orders and payments. Try the search box, then Compute.',
    mtInformation, [mbOK], 0);
end;

procedure TfrmMain.mnuDesktopIconClick(Sender: TObject);
var
  Where, Err: String;
begin
  if CreateDesktopIcon(Where, Err) then
  begin
    ActivateForDialog;
    MessageDlg('The desktop icon is there:' + LE + Where,
      mtInformation, [mbOK], 0);
  end
  else
  begin
    ActivateForDialog;
    MessageDlg('The desktop icon could not be made: ' + Err +
      '.', mtWarning, [mbOK], 0);
  end;
end;

procedure TfrmMain.mnuExitClick(Sender: TObject);
begin
  Close;
end;

procedure TfrmMain.mnuExportCSVClick(Sender: TObject);
var
  SD: TSelectDirectoryDialog;
  Dir: String;
begin
  SD := TSelectDirectoryDialog.Create(Self);
  try
    SD.Title := 'Export every table as CSV into which folder?';
    if not SD.Execute then Exit;
    Dir := CombinePath(SD.FileName, 'manot-csv-' +
      FormatDateTime('yyyymmdd-hhnn', Now));
  finally
    SD.Free;
  end;
  FData.ExportAllCSV(Dir);
  MessageDlg('Exported to ' + Dir, mtInformation, [mbOK], 0);
end;

procedure TfrmMain.mnuHebrewKeyboardClick(Sender: TObject);
begin
  ShowHebrewKeyboard;
end;

{ ---------------------------------------------------------------------------
  Menu
  --------------------------------------------------------------------------- }

procedure TfrmMain.mnuOpenClick(Sender: TObject);
var
  SD: TSelectDirectoryDialog;
  SDOwner: specialize TOwned<TSelectDirectoryDialog>;
begin
  SD := SDOwner.Own(TSelectDirectoryDialog.Create(Self));
  SD.Title := 'Choose the manot data folder (an empty folder starts a new one)';
  SD.InitialDir := FData.Dir;
  if SD.Execute then try
    OpenData(SD.FileName);
  except
    on E: Exception do MessageDlg(E.Message, mtError, [mbOK], 0);
  end;
end;

procedure TfrmMain.mnuPackClick(Sender: TObject);
begin
  if MessageDlg('Packing removes deleted rows for good and needs every other '
    + 'volunteer to close manot first. Continue?', mtConfirmation,
    [mbYes, mbNo], 0) <> mrYes then Exit;
  Screen.Cursor := crHourGlass;
  try
    FData.PackAll;
  finally
    Screen.Cursor := crDefault;
  end;
  RefreshAll;
end;

procedure TfrmMain.mnuRebuildKeysClick(Sender: TObject);
begin
  Screen.Cursor := crHourGlass;
  try
    FData.RebuildAllNameKeys;
    FIndex.Build(FData);
  finally
    Screen.Cursor := crDefault;
  end;
  RunSearch;
end;

procedure TfrmMain.mnuScreenFontClick(Sender: TObject);
var
  SPEC: TFontSpec;
begin
  SPEC := ScreenFont;
  if not ChooseFontSpec('Screen font', SPEC) then Exit;
  ScreenFont := SPEC;
  SaveFontSettings;
  ApplyFontsEverywhere(MainMenu1);
  QueueFit;
end;

function TfrmMain.NameOf(AHHID: Integer): String;
begin
  if (AHHID > 0) and (AHHID <= High(FNames)) and (FNames[AHHID] <> '') then
    Result := FNames[AHHID] + ' ' + MemberIDTag(AHHID)
  else if AHHID = 0 then Result := ''
  else
    Result := '(household ' + IntToStr(AHHID) + ')';
end;

procedure TfrmMain.NumFieldGetText(Sender: TField; var AText: String;
  DisplayText: Boolean);
begin
  // shown (not edited): a zero as "-"; otherwise the field's own text
  Sender.OnGetText := nil;
  try
    if DisplayText then AText := Sender.DisplayText else AText := Sender.Text;
  finally
    Sender.OnGetText := @NumFieldGetText;
  end;
  if DisplayText and not Sender.IsNull and (Sender.AsFloat = 0) then
    AText := '-';
  // a blank Cap is no limit, as 0 is
  if DisplayText and Sender.IsNull and (Sender.FieldName = 'RECIPCAP') then
    AText := '-';
end;

procedure TfrmMain.OfferDesktopIcon(Data: PtrInt);
var
  Where, Err, Note: String;
begin
  // Asked at every start while there is no working desktop icon (as filey
  // and OpenWP do), until the user says No; only a No is remembered.
  // DesktopIconOffered, from 1.0.0 and before, was set whatever the answer, so
  // it is dropped and the question comes back once.
  if Settings.ValueExists(INI_MAIN, 'DesktopIconOffered') then
  begin
    Settings.DeleteKey(INI_MAIN, 'DesktopIconOffered');
    SaveSettings;
  end;
  if not Settings.ReadBool(INI_MAIN, 'OfferDesktopIcon', True) then Exit;
  if not CanCreateDesktopIcon or DesktopIconExists then Exit;
  Note := DesktopIconNote;
  if Note <> '' then Note := Note + LE + LE;
  if MessageDlg('manot has no icon on the desktop. Put one there now?' +
    LE + LE + Note +
    'If you choose No, manot will not ask again; Tools > Create a desktop icon '
    +
    'makes one at any time.', mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
  begin
    Settings.WriteBool(INI_MAIN, 'OfferDesktopIcon', False);
    SaveSettings;
    Exit;
  end;
  if CreateDesktopIcon(Where, Err) then
  begin
    ActivateForDialog;
    MessageDlg('The desktop icon is there:' + LE + Where,
      mtInformation, [mbOK], 0);
  end
  else
  begin
    ActivateForDialog;
    MessageDlg('The desktop icon could not be made: ' + Err +
      '.' + LE + LE + 'You can try again from Tools > Create a desktop icon.',
      mtWarning, [mbOK], 0);
  end;
end;

procedure TfrmMain.OpenData(const ADir: String);
begin
  Screen.Cursor := crHourGlass;
  try
    ClearLast;
    FData.Open(ADir);
    BindGrids;
    FIndex.Build(FData);
    SaveConfig;
    RefreshAll;
    FCardsPage.DataOpened;
    FPrintPage.DataOpened;
    FArchivePage.DataOpened;
  finally
    Screen.Cursor := crDefault;
  end;
end;

procedure TfrmMain.OpenLinkClick(Sender: TObject);
begin
  OpenURL(TButton(Sender).Hint);
end;

procedure TfrmMain.PaymentNewRecord(DataSet: TDataSet);
begin
  DataSet.FieldByName('YEAR').AsInteger := FData.Year;
  DataSet.FieldByName('PAIDDATE').AsDateTime := Date;
end;

procedure TfrmMain.pcHHDetailChange(Sender: TObject);
begin
  QueueFit;
  if pcHHDetail.ActivePage = tsHHOrders then RefreshHouseholdOrders;
end;

procedure TfrmMain.pcHHViewChanging(Sender: TObject; var AllowChange: Boolean);
begin
  // With the focus on the tabs or the page being hidden, Qt passes it to the
  // first field of the page shown, and a field that gets the focus starts
  // editing the household; park it in the search box instead.
  QueueFit;
  if (Screen.ActiveControl <> nil) and pcHHView.IsParentOf(
    Screen.ActiveControl) or (Screen.ActiveControl = pcHHView) then
    if edtSearch.CanFocus then edtSearch.SetFocus;
end;

procedure TfrmMain.pcMainChange(Sender: TObject);
begin
  QueueFit;
  if not FData.IsOpen then Exit;
  if pcMain.ActivePage = tsOrders then RefreshOrders
  else if pcMain.ActivePage = tsPayments then RefreshBalances
  else if pcMain.ActivePage = tsGroups then RefreshMembers
  else if pcMain.ActivePage = tsSettings then RefreshSettings
  else if pcMain.ActivePage = tsLog then FData.Table(tbChangeLog).Last
  else if pcMain.ActivePage = tsCards then FCardsPage.Activated
  else if pcMain.ActivePage = tsPrint then FPrintPage.Activated
  else if pcMain.ActivePage = tsArchive then FArchivePage.Activated;
end;

procedure TfrmMain.PeopleNewRecord(DataSet: TDataSet);
begin
  DataSet.FieldByName('HHID').AsInteger := CurrentHHID;
  DataSet.FieldByName('ROLE').AsString := 'A';
end;

procedure TfrmMain.PickListDropDown(Sender: TObject);
var
  c: TComboBox;
  k, W: Integer;
begin
  c := TComboBox(Sender);
  W := 0;
  for k := 0 to c.Items.Count - 1 do
    W := Max(W, c.Canvas.TextWidth(c.Items[k]));
  WidenDropDown(c, W + 40);
end;

procedure TfrmMain.QueueFit;
begin
  // restarted by every scroll, change, resize or tab shown: fits once after
  if FFitTimer = nil then Exit;
  FFitTimer.Enabled := False;
  FFitTimer.Enabled := True;
end;

procedure TfrmMain.RefreshAll;
begin
  RefreshNames;
  RefreshTopBar;
  RefreshSettings;
  RefreshOrders;
  RefreshMembers;
  RefreshHouseholdOrders;
  RunSearch;
  RefreshStatus;
end;

{ ---------------------------------------------------------------------------
  Payments
  --------------------------------------------------------------------------- }

procedure TfrmMain.RefreshBalances;
var
  Paid: TCurrencyArray;
  k, N, Want: Integer;
  Bal, TotCharged, TotPaid, TotOwed: currency;
  Status: String;
  ShowRow: Boolean;
  Sym: String;
begin
  if not FData.IsOpen then Exit;
  if not FHaveLast then RunCompute(False);
  Paid := FData.PaymentsByHousehold;
  Sym := FData.CurrencySymbol;
  FBalances := nil;
  for k := 0 to High(FLast.Charges) do if FLast.Charges[k].HHID <> 0 then
    begin
      N := Length(FBalances);
      SetLength(FBalances, N + 1);
      FBalances[N].HHID := FLast.Charges[k].HHID;
      FBalances[N].Charged :=
        FLast.Charges[k].Explicit + FLast.Charges[k].Reciprocal +
        FLast.Charges[k].Shipping;
      FBalances[N].Held := FLast.Charges[k].PendingReciprocal;
      FBalances[N].Gifts := FLast.Charges[k].GiftsSent;
      if FBalances[N].HHID <= High(Paid) then
      begin
        FBalances[N].Paid := Paid[FBalances[N].HHID];
        Paid[FBalances[N].HHID] := 0;
      end;
    end;
  // Payments from households with no charges (credits, donations).
  for k := 1 to High(Paid) do if Paid[k] <> 0 then
    begin
      N := Length(FBalances);
      SetLength(FBalances, N + 1);
      FBalances[N].HHID := k;
      FBalances[N].Paid := Paid[k];
    end;

  Want := cbBalanceFilter.ItemIndex;
  FBalanceIDs := nil;
  TotCharged := 0;
  TotPaid := 0;
  TotOwed := 0;
  sgBalances.BeginUpdate;
  try
    sgBalances.RowCount := 1;
    for k := 0 to High(FBalances) do
    begin
      if FBalances[k].Charged = 0 then if FBalances[k].Paid = 0 then Continue;
      Bal := FBalances[k].Charged - FBalances[k].Paid;
      if Bal > 0 then Status := 'owes'
      else if Bal < 0 then Status := 'credit'
      else Status := 'paid';
      case Want of
        1: ShowRow := Bal > 0;
        2: ShowRow := Bal = 0;
        3: ShowRow := Bal < 0;
        4: ShowRow := FBalances[k].Held > 0;
        else
          ShowRow := True;
      end;
      TotCharged := TotCharged + FBalances[k].Charged;
      TotPaid := TotPaid + FBalances[k].Paid;
      if Bal > 0 then TotOwed := TotOwed + Bal;
      if not ShowRow then Continue;
      N := sgBalances.RowCount;
      sgBalances.RowCount := N + 1;
      IntArrayAdd(FBalanceIDs, FBalances[k].HHID);
      sgBalances.Cells[0, N] := IntToStr(FBalances[k].HHID);
      sgBalances.Cells[1, N] := NameOf(FBalances[k].HHID);
      sgBalances.Cells[2, N] := GridNumber(FBalances[k].Gifts);
      sgBalances.Cells[3, N] := GridMoney(FBalances[k].Charged, Sym);
      if FData.GetBool('ROUNDCHAI') then
        sgBalances.Cells[4, N] := GridMoney(ChaiCeiling(FBalances[k].Charged), Sym)
      else
        sgBalances.Cells[4, N] := '';
      sgBalances.Cells[5, N] := GridMoney(FBalances[k].Held, Sym);
      sgBalances.Cells[6, N] := GridMoney(FBalances[k].Paid, Sym);
      sgBalances.Cells[7, N] := GridMoney(Bal, Sym);
      sgBalances.Cells[8, N] := Status;
    end;
  finally
    sgBalances.EndUpdate;
  end;
  lblBalanceTotals.Caption :=
    Format('Charged %s, paid %s, still owed %s.  ' +
    'Please check before charging.', [MoneyStr(TotCharged, Sym),
    MoneyStr(TotPaid, Sym), MoneyStr(TotOwed, Sym)]);
  lblBalanceTotals.Hint :=
    'manot works these out from the orders, prices and payments ' +
    'entered, and comes without warranty.' + LE +
    'Check a household''s total, payments and balance ' +
    '(and the payments actually received) before charging anyone, sending a reminder or '
    + 'reporting the results.';
  lblBalanceTotals.ShowHint := True;
end;

procedure TfrmMain.RefreshHouseholdOrders;
var
  O: TDbf;
  OOwner: specialize TOwned<TDbf>;
  id, Sent, Recv: Integer;
  Txt, Who: String;
  Charged, Paid: currency;
begin
  if not FData.IsOpen then Exit;
  id := CurrentHHID;
  memoHHOrders.Lines.BeginUpdate;
  try
    memoHHOrders.Clear;
    if id = 0 then Exit;
    Txt := '';
    Sent := 0;
    Recv := 0;
    Charged := 0;
    O := OOwner.Own(FData.OpenReader(tbOrders));
    while not O.EOF do
    begin
      if O.FieldByName('YEAR').AsInteger = FData.Year then
      begin
        if O.FieldByName('SENDERID').AsInteger = id then
        begin
          Inc(Sent);
          if O.FieldByName('STATUS').AsString <> 'C' then
            Charged := Charged + RoundCents(O.FieldByName('PRICE').AsFloat);
          if O.FieldByName('RCPTHHID').AsInteger <> 0 then
            Who := NameOf(O.FieldByName('RCPTHHID').AsInteger)
          else
            Who := 'group: ' + GroupNameOf(
              O.FieldByName('RCPTGRPID').AsInteger);
          sb(Txt, ['  to   ', Who, '  (', O.FieldByName('SOURCE').AsString,
            ')', LE]);
        end
        else if O.FieldByName('RCPTHHID').AsInteger = id then
        begin
          Inc(Recv);
          if O.FieldByName('SENDERID').AsInteger <> 0 then
            Who := NameOf(O.FieldByName('SENDERID').AsInteger)
          else
            Who := 'group: ' + GroupNameOf(
              O.FieldByName('SENDGRPID').AsInteger);
          sb(Txt, ['  from ', Who, '  (', O.FieldByName('SOURCE').AsString,
            ')', LE]);
        end;
      end;
      O.Next;
    end;
    Paid := FData.PaidBy(id);
    // the household first, so that it is clear whose gifts these are
    memoHHOrders.Lines.Text :=
      NameOf(id) + LE + Format('%d gift(s) sent, %d received in %d. ' +
      'Charged %s, paid %s.  (E = explicit, R = reciprocal, G = through a group)',
      [Sent, Recv, FData.Year, MoneyStr(Charged, FData.CurrencySymbol),
      MoneyStr(Paid, FData.CurrencySymbol)]) + LE + LE + Txt;
  finally
    memoHHOrders.Lines.EndUpdate;
  end;
end;

{ ---------------------------------------------------------------------------
  Groups
  --------------------------------------------------------------------------- }

procedure TfrmMain.RefreshMembers;
var
  M: TDbf;
  MOwner: specialize TOwned<TDbf>;
  gid: Integer;
  G: TDataSet;
begin
  lbMembers.Items.BeginUpdate;
  try
    lbMembers.Clear;
    if not FData.IsOpen then Exit;
    G := FData.Table(tbGroups);
    if G.IsEmpty then Exit;
    gid := G.FieldByName('ID').AsInteger;
    if G.FieldByName('KIND').AsString = GROUP_ALL then
    begin
      lblMembers.Caption :=
        'Members: every active member household (computed)';
      btnAddMembers.Enabled := False;
      btnRemoveMember.Enabled := False;
      Exit;
    end;
    btnAddMembers.Enabled := True;
    btnRemoveMember.Enabled := True;
    M := MOwner.Own(FData.OpenReader(tbGrpMemb));
    while not M.EOF do
    begin
      if M.FieldByName('GROUPID').AsInteger = gid then
        lbMembers.Items.AddObject(NameOf(M.FieldByName('HHID').AsInteger),
          TObject(PtrInt(M.FieldByName('HHID').AsInteger)));
      M.Next;
    end;
    lblMembers.Caption := Format('Members of %s: %d',
      [G.FieldByName('NAME').AsString, lbMembers.Count]);
  finally
    lbMembers.Items.EndUpdate;
  end;
end;

procedure TfrmMain.RefreshNames;
var
  G: TDbf;
  GOwner: specialize TOwned<TDbf>;
begin
  FNames := FData.HouseholdNames;
  FGroupNames.Clear;
  G := GOwner.Own(FData.OpenReader(tbGroups));
  while not G.EOF do
  begin
    FGroupNames.Values[G.FieldByName('ID').AsString] :=
      G.FieldByName('NAME').AsString;
    G.Next;
  end;
end;

procedure TfrmMain.RefreshOrders;
var
  O: TDbf;
  OOwner: specialize TOwned<TDbf>;
  Rows: TStringList;
  Src, St, From, ToWho: String;
  Want, N, c: Integer;
  Cells: TStringList;
  CellsOwner: specialize TOwned<TStringList>;
  ShowRow: Boolean;
  Total: currency;
begin
  if not FData.IsOpen then Exit;
  Want := cbOrderFilter.ItemIndex;
  FOrderIDs := nil;
  Rows := TStringList.Create;
  sgOrders.BeginUpdate;
  try
    N := 0;
    Total := 0;
    O := OOwner.Own(FData.OpenReader(tbOrders));
    while not O.EOF do
    begin
      if O.FieldByName('YEAR').AsInteger = FData.Year then
      begin
        Src := O.FieldByName('SOURCE').AsString;
        St := O.FieldByName('STATUS').AsString;
        case Want of
          1: ShowRow := (Src = 'E') or (Src = '');
          2: ShowRow := Src = 'R';
          3: ShowRow := Src = 'G';
          4: ShowRow := St = 'C';
          5: ShowRow := O.FieldByName('LATE').AsBoolean;
          else
            ShowRow := True;
        end;
        if ShowRow then
        begin
          Inc(N);
          if St <> 'C' then
            Total := Total + RoundCents(O.FieldByName('PRICE').AsFloat);
          if O.FieldByName('SENDERID').AsInteger <> 0 then
            From := NameOf(O.FieldByName('SENDERID').AsInteger)
          else
            From := 'Group: ' + GroupNameOf(
              O.FieldByName('SENDGRPID').AsInteger);
          if O.FieldByName('RCPTHHID').AsInteger <> 0 then
            ToWho := NameOf(O.FieldByName('RCPTHHID').AsInteger)
          else
            ToWho := 'Group: ' + GroupNameOf(
              O.FieldByName('RCPTGRPID').AsInteger);
          IntArrayAdd(FOrderIDs, O.FieldByName('ID').AsInteger);
          Rows.Add(O.FieldByName('ID').AsString + #9 + From +
            #9 + ToWho + #9 + SourceCaption(Src) + #9 +
            StatusCaption(St) + #9 + GridMoney(
            RoundCents(O.FieldByName('PRICE').AsFloat), FData.CurrencySymbol) +
            #9 + FormatDateTime('yyyy-mm-dd hh:nn',
            O.FieldByName('ENTERED').AsDateTime) + #9 +
            O.FieldByName('ENTEREDBY').AsString + #9 +
            BoolToStr(O.FieldByName('LATE').AsBoolean, 'late', '') +
            #9 + O.FieldByName('SUBMITID').AsString);
        end;
      end;
      O.Next;
    end;
    sgOrders.RowCount := Rows.Count + 1;
    Cells := CellsOwner.Own(TStringList.Create);
    Cells.Delimiter := #9;
    Cells.StrictDelimiter := True;
    for N := 0 to Rows.Count - 1 do
    begin
      Cells.DelimitedText := Rows[N];
      for c := 0 to Min(Cells.Count, sgOrders.ColCount) - 1 do
        sgOrders.Cells[c, N + 1] := Cells[c];
    end;
    lblOrderCount.Caption :=
      Format('%d order(s) shown, %s',
      [Rows.Count, MoneyStr(Total, FData.CurrencySymbol)]);
  finally
    sgOrders.EndUpdate;
    Rows.Free;
  end;
end;

{ ---------------------------------------------------------------------------
  Settings and stage
  --------------------------------------------------------------------------- }

procedure TfrmMain.RefreshSettings;
var
  k: Integer;
begin
  if not FData.IsOpen then Exit;
  vleSettings.Strings.BeginUpdate;
  try
    vleSettings.Strings.Clear;
    FSettingKeys.Clear;
    for k := 0 to High(SETTING_DEFS) do
    begin
      if SETTING_DEFS[k].Key = 'IMPORTMAP' then Continue;
      if SETTING_DEFS[k].Key = 'STAGE' then Continue;
      vleSettings.Strings.Add(SETTING_DEFS[k].Caption + '=' +
        FData.GetSetting(SETTING_DEFS[k].Key));
      FSettingKeys.Add(SETTING_DEFS[k].Key);
    end;
  finally
    vleSettings.Strings.EndUpdate;
  end;
  seYear.Value := FData.Year;
  lblSettingsHint.Caption :=
    Format('Per-season settings apply to %d. Purim %d: %s ' +
    '(calculated %s).', [FData.Year, FData.Year, DateToISO(FData.PurimDay),
    DateToISO(PurimDate(FData.Year))]);
end;

procedure TfrmMain.RefreshStatus;
begin
  if not FData.IsOpen then Exit;
  StatusBar1.SimpleText :=
    Format('Data: %s    Households: %d    Volunteer: %s',
    [FData.Dir, FIndex.Count, FData.User]);
  if (FContacts <> nil) and (FContacts.WatchDir <> '') then
    StatusBar1.SimpleText := StatusBar1.SimpleText + '    Watching: ' +
      FContacts.WatchDir;
end;

procedure TfrmMain.RefreshTopBar;
var
  St: TStage;
  Purim: TDateTime;
begin
  if not FData.IsOpen then Exit;
  lblSynagogue.Caption := FData.GetSetting('SYNAGOGUE');
  lblYear.Caption := 'Season ' + IntToStr(FData.Year);
  Purim := FData.PurimDay;
  lblPurim.Caption := 'Purim: ' + FormatDateTime('ddd d mmm yyyy', Purim) +
    ' · ' + HebrewDateStr(Purim) + ' · ' +
    IntToStr(Trunc(Purim) - Trunc(Date)) + ' days · orders due ' +
    FormatDateTime('d mmm', FData.OrderDeadline);
  lblPurim.Hint := lblPurim.Caption;
  St := FData.Stage;
  lblStage.Caption := Format('Stage %d/%d: %s',
    [Ord(St) + 1, Ord(High(TStage)) + 1, STAGE_CAPTIONS[St]]);
  btnPrevStage.Enabled := St > Low(TStage);
  btnNextStage.Enabled := St < High(TStage);
  if St < High(TStage) then btnNextStage.Caption :=
      'Next: ' + STAGE_CAPTIONS[Succ(St)] + ' >'
  else
    btnNextStage.Caption := 'Done';
end;

{ ---------------------------------------------------------------------------
  Compute
  --------------------------------------------------------------------------- }

function TfrmMain.RunCompute(ASave: Boolean): Boolean;
var
  Input: TEngineInput;
begin
  Result := False;
  if not FData.IsOpen then Exit;
  ClearLast;
  Screen.Cursor := crHourGlass;
  try
    Input := FData.BuildEngineInput;
    FLast := ComputeSeason(Input);
    FHaveLast := True;
    if ASave then FData.SaveComputed(FLast);
    Result := True;
  finally
    Screen.Cursor := crDefault;
  end;
end;

{ ---------------------------------------------------------------------------
  Households and search
  --------------------------------------------------------------------------- }

procedure TfrmMain.RunSearch;
var
  k: Integer;
begin
  if Trim(edtSearch.Text) = '' then
  begin
    FHits := nil;
    sgHits.RowCount := 1;
    Exit;
  end;
  FHits := FIndex.Search(edtSearch.Text, 100);
  sgHits.RowCount := Length(FHits) + 1;
  for k := 0 to High(FHits) do
  begin
    sgHits.Cells[0, k + 1] := IntToStr(FHits[k].id);
    sgHits.Cells[1, k + 1] := FHits[k].Display;
    sgHits.Cells[2, k + 1] := FHits[k].Why;
  end;
end;

procedure TfrmMain.SaveConfig;
begin
  if FData.Dir <> '' then Settings.WriteString(INI_MAIN, 'DataDir', FData.Dir);
  if FContacts <> nil then
    Settings.WriteString(INI_MAIN, 'WatchDir', FContacts.WatchDir);
  SaveSettings;
end;

procedure TfrmMain.SearchClearClick(Sender: TObject);
begin
  edtSearch.Text := '';
  tmrSearch.Enabled := False;
  RunSearch;
  if edtSearch.CanFocus then edtSearch.SetFocus;
end;

procedure TfrmMain.sgBalancesDblClick(Sender: TObject);
begin
  btnRecordPaymentClick(Sender);
end;

procedure TfrmMain.sgHitsSelection(Sender: TObject; aCol, aRow: Integer);
begin
  if (aRow >= 1) and (aRow <= Length(FHits)) then
    FData.LocateID(tbHousehold, FHits[aRow - 1].id);
end;

procedure TfrmMain.ShowHouseholdsTab(Sender: TObject);
begin
  pcMain.ActivePage := tsHouseholds;
end;

procedure TfrmMain.StartupImport(Data: PtrInt);
var
  k: Integer;
begin
  // manot --import=forms.csv : open the import review straight away.
  for k := 1 to ParamCount do if Copy(ParamStr(k), 1, 9) = '--import=' then
      ImportOrdersFile(Copy(ParamStr(k), 10, MaxInt));
end;

procedure TfrmMain.tmrIndexTimer(Sender: TObject);
begin
  tmrIndex.Enabled := False;
  if not FData.IsOpen then Exit;
  FIndex.Build(FData);
  RefreshNames;
  RunSearch;
  RefreshStatus;
end;

procedure TfrmMain.tmrSearchTimer(Sender: TObject);
begin
  tmrSearch.Enabled := False;
  RunSearch;
end;

procedure TfrmMain.WatchFolderChanged(Sender: TObject);
begin
  SaveConfig;
  RefreshStatus;
end;

type
  TGridAccess = class(TCustomGrid);  // the title row's height

// The widest word of a column title in ACanvas's font, which the column
// must still fit: a word with a soft hyphen counts as its two parts. In
// pixels, not letters: "name" is wider than "Last".
function WidestWord(ACanvas: TCanvas; const ACaption: String): String;
var
  Words, Parts: TStringArray;
  k, j, Wide, Best: Integer;
  W: String;
begin
  Result := '';
  Best := 0;
  Words := ACaption.Split([' ']);
  for k := 0 to High(Words) do
  begin
    Parts := Words[k].Split([TITLE_SHY]);
    for j := 0 to High(Parts) do
    begin
      W := Parts[j];
      if j < High(Parts) then W := W + '-';
      Wide := ACanvas.TextWidth(W);
      if Wide > Best then
      begin
        Best := Wide;
        Result := W;
      end;
    end;
  end;
end;

// How many lines ACaption takes, wrapped into AWidth pixels (BreakTitle).
function WrappedLines(ACanvas: TCanvas; const ACaption: String;
  AWidth: Integer): Integer;
var
  s: String;
  k: Integer;
begin
  s := BreakTitle(ACanvas, ACaption, AWidth);
  Result := 1;
  for k := 1 to Length(s) do if s[k] = #10 then Inc(Result);
end;

procedure TfrmMain.FitGrid(AGrid: TDBGrid);
var
  k, MaxW, Used, Last, Lines, GridCol, X: Integer;
  Titles: array of String;
  G: TGridAccess;
begin
  // Each column as wide as its title and the rows on screen need (as filey
  // does), but at most about 40 characters, so that one long note does not
  // push the other columns out of sight; the last column may also take
  // whatever room is left. The hint shows a cut-off value in full.
  if not AGrid.Showing or (AGrid.Columns.Count = 0) or
    (AGrid.DataSource = nil) or (AGrid.DataSource.DataSet = nil) or
    not AGrid.DataSource.DataSet.Active then Exit;
  AGrid.Canvas.Font := AGrid.Font;
  MaxW := 40 * Max(6, AGrid.Canvas.TextWidth('0'));
  AGrid.BeginUpdate;
  try
    // Fitted to the rows on screen and only the widest word of each title:
    // a title wider than its data wraps onto more lines (the title row grows
    // to suit), so more columns fit side by side.
    SetLength(Titles, AGrid.Columns.Count);
    AGrid.Canvas.Font := AGrid.TitleFont;
    for k := 0 to AGrid.Columns.Count - 1 do
    begin
      Titles[k] := ColTitle(AGrid, AGrid.Columns[k]);
      AGrid.Columns[k].Title.Caption := WidestWord(AGrid.Canvas, Titles[k]);
    end;
    try
      AGrid.AutoAdjustColumns;
    finally
      for k := 0 to AGrid.Columns.Count - 1 do
        AGrid.Columns[k].Title.Caption := ' ';
    end;
    Last := -1;
    for k := 0 to AGrid.Columns.Count - 1 do if AGrid.Columns[k].Visible then
        Last := k;
    if Last < 0 then Exit;
    Used := 0;
    if dgIndicator in AGrid.Options then Used := 12;
    for k := 0 to Last - 1 do if AGrid.Columns[k].Visible then
      begin
        if AGrid.Columns[k].Width > MaxW then AGrid.Columns[k].Width := MaxW;
        Inc(Used, AGrid.Columns[k].Width);
      end;
    if AGrid.Columns[Last].Width > MaxW then AGrid.Columns[Last].Width :=
        Min(AGrid.Columns[Last].Width, Max(MaxW, AGrid.ClientWidth -
        Used - 4));
    // the title row as tall as the most-wrapped title among the columns
    // in view needs (scrolling sideways refits it: GridTopLeft)
    G := TGridAccess(TCustomGrid(AGrid));
    Lines := 1;
    AGrid.Canvas.Font := AGrid.TitleFont;
    GridCol := G.FixedCols;
    X := 0;
    for k := 0 to G.FixedCols - 1 do Inc(X, G.ColWidths[k]);
    for k := 0 to AGrid.Columns.Count - 1 do if AGrid.Columns[k].Visible then
      begin
        if GridCol >= G.LeftCol then
        begin
          if X >= AGrid.ClientWidth then Break;
          Lines := Max(Lines, WrappedLines(AGrid.Canvas, Titles[k],
            AGrid.Columns[k].Width - 2 * varCellPadding - 2));
          Inc(X, AGrid.Columns[k].Width);
        end;
        Inc(GridCol);
      end;
    k := Lines * AGrid.Canvas.TextHeight('Ay') + 2 * varCellPadding + 2;
    if G.RowHeights[0] <> k then G.RowHeights[0] := k;
  finally
    AGrid.EndUpdate;
  end;
end;

// A text built into the program (manot.lpi's resources: license.txt and
// PRIVACY.md), so every package shows the same words without looking for
// a file.
function BuiltInText(const AName: String): String;
var
  RS: TResourceStream;
begin
  Result := '';
  try
    RS := TResourceStream.Create(HInstance, AName, RT_RCDATA);
    try
      SetLength(Result, RS.Size);
      if RS.Size > 0 then RS.ReadBuffer(Result[1], RS.Size);
    finally
      RS.Free;
    end;
  except
    Result := '';
  end;
end;

// PRIVACY.md as plain text for a window: headings in capitals, no Markdown
// marks, and each paragraph or list item on one line so that it wraps to
// the window's width.
function MarkdownToText(const AText: String): String;
var
  L: TStringList;
  LOwner: specialize TOwned<TStringList>;
  k, p, q: Integer;
  Line, Para: String;

  procedure EndPara;
  begin
    if Para <> '' then Result := Result + Para + LE;
    Para := '';
  end;

begin
  Result := '';
  Para := '';
  L := LOwner.Own(TStringList.Create);
  L.Text := AText;
  for k := 0 to L.Count - 1 do
  begin
    Line := StringReplace(L[k], '**', '', [rfReplaceAll]);
    Line := StringReplace(Line, '`', '', [rfReplaceAll]);
    // <https://...> links lose their brackets; "File > Open" keeps its >
    p := Pos('<http', Line);
    while p > 0 do
    begin
      q := PosEx('>', Line, p);
      if q = 0 then Break;
      Delete(Line, q, 1);
      Delete(Line, p, 1);
      p := PosEx('<http', Line, p);
    end;
    if Trim(Line) = '' then
    begin
      EndPara;
      Result := Result + LE;
    end
    else if Copy(Line, 1, 2) = '# ' then
    begin
      EndPara;
      Result := Result + Copy(Line, 3, MaxInt) + LE;
    end
    else if Copy(Line, 1, 3) = '## ' then
    begin
      EndPara;
      Result := Result + UpperCase(Copy(Line, 4, MaxInt)) + LE;
    end
    else if Copy(Line, 1, 2) = '- ' then
    begin
      EndPara;
      Para := '  ' + #$E2#$80#$A2 + ' ' + Copy(Line, 3, MaxInt);
    end
    else
    begin
      Line := Trim(Line);
      if (Line <> '') and (Line[1] = '*') and (Line[Length(Line)] = '*') then
        Line := Copy(Line, 2, Length(Line) - 2);  // *Effective ...*
      if Para = '' then Para := Line else Para := Para + ' ' + Line;
    end;
  end;
  EndPara;
  // no more than one empty line in a row
  while Pos(LE + LE + LE, Result) > 0 do
    Result := StringReplace(Result, LE + LE + LE, LE + LE, [rfReplaceAll]);
end;

// A window with a long text to read (the license, the privacy policy),
// centred on the main window, with an optional button that opens a web page.
procedure ShowTextWindow(AOwner: TForm;
  const ATitle, AText, ALinkCaption, AURL: String);
var
  F: TForm;
  FormOwner: specialize TOwned<TForm>;
  M: TMemo;
  p: TPanel;
  B: TButton;
begin
  F := FormOwner.Own(TForm.CreateNew(AOwner));
  F.Caption := ATitle;
  F.Position := poOwnerFormCenter;
  F.Width := Min(820, Screen.WorkAreaWidth - 80);
  F.Height := Min(640, Screen.WorkAreaHeight - 80);
  F.BorderIcons := [biSystemMenu, biMaximize];
  p := TPanel.Create(F);
  p.Parent := F;
  p.Align := alBottom;
  p.BevelOuter := bvNone;
  p.AutoSize := True;
  B := TButton.Create(F);
  B.Parent := p;
  B.Caption := 'Close';
  B.Align := alRight;
  B.AutoSize := True;
  B.BorderSpacing.Around := 8;
  B.ModalResult := mrClose;
  B.Cancel := True;
  B.Default := True;
  if AURL <> '' then
  begin
    B := TButton.Create(F);
    B.Parent := p;
    B.Caption := ALinkCaption;
    B.Align := alLeft;
    B.AutoSize := True;
    B.BorderSpacing.Around := 8;
    B.Hint := AURL;
    B.ShowHint := True;
    B.OnClick := @TfrmMain(AOwner).OpenLinkClick;
  end;
  M := TMemo.Create(F);
  M.Parent := F;
  M.Align := alClient;
  M.BorderSpacing.Around := 8;
  M.ReadOnly := True;
  M.WordWrap := True;
  M.ScrollBars := ssAutoVertical;
  if AText = '' then M.Text := 'This text is missing from this copy of manot.'
  else
    M.Text := AText;
  F.ActiveControl := M;
  F.ShowModal;
end;

procedure TfrmMain.mnuLicenseClick(Sender: TObject);
begin
  ShowTextWindow(Self, 'License', BuiltInText('LICENSE'),
    'Full text of the GPL v2 (web)',
    'https://www.gnu.org/licenses/old-licenses/gpl-2.0.html');
end;

procedure TfrmMain.mnuPrivacyClick(Sender: TObject);
begin
  ShowTextWindow(Self, 'Privacy policy',
    MarkdownToText(BuiltInText('PRIVACY')),
    'Open it on the web',
    'https://gist.github.com/MarkAPaley/5bfbc8307ac6a31b5cdcfcb6a167a564');
end;

procedure TfrmMain.SetColumns(AGrid: TDBGrid; const ASpec: array of String);
var
  k, p1, p2, p3: Integer;
  Col: TColumn;
  s: String;
begin
  // Each spec is FIELD:Caption:Width, optionally followed by :Hint (shown
  // when the mouse is over the column, see GridHintMove)
  AGrid.Columns.Clear;
  for k := Low(ASpec) to High(ASpec) do
  begin
    s := ASpec[k];
    p1 := Pos(':', s);
    p2 := Pos(':', s, p1 + 1);
    p3 := Pos(':', s, p2 + 1);
    if p3 = 0 then p3 := Length(s) + 1;
    Col := AGrid.Columns.Add;
    Col.FieldName := Copy(s, 1, p1 - 1);
    // The title is drawn by DrawColumnTitle, wrapped onto as many lines as
    // the column's width needs; the grid itself draws a blank one.
    FColTitles.Values[AGrid.Name + '.' + Copy(s, 1, p1 - 1)] :=
      Copy(s, p1 + 1, p2 - p1 - 1);
    Col.Title.Caption := ' ';
    Col.Width := StrToIntDef(Copy(s, p2 + 1, p3 - p2 - 1), 80);
    FColHints.Values[AGrid.Name + '.' + Col.FieldName] :=
      Copy(s, p3 + 1, MaxInt);
    Col.Title.Alignment := taCenter;
    if Pos(';' + Col.FieldName + ';', CENTRED_FIELDS) > 0 then
      Col.Alignment := taCenter;
    // a drop-down list of the only values the field takes
    if FieldChoices(Col.FieldName) <> '' then
    begin
      Col.PickList.Text :=
        StringReplace(StringReplace(FieldChoices(Col.FieldName),
        ';', LE, [rfReplaceAll]), '=', '  ', [rfReplaceAll]);
      Col.ButtonStyle := cbsPickList;
      AGrid.OnSelectEditor := @GridSelectEditor;
    end;
  end;
  AGrid.OnMouseMove := @GridHintMove;
  WidthsSet(AGrid);  // for the chosen fonts
  // numbers on the right, a zero shown as a centred "-" (DBGridPrepare), and
  // a Yes/No never filled in as an empty box
  for k := 0 to AGrid.Columns.Count - 1 do
    if AGrid.Columns[k].Field is TNumericField then
    begin
      AGrid.Columns[k].Alignment := taRightJustify;
      if not Assigned(AGrid.Columns[k].Field.OnGetText) then
        AGrid.Columns[k].Field.OnGetText := @NumFieldGetText;
    end;
  AGrid.OnPrepareCanvas := @DBGridPrepare;
  AGrid.OnDrawColumnTitle := @DrawColumnTitle;
  TGridAccess(TCustomGrid(AGrid)).OnTopLeftChanged := @GridTopLeft;
  AGrid.OnUserCheckboxState := @GridCheckboxState;
  // the columns then fit the rows on screen, as they scroll and change
  if FFitGrids.IndexOf(AGrid) < 0 then FFitGrids.Add(AGrid);
  AGrid.OnResize := @GridResize;
  if Assigned(AGrid.DataSource) then
    AGrid.DataSource.OnDataChange := @GridDataChange;
  QueueFit;
end;

// The record buttons' hints, naming what they move through: "First
// household", "Next person", ...
procedure NavHints(ANav: TDBNavigator; const AOne: String);
begin
  ANav.Hints.Text :=
    'First ' + AOne + LE + 'Previous ' + AOne + LE + 'Next ' +
    AOne + LE + 'Last ' + AOne + LE + 'New ' + AOne + LE +
    'Delete this ' + AOne + LE + 'Edit this ' + AOne + LE +
    'Save the changes (also saved on moving to another ' + AOne +
    ')' + LE + 'Undo the changes to this ' + AOne + LE +
    'Reload from the data folder';
  ANav.ShowHint := True;
end;

procedure TfrmMain.SetHints;
begin
  NavHints(navHH, 'household');
  NavHints(navPeople, 'person in this household');
  NavHints(navAddr, 'address of this household');
  NavHints(navGroups, 'group');
  NavHints(navPayments, 'payment');
  NavHints(navBaskets, 'basket');
  NavHints(navBom, 'item in this basket');
  // Pop-up hints telling a new volunteer what each part of the Households
  // tab is for (the grid columns get theirs from SetColumns). The record
  // buttons above each grid show the LCL's own hints (First, Prior, ...).
  ShowHint := True;
  lblSynagogue.Hint := 'The synagogue''s name (Settings tab).';
  lblStage.Hint := 'Where the season is, one of ten stages from Set up on. ' +
    'The buttons beside it move to the next stage or back one.';
  btnNextStage.Hint :=
    'Move the season on to the next stage (manot asks first).';
  edtSearch.Hint :=
    'Type any part of a name (English or Hebrew), a street, a phone number, ' +
    'an email, or #12 for household 12.' + LE +
    'Enter goes to the first match; the down arrow goes into the list.';
  sgHits.Hint := 'The households that match. Click one to show it on the right.';
  btnNewHousehold.Hint :=
    'Add a household: type its details on the One household tab, ' +
    'then its people and addresses in the tabs below.';
  gridHH.Hint := '';
  tsHHBrowse.Hint :=
    'Every household, one per row. Double-click a row to see it on the One household tab.';
  tsHHRecord.Hint :=
    'The household picked on the Browse tab, one field per line.';
  sbHHRecord.Hint := tsHHRecord.Hint;
  lblHHRecord.Hint := tsHHRecord.Hint;
  memoHHOrders.Hint :=
    'This season''s gifts sent and received by the household picked above.';
end;

end.
