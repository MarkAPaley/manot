{ manot - uData.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

{ ==============================================================================
   uData

   TManotData: the one place that opens, creates, migrates and writes the
   tables (the "data-access unit" of the design). The rest of the program
   asks it for a table or a data source, a setting, the next ID, or the
   engine's input, and never builds a TDbf itself.

   What it takes care of:
   * Creating any missing table, and migrating one written by an older
     manot (its header no longer matches the spec): the old files are moved
     into the data folder's "backup" folder, a fresh table is created, and
     every field that still exists is copied across.
   * Every string field gets an OnSetText handler that cuts text to the
     field's BYTE width on a character boundary, so a long Hebrew name typed
     into a grid can never be stored as half a character.
   * IDs: a new row whose ID is still 0 gets max(ID)+1 just before it is
     posted. The scan uses a separate read-only TDbf, so the row being
     inserted is not disturbed (TDbf's unique indexes do not reject
     duplicates, so this is the safeguard).
   * The change log: when a record enters Edit/Insert its values are
     remembered (TDbf has no OldValue), and before it is posted the changed
     fields are written to CHANGELOG with the volunteer's name.
   * Search keys (NAMEKEYS) are rebuilt for a household whenever it, its
     people or its addresses are saved.
   * Settings: per-year key/value rows, with defaults (SETTING_DEFS).
   * The bridge to uEngine: BuildEngineInput reads one year's explicit
     orders; SaveComputed replaces that year's computed orders. Explicit
     orders are never touched by Compute, so a crash part-way through can
     simply be fixed by computing again.

   Nothing here touches the LCL.
============================================================================== }

unit uData;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, db, Dbf, uDBF, uEngine, uMUtils;

type
  TStage = (stSetup, stOrdersOpen, stOrdersClosed, stComputed, stBilled,
    stPrinted, stPacked, stDelivered, stReconciled, stArchived);

  TCurrencyArray = array of Currency;

  TAddrRec = record
    ID, HHID: Integer;
    AddrType: String;
    Zip, City, State, FromMMDD, ToMMDD: String;
  end;
  TAddrArray = array of TAddrRec;

  TSettingDef = record
    Key: String;
    Default: String;
    Caption: String;
    PerYear: Boolean;
  end;

  { TManotData }

  TManotData = class
  private
    FDir: String;
    FIDCache: array[TTable] of Integer;
    FKeySlotPos: Integer;
    FKeySlots: TIntArray;
    FOnChanged: TNotifyEvent;
    FSnapshot: array[TTable] of TStringList;
    FSources: array[TTable] of TDataSource;
    FSuspendLog: Integer;
    FTables: array[TTable] of TAccessDbf;
    FUser: String;
    FYear: Integer;
    procedure BlankUnusedKeySlots;
    // Households in mourning (STATUS L) whose MOURNTO date has passed go
    // back to Active, through the change log. A blank date never ends.
    procedure ConvertDietCodes;
    procedure DoAfterEditOrInsert(DataSet: TDataSet);
    procedure DoAfterPost(DataSet: TDataSet);
    procedure DoBeforeDelete(DataSet: TDataSet);
    procedure DoBeforePost(DataSet: TDataSet);
    procedure DoStringSetText(Sender: TField; const AText: String);
    procedure EndMourning;
    procedure EnsureIndexes(ATable: TTable);
    function GetStage: TStage;
    procedure HookFields(ATable: TTable);
    procedure MigrateTable(ATable: TTable; const AFileName: String);
    procedure OpenTable(ATable: TTable);
    procedure PutKey(AHHID: Integer; const AType, AKey: String; Seen: TStringList);
    procedure SeedNewData;
    procedure SetIDCounter(ATable: TTable; ANext: Integer);
    procedure SetStage(AValue: TStage);
    function TableOf(DataSet: TDataSet): TTable;

  public
    constructor Create;
    function AddHousehold(const ALegalName, ADonatedBy, AEmail: String;
      AMemberType: Char = 'M'): Integer;
    // Orders / engine
    function AddOrder(ASender, ASendGroup, ARcptHH, ARcptGroup: Integer;
      APrice: Currency; const ASubmitID: String; ALate: Boolean;
      const AEntered: TDateTime): Integer;
    function AddPayment(AHHID: Integer; AAmount: Currency; const AMethod,
      ARef: String; const ADate: TDateTime): Integer;
    // A new record's ID: one more than any the table has ever handed out,
    // even if that record has since been deleted (IDCounter), so an ID is
    // never given to a second household, order or payment. During
    // BeginBulk/EndBulk the table is scanned only once.
    function AllocID(ATable: TTable): Integer;
    procedure BeginBulk;   // no change log / key rebuilds per row
    function BuildEngineInput: TEngineInput;
    // Index = household ID; the name for cards (DONATEDBY, or the legal
    // name when DONATEDBY is blank).
    function CardNames: TStringArray;
    // Empties every household's "In memory of" card line, through the change
    // log, and returns the households it was cleared for. The line is a
    // dedication for one season's cards, not a record: manot keeps no
    // memorial or yahrzeit list.
    function ClearInMemoryLines: TStringArray;
    procedure Close;
    // This data folder's congregation code: six letters and digits made at
    // random when the folder is first opened, and never changed. Exported
    // contacts carry it, so a household's ID is only trusted on a card
    // from this congregation (uVCard).
    function CongregationCode: String;
    function CurrencySymbol: String;
    // Address in effect on ADate: its ID, or 0 for none.
    function EffectiveAddressID(AHHID: Integer; const ADate: TDateTime;
      out AZip, ADescr: String): Integer;
    procedure EndBulk;
    procedure ExportAllCSV(const ADir: String);
    // Archive helpers
    procedure ExportTableCSV(ATable: TTable; const AFileName: String);
    function GetBool(const AKey: String): Boolean;
    function GetMoney(const AKey: String): Currency;
    // Settings. AYear 0 = global; -1 (default) = the working year.
    function GetSetting(const AKey: String; AYear: Integer = -1): String;
    function GroupName(AID: Integer): String;
    function HouseholdDonatedBy(AID: Integer): String;
    function HouseholdName(AID: Integer): String;
    // Index = household ID; '' where no household has that ID.
    function HouseholdNames: TStringArray;
    // The lowest ID AllocID may hand out for ATable (0: none on record).
    function IDCounter(ATable: TTable): Integer;
    // How many households have an "In memory of" card line.
    function InMemoryCount: Integer;
    function IsLocalZip(const AZip: String): Boolean;
    function IsOpen: Boolean;
    function LoadAddresses: TAddrArray;
    // Households
    function LocateID(ATable: TTable; AID: Integer): Boolean;
    procedure LogChange(ATable: TTable; ARecID: Integer; const AChange: String);
    function LookupField(ATable: TTable; const AKeyField: String; AKey: Integer;
      const AResultField: String): String;
    function MaxID(ATable: TTable; const AField: String = 'ID'): Integer;
    function NextID(ATable: TTable): Integer;   // = AllocID
    procedure Open(const ADir: String);
    // A private, read-only cursor on a table (caller frees). The program's
    // own scans use these, so a grid's filter or position never affects a
    // result and a scan never moves a grid.
    function OpenReader(ATable: TTable): TDbf;
    function OrderDeadline: TDateTime;
    procedure PackAll;
    function PaidBy(AHHID: Integer): Currency;
    // Index = household ID; amount paid this year.
    function PaymentsByHousehold: TCurrencyArray;
    function PurimDay: TDateTime;
    procedure RebuildAllNameKeys;
    procedure RebuildNameKeys(AHHID: Integer; AKeepOld: Boolean = False);
    procedure SaveComputed(const R: TEngineResult);
    procedure SetSetting(const AKey, AValue: String; AYear: Integer = -1);
    // Safe string assignment: cuts to the field's byte width.
    procedure SetStr(AField: TField; const AValue: String);
    function SettingDef(const AKey: String): TSettingDef;
    procedure SetYear(AYear: Integer);
    function Source(ATable: TTable): TDataSource;
    function Table(ATable: TTable): TAccessDbf;
    procedure WriteNameKeys(AHHID: Integer; const AText: String);
    destructor Destroy; override;
    property Dir: String read FDir;
    property OnChanged: TNotifyEvent read FOnChanged write FOnChanged;
    property Stage: TStage read GetStage write SetStage;
    property User: String read FUser write FUser;
    property Year: Integer read FYear;
  end;

const
  STAGE_CAPTIONS: array[TStage] of String = ('Set up', 'Orders open',
    'Orders closed', 'Computed', 'Billed', 'Printed', 'Packed', 'Delivered',
    'Reconciled', 'Archived');

  SETTING_DEFS: array[0..25] of TSettingDef = (
    (Key: 'SYNAGOGUE'; Default: 'Our Synagogue'; Caption: 'Synagogue name'; PerYear: False),
    (Key: 'CURRENCY'; Default: '$'; Caption: 'Currency symbol'; PerYear: False),
    (Key: 'DELIVZIPS'; Default: ''; Caption: 'Delivery-area ZIP codes or prefixes (comma-separated; blank means everywhere is local)'; PerYear: False),
    (Key: 'STAGE'; Default: '0'; Caption: 'Season stage (0-9)'; PerYear: True),
    (Key: 'PRICEEACH'; Default: '5.00'; Caption: 'Price per individual gift'; PerYear: True),
    (Key: 'RECIPPRICE'; Default: '5.00'; Caption: 'Price per reciprocal gift'; PerYear: True),
    (Key: 'BASKETCOST'; Default: '12.00'; Caption: 'Cost to make one basket'; PerYear: True),
    (Key: 'SHIPFEE'; Default: '36.00'; Caption: 'Shipping fee per basket (members away at Purim)'; PerYear: True),
    (Key: 'GRPTRIGREC'; Default: 'Y'; Caption: 'Group and "everyone" orders trigger reciprocity (Y/N)'; PerYear: True),
    (Key: 'CAPPOLICY'; Default: 'C'; Caption: 'Over a reciprocity cap: C to contact the member, D to drop first-come'; PerYear: True),
    (Key: 'UNPAIDCARD'; Default: 'Y'; Caption: 'Unpaid senders still appear on cards (Y/N)'; PerYear: True),
    (Key: 'AWAYDEF'; Default: 'C'; Caption: 'Members away at Purim, default: C card only, S ship, D donate, H hold'; PerYear: True),
    (Key: 'DEADLINE'; Default: ''; Caption: 'Order deadline (YYYY-MM-DD; blank means 3 weeks before Purim)'; PerYear: True),
    (Key: 'PURIMDATE'; Default: ''; Caption: 'Purim date override (YYYY-MM-DD; blank means calculated)'; PerYear: True),
    (Key: 'ROUNDCHAI'; Default: 'Y'; Caption: 'Offer to round totals up to a multiple of 18 (Y/N)'; PerYear: True),
    (Key: 'SPAREPCT'; Default: '5'; Caption: 'Spare baskets to make (percent)'; PerYear: True),
    (Key: 'IMPORTMAP'; Default: ''; Caption: 'Remembered Tally column mapping (set by the import screen)'; PerYear: False),
    (Key: 'CARDDESIGN'; Default: 'Classic'; Caption: 'Card design for this season (Cards tab)'; PerYear: True),
    (Key: 'DIETNOTE'; Default: 'We have done our best to make this basket {DIET}, but we are volunteers and ' +
      'cannot control what manufacturers put in their packages, so we cannot guarantee it. ' +
      'Please check the labels.';
      Caption: 'Diet note on the card that goes with a basket for a household with a diet code ' +
      '({DIET} becomes its diets, for example "gluten-free and nut-free"; blank: no note)'; PerYear: False),
    (Key: 'BROWSER'; Default: ''; Caption: 'Browser used for printing (blank means find Edge, Chrome or Chromium)'; PerYear: False),
    (Key: 'PRINTER'; Default: 'Office printer'; Caption: 'Printer the calibration offsets are for'; PerYear: False),
    (Key: 'PRINTERS'; Default: ''; Caption: 'Printer offsets in mm: name|across|down; ... (set by calibration)'; PerYear: False),
    (Key: 'LABELTYPE'; Default: '5160'; Caption: 'Label sheet: 5160, 5163, 5164 or L7160'; PerYear: False),
    (Key: 'ROUTESIZE'; Default: '15'; Caption: 'Stops per delivery route when numbering routes'; PerYear: False),
    (Key: 'DEPOTADDR'; Default: ''; Caption: 'Where drivers start (the synagogue''s street address, one line)'; PerYear: False),
    (Key: 'MILES'; Default: 'Y'; Caption: 'Show distances in miles (Y) or kilometres (N)'; PerYear: False)
  );

  DELIV_CAPTIONS = 'D=Deliver, P=Pick up, H=Homebound, S=Ship';
  // A blanked ORDERS row kept for reuse by the next Compute (see SaveComputed).
  SRC_VOID = 'V';
  STATUS_CAPTIONS = 'A=Active, D=Deceased, M=Moved away, L=In mourning';
  // (L ends by itself on the household's "Mourning until" date, if it has one)

function DefaultSeasonYear(const AToday: TDateTime): Integer;
// A short fingerprint of an address as typed (case and spacing ignored);
// stored in ADDRESSES.GEOKEY when the address is located on the map.
function AddressGeoKey(const AAddr1, AAddr2, ACity, AState, AZip, ACountry: String): String;
// The address in effect on ADate among AAddrs for household AHHID: a
// seasonal address whose MMDD range contains the date wins, then the home
// address, then any other undated one. 0 if none.
function PickEffectiveAddress(const AAddrs: TAddrArray; AHHID: Integer;
  const ADate: TDateTime; out AZip, ADescr: String): Integer;

implementation

uses
  Variants, DateUtils, LazFileUtils, LazUTF8, uHebCal, uNames, uCrypt, uDiet;

function AddressGeoKey(const AAddr1, AAddr2, ACity, AState, AZip, ACountry: String): String;
var
  s: String;
begin
  s := UTF8UpperCase(Trim(AAddr1) + '|' + Trim(AAddr2) + '|' + Trim(ACity) + '|' +
    Trim(AState) + '|' + Trim(AZip) + '|' + Trim(ACountry));
  while Pos('  ', s) > 0 do s := StringReplace(s, '  ', ' ', [rfReplaceAll]);
  Result := Copy(SHA256Hex(SHA256String(s)), 1, 12);
end;

function DefaultSeasonYear(const AToday: TDateTime): Integer;
var
  y: Integer;
begin
  y := YearOf(AToday);
  if Trunc(AToday) > PurimDate(y) + 30 then Result := y + 1 else Result := y;
end;

{ TManotData }

// The settings key of ATable's ID counter: NEXTID.HOUSEHLD and so on.
function IDCounterKey(ATable: TTable): String;
begin
  Result := 'NEXTID.' + ChangeFileExt(TableSpec(ATable).FileName, '');
end;

// Six characters from letters and digits that cannot be mistaken for one
// another (no 0/O, 1/I/L), from a GUID's random bits.
function NewCongregationCode: String;
const
  ALPHABET = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
var
  G: TGUID;
  B: array[0..15] of Byte absolute G;
  k: Integer;
begin
  CreateGUID(G);
  Result := '';
  for k := 0 to 5 do
    Result := Result + ALPHABET[1 + (B[k] + 256 * B[k + 6]) mod Length(ALPHABET)];
end;

constructor TManotData.Create;
var
  t: TTable;
begin
  inherited Create;
  FUser := GetEnvironmentVariable('USERNAME');
  if FUser = '' then FUser := GetEnvironmentVariable('USER');
  if FUser = '' then FUser := 'volunteer';
  for t := Low(TTable) to High(TTable) do
    FSnapshot[t] := TStringList.Create;
end;

function TManotData.AddHousehold(const ALegalName, ADonatedBy, AEmail: String;
  AMemberType: Char): Integer;
var
  H: TAccessDbf;
begin
  H := FTables[tbHousehold];
  H.Append;
  Result := AllocID(tbHousehold);
  H.FieldByName('ID').AsInteger := Result;
  H.FieldByName('MEMBERTYPE').AsString := AMemberType;
  SetStr(H.FieldByName('LEGALNAME'), ALegalName);
  SetStr(H.FieldByName('DONATEDBY'), ADonatedBy);
  SetStr(H.FieldByName('EMAIL'), AEmail);
  H.FieldByName('STATUS').AsString := 'A';
  H.FieldByName('DELIVMODE').AsString := 'D';
  H.Post;
end;

{ ---- orders and the engine ---- }

function TManotData.AddOrder(ASender, ASendGroup, ARcptHH, ARcptGroup: Integer;
  APrice: Currency; const ASubmitID: String; ALate: Boolean;
  const AEntered: TDateTime): Integer;
var
  O: TAccessDbf;
begin
  O := FTables[tbOrders];
  O.Append;
  Result := AllocID(tbOrders);
  O.FieldByName('ID').AsInteger := Result;
  O.FieldByName('YEAR').AsInteger := FYear;
  O.FieldByName('SENDERID').AsInteger := ASender;
  O.FieldByName('SENDGRPID').AsInteger := ASendGroup;
  O.FieldByName('RCPTHHID').AsInteger := ARcptHH;
  O.FieldByName('RCPTGRPID').AsInteger := ARcptGroup;
  O.FieldByName('SOURCE').AsString := SRC_EXPLICIT;
  O.FieldByName('STATUS').AsString := ST_OK;
  O.FieldByName('PRICE').AsFloat := APrice;
  O.FieldByName('SHIPFEE').AsFloat := 0;
  if AEntered = 0 then
    O.FieldByName('ENTERED').AsDateTime := Now
  else
    O.FieldByName('ENTERED').AsDateTime := AEntered;
  SetStr(O.FieldByName('ENTEREDBY'), FUser);
  SetStr(O.FieldByName('SUBMITID'), ASubmitID);
  O.FieldByName('LATE').AsBoolean := ALate;
  O.Post;
end;

function TManotData.AddPayment(AHHID: Integer; AAmount: Currency; const AMethod,
  ARef: String; const ADate: TDateTime): Integer;
var
  P: TAccessDbf;
begin
  P := FTables[tbPayments];
  P.Append;
  Result := AllocID(tbPayments);
  P.FieldByName('ID').AsInteger := Result;
  P.FieldByName('YEAR').AsInteger := FYear;
  P.FieldByName('HHID').AsInteger := AHHID;
  P.FieldByName('AMOUNT').AsFloat := AAmount;
  SetStr(P.FieldByName('METHOD'), AMethod);
  SetStr(P.FieldByName('REF'), ARef);
  P.FieldByName('PAIDDATE').AsDateTime := ADate;
  P.Post;
end;

function TManotData.AllocID(ATable: TTable): Integer;
var
  Floor: Integer;
begin
  if (FSuspendLog > 0) and (FIDCache[ATable] > 0) then
    Result := FIDCache[ATable] + 1
  else
  begin
    Result := MaxID(ATable) + 1;
    Floor := IDCounter(ATable);
    if Floor > Result then Result := Floor;
  end;
  if FSuspendLog > 0 then
    FIDCache[ATable] := Result   // written by EndBulk
  else
    SetIDCounter(ATable, Result + 1);
end;

procedure TManotData.BeginBulk;
begin
  Inc(FSuspendLog);
end;

procedure TManotData.BlankUnusedKeySlots;
var
  K: TAccessDbf;
begin
  K := FTables[tbNameKeys];
  while FKeySlotPos <= High(FKeySlots) do
  begin
    K.PhysicalRecNo := FKeySlots[FKeySlotPos];
    Inc(FKeySlotPos);
    if K.FieldByName('HHID').AsInteger <> 0 then
    begin
      K.Edit;
      K.FieldByName('HHID').AsInteger := 0;
      K.FieldByName('KEYTYPE').AsString := '';
      K.FieldByName('NAMEKEY').AsString := '';
      K.Post;
    end;
  end;
  FKeySlots := nil;
  FKeySlotPos := 0;
end;

function TManotData.BuildEngineInput: TEngineInput;
var
  H, G, M, O: TDbf;
  k, gi: Integer;
  Zip, Descr, Away: String;
  Purim: TDateTime;
  Policy: String;
  Addrs: TAddrArray;
begin
  Result := Default(TEngineInput);
  Result.Settings.ReciprocalPrice := GetMoney('RECIPPRICE');
  Result.Settings.BasketCost := GetMoney('BASKETCOST');
  Result.Settings.ShipFee := GetMoney('SHIPFEE');
  Result.Settings.GroupTriggersReciprocity := GetBool('GRPTRIGREC');
  Policy := UpperCase(GetSetting('CAPPOLICY'));
  if (Policy <> '') and (Policy[1] = 'D') then
    Result.Settings.CapPolicy := 'D'
  else
    Result.Settings.CapPolicy := 'C';
  Away := UpperCase(GetSetting('AWAYDEF'));
  if Away = '' then Away := AWAY_CARDONLY;
  Purim := PurimDay;
  Addrs := LoadAddresses;

  // Private readers: the grids keep their position and do not redraw.
  H := OpenReader(tbHousehold);
  try
    while not H.EOF do
    begin
      k := Length(Result.Households);
      SetLength(Result.Households, k + 1);
      with Result.Households[k] do
      begin
        ID := H.FieldByName('ID').AsInteger;
        Name := H.FieldByName('LEGALNAME').AsString;
        MemberType := (H.FieldByName('MEMBERTYPE').AsString + 'M')[1];
        Status := (H.FieldByName('STATUS').AsString + 'A')[1];
        // mourning that ends before Purim does not need a review
        if (Status = 'L') and not H.FieldByName('MOURNTO').IsNull and
          (H.FieldByName('MOURNTO').AsDateTime < Purim) then
          Status := 'A';
        Reciproc := H.FieldByName('RECIPROC').AsBoolean;
        RecipCap := RoundCents(H.FieldByName('RECIPCAP').AsFloat);
        AwayAction := AWAY_LOCAL;
        if (PickEffectiveAddress(Addrs, ID, Purim, Zip, Descr) <> 0) and not IsLocalZip(Zip) then
        begin
          if H.FieldByName('AWAYPOLICY').AsString <> '' then
            AwayAction := H.FieldByName('AWAYPOLICY').AsString[1]
          else
            AwayAction := Away[1];
        end;
      end;
      H.Next;
    end;
  finally
    H.Free;
  end;

  G := OpenReader(tbGroups);
  M := OpenReader(tbGrpMemb);
  try
    while not G.EOF do
    begin
      k := Length(Result.Groups);
      SetLength(Result.Groups, k + 1);
      with Result.Groups[k] do
      begin
        ID := G.FieldByName('ID').AsInteger;
        Name := G.FieldByName('NAME').AsString;
        Kind := (G.FieldByName('KIND').AsString + GROUP_LIST)[1];
        Price := RoundCents(G.FieldByName('PRICE').AsFloat);
        OneBasket := G.FieldByName('ONEBASKET').AsBoolean;
        Members := nil;
      end;
      G.Next;
    end;
    while not M.EOF do
    begin
      for gi := 0 to High(Result.Groups) do
        if Result.Groups[gi].ID = M.FieldByName('GROUPID').AsInteger then
          IntArrayAdd(Result.Groups[gi].Members, M.FieldByName('HHID').AsInteger);
      M.Next;
    end;
  finally
    G.Free;
    M.Free;
  end;

  O := OpenReader(tbOrders);
  try
    while not O.EOF do
    begin
      if (O.FieldByName('YEAR').AsInteger = FYear) and
        ((O.FieldByName('SOURCE').AsString = SRC_EXPLICIT) or
        (O.FieldByName('SOURCE').AsString = '')) then
      begin
        k := Length(Result.Orders);
        SetLength(Result.Orders, k + 1);
        with Result.Orders[k] do
        begin
          ID := O.FieldByName('ID').AsInteger;
          SenderID := O.FieldByName('SENDERID').AsInteger;
          SendGroupID := O.FieldByName('SENDGRPID').AsInteger;
          RcptHHID := O.FieldByName('RCPTHHID').AsInteger;
          RcptGroupID := O.FieldByName('RCPTGRPID').AsInteger;
          Source := SRC_EXPLICIT;
          Status := (O.FieldByName('STATUS').AsString + ST_OK)[1];
          Price := RoundCents(O.FieldByName('PRICE').AsFloat);
          ShipFee := RoundCents(O.FieldByName('SHIPFEE').AsFloat);
          Entered := O.FieldByName('ENTERED').AsDateTime;
        end;
      end;
      O.Next;
    end;
  finally
    O.Free;
  end;
end;

function TManotData.CardNames: TStringArray;
var
  D: TDbf;
  id: Integer;
begin
  Result := nil;
  D := OpenReader(tbHousehold);
  try
    SetLength(Result, MaxID(tbHousehold) + 1);
    while not D.EOF do
    begin
      id := D.FieldByName('ID').AsInteger;
      if (id >= 0) and (id <= High(Result)) then
      begin
        Result[id] := Trim(D.FieldByName('DONATEDBY').AsString);
        if Result[id] = '' then Result[id] := D.FieldByName('LEGALNAME').AsString;
      end;
      D.Next;
    end;
  finally
    D.Free;
  end;
end;

function TManotData.ClearInMemoryLines: TStringArray;
var
  H: TAccessDbf;
  n: Integer;
begin
  Result := nil;
  H := FTables[tbHousehold];
  if not Assigned(H) or not Assigned(H.FindField('INMEMORY')) then Exit;
  if H.State in dsEditModes then H.Post;
  n := 0;
  H.DisableControls;
  try
    H.First;
    while not H.EOF do
    begin
      if Trim(H.FieldByName('INMEMORY').AsString) <> '' then
      begin
        H.Edit;
        H.FieldByName('INMEMORY').AsString := '';
        H.Post;
        SetLength(Result, n + 1);
        Result[n] := H.FieldByName('LEGALNAME').AsString;
        Inc(n);
      end;
      H.Next;
    end;
    H.First;
  finally
    H.EnableControls;
  end;
end;

procedure TManotData.Close;
var
  t: TTable;
begin
  for t := High(TTable) downto Low(TTable) do
  begin
    if Assigned(FTables[t]) then
    begin
      try
        if FTables[t].State in dsEditModes then FTables[t].Cancel;
        FTables[t].Close;
      except
        on E: Exception do LogError('Closing ' + TableSpec(t).FileName, E);
      end;
      FreeAndNil(FSources[t]);
      FreeAndNil(FTables[t]);
    end;
  end;
end;

function TManotData.CongregationCode: String;
begin
  Result := Trim(GetSetting('CONGCODE', 0));
end;

// Diet as codes (uDiet), from the letters and notes of before 1.0.10: on
// every opening, since an older manot sharing the folder may write the old
// kind again. What has no code (V for vegan, a note) goes to Notes, so
// nothing is lost; the change log records each change.
procedure TManotData.ConvertDietCodes;
var
  H: TAccessDbf;
  Old, Codes, Note: String;
  n: Integer;
begin
  H := FTables[tbHousehold];
  if not Assigned(H) or H.PhysicalReadOnly or not Assigned(H.FindField('DIETFLAGS')) then Exit;
  n := 0;
  H.DisableControls;
  try
    H.First;
    while not H.EOF do
    begin
      Old := H.FieldByName('DIETFLAGS').AsString;
      Note := H.FieldByName('NOTES').AsString;
      // codes already (perhaps to be put in order), or letters from before
      if not ParseDiet(Old, Codes) and ConvertOldDiet(Old, Codes) then
      begin
        if Trim(Note) <> '' then Note := Trim(Note) + '; ';
        Note := Note + 'Diet before manot 1.0.10: ' + Trim(Old);
      end;
      if Codes <> Trim(Old) then
      begin
        H.Edit;
        SetStr(H.FieldByName('DIETFLAGS'), Codes);
        SetStr(H.FieldByName('NOTES'), Note);
        H.Post;
        Inc(n);
      end;
      H.Next;
    end;
    H.First;
  finally
    H.EnableControls;
  end;
  if n > 0 then
    LogInfo(Format('Diet changed to codes (GF, LF, DF, NF) for %d household(s).', [n]));
end;

function TManotData.CurrencySymbol: String;
begin
  Result := GetSetting('CURRENCY');
  if Result = '' then Result := '$';
end;

procedure TManotData.DoAfterEditOrInsert(DataSet: TDataSet);
var
  t: TTable;
  k: Integer;
begin
  t := TableOf(DataSet);
  FSnapshot[t].Clear;
  for k := 0 to DataSet.FieldCount - 1 do
    if DataSet.State = dsInsert then
      FSnapshot[t].Add('')
    else
      FSnapshot[t].Add(DataSet.Fields[k].AsString);
end;

procedure TManotData.DoAfterPost(DataSet: TDataSet);
var
  t: TTable;
begin
  t := TableOf(DataSet);
  if FSuspendLog > 0 then Exit;
  case t of
    tbHousehold: RebuildNameKeys(DataSet.FieldByName('ID').AsInteger);
    tbPeople, tbAddresses: RebuildNameKeys(DataSet.FieldByName('HHID').AsInteger);
  end;
  if Assigned(FOnChanged) then FOnChanged(DataSet);
end;

procedure TManotData.DoBeforeDelete(DataSet: TDataSet);
var
  t: TTable;
  IDField: TField;
  RecID: Integer;
begin
  t := TableOf(DataSet);
  if (FSuspendLog > 0) or (t in [tbChangeLog, tbNameKeys, tbSettings, tbImports, tbCardLog]) then
    Exit;
  IDField := DataSet.FindField('ID');
  if Assigned(IDField) then RecID := IDField.AsInteger else RecID := 0;
  LogChange(t, RecID, 'deleted');
end;

procedure TManotData.DoBeforePost(DataSet: TDataSet);
var
  t: TTable;
  k, RecID: Integer;
  Change, Old, New: String;
  IDField: TField;
begin
  t := TableOf(DataSet);
  IDField := DataSet.FindField('ID');
  if Assigned(IDField) and (IDField.AsInteger = 0) then
    IDField.AsInteger := AllocID(t);
  if (t = tbOrders) and DataSet.FieldByName('ENTERED').IsNull then
  begin
    DataSet.FieldByName('ENTERED').AsDateTime := Now;
    SetStr(DataSet.FieldByName('ENTEREDBY'), FUser);
  end;
  if (t = tbOrders) or (t = tbPayments) then
    if DataSet.FieldByName('YEAR').AsInteger = 0 then
      DataSet.FieldByName('YEAR').AsInteger := FYear;
  if t = tbHousehold then
  begin
    if DataSet.FieldByName('STATUS').AsString = '' then
      DataSet.FieldByName('STATUS').AsString := 'A';
    if DataSet.FieldByName('MEMBERTYPE').AsString = '' then
      DataSet.FieldByName('MEMBERTYPE').AsString := 'M';
    if DataSet.FieldByName('DELIVMODE').AsString = '' then
      DataSet.FieldByName('DELIVMODE').AsString := 'D';
    if DataSet.FieldByName('SORTKEY').AsString = '' then
      SetStr(DataSet.FieldByName('SORTKEY'),
        UTF8UpperCase(DataSet.FieldByName('LEGALNAME').AsString));
  end;

  // A location typed into the Addresses grid by hand counts as located,
  // for this address as it now reads.
  if (t = tbAddresses) and (FSuspendLog = 0) and (FSnapshot[t].Count = DataSet.FieldCount) then
    if ((DataSet.FieldByName('LAT').AsString <> FSnapshot[t][DataSet.FieldByName('LAT').Index]) or
      (DataSet.FieldByName('LON').AsString <> FSnapshot[t][DataSet.FieldByName('LON').Index])) and
      (DataSet.FieldByName('GEOSTAT').AsString = FSnapshot[t][DataSet.FieldByName('GEOSTAT').Index]) then
    begin
      DataSet.FieldByName('GEOSTAT').AsString := 'H';
      DataSet.FieldByName('GEOKEY').AsString := AddressGeoKey(DataSet.FieldByName('ADDR1').AsString,
        DataSet.FieldByName('ADDR2').AsString, DataSet.FieldByName('CITY').AsString,
        DataSet.FieldByName('STATE').AsString, DataSet.FieldByName('ZIP').AsString,
        DataSet.FieldByName('COUNTRY').AsString);
    end;

  if (FSuspendLog > 0) or (t in [tbChangeLog, tbNameKeys, tbSettings, tbImports, tbCardLog]) then
    Exit;
  Change := '';
  for k := 0 to DataSet.FieldCount - 1 do
  begin
    New := DataSet.Fields[k].AsString;
    if k < FSnapshot[t].Count then Old := FSnapshot[t][k] else Old := '';
    if Old <> New then
    begin
      if Change <> '' then sb(Change, '; ');
      if DataSet.State = dsInsert then
        sb(Change, [DataSet.Fields[k].FieldName, '=', New])
      else
        sb(Change, [DataSet.Fields[k].FieldName, ': ', Old, ' -> ', New]);
    end;
  end;
  if Change = '' then Exit;
  if Assigned(IDField) then RecID := IDField.AsInteger else RecID := 0;
  if DataSet.State = dsInsert then Change := 'added: ' + Change;
  LogChange(t, RecID, Change);
end;

procedure TManotData.DoStringSetText(Sender: TField; const AText: String);
begin
  Sender.AsString := TruncateUTF8Bytes(AText, Sender.Size);
end;

function TManotData.EffectiveAddressID(AHHID: Integer; const ADate: TDateTime;
  out AZip, ADescr: String): Integer;
begin
  Result := PickEffectiveAddress(LoadAddresses, AHHID, ADate, AZip, ADescr);
end;

procedure TManotData.EndBulk;
var
  t: TTable;
begin
  if FSuspendLog > 0 then Dec(FSuspendLog);
  if FSuspendLog = 0 then
    for t := Low(TTable) to High(TTable) do
    begin
      if FIDCache[t] > 0 then SetIDCounter(t, FIDCache[t] + 1);
      FIDCache[t] := 0;
    end;
end;

procedure TManotData.EndMourning;
var
  H: TAccessDbf;
  Ended: String;
begin
  H := FTables[tbHousehold];
  if not Assigned(H) or not Assigned(H.FindField('MOURNTO')) then Exit;
  Ended := '';
  H.DisableControls;
  try
    H.First;
    while not H.EOF do
    begin
      if (H.FieldByName('STATUS').AsString = 'L') and not H.FieldByName('MOURNTO').IsNull and
        (H.FieldByName('MOURNTO').AsDateTime < Date) then
      begin
        H.Edit;
        H.FieldByName('STATUS').AsString := 'A';
        H.FieldByName('MOURNTO').Clear;
        H.Post;
        if Ended <> '' then Ended := Ended + ', ';
        Ended := Ended + H.FieldByName('LEGALNAME').AsString;
      end;
      H.Next;
    end;
    H.First;
  finally
    H.EnableControls;
  end;
  if Ended <> '' then
    LogInfo('Mourning dates passed; back to Active: ' + Ended);
end;

procedure TManotData.EnsureIndexes(ATable: TTable);
var
  Spec: TTableSpec;
  k, n: Integer;
  Found: Boolean;
  D: TAccessDbf;
begin
  Spec := TableSpec(ATable);
  D := FTables[ATable];
  D.IndexDefs.Update;
  // Drop indexes the spec no longer has (see the note in uDBF).
  for n := D.IndexDefs.Count - 1 downto 0 do
  begin
    Found := False;
    for k := 0 to High(Spec.Indexes) do
      if SameText(D.IndexDefs[n].Name, Spec.Indexes[k].Name) then Found := True;
    if not Found then
      try
        D.DeleteIndex(D.IndexDefs[n].Name);
      except
        on E: Exception do LogError('Removing index ' + D.IndexDefs[n].Name, E);
      end;
  end;
  D.IndexDefs.Update;
  for k := 0 to High(Spec.Indexes) do
  begin
    Found := False;
    for n := 0 to D.IndexDefs.Count - 1 do
      if SameText(D.IndexDefs[n].Name, Spec.Indexes[k].Name) then Found := True;
    if not Found then
      try
        D.AddIndex(Spec.Indexes[k].Name, Spec.Indexes[k].Expr, []);
      except
        on E: Exception do LogError('Adding index ' + Spec.Indexes[k].Name, E);
      end;
  end;
end;

procedure TManotData.ExportAllCSV(const ADir: String);
var
  t: TTable;
begin
  ForceDirectories(ADir);
  for t := Low(TTable) to High(TTable) do
    ExportTableCSV(t, CombinePath(ADir, ChangeFileExt(TableSpec(t).FileName, '.csv')));
end;

function TManotData.GetBool(const AKey: String): Boolean;
var
  s: String;
begin
  s := UpperCase(Trim(GetSetting(AKey)));
  Result := (s <> '') and (s[1] in ['Y', 'T', '1']);
end;

function TManotData.GetMoney(const AKey: String): Currency;
begin
  Result := ParseMoney(GetSetting(AKey), ParseMoney(SettingDef(AKey).Default));
end;

function TManotData.GetSetting(const AKey: String; AYear: Integer): String;
var
  S: TAccessDbf;
  Def: TSettingDef;
  Bm: TBookmark;
  Want: Integer;
begin
  Def := SettingDef(AKey);
  Result := Def.Default;
  if AYear = -1 then
  begin
    if Def.PerYear then Want := FYear else Want := 0;
  end
  else
    Want := AYear;
  S := FTables[tbSettings];
  if not Assigned(S) then Exit;
  Bm := S.GetBookmark;
  S.DisableControls;
  try
    S.First;
    while not S.EOF do
    begin
      if (S.FieldByName('YEAR').AsInteger = Want) and
        SameText(S.FieldByName('SKEY').AsString, AKey) then
      begin
        Result := S.FieldByName('SVALUE').AsString;
        Break;
      end;
      S.Next;
    end;
  finally
    if S.BookmarkValid(Bm) then S.GotoBookmark(Bm);
    S.FreeBookmark(Bm);
    S.EnableControls;
  end;
end;

function TManotData.GetStage: TStage;
var
  n: Integer;
begin
  n := StrToIntDef(GetSetting('STAGE'), 0);
  if (n < Ord(Low(TStage))) or (n > Ord(High(TStage))) then n := 0;
  Result := TStage(n);
end;

function TManotData.GroupName(AID: Integer): String;
begin
  if AID = 0 then Exit('');
  Result := LookupField(tbGroups, 'ID', AID, 'NAME');
  if Result = '' then Result := '(group ' + IntToStr(AID) + ')';
end;

procedure TManotData.HookFields(ATable: TTable);
var
  k: Integer;
  F: TField;
begin
  for k := 0 to FTables[ATable].FieldCount - 1 do
  begin
    F := FTables[ATable].Fields[k];
    case F.DataType of
      ftString: F.OnSetText := @DoStringSetText;
      ftFloat:
        if F.FieldName = 'QTY' then
          TFloatField(F).DisplayFormat := '0.##'
        else if (F.FieldName = 'LAT') or (F.FieldName = 'LON') then
          TFloatField(F).DisplayFormat := '0.000000'
        else
          TFloatField(F).DisplayFormat := '0.00';
      ftDate: TDateField(F).DisplayFormat := 'yyyy"-"mm"-"dd';
      ftDateTime: TDateTimeField(F).DisplayFormat := 'yyyy"-"mm"-"dd hh":"nn';
    end;
  end;
end;

function TManotData.HouseholdDonatedBy(AID: Integer): String;
var
  D: TDbf;
begin
  Result := '';
  D := OpenReader(tbHousehold);
  try
    if D.Locate('ID', AID, []) then
    begin
      Result := Trim(D.FieldByName('DONATEDBY').AsString);
      if Result = '' then Result := D.FieldByName('LEGALNAME').AsString;
    end;
  finally
    D.Free;
  end;
  if Result = '' then Result := '(household ' + IntToStr(AID) + ')';
end;

function TManotData.HouseholdName(AID: Integer): String;
begin
  if AID = 0 then Exit('');
  Result := LookupField(tbHousehold, 'ID', AID, 'LEGALNAME');
  if Result = '' then Result := '(household ' + IntToStr(AID) + ')';
end;

function TManotData.HouseholdNames: TStringArray;
var
  D: TDbf;
  id: Integer;
begin
  Result := nil;
  D := OpenReader(tbHousehold);
  try
    SetLength(Result, MaxID(tbHousehold) + 1);
    while not D.EOF do
    begin
      id := D.FieldByName('ID').AsInteger;
      if (id >= 0) and (id <= High(Result)) then
        Result[id] := D.FieldByName('LEGALNAME').AsString;
      D.Next;
    end;
  finally
    D.Free;
  end;
end;

function TManotData.IDCounter(ATable: TTable): Integer;
begin
  Result := StrToIntDef(GetSetting(IDCounterKey(ATable), 0), 0);
end;

function TManotData.InMemoryCount: Integer;
var
  D: TDbf;
begin
  Result := 0;
  D := OpenReader(tbHousehold);
  try
    while not D.EOF do
    begin
      if Trim(D.FieldByName('INMEMORY').AsString) <> '' then Inc(Result);
      D.Next;
    end;
  finally
    D.Free;
  end;
end;

function TManotData.IsLocalZip(const AZip: String): Boolean;
var
  Zips: TStringList;
  k: Integer;
  Z: String;
begin
  Z := Trim(GetSetting('DELIVZIPS'));
  if Z = '' then Exit(True);
  Zips := TStringList.Create;
  try
    Zips.CommaText := StringReplace(Z, ' ', ',', [rfReplaceAll]);
    for k := 0 to Zips.Count - 1 do
      if (Zips[k] <> '') and (Copy(Trim(AZip), 1, Length(Zips[k])) = Zips[k]) then
        Exit(True);
    Result := False;
  finally
    Zips.Free;
  end;
end;

function TManotData.IsOpen: Boolean;
begin
  Result := Assigned(FTables[tbHousehold]) and FTables[tbHousehold].Active;
end;

function TManotData.LoadAddresses: TAddrArray;
var
  A: TDbf;
  n: Integer;
begin
  Result := nil;
  A := OpenReader(tbAddresses);
  try
    while not A.EOF do
    begin
      n := Length(Result);
      SetLength(Result, n + 1);
      Result[n].ID := A.FieldByName('ID').AsInteger;
      Result[n].HHID := A.FieldByName('HHID').AsInteger;
      Result[n].AddrType := A.FieldByName('ADDRTYPE').AsString;
      Result[n].Zip := A.FieldByName('ZIP').AsString;
      Result[n].City := A.FieldByName('CITY').AsString;
      Result[n].State := A.FieldByName('STATE').AsString;
      Result[n].FromMMDD := A.FieldByName('FROMMMDD').AsString;
      Result[n].ToMMDD := A.FieldByName('TOMMDD').AsString;
      A.Next;
    end;
  finally
    A.Free;
  end;
end;

{ ---- households ---- }

function TManotData.LocateID(ATable: TTable; AID: Integer): Boolean;
begin
  Result := FTables[ATable].Locate('ID', AID, []);
end;

procedure TManotData.LogChange(ATable: TTable; ARecID: Integer; const AChange: String);
var
  L: TAccessDbf;
begin
  L := FTables[tbChangeLog];
  if not Assigned(L) or L.PhysicalReadOnly then Exit;
  try
    L.Append;
    L.FieldByName('WHEN').AsDateTime := Now;
    SetStr(L.FieldByName('WHO'), FUser);
    SetStr(L.FieldByName('TBL'), ExtractFileNameOnly(TableSpec(ATable).FileName));
    L.FieldByName('RECID').AsInteger := ARecID;
    SetStr(L.FieldByName('CHANGE'), AChange);
    L.Post;
  except
    on E: Exception do
    begin
      if L.State in dsEditModes then L.Cancel;
      LogError('Writing the change log', E);
    end;
  end;
end;

// One field of the row whose AKeyField = AKey, through a private reader so
// no grid moves or redraws.
function TManotData.LookupField(ATable: TTable; const AKeyField: String;
  AKey: Integer; const AResultField: String): String;
var
  D: TDbf;
begin
  Result := '';
  D := OpenReader(ATable);
  try
    if D.Locate(AKeyField, AKey, []) then
      Result := D.FieldByName(AResultField).AsString;
  finally
    D.Free;
  end;
end;

function TManotData.MaxID(ATable: TTable; const AField: String): Integer;
var
  D: TDbf;
  F: TField;
begin
  Result := 0;
  D := TDbf.Create(nil);
  try
    D.FilePath := FDir;
    D.TableName := TableSpec(ATable).FileName;
    D.ReadOnly := True;
    D.ShowDeleted := True; // a deleted row's ID is never reused
    D.Open;
    F := D.FieldByName(AField);
    while not D.EOF do
    begin
      if F.AsInteger > Result then Result := F.AsInteger;
      D.Next;
    end;
    D.Close;
  finally
    D.Free;
  end;
end;

procedure TManotData.MigrateTable(ATable: TTable; const AFileName: String);
var
  BackupDir, Stamp, BaseName, Src, OldName: String;
  OldFields: TStringList;
  OldD, NewD: TDbf;
  SR: TSearchRec;
  k: Integer;
  Spec: TTableSpec;
begin
  Spec := TableSpec(ATable);
  BackupDir := CombinePath(FDir, 'backup');
  ForceDirectories(BackupDir);
  Stamp := FormatDateTime('yyyymmdd"-"hhnnss', Now);
  BaseName := ExtractFileNameOnly(Spec.FileName);
  OldFields := DbfHeaderFieldNames(AFileName);
  OldName := '';
  try
    // Move the table and its companions (.MDX, .DBT) aside.
    if FindFirst(CombinePath(FDir, '*'), faAnyFile, SR) = 0 then
    try
      repeat
        if SameText(ExtractFileNameOnly(SR.Name), BaseName) then
        begin
          Src := CombinePath(FDir, SR.Name);
          if not RenameFile(Src, CombinePath(BackupDir, Stamp + '-' + SR.Name)) then
            raise Exception.CreateFmt('Cannot move %s aside to upgrade it.', [SR.Name]);
          if SameText(ExtractFileExt(SR.Name), '.dbf') then
            OldName := Stamp + '-' + SR.Name;
        end;
      until FindNext(SR) <> 0;
    finally
      FindClose(SR);
    end;
    LogInfo(Format('%s had an older layout; moved to backup and upgraded.',
      [Spec.FileName]));
    if (OldName = '') or (OldFields.Count = 0) then Exit;

    NewD := TDbf.Create(nil);
    OldD := TDbf.Create(nil);
    try
      NewD.FilePath := FDir;
      NewD.TableName := Spec.FileName;
      NewD.TableLevel := 7;
      ApplySchema(NewD, ATable);
      NewD.CreateTable;
      NewD.Open;
      OldD.FilePath := BackupDir;
      OldD.TableName := OldName;
      OldD.ReadOnly := True;
      OldD.OnTranslate := NewD.OnTranslate;
      try
        OldD.Open;
        OldD.First;
        while not OldD.EOF do
        begin
          NewD.Append;
          for k := 0 to NewD.FieldCount - 1 do
            if OldFields.IndexOf(UpperCase(NewD.Fields[k].FieldName)) >= 0 then
              if not OldD.FieldByName(NewD.Fields[k].FieldName).IsNull then
                NewD.Fields[k].Value := OldD.FieldByName(NewD.Fields[k].FieldName).Value;
          NewD.Post;
          OldD.Next;
        end;
      except
        on E: Exception do
          LogError('Copying rows from the old ' + Spec.FileName +
            ' (the original is kept in the backup folder)', E);
      end;
    finally
      OldD.Free;
      NewD.Close;
      NewD.Free;
    end;
  finally
    OldFields.Free;
  end;
end;

function TManotData.NextID(ATable: TTable): Integer;
begin
  Result := AllocID(ATable);
end;

procedure TManotData.Open(const ADir: String);
var
  t: TTable;
  IsNew: Boolean;
begin
  Close;
  FDir := ExcludeTrailingPathDelimiter(ADir);
  if not ForceDirectories(FDir) then
    raise Exception.CreateFmt('Cannot create the data folder "%s".', [FDir]);
  SetLogFile(CombinePath(FDir, 'manot.log'));
  IsNew := not FileExists(CombinePath(FDir, TableSpec(tbHousehold).FileName));
  for t := Low(TTable) to High(TTable) do
    OpenTable(t);
  FYear := StrToIntDef(GetSetting('CURYEAR', 0), 0);
  if FYear = 0 then
  begin
    FYear := DefaultSeasonYear(Now);
    SetSetting('CURYEAR', IntToStr(FYear), 0);
  end;
  if IsNew then SeedNewData;
  EndMourning;
  ConvertDietCodes;
  // made once, the first time any version with codes opens the folder
  if CongregationCode = '' then SetSetting('CONGCODE', NewCongregationCode, 0);
end;

function TManotData.OpenReader(ATable: TTable): TDbf;
begin
  Result := TDbf.Create(nil);
  try
    Result.FilePath := FDir;
    Result.TableName := TableSpec(ATable).FileName;
    Result.ReadOnly := True;
    Result.OnTranslate := FTables[ATable].OnTranslate;
    Result.Open;
  except
    Result.Free;
    raise;
  end;
end;

procedure TManotData.OpenTable(ATable: TTable);
var
  Spec: TTableSpec;
  FileName, Reason: String;
  D: TAccessDbf;
begin
  Spec := TableSpec(ATable);
  FileName := CombinePath(FDir, Spec.FileName);
  if FileExists(FileName) and not DbfHeaderMatchesSpec(FileName, ATable) then
    MigrateTable(ATable, FileName);

  D := TAccessDbf.Create(nil);
  FTables[ATable] := D;
  D.FilePath := FDir;
  D.TableName := Spec.FileName;
  D.TableLevel := 7;
  D.Exclusive := False;
  D.ShowDeleted := False;
  if not FileExists(FileName) then
  begin
    ApplySchema(D, ATable);
    D.CreateTable;
  end
  else
    case CheckDbfFileAccess(FileName, Reason) of
      dfaReadOnly:
        begin
          D.MarkPhysicalReadOnly(Reason);
          D.ReadOnly := True;
        end;
      dfaUnopenable:
        raise Exception.CreateFmt('Cannot open %s: %s.', [Spec.FileName, Reason]);
    end;
  // Index upkeep needs the table to ourselves. If another volunteer already
  // has it open, skip it this time; the table works either way.
  if not D.PhysicalReadOnly then
  begin
    D.Exclusive := True;
    try
      D.Open;
      EnsureIndexes(ATable);
      // Many deleted rows slow TDbf down (see SaveComputed): pack them away
      // while we have the table to ourselves.
      if (D.PhysicalRecordCount > 500) and
        (D.PhysicalRecordCount - D.ExactRecordCount > D.PhysicalRecordCount div 5) then
      begin
        D.PackTable;
        LogInfo(Spec.FileName + ': deleted rows packed away on opening.');
      end;
      D.Close;
    except
      on E: Exception do
      begin
        if D.Active then D.Close;
        DebugLog('Index upkeep skipped for ' + Spec.FileName + ': ' + E.Message);
      end;
    end;
    D.Exclusive := False;
  end;
  D.Open;
  HookFields(ATable);
  D.AfterEdit := @DoAfterEditOrInsert;
  D.AfterInsert := @DoAfterEditOrInsert;
  D.BeforePost := @DoBeforePost;
  D.AfterPost := @DoAfterPost;
  D.BeforeDelete := @DoBeforeDelete;
  FSources[ATable] := TDataSource.Create(nil);
  FSources[ATable].DataSet := D;
end;

function TManotData.OrderDeadline: TDateTime;
begin
  Result := ISOToDate(GetSetting('DEADLINE'), 0);
  if Result = 0 then Result := PurimDay - 21;
end;

procedure TManotData.PackAll;
var
  t: TTable;
begin
  for t := Low(TTable) to High(TTable) do
    if not FTables[t].PhysicalReadOnly then
    try
      FTables[t].Close;
      FTables[t].Exclusive := True;
      FTables[t].Open;
      FTables[t].PackTable;
      FTables[t].Close;
      FTables[t].Exclusive := False;
      FTables[t].Open;
      HookFields(t);
    except
      on E: Exception do
      begin
        LogError('Packing ' + TableSpec(t).FileName, E);
        FTables[t].Exclusive := False;
        if not FTables[t].Active then FTables[t].Open;
      end;
    end;
end;

function TManotData.PaidBy(AHHID: Integer): Currency;
var
  P: TDbf;
begin
  Result := 0;
  P := OpenReader(tbPayments);
  try
    while not P.EOF do
    begin
      if (P.FieldByName('HHID').AsInteger = AHHID) and
        (P.FieldByName('YEAR').AsInteger = FYear) then
        Result := Result + RoundCents(P.FieldByName('AMOUNT').AsFloat);
      P.Next;
    end;
  finally
    P.Free;
  end;
end;

function TManotData.PaymentsByHousehold: TCurrencyArray;
var
  D: TDbf;
  id, k: Integer;
begin
  Result := nil;
  SetLength(Result, MaxID(tbHousehold) + 1);
  for k := 0 to High(Result) do Result[k] := 0;
  D := OpenReader(tbPayments);
  try
    while not D.EOF do
    begin
      id := D.FieldByName('HHID').AsInteger;
      if (D.FieldByName('YEAR').AsInteger = FYear) and (id >= 0) and (id <= High(Result)) then
        Result[id] := Result[id] + RoundCents(D.FieldByName('AMOUNT').AsFloat);
      D.Next;
    end;
  finally
    D.Free;
  end;
end;

function TManotData.PurimDay: TDateTime;
begin
  Result := ISOToDate(GetSetting('PURIMDATE'), 0);
  if Result = 0 then Result := PurimDate(FYear);
end;

procedure TManotData.PutKey(AHHID: Integer; const AType, AKey: String; Seen: TStringList);
var
  K: TAccessDbf;
  Key: String;
begin
  Key := TruncateUTF8Bytes(AKey, 40);
  if (Key = '') or (Seen.IndexOf(AType + ':' + Key) >= 0) then Exit;
  Seen.Add(AType + ':' + Key);
  K := FTables[tbNameKeys];
  if FKeySlotPos <= High(FKeySlots) then
  begin
    K.PhysicalRecNo := FKeySlots[FKeySlotPos];
    Inc(FKeySlotPos);
    K.Edit;
  end
  else
    K.Append;
  K.FieldByName('HHID').AsInteger := AHHID;
  K.FieldByName('KEYTYPE').AsString := AType;
  K.FieldByName('NAMEKEY').AsString := Key;
  K.Post;
end;

procedure TManotData.RebuildAllNameKeys;
var
  H, P: TDbf;
  K: TAccessDbf;
  Texts: TStringArray;
  i, id: Integer;
begin
  Texts := nil;
  SetLength(Texts, MaxID(tbHousehold) + 1);
  H := OpenReader(tbHousehold);
  try
    while not H.EOF do
    begin
      id := H.FieldByName('ID').AsInteger;
      if (id > 0) and (id <= High(Texts)) then
        Texts[id] := H.FieldByName('LEGALNAME').AsString + ' ' +
          H.FieldByName('DONATEDBY').AsString + ' ';
      H.Next;
    end;
  finally
    H.Free;
  end;
  P := OpenReader(tbPeople);
  try
    while not P.EOF do
    begin
      id := P.FieldByName('HHID').AsInteger;
      if (id > 0) and (id <= High(Texts)) and (Texts[id] <> '') then
        Texts[id] := Texts[id] + ' ' + P.FieldByName('FIRSTNAME').AsString + ' ' +
          P.FieldByName('LASTNAME').AsString + ' ' + P.FieldByName('HEBNAME').AsString;
      P.Next;
    end;
  finally
    P.Free;
  end;
  K := FTables[tbNameKeys];
  BeginBulk;
  K.DisableControls;
  try
    // Every existing row is a slot to overwrite.
    FKeySlots := nil;
    FKeySlotPos := 0;
    K.First;
    while not K.EOF do
    begin
      IntArrayAdd(FKeySlots, K.PhysicalRecNo);
      K.Next;
    end;
    for i := 1 to High(Texts) do
      if Texts[i] <> '' then WriteNameKeys(i, Texts[i]);
    BlankUnusedKeySlots;
  finally
    K.EnableControls;
    EndBulk;
  end;
end;

procedure TManotData.RebuildNameKeys(AHHID: Integer; AKeepOld: Boolean);
var
  K: TAccessDbf;
  H, P: TDbf;
  Text: String;
begin
  if AHHID = 0 then Exit;
  K := FTables[tbNameKeys];
  if K.PhysicalReadOnly then Exit;
  Text := '';
  H := OpenReader(tbHousehold);
  try
    if H.Locate('ID', AHHID, []) then
      Text := H.FieldByName('LEGALNAME').AsString + ' ' +
        H.FieldByName('DONATEDBY').AsString;
  finally
    H.Free;
  end;
  P := OpenReader(tbPeople);
  try
    while not P.EOF do
    begin
      if P.FieldByName('HHID').AsInteger = AHHID then
        Text := Text + ' ' + P.FieldByName('FIRSTNAME').AsString + ' ' +
          P.FieldByName('LASTNAME').AsString + ' ' + P.FieldByName('HEBNAME').AsString;
      P.Next;
    end;
  finally
    P.Free;
  end;
  // This household's old rows and blank rows are reused (never deleted:
  // see SaveComputed for why).
  FKeySlots := nil;
  FKeySlotPos := 0;
  K.DisableControls;
  try
    K.First;
    while not K.EOF do
    begin
      if (K.FieldByName('HHID').AsInteger = 0) or
        (not AKeepOld and (K.FieldByName('HHID').AsInteger = AHHID)) then
        IntArrayAdd(FKeySlots, K.PhysicalRecNo);
      K.Next;
    end;
    WriteNameKeys(AHHID, Text);
    BlankUnusedKeySlots;
  finally
    K.EnableControls;
  end;
end;

procedure TManotData.SaveComputed(const R: TEngineResult);
var
  O: TAccessDbf;
  k, NextNo, Used: Integer;
  Src: String;
  Slots: TIntArray;
begin
  // Rewrite in place rather than delete-and-append: TDbf re-reads its
  // window backwards over every consecutive deleted row after each Delete,
  // so deleting thousands of rows is quadratic (half a minute for a normal
  // congregation). Last time's computed rows, and blanked "void" rows, are
  // overwritten; any left over are blanked (SOURCE 'V', YEAR 0) for next
  // time; only what does not fit is appended.
  O := FTables[tbOrders];
  BeginBulk;
  O.DisableControls;
  try
    Slots := nil;
    O.First;
    while not O.EOF do
    begin
      Src := O.FieldByName('SOURCE').AsString;
      if (Src = SRC_VOID) or ((O.FieldByName('YEAR').AsInteger = FYear) and
        ((Src = SRC_RECIPROCAL) or (Src = SRC_GROUP))) then
        IntArrayAdd(Slots, O.PhysicalRecNo);
      O.Next;
    end;
    NextNo := MaxID(tbOrders) + 1;
    if IDCounter(tbOrders) > NextNo then NextNo := IDCounter(tbOrders);
    Used := 0;
    for k := 0 to High(R.Computed) do
    begin
      if Used <= High(Slots) then
      begin
        O.PhysicalRecNo := Slots[Used];
        Inc(Used);
        O.Edit;
        if O.FieldByName('ID').AsInteger = 0 then
        begin
          O.FieldByName('ID').AsInteger := NextNo;
          Inc(NextNo);
        end;
      end
      else
      begin
        O.Append;
        O.FieldByName('ID').AsInteger := NextNo;
        Inc(NextNo);
      end;
      O.FieldByName('YEAR').AsInteger := FYear;
      O.FieldByName('SENDERID').AsInteger := R.Computed[k].SenderID;
      O.FieldByName('SENDGRPID').AsInteger := R.Computed[k].SendGroupID;
      O.FieldByName('RCPTHHID').AsInteger := R.Computed[k].RcptHHID;
      O.FieldByName('RCPTGRPID').AsInteger := R.Computed[k].RcptGroupID;
      O.FieldByName('SOURCE').AsString := R.Computed[k].Source;
      O.FieldByName('STATUS').AsString := R.Computed[k].Status;
      O.FieldByName('PRICE').AsFloat := R.Computed[k].Price;
      O.FieldByName('SHIPFEE').AsFloat := 0;
      O.FieldByName('ENTERED').AsDateTime := R.Computed[k].Entered;
      SetStr(O.FieldByName('ENTEREDBY'), 'Compute');
      O.FieldByName('SUBMITID').AsString := '';
      O.FieldByName('LATE').AsBoolean := False;
      O.Post;
    end;
    SetIDCounter(tbOrders, NextNo);
    while Used <= High(Slots) do
    begin
      O.PhysicalRecNo := Slots[Used];
      Inc(Used);
      O.Edit;
      O.FieldByName('YEAR').AsInteger := 0;
      O.FieldByName('SOURCE').AsString := SRC_VOID;
      O.FieldByName('SENDERID').AsInteger := 0;
      O.FieldByName('SENDGRPID').AsInteger := 0;
      O.FieldByName('RCPTHHID').AsInteger := 0;
      O.FieldByName('RCPTGRPID').AsInteger := 0;
      O.FieldByName('PRICE').AsFloat := 0;
      O.Post;
    end;
  finally
    O.EnableControls;
    EndBulk;
  end;
  LogChange(tbOrders, 0, Format('Compute %d: %d reciprocal/group orders written',
    [FYear, Length(R.Computed)]));
end;

{ ---- first run ---- }

procedure TManotData.SeedNewData;
var
  Pairs: TStringArray;
  k, p: Integer;
  N: TAccessDbf;
  G: TAccessDbf;
begin
  BeginBulk;
  try
    N := FTables[tbNickname];
    Pairs := DefaultNicknames;
    for k := 0 to High(Pairs) do
    begin
      p := Pos('=', Pairs[k]);
      N.Append;
      N.FieldByName('NAME').AsString := Copy(Pairs[k], 1, p - 1);
      N.FieldByName('EQUIV').AsString := Copy(Pairs[k], p + 1, MaxInt);
      N.Post;
    end;
    G := FTables[tbGroups];
    G.Append;
    G.FieldByName('ID').AsInteger := 1;
    G.FieldByName('NAME').AsString := 'Everyone in the congregation';
    G.FieldByName('KIND').AsString := GROUP_ALL;
    G.FieldByName('PRICE').AsFloat := 360;
    G.FieldByName('ONEBASKET').AsBoolean := False;
    G.FieldByName('CANSEND').AsBoolean := False;
    G.Post;
  finally
    EndBulk;
  end;
end;

procedure TManotData.SetIDCounter(ATable: TTable; ANext: Integer);
begin
  if ANext > IDCounter(ATable) then
    SetSetting(IDCounterKey(ATable), IntToStr(ANext), 0);
end;

procedure TManotData.SetSetting(const AKey, AValue: String; AYear: Integer);
var
  S: TAccessDbf;
  Def: TSettingDef;
  Want: Integer;
  Found: Boolean;
begin
  Def := SettingDef(AKey);
  if AYear = -1 then
  begin
    if Def.PerYear then Want := FYear else Want := 0;
  end
  else
    Want := AYear;
  S := FTables[tbSettings];
  S.DisableControls;
  try
    Found := False;
    S.First;
    while not S.EOF do
    begin
      if (S.FieldByName('YEAR').AsInteger = Want) and
        SameText(S.FieldByName('SKEY').AsString, AKey) then
      begin
        Found := True;
        Break;
      end;
      S.Next;
    end;
    if Found then
    begin
      if S.FieldByName('SVALUE').AsString = AValue then Exit;
      S.Edit;
    end
    else
    begin
      S.Append;
      S.FieldByName('YEAR').AsInteger := Want;
      S.FieldByName('SKEY').AsString := UpperCase(AKey);
    end;
    SetStr(S.FieldByName('SVALUE'), AValue);
    S.Post;
  finally
    S.EnableControls;
  end;
  if AKey <> 'IMPORTMAP' then
    LogChange(tbSettings, Want, AKey + ' = ' + AValue);
end;

procedure TManotData.SetStage(AValue: TStage);
begin
  SetSetting('STAGE', IntToStr(Ord(AValue)));
end;

procedure TManotData.SetStr(AField: TField; const AValue: String);
begin
  AField.AsString := TruncateUTF8Bytes(AValue, AField.Size);
end;

{ ---- settings ---- }

function TManotData.SettingDef(const AKey: String): TSettingDef;
var
  k: Integer;
begin
  for k := 0 to High(SETTING_DEFS) do
    if SameText(SETTING_DEFS[k].Key, AKey) then Exit(SETTING_DEFS[k]);
  Result := Default(TSettingDef);
  Result.Key := AKey;
  Result.PerYear := False;
end;

procedure TManotData.SetYear(AYear: Integer);
begin
  FYear := AYear;
  SetSetting('CURYEAR', IntToStr(AYear), 0);
end;

function TManotData.Source(ATable: TTable): TDataSource;
begin
  Result := FSources[ATable];
end;

function TManotData.Table(ATable: TTable): TAccessDbf;
begin
  Result := FTables[ATable];
end;

function TManotData.TableOf(DataSet: TDataSet): TTable;
var
  t: TTable;
begin
  for t := Low(TTable) to High(TTable) do
    if FTables[t] = DataSet then Exit(t);
  raise Exception.Create('Unknown table');
end;

procedure TManotData.WriteNameKeys(AHHID: Integer; const AText: String);
var
  K: TAccessDbf;
  Words, Codes: TStringArray;
  w, c: Integer;
  Seen: TStringList;
begin
  K := FTables[tbNameKeys];
  Seen := TStringList.Create;
  K.DisableControls;
  try
    Words := NameWords(AText);
    for w := 0 to High(Words) do
    begin
      if ContainsHebrew(Words[w]) then
      begin
        PutKey(AHHID, 'HEB', NormalizeHebrew(Words[w], True), Seen);
        Codes := DaitchMokotoff(HebrewToLatinSkeleton(Words[w], True), False);
        for c := 0 to High(Codes) do PutKey(AHHID, 'SKEL', Codes[c], Seen);
        Codes := DaitchMokotoff(HebrewToLatinSkeleton(Words[w], False), False);
        for c := 0 to High(Codes) do PutKey(AHHID, 'SKEL', Codes[c], Seen);
      end
      else
      begin
        if Length(FoldToASCII(Words[w])) < 2 then Continue;
        PutKey(AHHID, 'WORD', FoldToASCII(Words[w]), Seen);
        Codes := DaitchMokotoff(Words[w], True);
        for c := 0 to High(Codes) do PutKey(AHHID, 'DM', Codes[c], Seen);
        Codes := DaitchMokotoff(Words[w], False);
        for c := 0 to High(Codes) do PutKey(AHHID, 'SKEL', Codes[c], Seen);
      end;
    end;
  finally
    K.EnableControls;
    Seen.Free;
  end;
end;

destructor TManotData.Destroy;
var
  t: TTable;
begin
  Close;
  for t := Low(TTable) to High(TTable) do
    FSnapshot[t].Free;
  inherited Destroy;
end;

{ ---- archive helpers ---- }

function CSVQuote(const s: String): String;
begin
  if (Pos(',', s) > 0) or (Pos('"', s) > 0) or (Pos(#10, s) > 0) or (Pos(#13, s) > 0) then
    Result := '"' + StringReplace(s, '"', '""', [rfReplaceAll]) + '"'
  else
    Result := s;
end;

function PickEffectiveAddress(const AAddrs: TAddrArray; AHHID: Integer;
  const ADate: TDateTime; out AZip, ADescr: String): Integer;
var
  k, Seasonal, Home, Other: Integer;
begin
  Seasonal := -1;
  Home := -1;
  Other := -1;
  for k := 0 to High(AAddrs) do
    if AAddrs[k].HHID = AHHID then
    begin
      if AAddrs[k].FromMMDD <> '' then
      begin
        if MMDDRangeContains(AAddrs[k].FromMMDD, AAddrs[k].ToMMDD, ADate) then
          Seasonal := k;
      end
      else if AAddrs[k].AddrType = 'H' then
        Home := k
      else if (Other < 0) and (AAddrs[k].AddrType <> 'C') then
        Other := k;
    end;
  if Seasonal < 0 then Seasonal := Home;
  if Seasonal < 0 then Seasonal := Other;
  if Seasonal < 0 then
  begin
    AZip := '';
    ADescr := '';
    Exit(0);
  end;
  AZip := AAddrs[Seasonal].Zip;
  ADescr := Trim(AAddrs[Seasonal].City + ' ' + AAddrs[Seasonal].State);
  Result := AAddrs[Seasonal].ID;
end;

procedure TManotData.ExportTableCSV(ATable: TTable; const AFileName: String);
var
  D: TDbf;
  F: TFileStream;
  Line: String;
  k: Integer;
  V: String;
begin
  D := TDbf.Create(nil);
  F := TFileStream.Create(AFileName, fmCreate);
  try
    D.FilePath := FDir;
    D.TableName := TableSpec(ATable).FileName;
    D.ReadOnly := True;
    D.OnTranslate := FTables[ATable].OnTranslate;
    D.Open;
    Line := #$EF#$BB#$BF; // UTF-8 BOM so spreadsheet programs read Hebrew correctly
    for k := 0 to D.FieldCount - 1 do
    begin
      if k > 0 then sb(Line, ',');
      sb(Line, D.Fields[k].FieldName);
    end;
    sb(Line, LineEnding);
    F.WriteBuffer(Line[1], Length(Line));
    while not D.EOF do
    begin
      Line := '';
      for k := 0 to D.FieldCount - 1 do
      begin
        if k > 0 then sb(Line, ',');
        case D.Fields[k].DataType of
          ftDate: V := DateToISO(D.Fields[k].AsDateTime);
          ftDateTime:
            if D.Fields[k].IsNull then V := ''
            else V := FormatDateTime('yyyy"-"mm"-"dd" "hh":"nn":"ss', D.Fields[k].AsDateTime);
          ftFloat:
            if D.Fields[k].IsNull then V := ''
            else V := FormatFloat('0.00', D.Fields[k].AsFloat);
          else
            V := D.Fields[k].AsString;
        end;
        sb(Line, CSVQuote(V));
      end;
      sb(Line, LineEnding);
      F.WriteBuffer(Line[1], Length(Line));
      D.Next;
    end;
    D.Close;
  finally
    F.Free;
    D.Free;
  end;
end;

end.
