{ manot - uSeason.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

{ ==============================================================================
   uSeason

   TSeason: everything the print-outs need about the working season, read
   once. It runs Compute (without saving: printing never changes orders),
   then gathers, for every recipient, one card:

     who it is for, the names that go on it (in the design's order), how it
     travels (delivered, picked up, homebound, shipped, emailed, held,
     donated, or a group's one basket), the address in effect on Purim,
     the basket type, diet flags, route code ("R3-14") and a fingerprint of
     what is printed on it, so a corrected card can be found and reprinted.

   Cards for printing come out in packing order: route, then stop, then
   name; pick-ups, shipments, holds and group baskets after the delivery
   routes.

   Also here: the basket-type rule (shared with the Baskets tab's shopping
   list) and AssignRoutes, a simple helper that numbers delivery routes by
   ZIP code and street until real routing arrives (phase 4).
============================================================================== }

unit uSeason;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Dbf, uData, uDBF, uEngine, uMUtils;

const
  DLV_DELIVER = 'D';
  DLV_PICKUP = 'P';
  DLV_HOMEBOUND = 'H';
  DLV_SHIP = 'S';
  DLV_EMAIL = 'E';    // away at Purim, card only, sent by email
  DLV_HOLD = 'L';     // away at Purim, basket held until they are back
  DLV_DONATE = 'N';   // away at Purim, basket donated in their name
  DLV_GROUP = 'G';    // one basket for a group (the teachers' lounge)

  // Name order on a card
  ORDER_ALPHA = 'A';     // by sender's sort key (surname)
  ORDER_RECEIVED = 'R';  // as the orders came in
  ORDER_GROUPS = 'G';    // sending groups first, then by surname

type
  TCardSender = record
    HHID, GroupID: Integer;
    Name: String;
    InMemory: String;     // the household's "In memory of" line (blank: none)
    SortKey: String;
    Entered: TDateTime;
    Reciprocal: Boolean;
  end;
  TCardSenderArray = array of TCardSender;

  TSeasonCard = record
    Key: String;          // 'h142' (household) or 'g5' (one-basket group)
    RcptHH, RcptGroup: Integer;
    Recipient: String;    // the recipient's name for cards
    LegalName: String;
    SortKey: String;
    Route: String;
    Stop: Integer;
    RouteCode: String;    // 'R3-14', 'P-7', 'S-2', 'G-1'
    Delivery: Char;       // DLV_*
    Senders: TCardSenderArray;
    Email, Phone, Notes, Diet: String;
    AddrID: Integer;
    Addr1, Addr2, City, State, Zip, Country, AddrKind: String;
    BasketType: String;
    BasketTypeID: Integer;
    Fingerprint: String;
    Lat, Lon: Double;     // map location of the address (Located)
    Located: Boolean;
  end;
  TSeasonCardArray = array of TSeasonCard;

  THHInfo = record
    Exists: Boolean;
    CardName, LegalName, SortKey, Email, Phone, Notes, Diet: String;
    InMemory: String;
    Route: String;
    Stop: Integer;
    DelivMode: Char;
    MemberType, Status: Char;
    ListOptOut: Boolean;
  end;

  TBasketTypeRec = record
    ID: Integer;
    Name: String;
    Shippable: Boolean;
  end;
  TBasketTypeArray = array of TBasketTypeRec;

  { TSeason }

  TSeason = class
  private
    FAddrRows: array of record
      ID: Integer;
      Addr1, Addr2, City, State, Zip, Country, Kind: String;
      Lat, Lon: Double;
      Located: Boolean;
    end;
    FData: TManotData;
    FInput: TEngineInput;
    function AwayActionOf(AHHID: Integer): Char;
    procedure BuildCards;
    procedure LoadAddressRows;
    procedure LoadBasketTypes;
    procedure LoadHouseholds;
    function SenderFromEdge(const E: TGiftEdge): TCardSender;

  public
    BasketTypes: TBasketTypeArray;
    Cards: TSeasonCardArray;        // every recipient, packing order
    // on the card that goes with a basket for a household with a diet code
    // ({DIET}: its diets); blank: none
    DietNote: String;
    HH: array of THHInfo;
    Purim: TDateTime;
    R: TEngineResult;
    StdType, NutType, ShipType: Integer; // indexes into BasketTypes, -1 none
    Synagogue, CurrencySym: String;
    Warnings: TStringList;
    Year, HebYear: Integer;
    constructor Create(AData: TManotData);
    function CardIndex(const AKey: String): Integer;
    function EmailCards: TSeasonCardArray;
    function GiftCount: Integer;
    function Info(AHHID: Integer): THHInfo;
    // Cards that are printed (everything except DLV_EMAIL), packing order.
    function PrintedCards: TSeasonCardArray;
    // The names for one card in the given order (ORDER_*).
    function SortedSenders(const C: TSeasonCard; AOrder: Char): TCardSenderArray;
    // The biggest and smallest printed cards (by number of names).
    function WorstCaseKeys: TStringArray;
    destructor Destroy; override;
    property Data: TManotData read FData;
  end;

function DeliveryCaption(ADelivery: Char): String;
function BasketTypeIndexFor(const ATypes: TBasketTypeArray; AStd, ANut, AShip: Integer;
  const ADiet: String; AShipped: Boolean): Integer;
procedure ChooseBasketTypes(const ATypes: TBasketTypeArray; out AStd, ANut, AShip: Integer);
function LoadBasketTypeList(AData: TManotData): TBasketTypeArray;

// Gives every basket recipient that is delivered locally a route and stop
// number, in routes of at most AStopsPerRoute. By map (AByMap, uRoute):
// routes are slices of town around the synagogue in driving order, using
// the addresses' map locations; otherwise households are sorted by ZIP,
// street and house number. Pick-ups get route "P", shipments "S". With
// AOnlyBlank, households that already have a route keep it and the others
// get new routes. Returns the number of households changed; AInfo
// describes the result in a sentence or two.
function AssignRoutes(AData: TManotData; AStopsPerRoute: Integer;
  AOnlyBlank: Boolean; AByMap: Boolean; out AInfo: String): Integer; overload;
function AssignRoutes(AData: TManotData; AStopsPerRoute: Integer;
  AOnlyBlank: Boolean): Integer; overload;
// "about 8.4 mi" (straight-line km times the driving factor), in the unit
// the MILES setting asks for.
function DrivingDistanceText(AData: TManotData; AKmStraight: Double): String;

// The house number and street of "12B Maple Ave." -> 12, 'MAPLE AVE'.
procedure SplitStreet(const AAddr1: String; out ANumber: Integer; out AStreet: String);

implementation

uses
  LazUTF8, uHebCal, uCrypt, uGeo, uRoute, uDiet;

function BasketTypeIndexFor(const ATypes: TBasketTypeArray; AStd, ANut, AShip: Integer;
  const ADiet: String; AShipped: Boolean): Integer;
begin
  if AShipped and (AShip >= 0) then Result := AShip
  else if (ANut >= 0) and DietHas(ADiet, DIET_NUTFREE) then Result := ANut
  else Result := AStd;
end;

procedure ChooseBasketTypes(const ATypes: TBasketTypeArray; out AStd, ANut, AShip: Integer);
var
  k: Integer;
begin
  // Shipped -> the first "can ship" type; NF in the diet codes -> a type whose
  // name contains "nut"; everything else -> the first other type.
  AStd := -1;
  ANut := -1;
  AShip := -1;
  for k := 0 to High(ATypes) do
  begin
    if (ANut < 0) and (Pos('NUT', UpperCase(ATypes[k].Name)) > 0) then ANut := k;
    if (AShip < 0) and ATypes[k].Shippable then AShip := k;
  end;
  for k := 0 to High(ATypes) do
    if (k <> ANut) and (k <> AShip) then
    begin
      AStd := k;
      Break;
    end;
  if (AStd < 0) and (Length(ATypes) > 0) then AStd := 0;
end;

function DeliveryCaption(ADelivery: Char): String;
begin
  case ADelivery of
    DLV_DELIVER: Result := 'Delivered';
    DLV_PICKUP: Result := 'Pick-up';
    DLV_HOMEBOUND: Result := 'Homebound';
    DLV_SHIP: Result := 'Shipped';
    DLV_EMAIL: Result := 'Card by email';
    DLV_HOLD: Result := 'Held until back';
    DLV_DONATE: Result := 'Donated';
    DLV_GROUP: Result := 'Group basket';
  else
    Result := 'Delivered';
  end;
end;

function LoadBasketTypeList(AData: TManotData): TBasketTypeArray;
var
  B: TDbf;
  k: Integer;
begin
  Result := nil;
  B := AData.OpenReader(tbBaskets);
  try
    while not B.EOF do
    begin
      k := Length(Result);
      SetLength(Result, k + 1);
      Result[k].ID := B.FieldByName('ID').AsInteger;
      Result[k].Name := B.FieldByName('NAME').AsString;
      Result[k].Shippable := B.FieldByName('SHIPPABLE').AsBoolean;
      B.Next;
    end;
  finally
    B.Free;
  end;
end;

procedure SplitStreet(const AAddr1: String; out ANumber: Integer; out AStreet: String);
var
  s: String;
  i: Integer;
begin
  s := Trim(AAddr1);
  i := 1;
  while (i <= Length(s)) and (s[i] in ['0'..'9']) do Inc(i);
  ANumber := StrToIntDef(Copy(s, 1, i - 1), 0);
  // skip a unit letter or fraction stuck to the number ("12B", "12-14", "12 1/2")
  while (i <= Length(s)) and (s[i] in ['A'..'Z', 'a'..'z', '-', '/', '0'..'9']) and
    (i > 1) and (ANumber > 0) and not (s[i] = ' ') do Inc(i);
  AStreet := UTF8UpperCase(Trim(Copy(s, i, MaxInt)));
  while (AStreet <> '') and (AStreet[Length(AStreet)] in ['.', ',']) do
    SetLength(AStreet, Length(AStreet) - 1);
end;

{ TSeason }

constructor TSeason.Create(AData: TManotData);
var
  y, m, d: Integer;
begin
  inherited Create;
  FData := AData;
  Warnings := TStringList.Create;
  Year := AData.Year;
  Purim := AData.PurimDay;
  DateToHebrew(Purim, y, m, d);
  HebYear := y;
  Synagogue := AData.GetSetting('SYNAGOGUE');
  DietNote := Trim(AData.GetSetting('DIETNOTE'));
  CurrencySym := AData.CurrencySymbol;
  FInput := AData.BuildEngineInput;
  R := ComputeSeason(FInput);
  if R.Warnings <> nil then Warnings.AddStrings(R.Warnings);
  LoadHouseholds;
  LoadAddressRows;
  LoadBasketTypes;
  BuildCards;
end;

function TSeason.AwayActionOf(AHHID: Integer): Char;
var
  i: Integer;
begin
  i := FindHouseholdIndex(FInput, AHHID);
  if i >= 0 then Result := FInput.Households[i].AwayAction else Result := AWAY_LOCAL;
end;

function TSeason.CardIndex(const AKey: String): Integer;
var
  k: Integer;
begin
  for k := 0 to High(Cards) do
    if Cards[k].Key = AKey then Exit(k);
  Result := -1;
end;

function TSeason.EmailCards: TSeasonCardArray;
var
  k, n: Integer;
begin
  Result := nil;
  SetLength(Result, Length(Cards));
  n := 0;
  for k := 0 to High(Cards) do
    if Cards[k].Delivery = DLV_EMAIL then
    begin
      Result[n] := Cards[k];
      Inc(n);
    end;
  SetLength(Result, n);
end;

function TSeason.GiftCount: Integer;
begin
  Result := Length(R.Edges);
end;

function TSeason.Info(AHHID: Integer): THHInfo;
begin
  if (AHHID > 0) and (AHHID <= High(HH)) then
    Result := HH[AHHID]
  else
  begin
    Result := Default(THHInfo);
    Result.CardName := sb(['(household #', AHHID, ')']);
    Result.LegalName := Result.CardName;
    Result.SortKey := Result.CardName;
  end;
end;

procedure TSeason.LoadAddressRows;
var
  D: TDbf;
  k: Integer;
begin
  FAddrRows := nil;
  D := FData.OpenReader(tbAddresses);
  try
    while not D.EOF do
    begin
      k := Length(FAddrRows);
      SetLength(FAddrRows, k + 1);
      FAddrRows[k].ID := D.FieldByName('ID').AsInteger;
      FAddrRows[k].Addr1 := D.FieldByName('ADDR1').AsString;
      FAddrRows[k].Addr2 := D.FieldByName('ADDR2').AsString;
      FAddrRows[k].City := D.FieldByName('CITY').AsString;
      FAddrRows[k].State := D.FieldByName('STATE').AsString;
      FAddrRows[k].Zip := D.FieldByName('ZIP').AsString;
      FAddrRows[k].Country := D.FieldByName('COUNTRY').AsString;
      FAddrRows[k].Kind := D.FieldByName('ADDRTYPE').AsString;
      FAddrRows[k].Located := RowLocated(D);
      if FAddrRows[k].Located then
      begin
        FAddrRows[k].Lat := D.FieldByName('LAT').AsFloat;
        FAddrRows[k].Lon := D.FieldByName('LON').AsFloat;
      end;
      D.Next;
    end;
  finally
    D.Free;
  end;
end;

procedure TSeason.LoadBasketTypes;
begin
  BasketTypes := LoadBasketTypeList(FData);
  ChooseBasketTypes(BasketTypes, StdType, NutType, ShipType);
end;

procedure TSeason.LoadHouseholds;
var
  D: TDbf;
  id: Integer;
  s: String;
begin
  HH := nil;
  SetLength(HH, FData.MaxID(tbHousehold) + 1);
  D := FData.OpenReader(tbHousehold);
  try
    while not D.EOF do
    begin
      id := D.FieldByName('ID').AsInteger;
      if (id > 0) and (id <= High(HH)) then
      begin
        HH[id].Exists := True;
        HH[id].LegalName := D.FieldByName('LEGALNAME').AsString;
        HH[id].CardName := Trim(D.FieldByName('DONATEDBY').AsString);
        if HH[id].CardName = '' then HH[id].CardName := HH[id].LegalName;
        HH[id].SortKey := D.FieldByName('SORTKEY').AsString;
        if HH[id].SortKey = '' then HH[id].SortKey := UTF8UpperCase(HH[id].LegalName);
        HH[id].Email := D.FieldByName('EMAIL').AsString;
        HH[id].Phone := D.FieldByName('PHONE').AsString;
        HH[id].Notes := D.FieldByName('NOTES').AsString;
        HH[id].InMemory := Trim(D.FieldByName('INMEMORY').AsString);
        HH[id].Diet := DietFromStored(D.FieldByName('DIETFLAGS').AsString);
        HH[id].Route := Trim(D.FieldByName('ROUTE').AsString);
        HH[id].Stop := D.FieldByName('STOPNO').AsInteger;
        s := D.FieldByName('DELIVMODE').AsString;
        if s = '' then HH[id].DelivMode := DLV_DELIVER else HH[id].DelivMode := s[1];
        s := D.FieldByName('MEMBERTYPE').AsString;
        if s = '' then HH[id].MemberType := 'M' else HH[id].MemberType := s[1];
        s := D.FieldByName('STATUS').AsString;
        if s = '' then HH[id].Status := 'A' else HH[id].Status := s[1];
        HH[id].ListOptOut := D.FieldByName('LISTOPTOUT').AsBoolean;
      end;
      D.Next;
    end;
  finally
    D.Free;
  end;
end;

function TSeason.PrintedCards: TSeasonCardArray;
var
  k, n: Integer;
begin
  Result := nil;
  SetLength(Result, Length(Cards));
  n := 0;
  for k := 0 to High(Cards) do
    if Cards[k].Delivery <> DLV_EMAIL then
    begin
      Result[n] := Cards[k];
      Inc(n);
    end;
  SetLength(Result, n);
end;

function TSeason.SenderFromEdge(const E: TGiftEdge): TCardSender;
var
  I: THHInfo;
begin
  Result.HHID := E.SenderHH;
  Result.GroupID := E.SenderGroup;
  Result.Entered := E.FirstEntered;
  Result.Reciprocal := E.Source = SRC_RECIPROCAL;
  if E.SenderHH > 0 then
  begin
    I := Info(E.SenderHH);
    Result.Name := I.CardName;
    Result.InMemory := I.InMemory;
    Result.SortKey := I.SortKey;
  end
  else
  begin
    Result.InMemory := '';
    Result.Name := FData.GroupName(E.SenderGroup);
    Result.SortKey := UTF8UpperCase(Result.Name);
  end;
end;

function TSeason.SortedSenders(const C: TSeasonCard; AOrder: Char): TCardSenderArray;
var
  i, j: Integer;
  T: TCardSender;
  function Before(const A, B: TCardSender): Boolean;
  begin
    case AOrder of
      ORDER_RECEIVED:
        if A.Entered <> B.Entered then Exit(A.Entered < B.Entered);
      ORDER_GROUPS:
        if (A.GroupID > 0) <> (B.GroupID > 0) then Exit(A.GroupID > 0);
    end;
    Result := CompareStr(A.SortKey, B.SortKey) < 0;
  end;
begin
  Result := Copy(C.Senders, 0, Length(C.Senders));
  for i := 1 to High(Result) do
  begin
    T := Result[i];
    j := i - 1;
    while (j >= 0) and Before(T, Result[j]) do
    begin
      Result[j + 1] := Result[j];
      Dec(j);
    end;
    Result[j + 1] := T;
  end;
end;

function TSeason.WorstCaseKeys: TStringArray;
var
  k, Big, Small: Integer;
begin
  Result := nil;
  Big := -1;
  Small := -1;
  for k := 0 to High(Cards) do
  begin
    if Cards[k].Delivery = DLV_EMAIL then Continue;
    if (Big < 0) or (Length(Cards[k].Senders) > Length(Cards[Big].Senders)) then Big := k;
    if (Small < 0) or (Length(Cards[k].Senders) < Length(Cards[Small].Senders)) then Small := k;
  end;
  if Big >= 0 then
  begin
    SetLength(Result, 1);
    Result[0] := Cards[Big].Key;
  end;
  if (Small >= 0) and (Small <> Big) then
  begin
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)] := Cards[Small].Key;
  end;
end;

destructor TSeason.Destroy;
begin
  R.Warnings.Free;
  Warnings.Free;
  inherited Destroy;
end;

function CompareCards(const A, B: TSeasonCard): Integer;
  function Rank(const C: TSeasonCard): Integer;
  begin
    case C.Delivery of
      DLV_DELIVER, DLV_HOMEBOUND: if C.Route <> '' then Result := 0 else Result := 1;
      DLV_PICKUP: Result := 2;
      DLV_HOLD: Result := 3;
      DLV_DONATE: Result := 4;
      DLV_SHIP: Result := 5;
      DLV_GROUP: Result := 6;
    else
      Result := 7; // email
    end;
  end;
  function RouteCompare(const x, y: String): Integer;
  var
    nx, ny: Integer;
  begin
    // "R2" before "R10": compare the digits as numbers
    nx := StrToIntDef(OnlyDigits(x), -1);
    ny := StrToIntDef(OnlyDigits(y), -1);
    if (nx >= 0) and (ny >= 0) and (nx <> ny) then Exit(nx - ny);
    Result := CompareStr(x, y);
  end;
begin
  Result := Rank(A) - Rank(B);
  if Result <> 0 then Exit;
  Result := RouteCompare(A.Route, B.Route);
  if Result <> 0 then Exit;
  Result := A.Stop - B.Stop;
  if Result <> 0 then Exit;
  Result := CompareStr(A.SortKey, B.SortKey);
  if Result = 0 then Result := CompareStr(A.Key, B.Key);
end;

function Fingerprint(const C: TSeasonCard): String;
var
  L: TStringList;
  k: Integer;
begin
  L := TStringList.Create;
  try
    for k := 0 to High(C.Senders) do
      if C.Senders[k].InMemory = '' then
        L.Add(C.Senders[k].Name)
      else
        L.Add(C.Senders[k].Name + #2 + C.Senders[k].InMemory);
    L.Sort;
    Result := Copy(SHA256Hex(SHA256String(C.Recipient + #1 + C.RouteCode + #1 +
      L.Text)), 1, 16);
  finally
    L.Free;
  end;
end;

procedure SortCardArray(var A: TSeasonCardArray);
var
  i, j: Integer;
  T: TSeasonCard;
  Gap: Integer;
begin
  // Shell sort: a few hundred cards, no need for more.
  Gap := Length(A) div 2;
  while Gap > 0 do
  begin
    for i := Gap to High(A) do
    begin
      T := A[i];
      j := i;
      while (j >= Gap) and (CompareCards(A[j - Gap], T) > 0) do
      begin
        A[j] := A[j - Gap];
        Dec(j, Gap);
      end;
      A[j] := T;
    end;
    Gap := Gap div 2;
  end;
end;

procedure TSeason.BuildCards;
var
  Keys: TStringList;
  e, ci, k, Pos1, StopCount, NextStop: Integer;
  Key: String;
  C: TSeasonCard;
  I: THHInfo;
  Paid: TCurrencyArray;
  HideUnpaid, Shipped: Boolean;
  Away: Char;
  Charged: Currency;
  S: TCardSender;
  Addrs: TAddrArray;
  Zip, Descr: String;
  a: Integer;
begin
  Cards := nil;
  HideUnpaid := not FData.GetBool('UNPAIDCARD');
  Paid := FData.PaymentsByHousehold;
  Addrs := FData.LoadAddresses;
  Keys := TStringList.Create;
  try
    Keys.Sorted := True;
    Keys.Duplicates := dupIgnore;
    for e := 0 to High(R.Edges) do
    begin
      if R.Edges[e].RcptHH > 0 then Key := 'h' + IntToStr(R.Edges[e].RcptHH)
      else Key := 'g' + IntToStr(R.Edges[e].RcptGroup);
      ci := Keys.IndexOf(Key);
      if ci < 0 then
      begin
        C := Default(TSeasonCard);
        C.Key := Key;
        C.RcptHH := R.Edges[e].RcptHH;
        C.RcptGroup := R.Edges[e].RcptGroup;
        if C.RcptHH > 0 then
        begin
          I := Info(C.RcptHH);
          C.Recipient := I.CardName;
          C.LegalName := I.LegalName;
          C.SortKey := I.SortKey;
          C.Route := I.Route;
          C.Stop := I.Stop;
          C.Email := I.Email;
          C.Phone := I.Phone;
          C.Notes := I.Notes;
          C.Diet := I.Diet;
          Shipped := IntArrayContains(R.ShippedHouseholds, C.RcptHH);
          Away := AwayActionOf(C.RcptHH);
          if IntArrayContains(R.CardOnlyHouseholds, C.RcptHH) then C.Delivery := DLV_EMAIL
          else if Shipped or (I.DelivMode = DLV_SHIP) then C.Delivery := DLV_SHIP
          else if Away = AWAY_HOLD then C.Delivery := DLV_HOLD
          else if Away = AWAY_DONATE then C.Delivery := DLV_DONATE
          else if I.DelivMode = DLV_PICKUP then C.Delivery := DLV_PICKUP
          else if I.DelivMode = DLV_HOMEBOUND then C.Delivery := DLV_HOMEBOUND
          else C.Delivery := DLV_DELIVER;
          C.AddrID := PickEffectiveAddress(Addrs, C.RcptHH, Purim, Zip, Descr);
          for a := 0 to High(FAddrRows) do
            if FAddrRows[a].ID = C.AddrID then
            begin
              C.Addr1 := FAddrRows[a].Addr1;
              C.Addr2 := FAddrRows[a].Addr2;
              C.City := FAddrRows[a].City;
              C.State := FAddrRows[a].State;
              C.Zip := FAddrRows[a].Zip;
              C.Country := FAddrRows[a].Country;
              C.AddrKind := Descr;
              C.Located := FAddrRows[a].Located;
              C.Lat := FAddrRows[a].Lat;
              C.Lon := FAddrRows[a].Lon;
              Break;
            end;
          if (C.AddrID = 0) and (C.Delivery in [DLV_DELIVER, DLV_HOMEBOUND, DLV_SHIP]) then
            Warnings.Add(sb([C.Recipient, ' (#', C.RcptHH, ') has no address to ',
              LowerCase(DeliveryCaption(C.Delivery)), ' to.']));
          k := BasketTypeIndexFor(BasketTypes, StdType, NutType, ShipType, C.Diet,
            C.Delivery = DLV_SHIP);
        end
        else
        begin
          C.Recipient := FData.GroupName(C.RcptGroup);
          C.LegalName := C.Recipient;
          C.SortKey := UTF8UpperCase(C.Recipient);
          C.Delivery := DLV_GROUP;
          k := StdType;
        end;
        if (k >= 0) and (C.Delivery <> DLV_EMAIL) then
        begin
          C.BasketType := BasketTypes[k].Name;
          C.BasketTypeID := BasketTypes[k].ID;
        end;
        ci := Length(Cards);
        SetLength(Cards, ci + 1);
        Cards[ci] := C;
        Keys.AddObject(Key, TObject(PtrInt(ci)));
      end
      else
        ci := PtrInt(Keys.Objects[ci]);
      // the name on the card
      if HideUnpaid and (R.Edges[e].SenderHH > 0) then
      begin
        k := ChargeIndex(R, R.Edges[e].SenderHH);
        Charged := 0;
        if k >= 0 then
          Charged := R.Charges[k].Explicit + R.Charges[k].Reciprocal + R.Charges[k].Shipping;
        if (R.Edges[e].SenderHH <= High(Paid)) and (Paid[R.Edges[e].SenderHH] < Charged) then
          Continue;
      end;
      S := SenderFromEdge(R.Edges[e]);
      k := Length(Cards[ci].Senders);
      SetLength(Cards[ci].Senders, k + 1);
      Cards[ci].Senders[k] := S;
    end;
  finally
    Keys.Free;
  end;

  // Route codes. Households without a route still get a code within their
  // delivery kind, numbered in name order, so every card can be matched to
  // its basket.
  SortCardArray(Cards);
  StopCount := 0;
  NextStop := 0;
  Pos1 := 0;
  for ci := 0 to High(Cards) do
  begin
    case Cards[ci].Delivery of
      DLV_DELIVER, DLV_HOMEBOUND:
        if Cards[ci].Route <> '' then
        begin
          if Cards[ci].Stop > 0 then
            Cards[ci].RouteCode := sb([Cards[ci].Route, '-', Cards[ci].Stop])
          else
            Cards[ci].RouteCode := Cards[ci].Route;
        end
        else
        begin
          Inc(StopCount);
          Cards[ci].RouteCode := sb(['D-', StopCount]);
        end;
      DLV_PICKUP: begin Inc(NextStop); Cards[ci].RouteCode := sb(['P-', NextStop]); end;
      DLV_SHIP, DLV_HOLD, DLV_DONATE:
        begin
          Inc(Pos1);
          Cards[ci].RouteCode := sb([Cards[ci].Delivery, '-', Pos1]);
        end;
      DLV_GROUP: Cards[ci].RouteCode := sb(['G-', Cards[ci].RcptGroup]);
      DLV_EMAIL: Cards[ci].RouteCode := sb(['E-', Cards[ci].RcptHH]);
    end;
    Cards[ci].Fingerprint := Fingerprint(Cards[ci]);
  end;
  if StopCount > 0 then
    Warnings.Add(sb([StopCount, ' delivered baskets have no route yet; they are ',
      'coded D-1, D-2, ... (Print tab, "Number routes" assigns routes).']));
end;

function AssignRoutes(AData: TManotData; AStopsPerRoute: Integer;
  AOnlyBlank: Boolean): Integer;
var
  Info: String;
begin
  Result := AssignRoutes(AData, AStopsPerRoute, AOnlyBlank, False, Info);
end;

function AssignRoutes(AData: TManotData; AStopsPerRoute: Integer;
  AOnlyBlank: Boolean; AByMap: Boolean; out AInfo: String): Integer;
type
  TStopRec = record
    HHID: Integer;
    Zip, Street, Name: String;
    Number: Integer;
    Kind: Char; // D deliver/homebound, P pickup, S ship/hold/donate
    Lat, Lon: Double;
    Located: Boolean;
    NewRoute: String;
    NewStop: Integer;
  end;
var
  Season: TSeason;
  Stops: array of TStopRec;
  T: TStopRec;
  k, i, j, n, RouteNo, StopNo, MaxRoute, PickNo, ShipNo, Deliv: Integer;
  H: TDbf;
  RouteMax: TStringList;
  RS: TRouteStopArray;
  Plan: TRoutePlan;
  DLat, DLon: Double;
  HaveDepot: Boolean;
  function StopBefore(const A, B: TStopRec): Boolean;
  begin
    if A.Kind <> B.Kind then Exit(A.Kind < B.Kind);
    if A.Zip <> B.Zip then Exit(CompareStr(A.Zip, B.Zip) < 0);
    if A.Street <> B.Street then Exit(CompareStr(A.Street, B.Street) < 0);
    if A.Number <> B.Number then Exit(A.Number < B.Number);
    Result := CompareStr(A.Name, B.Name) < 0;
  end;
begin
  Result := 0;
  AInfo := '';
  if AStopsPerRoute < 1 then AStopsPerRoute := 15;
  Season := TSeason.Create(AData);
  RouteMax := TStringList.Create;
  try
    Stops := nil;
    MaxRoute := 0;
    // existing routes (kept when AOnlyBlank)
    for k := 1 to High(Season.HH) do
      if Season.HH[k].Exists and (Season.HH[k].Route <> '') then
      begin
        n := StrToIntDef(OnlyDigits(Season.HH[k].Route), 0);
        if (Season.HH[k].Route[1] in ['R', 'r']) and (n > MaxRoute) then MaxRoute := n;
        i := RouteMax.IndexOfName(Season.HH[k].Route);
        if i < 0 then RouteMax.Values[Season.HH[k].Route] := IntToStr(Season.HH[k].Stop)
        else if Season.HH[k].Stop > StrToIntDef(RouteMax.ValueFromIndex[i], 0) then
          RouteMax.ValueFromIndex[i] := IntToStr(Season.HH[k].Stop);
      end;
    if not AOnlyBlank then
    begin
      MaxRoute := 0;
      RouteMax.Clear;
    end;
    for k := 0 to High(Season.Cards) do
    begin
      if Season.Cards[k].RcptHH = 0 then Continue;
      if AOnlyBlank and (Season.HH[Season.Cards[k].RcptHH].Route <> '') then Continue;
      T := Default(TStopRec);
      T.HHID := Season.Cards[k].RcptHH;
      T.Zip := Trim(Season.Cards[k].Zip);
      SplitStreet(Season.Cards[k].Addr1, T.Number, T.Street);
      T.Name := Season.Cards[k].SortKey;
      T.Lat := Season.Cards[k].Lat;
      T.Lon := Season.Cards[k].Lon;
      T.Located := Season.Cards[k].Located;
      case Season.Cards[k].Delivery of
        DLV_DELIVER, DLV_HOMEBOUND: T.Kind := 'D';
        DLV_PICKUP: T.Kind := 'P';
        DLV_SHIP, DLV_HOLD, DLV_DONATE: T.Kind := 'S';
      else
        Continue; // email cards and group baskets have no route
      end;
      n := Length(Stops);
      SetLength(Stops, n + 1);
      Stops[n] := T;
    end;
    for i := 1 to High(Stops) do
    begin
      T := Stops[i];
      j := i - 1;
      while (j >= 0) and StopBefore(T, Stops[j]) do
      begin
        Stops[j + 1] := Stops[j];
        Dec(j);
      end;
      Stops[j + 1] := T;
    end;

    PickNo := StrToIntDef(RouteMax.Values['P'], 0);
    ShipNo := StrToIntDef(RouteMax.Values['S'], 0);
    Deliv := 0;
    for k := 0 to High(Stops) do
      if Stops[k].Kind = 'D' then Inc(Deliv);

    n := 0;
    for k := 0 to High(Stops) do
      if (Stops[k].Kind = 'D') and Stops[k].Located then Inc(n);
    if AByMap and (Deliv > 0) and (n = 0) then
    begin
      AByMap := False;
      if AOnlyBlank then
        AInfo := 'None of the stops without a route is on the map yet ("Locate addresses" ' +
          'finds them), so '
      else
        AInfo := 'No delivery address is on the map yet ("Locate addresses" finds them), so ';
    end;
    if AByMap and (Deliv > 0) then
    begin
      HaveDepot := DepotLocation(AData, DLat, DLon);
      RS := nil;
      SetLength(RS, Deliv);
      n := 0;
      for k := 0 to High(Stops) do
        if Stops[k].Kind = 'D' then
        begin
          RS[n].Ref := k;
          RS[n].Lat := Stops[k].Lat;
          RS[n].Lon := Stops[k].Lon;
          RS[n].Located := Stops[k].Located;
          RS[n].Zip := Stops[k].Zip;
          RS[n].Street := Stops[k].Street;
          RS[n].Number := Stops[k].Number;
          Inc(n);
        end;
      Plan := PlanRoutes(RS, DLat, DLon, HaveDepot, AStopsPerRoute);
      for i := 0 to High(RS) do
      begin
        Stops[RS[i].Ref].NewRoute := 'R' + IntToStr(MaxRoute + RS[i].Route + 1);
        Stops[RS[i].Ref].NewStop := RS[i].Order;
      end;
      AInfo := Plural(Plan.Routes, 'delivery route', 'delivery routes') + ' planned by map, ' +
        DrivingDistanceText(AData, Plan.TotalKm) + ' of driving in all';
      if not HaveDepot then
        AInfo := AInfo + ' (starting from the middle of town: the synagogue''s address is not located)';
      AInfo := AInfo + '.';
      if Plan.Unlocated > 0 then
        if Plan.Unlocated = 1 then
          AInfo := AInfo + ' 1 stop has no map location and was placed by street and ZIP code.'
        else
          AInfo := AInfo + sb([' ', Plan.Unlocated, ' stops have no map location and were ',
            'placed by street and ZIP code.']);
    end
    else
    begin
      RouteNo := MaxRoute;
      StopNo := AStopsPerRoute; // forces a new route for the first stop
      for k := 0 to High(Stops) do
        if Stops[k].Kind = 'D' then
        begin
          if StopNo >= AStopsPerRoute then
          begin
            Inc(RouteNo);
            StopNo := 0;
          end;
          Inc(StopNo);
          Stops[k].NewRoute := 'R' + IntToStr(RouteNo);
          Stops[k].NewStop := StopNo;
        end;
      if Deliv > 0 then
        AInfo := AInfo + Plural(RouteNo - MaxRoute, 'delivery route was', 'delivery routes were') +
          ' numbered by ZIP code and street.';
    end;
    for k := 0 to High(Stops) do
      case Stops[k].Kind of
        'P':
          begin
            Inc(PickNo);
            Stops[k].NewRoute := 'P';
            Stops[k].NewStop := PickNo;
          end;
        'S':
          begin
            Inc(ShipNo);
            Stops[k].NewRoute := 'S';
            Stops[k].NewStop := ShipNo;
          end;
      end;

    H := AData.Table(tbHousehold);
    AData.BeginBulk;
    try
      for k := 0 to High(Stops) do
        if AData.LocateID(tbHousehold, Stops[k].HHID) then
          if (H.FieldByName('ROUTE').AsString <> Stops[k].NewRoute) or
            (H.FieldByName('STOPNO').AsInteger <> Stops[k].NewStop) then
          begin
            H.Edit;
            H.FieldByName('ROUTE').AsString := Stops[k].NewRoute;
            H.FieldByName('STOPNO').AsInteger := Stops[k].NewStop;
            H.Post;
            Inc(Result);
          end;
    finally
      AData.EndBulk;
    end;
    if Result > 0 then
      AData.LogChange(tbHousehold, 0, sb(['Routes numbered: ', Result,
        ' households, ', AStopsPerRoute, ' stops per route. ', AInfo]));
  finally
    RouteMax.Free;
    Season.Free;
  end;
end;

{ ---------------------------------------------------------------------------
  Routes
  --------------------------------------------------------------------------- }

function DrivingDistanceText(AData: TManotData; AKmStraight: Double): String;
var
  km: Double;
begin
  km := AKmStraight * DRIVING_FACTOR;
  if AData.GetBool('MILES') then
    Result := 'about ' + FormatFloat('0.0', km / KM_PER_MILE) + ' mi'
  else
    Result := 'about ' + FormatFloat('0.0', km) + ' km';
end;

end.
