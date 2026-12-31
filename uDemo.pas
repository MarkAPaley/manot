{ manot - uDemo.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

{ ==============================================================================
   uDemo

   Fills an EMPTY data folder with a fictional sample congregation, for testing,
   training and screenshots. Every name, address, email and phone number is
   invented (emails use the reserved example.org domain, phones the 555-01xx
   range). The same seed always gives the same congregation.

   It deliberately includes the cases manot has to get right:
   * Rosenbaum, Rosenberg and Rosenfeld living on the same street; Cohen,
     Kohen and כהן; Schwartz and Shvarts; and Ichabod Ferguson.
   * Hebrew-script households and mixed Hebrew/English card names.
   * Snowbirds with a winter address (some ask for their basket to be
     shipped), students with a college address, a few households marked
     deceased, moved away or in mourning.
   * Staff and clergy as non-member households in groups; a one-basket group
     (the office) and a sending group (the Sisterhood).
   * Orders entered over several weeks, "send to everyone" buyers, group
     orders, reciprocators with and without caps, and payments ranging from
     paid in full to nothing yet.
============================================================================== }

unit uDemo;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, uData;

// AHouseholds member households (staff are added on top). Raises if the
// data folder already has households.
procedure GenerateDemoData(AData: TManotData; AHouseholds: Integer = 300;
  ASeed: Integer = 5787);

implementation

uses
  DateUtils, Math, uDBF, uEngine, uMUtils, uSeason, uPrint;

const
  SURNAMES: array[0..63] of String = (
    'Abrams', 'Adler', 'Applebaum', 'Baron', 'Berger', 'Bernstein', 'Blum',
    'Brenner', 'Cantor', 'Cohen', 'Kohen', 'Cohn', 'Diamond', 'Eisen',
    'Epstein', 'Feldman', 'Fine', 'Fishman', 'Frank', 'Friedman', 'Gold',
    'Goldberg', 'Goldstein', 'Gordon', 'Greenberg', 'Gross', 'Halpern',
    'Hirsch', 'Horowitz', 'Jacobs', 'Kaplan', 'Katz', 'Klein', 'Kramer',
    'Landau', 'Levi', 'Levy', 'Lieberman', 'Marcus', 'Meyer', 'Mizrahi',
    'Moskowitz', 'Moskovitz', 'Nadler', 'Peretz', 'Perlman', 'Reich', 'Rosen',
    'Roth', 'Rubin', 'Sachs', 'Schwartz', 'Shvarts', 'Segal', 'Siegel',
    'Shapiro', 'Silver', 'Singer', 'Stein', 'Stern', 'Strauss', 'Weiss',
    'Weinberg', 'Zucker');
  HEB_SURNAMES: array[0..7] of String =
    ('כהן', 'לוי', 'מזרחי', 'פרץ', 'ביטון',
    'אברהם', 'פרידמן', 'שפירא');
  MEN: array[0..17] of String = ('David', 'Michael', 'Daniel', 'Benjamin',
    'Jonathan', 'Samuel', 'Joseph', 'Aaron', 'Ari', 'Eli', 'Noah', 'Adam',
    'Robert', 'William', 'Isaac', 'Avi', 'Moshe', 'Jacob');
  WOMEN: array[0..17] of String = ('Sarah', 'Rachel', 'Leah', 'Miriam',
    'Rebecca', 'Hannah', 'Esther', 'Naomi', 'Dina', 'Tova', 'Ruth', 'Rivka',
    'Susan', 'Deborah', 'Judith', 'Yael', 'Chaya', 'Elizabeth');
  HEB_MEN: array[0..3] of String =
    ('יעקב', 'משה', 'דוד', 'יוסף');
  HEB_WOMEN: array[0..3] of String =
    ('שרה', 'רחל', 'לאה', 'מרים');
  KID_NAMES: array[0..11] of String =
    ('Ella', 'Max', 'Lily', 'Ethan', 'Maya', 'Noam', 'Talia',
    'Gabe', 'Shira', 'Eitan', 'Ava', 'Zev');
  STREETS: array[0..9] of String =
    ('Maple Ave', 'Oak St', 'Elm St', 'Cedar Ln', 'Birch Rd',
    'Willow Way', 'Chestnut St', 'Hillcrest Dr', 'Park Pl', 'Sycamore Ct');
  PETS: array[0..5] of String =
    ('our dog Biscuit', 'Latke the cat', 'our goldfish',
    'all our pets', 'Rugelach the dog', 'the bunnies');
  WINTER: array[0..3] of String =
    ('Boca Raton|FL|33431', 'Delray Beach|FL|33445',
    'Scottsdale|AZ|85251', 'Palm Springs|CA|92262');
  COLLEGES: array[0..3] of String = ('Ann Arbor|MI|48109', 'Madison|WI|53706',
    'Ithaca|NY|14853', 'Waltham|MA|02453');

{ The demo's own random numbers. The RTL's Random is not stable across
  compilers (FPC 3.2 uses a Mersenne Twister, 3.3 Xoshiro128**), so the same
  seed made different households on each. SplitMix64 is pure 64-bit integer
  arithmetic, so a seed gives the same congregation on any compiler and
  platform. Keep to one Rnd call per statement: FPC does not promise the
  order in which the operands of an expression, or the arguments of a call,
  are evaluated. }
var
  RngState: QWord;

{$push}{$Q-}{$R-}
function RngNext: QWord;
var
  z: QWord;
begin
  RngState := RngState + QWord($9E3779B97F4A7C15);
  z := RngState;
  z := (z xor (z shr 30)) * QWord($BF58476D1CE4E5B9);
  z := (z xor (z shr 27)) * QWord($94D049BB133111EB);
  Result := z xor (z shr 31);
end;

// 0 .. N-1 (N > 0).
function Rnd(N: Integer): Integer;
begin
  Result := integer(((RngNext shr 32) * QWord(N)) shr 32);
end;

// 0 <= x < 1.
function RndFloat: double;
begin
  Result := (RngNext shr 11) * (1.0 / 9007199254740992.0);
end;

procedure SeedRng(ASeed: Integer);
begin
  RngState := QWord(int64(ASeed));
end;
{$pop}

procedure AddAddress(AData: TManotData; AHHID: Integer; AType: char;
  const AAddr1, ACity, AState, AZip, AFrom, ATo: String; AForDeliv: Boolean);
var
  A: TAccessDbf;
begin
  A := AData.Table(tbAddresses);
  A.Append;
  A.FieldByName('ID').AsInteger := AData.AllocID(tbAddresses);
  A.FieldByName('HHID').AsInteger := AHHID;
  A.FieldByName('ADDRTYPE').AsString := AType;
  AData.SetStr(A.FieldByName('ADDR1'), AAddr1);
  AData.SetStr(A.FieldByName('CITY'), ACity);
  AData.SetStr(A.FieldByName('STATE'), AState);
  AData.SetStr(A.FieldByName('ZIP'), AZip);
  A.FieldByName('COUNTRY').AsString := 'USA';
  A.FieldByName('FROMMMDD').AsString := AFrom;
  A.FieldByName('TOMMDD').AsString := ATo;
  A.FieldByName('FORBILL').AsBoolean := AType = 'H';
  A.FieldByName('FORDELIV').AsBoolean := AForDeliv;
  A.Post;
end;

procedure AddGroup(AData: TManotData; AID: Integer; const AName: String;
  AKind: char; APrice: currency; AOneBasket, ACanSend: Boolean);
var
  G: TAccessDbf;
begin
  G := AData.Table(tbGroups);
  if G.Locate('ID', AID, []) then G.Edit else G.Append;
  G.FieldByName('ID').AsInteger := AID;
  AData.SetStr(G.FieldByName('NAME'), AName);
  G.FieldByName('KIND').AsString := AKind;
  G.FieldByName('PRICE').AsFloat := APrice;
  G.FieldByName('ONEBASKET').AsBoolean := AOneBasket;
  G.FieldByName('CANSEND').AsBoolean := ACanSend;
  G.Post;
end;

procedure AddMember(AData: TManotData; AGroup, AHHID: Integer);
var
  M: TAccessDbf;
begin
  M := AData.Table(tbGrpMemb);
  M.Append;
  M.FieldByName('GROUPID').AsInteger := AGroup;
  M.FieldByName('HHID').AsInteger := AHHID;
  M.Post;
end;

procedure AddPerson(AData: TManotData; AHHID: Integer;
  const AFirst, ALast, ARole, AEmail: String);
var
  P: TAccessDbf;
begin
  P := AData.Table(tbPeople);
  P.Append;
  P.FieldByName('ID').AsInteger := AData.AllocID(tbPeople);
  P.FieldByName('HHID').AsInteger := AHHID;
  AData.SetStr(P.FieldByName('FIRSTNAME'), AFirst);
  AData.SetStr(P.FieldByName('LASTNAME'), ALast);
  P.FieldByName('ROLE').AsString := ARole;
  AData.SetStr(P.FieldByName('EMAIL'), AEmail);
  P.Post;
end;

function Pick(const A: array of String): String;
begin
  Result := A[Rnd(Length(A))];
end;

procedure SplitCity(const s: String; out ACity, AState, AZip: String);
var
  L: TStringList;
  LOwner: specialize TOwned<TStringList>;
begin
  L := LOwner.Own(TStringList.Create);
  L.Delimiter := '|';
  L.StrictDelimiter := True;
  L.DelimitedText := s;
  ACity := L[0];
  AState := L[1];
  AZip := L[2];
end;

const
  // the fictional town: Temple Way in the middle, the ten demo streets on a grid
  DEMO_LAT = 40.7015;
  DEMO_LON = -74.3218;

// Map positions for the demo town's addresses (GEOSTAT D), so route
// planning can be tried without the internet. Real addresses are found
// with the Census geocoder (uGeo); these are invented and would not be.
procedure AssignDemoLocations(AData: TManotData);
var
  A: TAccessDbf;
  Number, k, si: Integer;
  Street: String;
  t, Lat, Lon: double;
begin
  AData.SetSetting('DEPOTADDR', '1 Temple Way, Springfield, NJ 07001');
  AData.SetSetting('DEPOTLOC', CssNum6(DEMO_LAT) + ',' +
    CssNum6(DEMO_LON) + ',' + AddressGeoKey(
    '1 Temple Way, Springfield, NJ 07001', '', '', '', '', ''), 0);
  A := AData.Table(tbAddresses);
  A.First;
  while not A.EOF do
  begin
    if (A.FieldByName('CITY').AsString = 'Springfield') and
      (A.FieldByName('STATE').AsString = 'NJ') then
    begin
      SplitStreet(A.FieldByName('ADDR1').AsString, Number, Street);
      si := -1;
      for k := 0 to High(STREETS) do if UpperCase(STREETS[k]) = Street then
          si := k;
      t := Max(0, Min(1, (Number - 10) / 900));
      if si < 0 then
      begin
        Lat := DEMO_LAT;      // Temple Way
        Lon := DEMO_LON + 0.0004 * Number;
      end
      else if si mod 2 = 0 then
      begin
        // east-west streets, 500 m apart; odd numbers on the north side
        Lat := DEMO_LAT + ((si div 2) - 2) * 0.0045 + (Number mod 2) * 0.00012;
        Lon := DEMO_LON - 0.02 + 0.04 * t;
      end
      else
      begin
        // north-south streets
        Lon := DEMO_LON + ((si div 2) - 2) * 0.006 + 0.003 +
          (Number mod 2) * 0.00015;
        Lat := DEMO_LAT - 0.015 + 0.03 * t;
      end;
      A.Edit;
      A.FieldByName('LAT').AsFloat := Lat;
      A.FieldByName('LON').AsFloat := Lon;
      A.FieldByName('GEOSTAT').AsString := 'D';
      A.FieldByName('GEOKEY').AsString :=
        AddressGeoKey(A.FieldByName('ADDR1').AsString,
        A.FieldByName('ADDR2').AsString, A.FieldByName('CITY').AsString,
        A.FieldByName('STATE').AsString, A.FieldByName('ZIP').AsString,
        A.FieldByName('COUNTRY').AsString);
      A.Post;
    end;
    A.Next;
  end;
end;

procedure GenerateDemoData(AData: TManotData; AHouseholds: Integer;
  ASeed: Integer);
var
  H: TAccessDbf;
  Members, Staff, Senders: TIntArray;
  i, k, N, r, HHID, Kids, Target: Integer;
  Last, First1, First2, Legal, Donated, Email, Street, City,
  State, Zip: String;
  Hebrew: Boolean;
  Owed: array of currency;
  SeasonStart, Entered: TDateTime;
  Pay: currency;
  Purim: TDateTime;
  B: TAccessDbf;

  procedure SetHH(const AField, AValue: String);
  begin
    AData.SetStr(H.FieldByName(AField), AValue);
  end;

  function NewHousehold(const ALegal, ADonated, AEmail, APhone: String;
    AType: char): Integer;
  begin
    H.Append;
    Result := AData.AllocID(tbHousehold);
    H.FieldByName('ID').AsInteger := Result;
    H.FieldByName('MEMBERTYPE').AsString := AType;
    SetHH('LEGALNAME', ALegal);
    SetHH('DONATEDBY', ADonated);
    SetHH('EMAIL', AEmail);
    SetHH('PHONE', APhone);
    H.FieldByName('STATUS').AsString := 'A';
    H.FieldByName('DELIVMODE').AsString := 'D';
    H.Post;
  end;

begin
  if AData.Table(tbHousehold).RecordCount > 0 then
    raise Exception.Create(
      'Demo data can only be generated into an empty data folder.');
  SeedRng(ASeed);
  H := AData.Table(tbHousehold);
  Members := nil;
  Staff := nil;
  Purim := AData.PurimDay;
  SeasonStart := Purim - 60;

  AData.BeginBulk;
  try
    AData.SetSetting('SYNAGOGUE',
      'Congregation Beth Demo (fictional sample data)');
    AData.SetSetting('DELIVZIPS', '0700');
    AData.SetSetting('PRICEEACH', '5.00');
    AData.SetSetting('RECIPPRICE', '5.00');
    AData.SetSetting('BASKETCOST', '12.00');

    { --- member households --- }
    for i := 1 to AHouseholds do
    begin
      Hebrew := (Rnd(100) < 6) and (i > 4);
      if i = 1 then Last := 'Rosenbaum'
      else if i = 2 then Last := 'Rosenberg'
      else if i = 3 then Last := 'Rosenfeld'
      else if i = 4 then Last := 'Ferguson'
      else if Hebrew then Last := Pick(HEB_SURNAMES)
      else Last := Pick(SURNAMES);
      if Hebrew then
      begin
        First1 := Pick(HEB_MEN);
        First2 := Pick(HEB_WOMEN);
      end
      else if i = 4 then
      begin
        First1 := 'Ichabod';
        First2 := 'Rose';
      end
      else
      begin
        First1 := Pick(MEN);
        First2 := Pick(WOMEN);
      end;

      N := Rnd(100);
      if Hebrew then Legal := Last + ', ' + First1 + ' ו' + First2
      else if N < 70 then Legal := Last + ', ' + First1 + ' & ' + First2
      else if N < 85 then Legal := Last + ', ' + First1
      else
        Legal := Last + ', ' + First2;

      N := Rnd(100);
      if Hebrew then Donated := 'משפחת ' + Last
      else if N < 40 then Donated := 'The ' + Last + ' Family'
      else if N < 55 then Donated := 'The ' + Last + 's and ' + Pick(PETS)
      else if N < 65 then Donated :=
          'The ' + Last + ' Family · משפחת ' + Last
      else if N < 80 then Donated := First1 + ' & ' + First2 + ' ' + Last
      else
        Donated := '';
      if i = 4 then Donated :=
          'Ichabod Ferguson (formerly "I have forgotten")';

      if Hebrew then Email := 'family' + IntToStr(i) + '@example.org'
      else
        Email := LowerCase(First1 + '.' + Last) + IntToStr(i) + '@example.org';
      HHID := NewHousehold(Legal, Donated, Email,
        Format('(201) 555-01%.2d', [Rnd(100)]), 'M');
      IntArrayAdd(Members, HHID);

      if Hebrew then AddPerson(AData, HHID, First1, Last, 'A', Email)
      else
      begin
        AddPerson(AData, HHID, First1, Last, 'A', Email);
        if Pos('&', Legal) > 0 then
          AddPerson(AData, HHID, First2, Last, 'A', '');
      end;
      Kids := 0;
      if Rnd(100) < 50 then Kids := 1 + Rnd(3);
      for k := 1 to Kids do
        AddPerson(AData, HHID, Pick(KID_NAMES), Last, 'C', '');

      if i <= 3 then Street := '1' + IntToStr(i) + ' Maple Ave'
      else
      begin
        r := 10 + Rnd(900);
        Street := IntToStr(r) + ' ' + Pick(STREETS);
      end;
      AddAddress(AData, HHID, 'H', Street, 'Springfield', 'NJ',
        '0700' + IntToStr(1 + Rnd(9)), '', '', True);

      // Snowbirds (about 10%).
      if (i > 4) and (Rnd(100) < 10) then
      begin
        SplitCity(Pick(WINTER), City, State, Zip);
        AddAddress(AData, HHID, 'W', IntToStr(100 + Rnd(8000)) + ' Ocean Blvd',
          City, State, Zip, '1201', '0415', True);
        if Rnd(100) < 35 then
        begin
          H.Locate('ID', HHID, []);
          H.Edit;
          H.FieldByName('AWAYPOLICY').AsString := AWAY_SHIP;
          H.Post;
        end;
      end;
      // A student away at college (no delivery there).
      if (Kids > 0) and (Rnd(100) < 12) then
      begin
        SplitCity(Pick(COLLEGES), City, State, Zip);
        AddAddress(AData, HHID, 'C', 'Residence Hall ' + IntToStr(1 + Rnd(20)),
          City, State, Zip, '', '', False);
      end;
    end;

    // A few special statuses and reciprocators.
    H.First;
    while not H.EOF do
    begin
      N := Rnd(1000);
      H.Edit;
      if N < 7 then H.FieldByName('STATUS').AsString := 'D'
      else if N < 17 then H.FieldByName('STATUS').AsString := 'L'
      else if N < 27 then H.FieldByName('STATUS').AsString := 'M';
      case Rnd(100) of
        0..3: H.FieldByName('DIETFLAGS').AsString := 'NF';
        4: H.FieldByName('DIETFLAGS').AsString := 'GF NF';
        5: H.FieldByName('DIETFLAGS').AsString := 'GF';
        6: H.FieldByName('DIETFLAGS').AsString := 'DF';
        7: H.FieldByName('DIETFLAGS').AsString := 'LF';
      end;
      if Rnd(100) < 30 then
      begin
        H.FieldByName('RECIPROC').AsBoolean := True;
        case Rnd(4) of
          0: H.FieldByName('RECIPCAP').AsFloat := 36;
          1: H.FieldByName('RECIPCAP').AsFloat := 54;
          2: H.FieldByName('RECIPCAP').AsFloat := 90;
        end;
      end;
      H.Post;
      H.Next;
    end;

    { --- staff, clergy and groups --- }
    AddGroup(AData, 1, 'Everyone in the congregation', GROUP_ALL,
      360, False, False);
    AddGroup(AData, 2, 'Teachers', GROUP_LIST, 18, False, False);
    AddGroup(AData, 3, 'Office and maintenance staff', GROUP_LIST,
      18, True, False);
    AddGroup(AData, 4, 'Clergy', GROUP_LIST, 18, False, False);
    AddGroup(AData, 5, 'Sisterhood', GROUP_LIST, 0, False, True);
    for i := 1 to 12 do
    begin
      First1 := Pick(WOMEN);
      if Rnd(3) = 0 then First1 := Pick(MEN);
      Last := Pick(SURNAMES);
      HHID := NewHousehold(Last + ', ' + First1 + ' (teacher)',
        'Morah/Moreh ' + First1, LowerCase(First1) + '.teacher' +
        IntToStr(i) + '@example.org', Format('(201) 555-01%.2d',
        [Rnd(100)]), 'S');
      r := 10 + Rnd(900);
      Street := IntToStr(r) + ' ' + Pick(STREETS);
      AddAddress(AData, HHID, 'H', Street,
        'Springfield', 'NJ', '0700' + IntToStr(1 + Rnd(9)), '', '', True);
      AddMember(AData, 2, HHID);
      IntArrayAdd(Staff, HHID);
    end;
    for i := 1 to 4 do
    begin
      HHID := NewHousehold('Office staff member ' + IntToStr(i),
        '', 'office' + IntToStr(i) + '@example.org', '', 'S');
      AddMember(AData, 3, HHID);
    end;
    HHID := NewHousehold('Gold, Rabbi Eliana', 'Rabbi Eliana Gold',
      'rabbi@example.org', '(201) 555-0100', 'S');
    AddAddress(AData, HHID, 'H', '1 Temple Way', 'Springfield',
      'NJ', '07001', '', '', True);
    AddMember(AData, 4, HHID);
    HHID := NewHousehold('Stern, Cantor Avi', 'Cantor Avi Stern',
      'cantor@example.org', '(201) 555-0101', 'S');
    AddAddress(AData, HHID, 'H', '3 Temple Way', 'Springfield',
      'NJ', '07001', '', '', True);
    AddMember(AData, 4, HHID);
    for i := 0 to 24 do AddMember(AData, 5, Members[Rnd(Length(Members))]);

    { --- orders --- }
    SetLength(Owed, Length(Members) + Length(Staff) + 40);
    for i := 0 to High(Owed) do Owed[i] := 0;
    Senders := nil;
    for i := 0 to High(Members) do
    begin
      if Rnd(100) >= 65 then Continue;
      HHID := Members[i];
      IntArrayAdd(Senders, HHID);
      Target := 3 + Rnd(12);
      if Rnd(100) < 15 then Target := Target + 10;
      for k := 1 to Target do
      begin
        N := Members[Rnd(Length(Members))];
        if N = HHID then Continue;
        r := Rnd(45);
        Entered := SeasonStart + r + RndFloat * 0.9;
        AData.AddOrder(HHID, 0, N, 0, 5, '', False, Entered);
        Owed[i] := Owed[i] + 5;
      end;
      r := Rnd(45);
      Entered := SeasonStart + r + RndFloat * 0.9;
      if Rnd(100) < 4 then
      begin
        AData.AddOrder(HHID, 0, 0, 1, 360, '', False, Entered);
        Owed[i] := Owed[i] + 360;
      end;
      if Rnd(100) < 25 then
      begin
        AData.AddOrder(HHID, 0, 0, 2, 18, '', False, Entered);
        Owed[i] := Owed[i] + 18;
      end;
      if Rnd(100) < 15 then
      begin
        AData.AddOrder(HHID, 0, 0, 3, 18, '', False, Entered);
        Owed[i] := Owed[i] + 18;
      end;
      if Rnd(100) < 20 then
      begin
        AData.AddOrder(HHID, 0, 0, 4, 18, '', False, Entered);
        Owed[i] := Owed[i] + 18;
      end;
    end;
    // The Sisterhood sends to the clergy (a group sender, no charge).
    AData.AddOrder(0, 5, 0, 4, 0, '', False, SeasonStart + 10);

    { --- payments --- }
    for i := 0 to High(Members) do
    begin
      if Owed[i] <= 0 then Continue;
      N := Rnd(100);
      if N < 75 then Pay := Owed[i]
      else if N < 85 then Pay := RoundCents(Owed[i] / 2)
      else Pay := 0;
      if Pay > 0 then case Rnd(3) of
          0: begin
            r := 1000 + Rnd(9000);
            AData.AddPayment(Members[i], Pay, 'Check', IntToStr(r),
              SeasonStart + 50 + Rnd(10));
          end;
          1: AData.AddPayment(Members[i], Pay, 'Zelle', '',
              SeasonStart + 50 + Rnd(10));
          2: begin
            r := Rnd(99999);
            AData.AddPayment(Members[i], Pay, 'PayPal', 'PP-' + IntToStr(r),
              SeasonStart + 50 + Rnd(10));
          end;
        end;
    end;

    { --- baskets --- }
    B := AData.Table(tbBaskets);
    B.Append; B.FieldByName('ID').AsInteger := 1;
    B.FieldByName('NAME').AsString := 'Standard';
    B.FieldByName('SHIPPABLE').AsBoolean := False; B.Post;
    B.Append; B.FieldByName('ID').AsInteger := 2;
    B.FieldByName('NAME').AsString := 'Nut-free';
    B.FieldByName('SHIPPABLE').AsBoolean := False; B.Post;
    B.Append; B.FieldByName('ID').AsInteger := 3;
    B.FieldByName('NAME').AsString := 'Shelf-stable (for shipping)';
    B.FieldByName('SHIPPABLE').AsBoolean := True; B.Post;
    B := AData.Table(tbBomItems);
    for k := 1 to 3 do
    begin
      B.Append; B.FieldByName('BASKETID').AsInteger := k;
      if k = 2 then B.FieldByName('ITEM').AsString :=
          'Hamantaschen, nut-free bakery'
      else B.FieldByName('ITEM').AsString := 'Hamantaschen';
      B.FieldByName('UNITCOST').AsFloat := 0.75;
      B.FieldByName('QTY').AsFloat := 4; B.Post;
      B.Append; B.FieldByName('BASKETID').AsInteger := k;
      if k = 3 then B.FieldByName('ITEM').AsString := 'Dried apricots (sealed)'
      else B.FieldByName('ITEM').AsString := 'Clementine';
      B.FieldByName('UNITCOST').AsFloat := 0.60;
      B.FieldByName('QTY').AsFloat := 1; B.Post;
      B.Append; B.FieldByName('BASKETID').AsInteger := k;
      B.FieldByName('ITEM').AsString := 'Juice box';
      B.FieldByName('UNITCOST').AsFloat := 0.50;
      B.FieldByName('QTY').AsFloat := 1; B.Post;
      B.Append; B.FieldByName('BASKETID').AsInteger := k;
      B.FieldByName('ITEM').AsString := 'Bag, ribbon and card';
      B.FieldByName('UNITCOST').AsFloat := 1.25;
      B.FieldByName('QTY').AsFloat := 1; B.Post;
    end;

    AData.Stage := stOrdersClosed;
    AssignDemoLocations(AData);
  finally
    AData.EndBulk;
  end;
  AData.RebuildAllNameKeys;
  AData.LogChange(tbHousehold, 0,
    Format('Demo data generated: %d households', [AHouseholds]));
end;

end.
