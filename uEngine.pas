{ manot - uEngine.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

{ ==============================================================================
   uEngine

   The "Compute" step: turns one year's explicit orders into the full set of
   gifts, baskets, cards and charges. Pure computation on in-memory records,
   with no database or UI, so it can be tested on its own (tests/).

   1. Group orders are expanded. A gift to a list group (Teachers) becomes one
      gift per member, unless the group gets ONE shared basket (the teachers'
      lounge), in which case the group itself is the recipient. A gift to the
      "all members" group becomes one gift to every active member household
      except the sender.

   2. Gifts are de-duplicated into sender -> recipient edges: a recipient
      reached by the same sender twice (directly and through a group) gets
      one card line.

   3. Reciprocity. If X sends to A, A has RECIPROC set and A does not already
      send to X, a reciprocal gift A -> X is added. One pass is enough: a new
      gift A -> X could only make X reciprocate back to A, and X -> A already
      exists, so nothing cascades. Gifts that reached A only through a group
      trigger reciprocity only when GroupTriggersReciprocity is on (default:
      on). Candidates are taken in first-come order (the triggering order's
      entry time); once A's reciprocal total would pass RECIPCAP (0 = no cap)
      the rest are either held for the committee to contact A (policy 'C',
      default) or dropped (policy 'D').

   4. Baskets and money. One basket per distinct recipient household (and
      per one-basket group), excluding recipients whose card goes by email
      only. Revenue is what senders are charged; cost is baskets x basket
      cost. Shipping is treated as a pass-through: the fee charged to an away
      member who asked for their basket to be shipped equals its cost.
============================================================================== }

unit uEngine;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, uMUtils;

const
  SRC_EXPLICIT = 'E';
  SRC_RECIPROCAL = 'R';
  SRC_GROUP = 'G';

  ST_OK = ' ';
  ST_CONTACT = 'C';   // over the reciprocity cap: committee contacts the member
  ST_DROPPED = 'X';   // over the cap and dropped, or cancelled

  GROUP_ALL = 'A';    // computed: every active member household
  GROUP_LIST = 'L';   // explicit member list (GRPMEMB)

  AWAY_LOCAL = ' ';
  AWAY_SHIP = 'S';
  AWAY_DONATE = 'D';
  AWAY_HOLD = 'H';
  AWAY_CARDONLY = 'C';

type
  TEngHousehold = record
    ID: Integer;
    Name: String;
    MemberType: char;     // 'M' member, 'N' non-member, 'S' staff
    Status: char;         // 'A' active, 'D' deceased, 'M' moved, 'L' in mourning
    Reciproc: Boolean;
    RecipCap: currency;   // 0 = no cap
    AwayAction: char;     // AWAY_* on Purim day
  end;

  TEngGroup = record
    ID: Integer;
    Name: String;
    Kind: char;
    Price: currency;
    OneBasket: Boolean;
    Members: TIntArray;
  end;

  TEngOrder = record
    ID: Integer;
    SenderID: Integer;    // household, or 0 when a group sends
    SendGroupID: Integer;
    RcptHHID: Integer;
    RcptGroupID: Integer;
    Source: char;
    Status: char;
    Price: currency;
    ShipFee: currency;
    Entered: TDateTime;
  end;
  TEngOrderArray = array of TEngOrder;

  TEngSettings = record
    ReciprocalPrice: currency;
    BasketCost: currency;
    ShipFee: currency;
    GroupTriggersReciprocity: Boolean;
    CapPolicy: char;      // 'C' contact, 'D' drop first-come overflow
  end;

  TEngineInput = record
    Households: array of TEngHousehold;
    Groups: array of TEngGroup;
    Orders: TEngOrderArray; // explicit orders only (Source = 'E'), this year
    Settings: TEngSettings;
  end;

  // One card line: Sender (household or sending group) -> recipient
  // (household, or a one-basket group).
  TGiftEdge = record
    SenderHH: Integer;
    SenderGroup: Integer;
    RcptHH: Integer;
    RcptGroup: Integer;
    Direct: Boolean;      // at least one direct (not group-expanded) gift
    Source: char;         // 'E' explicit/group, 'R' reciprocal
    FirstEntered: TDateTime;
  end;
  TGiftEdgeArray = array of TGiftEdge;

  THouseholdCharge = record
    HHID: Integer;
    Explicit: currency;
    Reciprocal: currency;
    PendingReciprocal: currency; // held for contact, not yet charged
    Shipping: currency;
    GiftsSent: Integer;
    GiftsReceived: Integer;
  end;

  TEngineResult = record
    Computed: TEngOrderArray;    // 'R' and 'G' orders to store
    Edges: TGiftEdgeArray;       // card lines (accepted gifts only)
    Charges: array of THouseholdCharge;
    BasketHouseholds: TIntArray; // recipient households getting a basket
    BasketGroups: TIntArray;     // one-basket groups getting a basket
    CardOnlyHouseholds: TIntArray;
    ShippedHouseholds: TIntArray;
    ExplicitRevenue: currency;
    ReciprocalRevenue: currency;
    PendingRevenue: currency;
    ShippingRevenue: currency;
    BasketCost: currency;
    ShippingCost: currency;
    ContactHouseholds: TIntArray; // over their cap, to be contacted
    Warnings: TStringList;       // caller frees
  end;

function ComputeSeason(const AInput: TEngineInput): TEngineResult;
function FindHouseholdIndex(const AInput: TEngineInput; AID: Integer): Integer;
function ChargeIndex(const R: TEngineResult; AHHID: Integer): Integer;
function TotalRevenue(const R: TEngineResult): currency;
function TotalCost(const R: TEngineResult): currency;
function BasketCount(const R: TEngineResult): Integer;
// Sender display keys of every edge into a recipient, for cards/preview.
function SendersOf(const R: TEngineResult;
  ARcptHH, ARcptGroup: Integer): TGiftEdgeArray;

implementation

function ChargeIndex(const R: TEngineResult; AHHID: Integer): Integer;
var
  k: Integer;
begin
  for k := 0 to High(R.Charges) do if R.Charges[k].HHID = AHHID then Exit(k);
  Result := -1;
end;

function EnsureCharge(var R: TEngineResult; AHHID: Integer): Integer;
begin
  Result := ChargeIndex(R, AHHID);
  if Result >= 0 then Exit;
  SetLength(R.Charges, Length(R.Charges) + 1);
  Result := High(R.Charges);
  FillChar(R.Charges[Result], SizeOf(THouseholdCharge), 0);
  R.Charges[Result].HHID := AHHID;
end;

function FindGroupIndex(const AInput: TEngineInput; AID: Integer): Integer;
var
  k: Integer;
begin
  for k := 0 to High(AInput.Groups) do if AInput.Groups[k].ID = AID then
      Exit(k);
  Result := -1;
end;

function FindHouseholdIndex(const AInput: TEngineInput; AID: Integer): Integer;
var
  k: Integer;
begin
  for k := 0 to High(AInput.Households) do
    if AInput.Households[k].ID = AID then Exit(k);
  Result := -1;
end;

{ A simple open hash of edges keyed by (sender, recipient) so that 500
  households x hundreds of gifts stays fast. Keys pack the four ids. }
type
  TEdgeIndex = record
    Keys: array of String;
    Slots: array of Integer;
    Count: Integer;
  end;

function EdgeKey(ASenderHH, ASenderGroup, ARcptHH, ARcptGroup:
  Integer): String;
begin
  Result := IntToStr(ASenderHH) + '/' + IntToStr(ASenderGroup) +
    '>' + IntToStr(ARcptHH) + '/' + IntToStr(ARcptGroup);
end;

// FNV-1a. The multiplication is meant to wrap around, so range and
// overflow checking are switched off for this one function.
{$PUSH}{$R-}{$Q-}
function HashOf(const s: String; AModulo: Integer): Integer;
var
  h: cardinal;
  k: Integer;
begin
  h := 2166136261;
  for k := 1 to Length(s) do h := (h xor Ord(s[k])) * 16777619;
  Result := integer(h mod cardinal(AModulo));
end;
{$POP}

function BasketCount(const R: TEngineResult): Integer;
begin
  Result := Length(R.BasketHouseholds) + Length(R.BasketGroups);
end;

function EdgeIndexFind(const X: TEdgeIndex; const AKey: String): Integer;
var
  p: Integer;
begin
  p := HashOf(AKey, Length(X.Keys));
  while X.Slots[p] >= 0 do
  begin
    if X.Keys[p] = AKey then Exit(X.Slots[p]);
    p := (p + 1) mod Length(X.Keys);
  end;
  Result := -1;
end;

procedure EdgeIndexInit(var X: TEdgeIndex; ACapacity: Integer);
var
  k: Integer;
begin
  if ACapacity < 64 then ACapacity := 64;
  SetLength(X.Keys, ACapacity * 2);
  SetLength(X.Slots, ACapacity * 2);
  for k := 0 to High(X.Slots) do X.Slots[k] := -1;
  X.Count := 0;
end;

procedure EdgeIndexPut(var X: TEdgeIndex; const AKey: String; AValue: Integer);
var
  p, k: Integer;
  OldKeys: array of String;
  OldSlots: array of Integer;
begin
  // Keep the table at most half full so probes stay short.
  if (X.Count + 1) * 2 > Length(X.Keys) then
  begin
    OldKeys := X.Keys;
    OldSlots := X.Slots;
    EdgeIndexInit(X, Length(OldKeys));
    for k := 0 to High(OldKeys) do if OldSlots[k] >= 0 then
        EdgeIndexPut(X, OldKeys[k], OldSlots[k]);
  end;
  p := HashOf(AKey, Length(X.Keys));
  while (X.Slots[p] >= 0) and (X.Keys[p] <> AKey) do
    p := (p + 1) mod Length(X.Keys);
  if X.Slots[p] < 0 then Inc(X.Count);
  X.Keys[p] := AKey;
  X.Slots[p] := AValue;
end;

function ComputeSeason(const AInput: TEngineInput): TEngineResult;
var
  Index: TEdgeIndex;
  Edges: TGiftEdgeArray;
  k, j, g, hi, e, ci, rIdx: Integer;
  O: TEngOrder;
  NewO: TEngOrder;
  Grp: TEngGroup;
  Key: String;
  Sum: currency;
  Cands: array of record Edge: Integer;
    // index of the triggering edge s -> r
    Recipient: Integer; // r, the reciprocating household
    end;
  Tmp: TGiftEdge;
  Swapped: Boolean;
  RecipSum: array of record HHID: Integer;
    Total: currency;
    end;
  ViaGroupOnly: Boolean;

  function Valid(AHHID: Integer): Boolean;
  var
    X: Integer;
  begin
    X := FindHouseholdIndex(AInput, AHHID);
    Result := (X >= 0) and (AInput.Households[X].Status <> 'D');
  end;

  procedure AddEdge(ASenderHH, ASenderGroup, ARcptHH, ARcptGroup: Integer;
    ADirect: Boolean; ASource: char; AEntered: TDateTime);
  var
    X: Integer;
    K2: String;
  begin
    if (ASenderHH <> 0) and (ASenderHH = ARcptHH) then Exit;
    // never to yourself
    K2 := EdgeKey(ASenderHH, ASenderGroup, ARcptHH, ARcptGroup);
    X := EdgeIndexFind(Index, K2);
    if X >= 0 then
    begin
      if ADirect then Edges[X].Direct := True;
      if AEntered < Edges[X].FirstEntered then
        Edges[X].FirstEntered := AEntered;
      Exit;
    end;
    SetLength(Edges, Length(Edges) + 1);
    X := High(Edges);
    Edges[X].SenderHH := ASenderHH;
    Edges[X].SenderGroup := ASenderGroup;
    Edges[X].RcptHH := ARcptHH;
    Edges[X].RcptGroup := ARcptGroup;
    Edges[X].Direct := ADirect;
    Edges[X].Source := ASource;
    Edges[X].FirstEntered := AEntered;
    EdgeIndexPut(Index, K2, X);
  end;

  function RecipTotalIndex(AHHID: Integer): Integer;
  var
    X: Integer;
  begin
    for X := 0 to High(RecipSum) do if RecipSum[X].HHID = AHHID then Exit(X);
    SetLength(RecipSum, Length(RecipSum) + 1);
    Result := High(RecipSum);
    RecipSum[Result].HHID := AHHID;
    RecipSum[Result].Total := 0;
  end;

begin
  Result := Default(TEngineResult);
  Result.Warnings := TStringList.Create;
  Edges := nil;
  EdgeIndexInit(Index, Length(AInput.Orders) * 4);

  { 1 + 2: explicit and group gifts -> edges; group expansion orders }
  for k := 0 to High(AInput.Orders) do
  begin
    O := AInput.Orders[k];
    if O.Status = ST_DROPPED then Continue;

    if O.SenderID <> 0 then
    begin
      if not Valid(O.SenderID) then
        Result.Warnings.Add(Format('Order %d: sender household %d is missing ' +
          'or marked deceased.', [O.ID, O.SenderID]));
      ci := EnsureCharge(Result, O.SenderID);
      Result.Charges[ci].Explicit :=
        Result.Charges[ci].Explicit + O.Price + O.ShipFee;
      Result.ExplicitRevenue := Result.ExplicitRevenue + O.Price + O.ShipFee;
    end;

    if O.RcptHHID <> 0 then
    begin
      if O.RcptHHID = O.SenderID then
      begin
        Result.Warnings.Add(Format('Order %d sends to the sender''s own ' +
          'household; ignored for cards and baskets.', [O.ID]));
        Continue;
      end;
      if not Valid(O.RcptHHID) then
      begin
        Result.Warnings.Add(Format('Order %d: recipient household %d is ' +
          'missing or marked deceased; no basket.', [O.ID, O.RcptHHID]));
        Continue;
      end;
      hi := FindHouseholdIndex(AInput, O.RcptHHID);
      if AInput.Households[hi].Status = 'L' then
        Result.Warnings.Add(Format('Order %d goes to %s, marked as in ' +
          'mourning: please review.', [O.ID, AInput.Households[hi].Name]));
      AddEdge(O.SenderID, O.SendGroupID, O.RcptHHID, 0, True,
        SRC_EXPLICIT, O.Entered);
    end
    else if O.RcptGroupID <> 0 then
    begin
      g := FindGroupIndex(AInput, O.RcptGroupID);
      if g < 0 then
      begin
        Result.Warnings.Add(Format('Order %d: group %d no longer exists.',
          [O.ID, O.RcptGroupID]));
        Continue;
      end;
      Grp := AInput.Groups[g];
      if Grp.OneBasket then
        AddEdge(O.SenderID, O.SendGroupID, 0, Grp.ID, True, SRC_EXPLICIT, O.Entered)
      else if Grp.Kind = GROUP_ALL then
      begin
        for j := 0 to High(AInput.Households) do with AInput.Households[j] do
            if (MemberType = 'M') and (Status <> 'D') and (Status <> 'M') and
              (ID <> O.SenderID) then
            begin
              AddEdge(O.SenderID, O.SendGroupID, ID, 0, False,
                SRC_GROUP, O.Entered);
              NewO := O;
              NewO.ID := 0;
              NewO.RcptHHID := ID;
              NewO.RcptGroupID := 0;
              NewO.Source := SRC_GROUP;
              NewO.Status := ST_OK;
              NewO.Price := 0;
              NewO.ShipFee := 0;
              SetLength(Result.Computed, Length(Result.Computed) + 1);
              Result.Computed[High(Result.Computed)] := NewO;
            end;
      end
      else
        for j := 0 to High(Grp.Members) do
          if Valid(Grp.Members[j]) and (Grp.Members[j] <> O.SenderID) then
          begin
            AddEdge(O.SenderID, O.SendGroupID, Grp.Members[j], 0, False,
              SRC_GROUP, O.Entered);
            NewO := O;
            NewO.ID := 0;
            NewO.RcptHHID := Grp.Members[j];
            NewO.RcptGroupID := 0;
            NewO.Source := SRC_GROUP;
            NewO.Status := ST_OK;
            NewO.Price := 0;
            NewO.ShipFee := 0;
            SetLength(Result.Computed, Length(Result.Computed) + 1);
            Result.Computed[High(Result.Computed)] := NewO;
          end;
    end;
  end;

  { 3: reciprocity candidates. Taken from the edges as they stand now, so
    reciprocal gifts added below never trigger more (see the unit header). }
  Cands := nil;
  for e := 0 to High(Edges) do
  begin
    if (Edges[e].SenderHH = 0) or (Edges[e].RcptHH = 0) then Continue;
    hi := FindHouseholdIndex(AInput, Edges[e].RcptHH);
    if (hi < 0) or not AInput.Households[hi].Reciproc then Continue;
    if AInput.Households[hi].Status = 'D' then Continue;
    if not Valid(Edges[e].SenderHH) then Continue;
    ViaGroupOnly := not Edges[e].Direct;
    if ViaGroupOnly and not AInput.Settings.GroupTriggersReciprocity then
      Continue;
    Key := EdgeKey(Edges[e].RcptHH, 0, Edges[e].SenderHH, 0);
    if EdgeIndexFind(Index, Key) >= 0 then Continue; // already sends back
    SetLength(Cands, Length(Cands) + 1);
    Cands[High(Cands)].Edge := e;
    Cands[High(Cands)].Recipient := Edges[e].RcptHH;
  end;

  // First-come order: by the triggering gift's entry time (stable sort).
  repeat
    Swapped := False;
    for k := 0 to High(Cands) - 1 do
      if Edges[Cands[k].Edge].FirstEntered >
        Edges[Cands[k + 1].Edge].FirstEntered then
      begin
        j := Cands[k].Edge;
        Cands[k].Edge := Cands[k + 1].Edge;
        Cands[k + 1].Edge := j;
        j := Cands[k].Recipient;
        Cands[k].Recipient := Cands[k + 1].Recipient;
        Cands[k + 1].Recipient := j;
        Swapped := True;
      end;
  until not Swapped;

  RecipSum := nil;
  for k := 0 to High(Cands) do
  begin
    Tmp := Edges[Cands[k].Edge];
    hi := FindHouseholdIndex(AInput, Cands[k].Recipient);
    rIdx := RecipTotalIndex(Cands[k].Recipient);
    NewO := Default(TEngOrder);
    NewO.SenderID := Cands[k].Recipient;
    NewO.RcptHHID := Tmp.SenderHH;
    NewO.Source := SRC_RECIPROCAL;
    NewO.Price := AInput.Settings.ReciprocalPrice;
    NewO.Entered := Tmp.FirstEntered;
    Sum := RecipSum[rIdx].Total + NewO.Price;
    ci := EnsureCharge(Result, Cands[k].Recipient);
    if (AInput.Households[hi].RecipCap > 0) and
      (Sum > AInput.Households[hi].RecipCap) then
    begin
      if AInput.Settings.CapPolicy = 'D' then NewO.Status := ST_DROPPED
      else
      begin
        NewO.Status := ST_CONTACT;
        Result.Charges[ci].PendingReciprocal :=
          Result.Charges[ci].PendingReciprocal + NewO.Price;
        Result.PendingRevenue := Result.PendingRevenue + NewO.Price;
        if not IntArrayContains(Result.ContactHouseholds,
          Cands[k].Recipient) then
          IntArrayAdd(Result.ContactHouseholds, Cands[k].Recipient);
      end;
    end
    else
    begin
      NewO.Status := ST_OK;
      RecipSum[rIdx].Total := Sum;
      Result.Charges[ci].Reciprocal :=
        Result.Charges[ci].Reciprocal + NewO.Price;
      Result.ReciprocalRevenue := Result.ReciprocalRevenue + NewO.Price;
      AddEdge(Cands[k].Recipient, 0, Tmp.SenderHH, 0, True,
        SRC_RECIPROCAL, Tmp.FirstEntered);
    end;
    SetLength(Result.Computed, Length(Result.Computed) + 1);
    Result.Computed[High(Result.Computed)] := NewO;
  end;

  { 4: baskets, cards, money }
  Result.Edges := Edges;
  for e := 0 to High(Edges) do
  begin
    if Edges[e].SenderHH <> 0 then
    begin
      ci := EnsureCharge(Result, Edges[e].SenderHH);
      Inc(Result.Charges[ci].GiftsSent);
    end;
    if Edges[e].RcptHH <> 0 then
    begin
      ci := EnsureCharge(Result, Edges[e].RcptHH);
      Inc(Result.Charges[ci].GiftsReceived);
      hi := FindHouseholdIndex(AInput, Edges[e].RcptHH);
      if (hi >= 0) and (AInput.Households[hi].AwayAction = AWAY_CARDONLY) then
      begin
        if not IntArrayContains(Result.CardOnlyHouseholds,
          Edges[e].RcptHH) then
          IntArrayAdd(Result.CardOnlyHouseholds, Edges[e].RcptHH);
      end
      else if not IntArrayContains(Result.BasketHouseholds,
        Edges[e].RcptHH) then
      begin
        IntArrayAdd(Result.BasketHouseholds, Edges[e].RcptHH);
        if (hi >= 0) and (AInput.Households[hi].AwayAction = AWAY_SHIP) then
        begin
          IntArrayAdd(Result.ShippedHouseholds, Edges[e].RcptHH);
          Result.Charges[ci].Shipping :=
            Result.Charges[ci].Shipping + AInput.Settings.ShipFee;
          Result.ShippingRevenue :=
            Result.ShippingRevenue + AInput.Settings.ShipFee;
          Result.ShippingCost := Result.ShippingCost + AInput.Settings.ShipFee;
        end;
      end;
    end
    else if (Edges[e].RcptGroup <> 0) and not
      IntArrayContains(Result.BasketGroups, Edges[e].RcptGroup) then
      IntArrayAdd(Result.BasketGroups, Edges[e].RcptGroup);
  end;
  Result.BasketCost := BasketCount(Result) * AInput.Settings.BasketCost;
end;

function SendersOf(const R: TEngineResult;
  ARcptHH, ARcptGroup: Integer): TGiftEdgeArray;
var
  e: Integer;
begin
  Result := nil;
  for e := 0 to High(R.Edges) do
    if (R.Edges[e].RcptHH = ARcptHH) and (R.Edges[e].RcptGroup = ARcptGroup) then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := R.Edges[e];
    end;
end;

function TotalCost(const R: TEngineResult): currency;
begin
  Result := R.BasketCost + R.ShippingCost;
end;

function TotalRevenue(const R: TEngineResult): currency;
begin
  Result := R.ExplicitRevenue + R.ReciprocalRevenue + R.ShippingRevenue;
end;

end.
