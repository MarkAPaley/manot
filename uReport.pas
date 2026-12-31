{ manot - uReport.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

{ ==============================================================================
   uReport

   The Compute report as plain text: gifts, baskets, money, households over
   their reciprocity cap, members away at Purim, warnings, and the three
   biggest cards (the worst case for card layout).

   Kept out of the window code so the console tests can check it, and so the
   season's master record (phase 3) can include exactly the same text.

   Columns are padded by CHARACTERS (not bytes, which is what Format's %-50s
   does), so a Hebrew name never splits a UTF-8 sequence or misaligns the
   columns after it.
============================================================================== }

unit uReport;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, uData, uEngine;

// AData must be open; R is the result of ComputeSeason for its working year.
procedure BuildComputeReport(AData: TManotData; const R: TEngineResult;
  ALines: TStrings);

// Pads/cuts s to exactly AWidth characters (UTF-8 aware).
function PadChars(const s: String; AWidth: Integer): String;
function PadLeftChars(const s: String; AWidth: Integer): String;

implementation

uses
  Math, LazUTF8, Dbf, uDBF, uHebCal, uMUtils, uNames;

const
  LRM = #$E2#$80#$8E; // U+200E LEFT-TO-RIGHT MARK

// Hebrew text followed by digits or punctuation would pull them into its
// right-to-left run; marks on both sides keep it in its place.
function Isolate(const s: String): String;
begin
  if ContainsHebrew(s) then Result := LRM + s + LRM else Result := s;
end;

// Characters that take up a column: UTF-8 length less the zero-width
// direction marks.
function VisibleLength(const s: String): Integer;
var
  p: Integer;
begin
  Result := UTF8Length(s);
  p := Pos(LRM, s);
  while p > 0 do
  begin
    Dec(Result);
    p := Pos(LRM, s, p + Length(LRM));
  end;
end;

procedure BuildComputeReport(AData: TManotData; const R: TEngineResult;
  ALines: TStrings);
var
  Sym, Line, Descr, Zip: String;
  Names, CardNames: TStringArray;
  k, j, n, Explicit, MaxSenders, MinSenders, Spares: Integer;
  Senders: TGiftEdgeArray;
  TopCards: array of record HH, Count: Integer;
    end;
  Purim: TDateTime;
  Addrs: TAddrArray;
  Held: currency;
  Groups: TStringList;

  function NameOf(AHHID: Integer): String;
  begin
    if (AHHID > 0) and (AHHID <= High(Names)) and (Names[AHHID] <> '') then
      Result := Isolate(Names[AHHID]) + ' ' + MemberIDTag(AHHID)
    else
      Result := '(household ' + IntToStr(AHHID) + ')';
  end;

  procedure Money(const ACaption: String; AValue: currency;
  const ANote: String = '');
  begin
    ALines.Add('  ' + PadChars(ACaption, 26) +
      PadLeftChars(MoneyStr(AValue, Sym), 14) + ANote);
  end;

  procedure Count(const ACaption: String; AValue: Integer;
  const ANote: String = '');
  begin
    ALines.Add('  ' + PadChars(ACaption, 36) +
      PadLeftChars(IntToStr(AValue), 6) + ANote);
  end;

begin
  ALines.BeginUpdate;
  Groups := TStringList.Create;
  try
    ALines.Clear;
    Sym := AData.CurrencySymbol;
    Purim := AData.PurimDay;
    Names := AData.HouseholdNames;
    CardNames := AData.CardNames;
    with AData.OpenReader(tbGroups) do try
      while not EOF do
      begin
        Groups.Values[FieldByName('ID').AsString] :=
          FieldByName('NAME').AsString;
        Next;
      end;
    finally
      Free;
    end;

    ALines.Add(Format('%s - Mishloach Manot %d',
      [AData.GetSetting('SYNAGOGUE'), AData.Year]));
    ALines.Add(Format('Purim: %s (%s).  Computed %s by %s.',
      [FormatDateTime('dddd d mmmm yyyy', Purim), HebrewDateStr(Purim),
      FormatDateTime('yyyy-mm-dd hh:nn', Now), AData.User]));
    if AData.Stage < stOrdersClosed then
      ALines.Add('NOTE: orders are still open, so these figures are provisional.');
    // manot comes without warranty (GPL v2): the people who charge members
    // should check the sums themselves (PRIVACY.md, "Accuracy of the figures").
    ALines.Add('CHECK THE FIGURES: they are worked out from what was entered, and manot comes ' + 'without warranty.');
    ALines.Add('Check each household''s total, payments and balance before charging anyone ' + 'or reporting the results.');
    ALines.Add('');

    Explicit := 0;
    for k := 0 to High(R.Edges) do if R.Edges[k].Source <> SRC_RECIPROCAL then
        Inc(Explicit);
    ALines.Add('GIFTS (card lines: one per sender per recipient)');
    Count('From orders and groups', Explicit);
    Count('Reciprocal, accepted', Length(R.Edges) - Explicit);
    Count('Total card lines', Length(R.Edges));
    Money('Reciprocal held over caps', R.PendingRevenue,
      '  (not yet charged)');
    ALines.Add('');

    Spares := StrToIntDef(AData.GetSetting('SPAREPCT'), 0);
    ALines.Add('BASKETS');
    Count('Households receiving a basket', Length(R.BasketHouseholds));
    Count('One-basket groups', Length(R.BasketGroups));
    Count('Total baskets', BasketCount(R),
      Format('   + %d%% spares = %d to make',
      [Spares, BasketCount(R) + Ceil(BasketCount(R) * Spares / 100)]));
    Count('Card only (away, card by email)', Length(R.CardOnlyHouseholds));
    Count('To be shipped', Length(R.ShippedHouseholds));
    ALines.Add('');

    ALines.Add('MONEY');
    Money('Orders and groups', R.ExplicitRevenue);
    Money('Reciprocal gifts', R.ReciprocalRevenue);
    Money('Shipping fees', R.ShippingRevenue);
    Money('Revenue', TotalRevenue(R));
    Money('Basket cost', R.BasketCost);
    Money('Shipping cost', R.ShippingCost);
    Money('Net for the synagogue', TotalRevenue(R) - TotalCost(R));
    ALines.Add('');

    if Length(R.ContactHouseholds) > 0 then
    begin
      ALines.Add(Format('OVER THEIR RECIPROCITY CAP - please contact (%d)',
        [Length(R.ContactHouseholds)]));
      for k := 0 to High(R.ContactHouseholds) do
      begin
        j := ChargeIndex(R, R.ContactHouseholds[k]);
        if j >= 0 then Held := R.Charges[j].PendingReciprocal else Held := 0;
        ALines.Add('  ' + PadChars(NameOf(R.ContactHouseholds[k]), 50) +
          '  ' + MoneyStr(Held, Sym) + ' more would be needed');
      end;
      ALines.Add('');
    end;

    if (Length(R.CardOnlyHouseholds) > 0) or
      (Length(R.ShippedHouseholds) > 0) then
    begin
      Addrs := AData.LoadAddresses;
      ALines.Add('AWAY AT PURIM');
      for k := 0 to High(R.ShippedHouseholds) do
      begin
        PickEffectiveAddress(Addrs, R.ShippedHouseholds[k], Purim, Zip, Descr);
        ALines.Add('  ship       ' +
          PadChars(NameOf(R.ShippedHouseholds[k]), 50) + ' ' + Descr);
      end;
      for k := 0 to High(R.CardOnlyHouseholds) do
      begin
        PickEffectiveAddress(Addrs, R.CardOnlyHouseholds[k],
          Purim, Zip, Descr);
        ALines.Add('  card only  ' +
          PadChars(NameOf(R.CardOnlyHouseholds[k]), 50) + ' ' + Descr);
      end;
      ALines.Add('');
    end;

    if Assigned(R.Warnings) and (R.Warnings.Count > 0) then
    begin
      ALines.Add(Format('PLEASE REVIEW (%d)', [R.Warnings.Count]));
      for k := 0 to R.Warnings.Count - 1 do ALines.Add('  ' + R.Warnings[k]);
      ALines.Add('');
    end;

    // The biggest cards: the worst case for card layout.
    TopCards := nil;
    MaxSenders := 0;
    MinSenders := MaxInt;
    for k := 0 to High(R.BasketHouseholds) do
    begin
      n := Length(SendersOf(R, R.BasketHouseholds[k], 0));
      if n > MaxSenders then MaxSenders := n;
      if n < MinSenders then MinSenders := n;
      j := Length(TopCards);
      SetLength(TopCards, j + 1);
      TopCards[j].HH := R.BasketHouseholds[k];
      TopCards[j].Count := n;
      while (j > 0) and (TopCards[j - 1].Count < TopCards[j].Count) do
      begin
        n := TopCards[j - 1].HH; TopCards[j - 1].HH := TopCards[j].HH;
        TopCards[j].HH := n;
        n := TopCards[j - 1].Count; TopCards[j - 1].Count := TopCards[j].Count;
        TopCards[j].Count := n;
        Dec(j);
      end;
    end;
    if Length(TopCards) > 0 then
    begin
      ALines.Add(Format(
        'CARDS: from %d to %d names per card. The three biggest:',
        [MinSenders, MaxSenders]));
      for k := 0 to Min(2, High(TopCards)) do
      begin
        ALines.Add(Format('  For %s (%d names):',
          [NameOf(TopCards[k].HH), TopCards[k].Count]));
        Senders := SendersOf(R, TopCards[k].HH, 0);
        Line := '    ';
        for j := 0 to High(Senders) do
        begin
          if j > 0 then sb(Line, ' · ');
          if (Senders[j].SenderHH > 0) and
            (Senders[j].SenderHH <= High(CardNames)) then
            sb(Line, Isolate(CardNames[Senders[j].SenderHH]))
          else
            sb(Line, Groups.Values[IntToStr(Senders[j].SenderGroup)]);
          if VisibleLength(Line) > 110 then
          begin
            ALines.Add(Line);
            Line := '    ';
          end;
        end;
        if Trim(Line) <> '' then ALines.Add(Line);
      end;
    end;
    // A line whose first letter is Hebrew would be laid out right-to-left
    // as a whole; a LEFT-TO-RIGHT MARK at the start keeps the columns.
    for k := 0 to ALines.Count - 1 do if ContainsHebrew(ALines[k]) then
        ALines[k] := LRM + ALines[k];
  finally
    Groups.Free;
    ALines.EndUpdate;
  end;
end;

function PadChars(const s: String; AWidth: Integer): String;
var
  n: Integer;
begin
  n := VisibleLength(s);
  if n >= AWidth then Result := s
  else
    Result := s + StringOfChar(' ', AWidth - n);
end;

function PadLeftChars(const s: String; AWidth: Integer): String;
var
  n: Integer;
begin
  n := VisibleLength(s);
  if n >= AWidth then Result := s
  else Result := StringOfChar(' ', AWidth - n) + s;
end;

end.
