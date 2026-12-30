{ manot - uSearch.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

{ ==============================================================================
   uSearch

   The household search box: one query, ranked results, any useful field.

   TSearchIndex holds every household in memory (a few hundred to a few
   thousand rows, so a full scan per keystroke is instant) with its words
   pre-coded. Each query word must match something in a household (AND);
   the household's score is the sum of each query word's best match:

     member ID (#0142 or 142) ................ 1000
     email (contains '@') ..................... 400
     phone digits (4 or more) ................. 300
     exact word ............................... 100
     word starts with the query (2+ letters) ..  80
     nickname (Bob = Robert) ..................  60
     word contains the query (3+ letters) .....  50
     same Daitch-Mokotoff code ................  45
     typo: edit distance 1 (2 for long words) .  35 / 25
     Hebrew/English spelling (Cohen = כהן) ....  30
     same consonants, Hebrew (כוהן = כהן) ....  30

   Words come from the legal name, DONATEDBY, every person's first, last and
   Hebrew names, and the street and city of each address.

   MatchTyped finds the household a family's name typed on an order form
   means. It is stricter than the search box: a gift must not go to the wrong
   family unseen, so it is Sure only when every typed word is a name of the
   household as written (or a nickname), its whole surname is there, it is
   an active household, and no other comes close. Streets never count.
   Anything less is only a suggestion for the volunteer.
============================================================================== }

unit uSearch;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, uData, uNames, uMUtils;

type
  TSearchWord = record
    Text: String;        // folded (Latin) or normalized (Hebrew)
    IsHebrew: Boolean;
    IsName: Boolean;     // from a name, not an address
    DM: TStringArray;
    Skel: TStringArray;
    Nick: String;        // canonical nickname form ('' = none)
  end;

  TSearchEntry = record
    ID: Integer;
    Display: String;
    Status: char;
    Email: String;       // upper-cased, all emails of the household
    Phones: String;      // digits only, all phones
    Surnames: array of TStringArray; // each surname's words, coded as Text
    Words: array of TSearchWord;
  end;

  TSearchHit = record
    ID: Integer;
    Score: Integer;
    Display: String;
    Why: String;
  end;
  TSearchHitArray = array of TSearchHit;

  // What a name typed on an order form was found to mean.
  TTypedMatch = record
    ID: Integer;         // the household, or the best guess; 0 = none
    Sure: Boolean;       // certain enough to use without asking
    Several: Boolean;    // others fit about as well: ID is only the first
    Why: String;         // how it matched, or why it needs a look
    Query: String;       // what to start the household picker with
  end;

  { TSearchIndex }

  TSearchIndex = class
  private
    FEntries: array of TSearchEntry;
    FFormal: TStringList; // every FORMAL name, sorted
    FNick: TStringList;   // NICK=FORMAL, folded upper-case
    function CanonicalNick(const AFolded: String): String;
    function MakeWord(const AWord: String): TSearchWord;
    function ScoreToken(const E: TSearchEntry; const AToken: String;
      const Q: TSearchWord; out AWhy: String;
      ANamesOnly: Boolean = False): Integer;
    function SurnameIn(const E: TSearchEntry;
      const AWords: array of TSearchWord): Boolean;

  public
    constructor Create;
    procedure Build(AData: TManotData);
    function Count: Integer;
    function DisplayOf(AID: Integer): String;
    // True when AText holds the whole surname of some household.
    function HasSurname(const AText: String): Boolean;
    function MatchTyped(const AText: String): TTypedMatch;
    function Search(const AQuery: String; AMax: Integer = 50;
      AActiveOnly: Boolean = False): TSearchHitArray;
    destructor Destroy; override;
  end;

implementation

uses
  LazUTF8, uDBF, Dbf;

constructor TSearchIndex.Create;
begin
  inherited Create;
  FNick := TStringList.Create;
  FNick.CaseSensitive := False;
  FFormal := TStringList.Create;
  FFormal.Sorted := True;
  FFormal.Duplicates := dupIgnore;
end;

procedure TSearchIndex.Build(AData: TManotData);
var
  H, P, A: TDbf;
  HOwner, POwner, AOwner: specialize TOwned<TDbf>;
  k, n: Integer;
  Legal: String;
  Words: TStringArray;
  Texts, Streets: array of String;
  Map: TStringList;
  MapOwner: specialize TOwned<TStringList>;
  idx: Integer;

  procedure AddText(var ATexts: array of String; AHHID: Integer;
  const AText: String);
  var
    i: Integer;
  begin
    i := Map.IndexOf(IntToStr(AHHID));
    if i < 0 then Exit;
    i := PtrInt(Map.Objects[i]);
    ATexts[i] := ATexts[i] + ' ' + AText;
  end;

  procedure AddWords(var E: TSearchEntry; const AText: String;
    AIsName: Boolean);
  var
    w: String;
  begin
    for w in NameWords(AText) do
    begin
      if (Length(w) < 2) and not ContainsHebrew(w) then Continue;
      SetLength(E.Words, Length(E.Words) + 1);
      E.Words[High(E.Words)] := MakeWord(w);
      E.Words[High(E.Words)].IsName := AIsName;
    end;
  end;

  procedure AddSurname(var E: TSearchEntry; const ASurname: String);
  var
    W: TStringArray;
    i: Integer;
  begin
    W := NameWords(ASurname);
    if Length(W) = 0 then Exit;
    for i := 0 to High(W) do W[i] := MakeWord(W[i]).Text;
    SetLength(E.Surnames, Length(E.Surnames) + 1);
    E.Surnames[High(E.Surnames)] := W;
  end;

begin
  FEntries := nil;
  FNick.Clear;
  FFormal.Clear;
  // Read through private read-only cursors so the program's grids do not move.
  Map := MapOwner.Own(TStringList.Create);
  Map.Sorted := True;
  with AData.OpenReader(tbNickname) do try
    while not EOF do
    begin
      FNick.Add(FoldToASCII(FieldByName('NAME').AsString) +
        '=' + FoldToASCII(FieldByName('EQUIV').AsString));
      FFormal.Add(FoldToASCII(FieldByName('EQUIV').AsString));
      Next;
    end;
    Close;
  finally
    Free;
  end;

  H := HOwner.Own(AData.OpenReader(tbHousehold));
  Texts := nil;
  Streets := nil;
  while not H.EOF do
  begin
    n := Length(FEntries);
    SetLength(FEntries, n + 1);
    SetLength(Texts, n + 1);
    SetLength(Streets, n + 1);
    FEntries[n].ID := H.FieldByName('ID').AsInteger;
    FEntries[n].Display := H.FieldByName('LEGALNAME').AsString +
      ' ' + MemberIDTag(FEntries[n].ID);
    FEntries[n].Status := (H.FieldByName('STATUS').AsString + 'A')[1];
    FEntries[n].Email := UTF8UpperCase(H.FieldByName('EMAIL').AsString);
    FEntries[n].Phones := OnlyDigits(H.FieldByName('PHONE').AsString);
    Texts[n] := H.FieldByName('LEGALNAME').AsString + ' ' +
      H.FieldByName('DONATEDBY').AsString;
    // "Cohen, David & Sarah"; with no comma, the last word
    Legal := H.FieldByName('LEGALNAME').AsString;
    Words := NameWords(Legal);
    if Pos(',', Legal) > 0 then
      AddSurname(FEntries[n], Copy(Legal, 1, Pos(',', Legal) - 1))
    else if Length(Words) > 0 then
      AddSurname(FEntries[n], Words[High(Words)]);
    Map.AddObject(IntToStr(FEntries[n].ID), TObject(PtrInt(n)));
    H.Next;
  end;
  H.Close;

  P := POwner.Own(AData.OpenReader(tbPeople));
  while not P.EOF do
  begin
    AddText(Texts, P.FieldByName('HHID').AsInteger,
      P.FieldByName('FIRSTNAME').AsString + ' ' +
      P.FieldByName('LASTNAME').AsString + ' ' +
      P.FieldByName('HEBNAME').AsString);
    idx := Map.IndexOf(IntToStr(P.FieldByName('HHID').AsInteger));
    if idx >= 0 then with FEntries[PtrInt(Map.Objects[idx])] do
      begin
        Email := Email + ' ' + UTF8UpperCase(P.FieldByName('EMAIL').AsString);
        Phones := Phones + ' ' + OnlyDigits(P.FieldByName('PHONE').AsString);
        AddSurname(FEntries[PtrInt(Map.Objects[idx])],
          P.FieldByName('LASTNAME').AsString);
      end;
    P.Next;
  end;
  P.Close;

  A := AOwner.Own(AData.OpenReader(tbAddresses));
  while not A.EOF do
  begin
    AddText(Streets, A.FieldByName('HHID').AsInteger, A.FieldByName('ADDR1').AsString +
      ' ' + A.FieldByName('CITY').AsString);
    A.Next;
  end;
  A.Close;

  for k := 0 to High(FEntries) do
  begin
    AddWords(FEntries[k], Texts[k], True);
    AddWords(FEntries[k], Streets[k], False);
  end;
end;

function TSearchIndex.CanonicalNick(const AFolded: String): String;
begin
  Result := FNick.Values[AFolded];
  // A formal name is its own canonical form.
  if (Result = '') and (FFormal.IndexOf(AFolded) >= 0) then Result := AFolded;
end;

function TSearchIndex.Count: Integer;
begin
  Result := Length(FEntries);
end;

function TSearchIndex.DisplayOf(AID: Integer): String;
var
  k: Integer;
begin
  for k := 0 to High(FEntries) do if FEntries[k].ID = AID then
      Exit(FEntries[k].Display);
  Result := '';
end;

function TSearchIndex.MakeWord(const AWord: String): TSearchWord;
begin
  Result := Default(TSearchWord);
  Result.IsHebrew := ContainsHebrew(AWord);
  if Result.IsHebrew then
  begin
    Result.Text := NormalizeHebrew(AWord, False);
    Result.Skel := DaitchMokotoff(HebrewToLatinSkeleton(AWord, True), False);
    // Also without vav, since vav is often only a vowel (כוהן / כהן).
    if HebrewToLatinSkeleton(AWord, False) <>
      HebrewToLatinSkeleton(AWord, True) then
      Result.Skel := Concat(Result.Skel, DaitchMokotoff(
        HebrewToLatinSkeleton(AWord, False), False));
  end
  else
  begin
    Result.Text := FoldToASCII(AWord);
    Result.DM := DaitchMokotoff(AWord, True);
    Result.Skel := DaitchMokotoff(AWord, False);
    Result.Nick := CanonicalNick(Result.Text);
  end;
end;

destructor TSearchIndex.Destroy;
begin
  FNick.Free;
  FFormal.Free;
  inherited Destroy;
end;

// True when A and B share a code of 2 or more digits: a one-digit skeleton
// (Leah, Lee, לוי without vav: 8) says too little to call a match.
function AnyShared(const A, B: TStringArray): Boolean;
var
  i, j: Integer;
begin
  for i := 0 to High(A) do for j := 0 to High(B) do
      if (Length(A[i]) >= 2) and (A[i] = B[j]) then Exit(True);
  Result := False;
end;

function TSearchIndex.ScoreToken(const E: TSearchEntry;
  const AToken: String; const Q: TSearchWord; out AWhy: String;
  ANamesOnly: Boolean): Integer;
var
  w, s, d, Limit, v, QLen: Integer;
  Digits: String;
  W1: TSearchWord;
  Numeric: Boolean;
begin
  Result := 0;
  AWhy := '';
  Digits := OnlyDigits(AToken);
  // Member ID: "#142", "142", "(#0142)"
  if (Digits <> '') and (Length(Digits) <= 5) and
    (Length(Digits) >= Length(
    StringReplace(StringReplace(StringReplace(AToken, '#', '', []),
    '(', '', []), ')', '', []))) then
    if TryStrToInt(Digits, v) and (v = E.ID) then
    begin
      AWhy := 'member ID';
      Exit(1000);
    end;
  if Pos('@', AToken) > 0 then
  begin
    if Pos(UTF8UpperCase(AToken), E.Email) > 0 then
    begin
      AWhy := 'email';
      Exit(400);
    end;
    Exit(0);
  end;
  if (Length(Digits) >= 4) and (Length(Digits) = Length(AToken)) then
  begin
    if Pos(Digits, E.Phones) > 0 then
    begin
      AWhy := 'phone';
      Exit(300);
    end;
  end;

  if Q.Text = '' then Exit(0);
  QLen := UTF8Length(Q.Text);
  // A number (a member ID, house number, zip) matches only exactly or as part
  // of a word: "0004" is not a misspelling of "8004".
  Numeric := OnlyDigits(Q.Text) = Q.Text;
  for w := 0 to High(E.Words) do
  begin
    W1 := E.Words[w];
    if ANamesOnly and not W1.IsName then Continue;
    s := 0;
    if W1.Text = Q.Text then
    begin
      s := 100;
      if s > Result then AWhy := 'exact';
    end
    else if (UTF8Length(Q.Text) >= 2) and (Pos(Q.Text, W1.Text) = 1) then
    begin
      s := 80;
      if s > Result then AWhy := 'starts with';
    end
    else if (Q.Nick <> '') and (Q.Nick = W1.Nick) then
    begin
      s := 60;
      if s > Result then AWhy := 'nickname';
    end
    else if (UTF8Length(Q.Text) >= 3) and (Pos(Q.Text, W1.Text) > 0) then
    begin
      s := 50;
      if s > Result then AWhy := 'contains';
    end
    else if Numeric then // no sound-alike or spelling matches for numbers
    else if (UTF8Length(Q.Text) >= 3) and not Q.IsHebrew and
      not W1.IsHebrew and AnyShared(Q.DM, W1.DM) then
    begin
      s := 45;
      if s > Result then AWhy := 'sounds like';
    end
    else
    begin
      if Q.IsHebrew = W1.IsHebrew then
      begin
        if QLen > 5 then Limit := 2 else Limit := 1;
        // Only words of about the same length can be within Limit edits.
        if (QLen >= 4) and (Abs(UTF8Length(W1.Text) - QLen) <= Limit) then
        begin
          d := EditDistance(Q.Text, W1.Text);
          if d <= Limit then
          begin
            if d = 1 then s := 35 else s := 25;
            if s > Result then AWhy := 'spelling';
          end;
        end;
      end;
      if (s = 0) and (UTF8Length(Q.Text) >= 3) then
        if Q.IsHebrew <> W1.IsHebrew then
        begin
          // Letter by letter, not by skeleton code: the codes make Hannah = כהן.
          if (Q.IsHebrew and HebrewLatinMatch(Q.Text, W1.Text)) or
            (W1.IsHebrew and HebrewLatinMatch(W1.Text, Q.Text)) then
          begin
            s := 30;
            if s > Result then AWhy := 'Hebrew/English';
          end;
        end
        // Hebrew spellings with and without vav (כוהן / כהן). Not for English:
        // there "sounds like" and typos already cover Kohen and Cohn, and the
        // skeleton alone makes Cohen = Hannah.
        else if Q.IsHebrew and AnyShared(Q.Skel, W1.Skel) then
        begin
          s := 30;
          if s > Result then AWhy := 'consonants';
        end;
    end;
    if s > Result then Result := s;
  end;
end;

// Every word of one of the household's surnames is among AWords.
function TSearchIndex.SurnameIn(const E: TSearchEntry;
  const AWords: array of TSearchWord): Boolean;
var
  i, j, k: Integer;
  Found: Boolean;
begin
  for i := 0 to High(E.Surnames) do
  begin
    Found := False;
    for j := 0 to High(E.Surnames[i]) do
    begin
      Found := False;
      for k := 0 to High(AWords) do
        if AWords[k].Text = E.Surnames[i][j] then Found := True;
      if not Found then Break;
    end;
    if Found then Exit(True);
  end;
  Result := False;
end;

// The names in a line typed on a form, without "the", "family", titles and
// initials. AInitials: some were dropped, so the line said more than this.
// APlural: it reads as a plural or possessive ("the Cohens", "Cohen's").
function TypedNameWords(const AText: String;
  out AInitials, APlural: Boolean): TStringArray;
const
  FILLERS = ' THE FAMILY FAM MR MRS MS MISS MX DR RABBI משפחת משפחה ';
var
  w: String;
begin
  Result := nil;
  AInitials := False;
  APlural := False;
  for w in NameWords(StringReplace(AText, '’', '''', [rfReplaceAll])) do
  begin
    if UTF8UpperCase(w) = 'THE' then APlural := True;
    if Pos(' ' + UTF8UpperCase(w) + ' ', FILLERS) > 0 then Continue;
    if UTF8Length(w) < 2 then
    begin
      AInitials := True;
      Continue;
    end;
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)] := w;
  end;
  if Length(Result) = 0 then Exit;
  w := UTF8LowerCase(Result[High(Result)]);
  if Copy(w, Length(w) - 1, 2) = '''s' then APlural := True;
end;

// "Cohens" and "Cohen's" -> "Cohen", "Katzes" -> "Katz"; '' if not a plural.
function Singular(const AWord: String): String;
var
  s, Stem: String;
begin
  Result := '';
  s := LowerCase(AWord);
  if (Length(s) < 4) or (s[Length(s)] <> 's') then Exit;
  if s[Length(s) - 1] = '''' then Exit(Copy(AWord, 1, Length(AWord) - 2));
  Stem := Copy(s, 1, Length(s) - 2);
  if (s[Length(s) - 1] = 'e') and ((Stem[Length(Stem)] in ['s', 'x', 'z']) or
    (Copy(Stem, Length(Stem) - 1, 2) = 'ch') or
    (Copy(Stem, Length(Stem) - 1, 2) = 'sh')) then
    Exit(Copy(AWord, 1, Length(AWord) - 2));
  Result := Copy(AWord, 1, Length(AWord) - 1);
end;

function HasLetter(const s: String): Boolean;
var
  i: Integer;
begin
  for i := 1 to Length(s) do
    if (s[i] in ['A'..'Z', 'a'..'z']) or (Ord(s[i]) >= $C0) then Exit(True);
  Result := False;
end;

// The digits of a query that is a phone number written with punctuation:
// "(201) 555-0101", "555-0101", "201.555.0101", "+1 201 555 0101". Phones are
// indexed as digits only, so such a query is searched as one digit string.
// '' for anything else, including bare digits (member IDs, house numbers and
// whole phone numbers typed as digits are handled word by word) and numbers
// separated only by spaces that are not phone-length ("8004 07601").
function PhoneQueryDigits(const s: String): String;
var
  i: Integer;
  Punct, Spaced: Boolean;
begin
  Result := '';
  Punct := False;
  Spaced := False;
  for i := 1 to Length(s) do case s[i] of
      '0'..'9': ;
      '-', '.', '(', ')', '+': Punct := True;
      ' ': Spaced := True;
      else
        Exit;
    end;
  Result := OnlyDigits(s);
  if (Length(Result) < 4) or not (Punct or Spaced) or
    (not Punct and not (Length(Result) in [7, 10, 11])) then Exit('');
  // A leading country code 1 ("+1 ...", "1-201-...") is not in most stored numbers.
  if (Length(Result) = 11) and (Result[1] = '1') then Delete(Result, 1, 1);
end;

function TSearchIndex.HasSurname(const AText: String): Boolean;
var
  Words: TStringArray;
  Coded: array of TSearchWord;
  Initials, IsPlural: Boolean;
  k: Integer;
  One: String;
begin
  Result := False;
  Words := TypedNameWords(AText, Initials, IsPlural);
  if Length(Words) = 0 then Exit;
  Coded := nil;
  SetLength(Coded, Length(Words));
  for k := 0 to High(Words) do Coded[k] := MakeWord(Words[k]);
  One := Singular(Words[High(Words)]);
  if One <> '' then
  begin
    SetLength(Coded, Length(Coded) + 1);
    Coded[High(Coded)] := MakeWord(One);
  end;
  for k := 0 to High(FEntries) do
    if SurnameIn(FEntries[k], Coded) then Exit(True);
end;

function TSearchIndex.MatchTyped(const AText: String): TTypedMatch;
var
  Words: TStringArray;
  Initials, IsPlural: Boolean;
  One: String;
  Hits: TSearchHitArray;
  M: TTypedMatch;

  // The best household with every word of AWords among its names.
  function Match(const AWords: TStringArray): TTypedMatch;
  var
    Coded: array of TSearchWord;
    k, t, s, Total, Best, Next: Integer;
    Why, AllWhy: String;
    Exact, BestExact, BestSurname: Boolean;
    BestStatus: char;
  begin
    Result := Default(TTypedMatch);
    Result.Query := String.Join(' ', AWords);
    Coded := nil;
    SetLength(Coded, Length(AWords));
    for t := 0 to High(AWords) do Coded[t] := MakeWord(AWords[t]);
    Best := 0;
    Next := 0;
    BestExact := False;
    BestSurname := False;
    BestStatus := 'A';
    for k := 0 to High(FEntries) do
    begin
      if FEntries[k].Status = 'D' then Continue;
      Total := 0;
      Exact := True;
      AllWhy := '';
      for t := 0 to High(AWords) do
      begin
        s := ScoreToken(FEntries[k], AWords[t], Coded[t], Why, True);
        if s = 0 then
        begin
          Total := 0;
          Break;
        end;
        Inc(Total, s);
        if (Why <> 'exact') and (Why <> 'nickname') then Exact := False;
        if Pos(Why, AllWhy) = 0 then
        begin
          if AllWhy <> '' then AllWhy := AllWhy + ', ';
          AllWhy := AllWhy + Why;
        end;
      end;
      if Total = 0 then Continue;
      if Total > Best then
      begin
        Next := Best;
        Best := Total;
        BestExact := Exact;
        BestSurname := SurnameIn(FEntries[k], Coded);
        BestStatus := FEntries[k].Status;
        Result.ID := FEntries[k].ID;
        Result.Why := AllWhy;
      end
      else if Total > Next then Next := Total;
    end;
    if Result.ID = 0 then Exit;
    Result.Sure := BestExact and BestSurname and (BestStatus = 'A') and
      (Best >= Next + 50);
    Result.Several := (Next > 0) and (Best < Next + 50);
    if Result.Several then
      Result.Why := 'several families fit: choose'
    else if BestExact and not BestSurname then
      Result.Why := 'no full surname typed'
    else if BestExact and (BestStatus = 'M') then
      Result.Why := 'moved away'
    else if BestExact and (BestStatus = 'L') then
      Result.Why := 'in mourning';
  end;

begin
  Result := Default(TTypedMatch);
  Result.Query := Trim(AText);
  Result.Why := 'no family found';
  Words := TypedNameWords(AText, Initials, IsPlural);
  if (Pos('@', AText) = 0) and (Length(Words) > 0) then
  begin
    M := Match(Words);
    if not M.Sure then
    begin
      // "the Cohens": without a "the", Roberts may not be a plural of Robert
      One := Singular(Words[High(Words)]);
      if One <> '' then
      begin
        Words[High(Words)] := One;
        if IsPlural or (M.ID = 0) then
        begin
          Result := Match(Words);
          if not IsPlural then Result.Sure := False;
          if (Result.ID <> 0) and (Result.Sure or (M.ID = 0) or
            HasSurname(One)) then M := Result;
        end;
      end;
    end;
    if M.ID <> 0 then
    begin
      Result := M;
      if Initials and Result.Sure then
      begin
        Result.Sure := False;
        Result.Why := 'check the initial';
      end;
      Exit;
    end;
    Result := Default(TTypedMatch);
    Result.Why := 'no family found';
    // for the picker: the surname is usually the last word, or the first
    // before a comma
    if Pos(',', AText) > 0 then Result.Query := Words[0]
    else
      Result.Query := Words[High(Words)];
  end;
  // A street, phone, email or member ID in the line: only ever a suggestion.
  Hits := Search(AText, 1, True);
  if Length(Hits) > 0 then
  begin
    Result.ID := Hits[0].ID;
    Result.Why := 'by address, phone, email or ID';
    Result.Query := Trim(AText);
  end;
end;

function TSearchIndex.Search(const AQuery: String; AMax: Integer;
  AActiveOnly: Boolean): TSearchHitArray;
var
  Part, Piece: String;
  Tokens: TStringArray;
  Coded: array of TSearchWord;
  Raw: TStringList;
  RawOwner: specialize TOwned<TStringList>;
  k, t, s, Total, i: Integer;
  Why, AllWhy: String;
  Hit: TSearchHit;
  Ok: Boolean;
begin
  Result := nil;
  Part := PhoneQueryDigits(Trim(AQuery));
  if Part <> '' then Tokens := [Part]
  else
  begin
    Raw := RawOwner.Own(TStringList.Create);
    // Keep '@', '#' and digits together; NameWords would split an email.
    Raw.Delimiter := ' ';
    Raw.StrictDelimiter := True;
    Raw.DelimitedText := StringReplace(StringReplace(Trim(AQuery),
      ',', ' ', [rfReplaceAll]), '&', ' ', [rfReplaceAll]);
    Tokens := nil;
    for k := 0 to Raw.Count - 1 do if Trim(Raw[k]) <> '' then
      begin
        if (UpperCase(Raw[k]) = 'AND') or (Raw[k] = #$D7#$95) then Continue;
        // "Brand-New", "בן־דוד": names are indexed as separate words, so
        // split them the same way (a phone number was caught above)
        Part := Trim(Raw[k]);
        if HasLetter(Part) then
          Part := StringReplace(StringReplace(Part, '-', ' ', [rfReplaceAll]),
            #$D6#$BE, ' ', [rfReplaceAll]);
        for Piece in Part.Split([' ']) do if Trim(Piece) <> '' then
          begin
            SetLength(Tokens, Length(Tokens) + 1);
            Tokens[High(Tokens)] := Trim(Piece);
          end;
      end;
  end;
  if Length(Tokens) = 0 then Exit;
  // Code each query word once, not once per household.
  SetLength(Coded, Length(Tokens));
  for t := 0 to High(Tokens) do Coded[t] := MakeWord(Tokens[t]);

  for k := 0 to High(FEntries) do
  begin
    if AActiveOnly and (FEntries[k].Status = 'D') then Continue;
    Total := 0;
    Ok := True;
    AllWhy := '';
    for t := 0 to High(Tokens) do
    begin
      s := ScoreToken(FEntries[k], Tokens[t], Coded[t], Why);
      if s = 0 then
      begin
        Ok := False;
        Break;
      end;
      Inc(Total, s);
      if Pos(Why, AllWhy) = 0 then
      begin
        if AllWhy <> '' then AllWhy := AllWhy + ', ';
        AllWhy := AllWhy + Why;
      end;
    end;
    if not Ok then Continue;
    Hit.ID := FEntries[k].ID;
    Hit.Score := Total;
    Hit.Display := FEntries[k].Display;
    if FEntries[k].Status = 'D' then
      Hit.Display := Hit.Display + ' [deceased]';
    Hit.Why := AllWhy;
    // Insert in score order (then by name).
    i := Length(Result);
    SetLength(Result, i + 1);
    while (i > 0) and ((Result[i - 1].Score < Hit.Score) or
        ((Result[i - 1].Score = Hit.Score) and
        (UTF8CompareText(Result[i - 1].Display, Hit.Display) > 0))) do
    begin
      Result[i] := Result[i - 1];
      Dec(i);
    end;
    Result[i] := Hit;
  end;
  if Length(Result) > AMax then SetLength(Result, AMax);
end;

end.
