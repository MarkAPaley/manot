{ manot - uVCard.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

{ ==============================================================================
   uVCard

   Contact cards (.vcf) in and out (phase 4): a synagogue office's
   membership list often lives in Google Contacts, Outlook or an iPhone,
   and new members arrive as a shared contact.

   Reading (ParseVCards) copes with what those programs actually write:
   * vCard 2.1 (Outlook): QUOTED-PRINTABLE with "=" soft line breaks,
     CHARSET=windows-1255 / ISO-8859-8 / UTF-8, bare type parameters
     ("TEL;HOME;VOICE:").
   * vCard 3.0 (Google, iPhone): folded lines, TYPE=..., grouped properties
     ("item1.EMAIL"), escaped \, \; \n.
   * vCard 4.0: TYPE="home,voice", VALUE=uri tel:... .
   * Files saved as UTF-16 (with a byte-order mark), and files with no
     charset that are not UTF-8 (read as Windows Hebrew when they look like
     it, else Western).
   Several cards per file; photos and other binary values are skipped.

   Writing (HouseholdVCard / ExportVCards): one vCard 3.0 per household:
   the name on cards, the people, emails, phones, home address, and
   X-MANOT-ID and X-MANOT-CONGREGATION (the data folder's congregation
   code) so the same card can be matched back exactly.

   Importing (TVCardImport): each card is matched to a household by
   X-MANOT-ID, then email, then phone, then a clear name match (the same
   rule as the order-form import), and the volunteer reviews the result.
   X-MANOT-ID counts only on a card from this congregation: its
   X-MANOT-CONGREGATION is this folder's code or, on a card written before
   there were codes, its ORG is this synagogue's name. Another
   congregation's household #38 is not this one's, so such a card is
   matched like any other.
   Update adds what the household is missing (email, phone, people, an
   address) and never overwrites; New creates a household.

   No LCL here, so the console tests can use it.
============================================================================== }

unit uVCard;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, uData, uSearch, uMUtils;

type
  TVCardTel = record
    Number: String;
    Kinds: String;           // 'HOME,VOICE', 'CELL', ...
  end;

  TVCardAddr = record
    Street, City, Region, Postal, Country: String;
    Kinds: String;
  end;

  TVCard = record
    FormattedName: String;   // FN
    Family, Given, Additional, Prefix, Suffix: String; // N
    Nickname: String;
    Org: String;
    Note: String;
    Emails: TStringArray;
    Tels: array of TVCardTel;
    Addrs: array of TVCardAddr;
    ManotID: Integer;        // X-MANOT-ID, 0 when absent
    CongCode: String;        // X-MANOT-CONGREGATION, '' when absent
  end;
  TVCardArray = array of TVCard;

  TVCardStatus = (vsMatched, vsUnsure, vsNew);

  TVCardRow = record
    Card: TVCard;
    Status: TVCardStatus;
    HHID: Integer;
    MatchHow: String;
    Action: Char;            // 'U' update, 'N' new household, 'S' skip
    Notes: String;
  end;

  { TVCardImport }

  TVCardImport = class
  private
    FData: TManotData;
    FFileName: String;
    FIndex: TSearchIndex;
    // True when C's X-MANOT-ID is one of this data folder's (see the header).
    function FromThisCongregation(const C: TVCard): Boolean;
    // The household C belongs to, or 0. When its email or phone belongs to
    // more than one household, returns 0 with those households in AShared.
    function MatchCard(const C: TVCard; out AHow: String; out AUnsure: Integer;
      out AShared: TIntArray): Integer;
    function NewHousehold(const C: TVCard): Integer;
    function UpdateHousehold(AHHID: Integer; const C: TVCard): String;

  public
    Rows: array of TVCardRow;
    constructor Create(AData: TManotData; AIndex: TSearchIndex);
    procedure Analyze;
    function Apply: String;
    procedure LoadFile(const AFileName: String);
    procedure LoadText(const AText: String);
    // What Update would add to the row's household ('' = nothing).
    function PreviewUpdate(ARow: Integer): String;
    property FileName: String read FFileName;
  end;

const
  VCARD_STATUS_CAPTIONS: array[TVCardStatus] of String = ('Matched', 'Check', 'New');

// Text of a .vcf file (any of the encodings above) to UTF-8.
function DecodeVCardFile(const ABytes: String): String;
function ParseVCards(const AText: String): TVCardArray;
function DisplayName(const C: TVCard): String;
// The digits of a phone number, without a leading US 1: '(201) 555-0142' -> '2015550142'.
function PhoneKey(const APhone: String): String;
// "David & Sarah" / "David and Sarah" -> ['David', 'Sarah'].
function SplitGivenNames(const AGiven: String): TStringArray;

function HouseholdVCard(AData: TManotData; AHHID: Integer): String;
// Writes every current household (AIDs nil: active or in mourning, not
// deceased or moved away) or the listed ones; returns the count.
function ExportVCards(AData: TManotData; const AIDs: TIntArray; const AFileName: String): Integer;

implementation

uses
  Dbf, uDBF, LazUTF8, LConvEncoding, Math, uNames;

{ ---------------------------------------------------------------------------
  Decoding
  --------------------------------------------------------------------------- }

function DecodeVCardFile(const ABytes: String): String;
var
  W: UnicodeString;
  i: Integer;
begin
  Result := ABytes;
  if (Length(Result) >= 2) and (Result[1] = #$FF) and (Result[2] = #$FE) then
  begin
    // UTF-16 little-endian (Windows "Unicode")
    SetLength(W, (Length(Result) - 2) div 2);
    if Length(W) > 0 then Move(Result[3], W[1], Length(W) * 2);
    Exit(UTF8Encode(W));
  end;
  if (Length(Result) >= 2) and (Result[1] = #$FE) and (Result[2] = #$FF) then
  begin
    SetLength(W, (Length(Result) - 2) div 2);
    for i := 1 to Length(W) do
      W[i] := WideChar((Ord(Result[2 * i + 1]) shl 8) or Ord(Result[2 * i + 2]));
    Exit(UTF8Encode(W));
  end;
  Result := StripUTF8BOM(Result);
end;

function HexVal(c: Char): Integer;
begin
  case c of
    '0'..'9': Result := Ord(c) - Ord('0');
    'A'..'F': Result := Ord(c) - Ord('A') + 10;
    'a'..'f': Result := Ord(c) - Ord('a') + 10;
  else
    Result := -1;
  end;
end;

function DecodeQP(const s: String): String;
var
  i, h1, h2: Integer;
begin
  Result := '';
  i := 1;
  while i <= Length(s) do
  begin
    if (s[i] = '=') and (i + 2 <= Length(s)) then
    begin
      h1 := HexVal(s[i + 1]);
      h2 := HexVal(s[i + 2]);
      if (h1 >= 0) and (h2 >= 0) then
      begin
        Result := Result + Chr(h1 * 16 + h2);
        Inc(i, 3);
        Continue;
      end;
    end;
    if (s[i] = '=') and (i = Length(s)) then Break; // soft break left over
    Result := Result + s[i];
    Inc(i);
  end;
end;

// Splits a structured value on unescaped ';' (or ',' for lists).
function SplitStructured(const s: String; ASep: Char): TStringArray;
var
  i, n: Integer;
  Cur: String;
begin
  Result := nil;
  Cur := '';
  i := 1;
  while i <= Length(s) do
  begin
    if (s[i] = '\') and (i < Length(s)) then
    begin
      Cur := Cur + s[i] + s[i + 1];
      Inc(i, 2);
      Continue;
    end;
    if s[i] = ASep then
    begin
      n := Length(Result);
      SetLength(Result, n + 1);
      Result[n] := Cur;
      Cur := '';
    end
    else
      Cur := Cur + s[i];
    Inc(i);
  end;
  n := Length(Result);
  SetLength(Result, n + 1);
  Result[n] := Cur;
end;

// Bytes in a legacy code page to UTF-8. No charset given and not valid
// UTF-8: Windows Hebrew if most high bytes are Hebrew letters, else Western.
function ToUTF8(const s, ACharset: String): String;
var
  cs: String;
  i, High, Heb: Integer;
begin
  cs := LowerCase(Trim(ACharset));
  if (cs = '') or (cs = 'utf-8') or (cs = 'utf8') then
  begin
    if FindInvalidUTF8Codepoint(PChar(s), Length(s)) < 0 then Exit(s);
    High := 0;
    Heb := 0;
    for i := 1 to Length(s) do
      if Ord(s[i]) >= $80 then
      begin
        Inc(High);
        if Ord(s[i]) in [$E0..$FA] then Inc(Heb);
      end;
    if (High > 0) and (Heb * 10 >= High * 7) then cs := 'cp1255' else cs := 'cp1252';
  end;
  if (cs = 'windows-1255') or (cs = 'iso-8859-8') or (cs = 'iso-8859-8-i') or (cs = 'cp1255') then
    Result := ConvertEncoding(s, 'cp1255', EncodingUTF8)
  else if (cs = 'windows-1252') or (cs = 'iso-8859-1') or (cs = 'cp1252') or (cs = 'us-ascii') then
    Result := ConvertEncoding(s, 'cp1252', EncodingUTF8)
  else
    Result := ConvertEncoding(s, NormalizeEncoding(cs), EncodingUTF8);
end;

function Unescape(const s: String): String;
var
  i: Integer;
begin
  Result := '';
  i := 1;
  while i <= Length(s) do
  begin
    if (s[i] = '\') and (i < Length(s)) then
    begin
      case s[i + 1] of
        'n', 'N': Result := Result + LineEnding;
      else
        Result := Result + s[i + 1];
      end;
      Inc(i, 2);
    end
    else
    begin
      Result := Result + s[i];
      Inc(i);
    end;
  end;
  Result := Trim(Result);
end;

function Part(const A: TStringArray; AIdx: Integer): String;
begin
  if AIdx <= High(A) then Result := Unescape(A[AIdx]) else Result := '';
end;

{ ---------------------------------------------------------------------------
  Parsing
  --------------------------------------------------------------------------- }

type
  TProp = record
    Name: String;            // upper case, group removed
    Kinds: String;           // TYPE values and bare parameters, upper case, comma separated
    Charset, Encoding: String;
    Value: String;           // decoded to UTF-8, still escaped
  end;

// Folds a content line at 75 bytes without splitting a UTF-8 character.
procedure AddLine(L: TStrings; const s: String);
var
  Rest: String;
  n: Integer;
  First: Boolean;
begin
  Rest := s;
  First := True;
  while True do
  begin
    if First then n := 75 else n := 74;
    if Length(Rest) <= n then
    begin
      if First then L.Add(Rest) else L.Add(' ' + Rest);
      Break;
    end;
    while (n > 1) and ((Ord(Rest[n + 1]) and $C0) = $80) do Dec(n);
    if First then L.Add(Copy(Rest, 1, n)) else L.Add(' ' + Copy(Rest, 1, n));
    Delete(Rest, 1, n);
    First := False;
  end;
end;

function DisplayName(const C: TVCard): String;
begin
  Result := Trim(C.FormattedName);
  if Result = '' then Result := Trim(C.Given + ' ' + C.Family);
  if Result = '' then Result := Trim(C.Org);
  if (Result = '') and (Length(C.Emails) > 0) then Result := C.Emails[0];
end;

{ ---------------------------------------------------------------------------
  Writing
  --------------------------------------------------------------------------- }

function Esc(const s: String): String;
begin
  Result := StringReplace(s, '\', '\\', [rfReplaceAll]);
  Result := StringReplace(Result, ';', '\;', [rfReplaceAll]);
  Result := StringReplace(Result, ',', '\,', [rfReplaceAll]);
  Result := StringReplace(Result, #13#10, '\n', [rfReplaceAll]);
  Result := StringReplace(Result, #10, '\n', [rfReplaceAll]);
end;

function ExportVCards(AData: TManotData; const AIDs: TIntArray; const AFileName: String): Integer;
var
  H: TDbf;
  IDs: TIntArray;
  SB: TStringBuilder;
  k: Integer;
  FS: TFileStream;
  s: String;
begin
  IDs := AIDs;
  if IDs = nil then
  begin
    H := AData.OpenReader(tbHousehold);
    try
      while not H.EOF do
      begin
        if (H.FieldByName('STATUS').AsString = 'A') or (H.FieldByName('STATUS').AsString = 'L') or
          (H.FieldByName('STATUS').AsString = '') then
          IntArrayAdd(IDs, H.FieldByName('ID').AsInteger);
        H.Next;
      end;
    finally
      H.Free;
    end;
  end;
  SB := TStringBuilder.Create;
  try
    Result := 0;
    for k := 0 to High(IDs) do
    begin
      s := HouseholdVCard(AData, IDs[k]);
      if s <> '' then
      begin
        SB.Append(s);
        Inc(Result);
      end;
    end;
    s := SB.ToString;
  finally
    SB.Free;
  end;
  FS := TFileStream.Create(AFileName, fmCreate);
  try
    if s <> '' then FS.WriteBuffer(s[1], Length(s));
  finally
    FS.Free;
  end;
end;

function HouseholdVCard(AData: TManotData; AHHID: Integer): String;
var
  L, Emails, Phones, Givens: TStringList;
  H, P, A: TDbf;
  Family, Legal, CardName, s, Street: String;
  Found: Boolean;
begin
  Result := '';
  L := TStringList.Create;
  Emails := TStringList.Create;
  Phones := TStringList.Create;
  Givens := TStringList.Create;
  try
    L.LineBreak := #13#10;
    Emails.CaseSensitive := False;
    H := AData.OpenReader(tbHousehold);
    try
      if not H.Locate('ID', AHHID, []) then Exit;
      Legal := H.FieldByName('LEGALNAME').AsString;
      CardName := Trim(H.FieldByName('DONATEDBY').AsString);
      if CardName = '' then CardName := Legal;
      if Trim(H.FieldByName('EMAIL').AsString) <> '' then Emails.Add(Trim(H.FieldByName('EMAIL').AsString));
      if Trim(H.FieldByName('PHONE').AsString) <> '' then Phones.Add(Trim(H.FieldByName('PHONE').AsString));
    finally
      H.Free;
    end;
    Family := '';
    P := AData.OpenReader(tbPeople);
    try
      while not P.EOF do
      begin
        // adults' names go in the contact's name; children (role C) do not
        if (P.FieldByName('HHID').AsInteger = AHHID) and (P.FieldByName('ROLE').AsString <> 'C') then
        begin
          if Family = '' then Family := Trim(P.FieldByName('LASTNAME').AsString);
          if Trim(P.FieldByName('FIRSTNAME').AsString) <> '' then
            Givens.Add(Trim(P.FieldByName('FIRSTNAME').AsString));
          s := Trim(P.FieldByName('EMAIL').AsString);
          if (s <> '') and (Emails.IndexOf(s) < 0) then Emails.Add(s);
          s := Trim(P.FieldByName('PHONE').AsString);
          if (s <> '') and (Phones.IndexOf(s) < 0) then Phones.Add(s);
        end;
        P.Next;
      end;
    finally
      P.Free;
    end;
    if (Family = '') and (Pos(',', Legal) > 0) then Family := Trim(Copy(Legal, 1, Pos(',', Legal) - 1));
    if (Givens.Count = 0) and (Pos(',', Legal) > 0) then
      Givens.Add(Trim(Copy(Legal, Pos(',', Legal) + 1, MaxInt)));
    AddLine(L, 'BEGIN:VCARD');
    AddLine(L, 'VERSION:3.0');
    AddLine(L, 'FN:' + Esc(CardName));
    s := '';
    if Givens.Count > 0 then
    begin
      Givens.Delimiter := #1;
      s := StringReplace(Givens.DelimitedText, #1, ' & ', [rfReplaceAll]);
      s := StringReplace(s, '"', '', [rfReplaceAll]);
    end;
    AddLine(L, 'N:' + Esc(Family) + ';' + Esc(s) + ';;;');
    for s in Emails do AddLine(L, 'EMAIL;TYPE=INTERNET:' + Esc(s));
    for s in Phones do AddLine(L, 'TEL;TYPE=VOICE:' + Esc(s));
    A := AData.OpenReader(tbAddresses);
    try
      Found := False;
      while not A.EOF and not Found do
      begin
        if (A.FieldByName('HHID').AsInteger = AHHID) and (A.FieldByName('ADDRTYPE').AsString = 'H') then
        begin
          Street := Trim(A.FieldByName('ADDR1').AsString);
          if Trim(A.FieldByName('ADDR2').AsString) <> '' then
            Street := Street + LineEnding + Trim(A.FieldByName('ADDR2').AsString);
          AddLine(L, 'ADR;TYPE=HOME:;;' + Esc(Street) + ';' + Esc(Trim(A.FieldByName('CITY').AsString)) +
            ';' + Esc(Trim(A.FieldByName('STATE').AsString)) + ';' + Esc(Trim(A.FieldByName('ZIP').AsString)) +
            ';' + Esc(Trim(A.FieldByName('COUNTRY').AsString)));
          Found := True;
        end;
        A.Next;
      end;
    finally
      A.Free;
    end;
    AddLine(L, 'ORG:' + Esc(AData.GetSetting('SYNAGOGUE')));
    AddLine(L, 'NOTE:' + Esc(sb(['manot household #', AHHID, ' (', Legal, ')'])));
    AddLine(L, 'X-MANOT-ID:' + IntToStr(AHHID));
    AddLine(L, 'X-MANOT-CONGREGATION:' + AData.CongregationCode);
    AddLine(L, 'END:VCARD');
    Result := L.Text;
  finally
    L.Free;
    Emails.Free;
    Phones.Free;
    Givens.Free;
  end;
end;

function ParseProp(const ALine: String; out P: TProp): Boolean;
var
  i, Colon: Integer;
  InQ: Boolean;
  Head, Param, PName, PVal: String;
  Params: TStringArray;
  k: Integer;
begin
  P := Default(TProp);
  Colon := 0;
  InQ := False;
  for i := 1 to Length(ALine) do
  begin
    if ALine[i] = '"' then InQ := not InQ
    else if (ALine[i] = ':') and not InQ then
    begin
      Colon := i;
      Break;
    end;
  end;
  if Colon = 0 then Exit(False);
  Head := Copy(ALine, 1, Colon - 1);
  P.Value := Copy(ALine, Colon + 1, MaxInt);
  Params := SplitStructured(Head, ';');
  P.Name := UpperCase(Trim(Params[0]));
  if Pos('.', P.Name) > 0 then P.Name := Copy(P.Name, LastDelimiter('.', P.Name) + 1, MaxInt);
  for k := 1 to High(Params) do
  begin
    Param := Trim(Params[k]);
    if Pos('=', Param) > 0 then
    begin
      PName := UpperCase(Copy(Param, 1, Pos('=', Param) - 1));
      PVal := StringReplace(Copy(Param, Pos('=', Param) + 1, MaxInt), '"', '', [rfReplaceAll]);
      if PName = 'TYPE' then
      begin
        if P.Kinds <> '' then P.Kinds := P.Kinds + ',';
        P.Kinds := P.Kinds + UpperCase(PVal);
      end
      else if PName = 'CHARSET' then P.Charset := PVal
      else if PName = 'ENCODING' then P.Encoding := UpperCase(PVal);
    end
    else
    begin
      // vCard 2.1 bare parameters: TEL;HOME;VOICE  or  NOTE;QUOTED-PRINTABLE
      if (UpperCase(Param) = 'QUOTED-PRINTABLE') or (UpperCase(Param) = 'BASE64') then
        P.Encoding := UpperCase(Param)
      else
      begin
        if P.Kinds <> '' then P.Kinds := P.Kinds + ',';
        P.Kinds := P.Kinds + UpperCase(Param);
      end;
    end;
  end;
  if P.Encoding = 'QUOTED-PRINTABLE' then P.Value := DecodeQP(P.Value);
  P.Value := ToUTF8(P.Value, P.Charset);
  Result := True;
end;

function ParseVCards(const AText: String): TVCardArray;
var
  Raw, Lines: TStringList;
  k, n: Integer;
  s, Cur: String;
  P: TProp;
  C: TVCard;
  InCard, CurQP: Boolean;
  F: TStringArray;
  Tel: TVCardTel;
  Adr: TVCardAddr;
begin
  Result := nil;
  Raw := TStringList.Create;
  Lines := TStringList.Create;
  try
    Raw.Text := StringReplace(StringReplace(AText, #13#10, #10, [rfReplaceAll]), #13, #10, [rfReplaceAll]);
    // unfold: a line starting with a space or tab continues the one before;
    // in quoted-printable values a trailing "=" joins the next line
    Cur := '';
    CurQP := False;
    for k := 0 to Raw.Count - 1 do
    begin
      s := Raw[k];
      if (Cur <> '') and (s <> '') and (s[1] in [' ', #9]) then
        Cur := Cur + Copy(s, 2, MaxInt)
      else if (Cur <> '') and CurQP and (Cur[Length(Cur)] = '=') then
        Cur := Copy(Cur, 1, Length(Cur) - 1) + s
      else
      begin
        if Cur <> '' then Lines.Add(Cur);
        Cur := s;
        CurQP := Pos('QUOTED-PRINTABLE', UpperCase(Copy(s, 1, Max(0, Pos(':', s))))) > 0;
      end;
    end;
    if Cur <> '' then Lines.Add(Cur);

    InCard := False;
    C := Default(TVCard);
    for k := 0 to Lines.Count - 1 do
    begin
      if not ParseProp(Lines[k], P) then Continue;
      if (P.Name = 'BEGIN') and SameText(Trim(P.Value), 'VCARD') then
      begin
        C := Default(TVCard);
        InCard := True;
        Continue;
      end;
      if not InCard then Continue;
      if (P.Name = 'END') and SameText(Trim(P.Value), 'VCARD') then
      begin
        n := Length(Result);
        SetLength(Result, n + 1);
        Result[n] := C;
        InCard := False;
        Continue;
      end;
      if (P.Encoding = 'BASE64') or (P.Encoding = 'B') then Continue; // photos, logos
      if P.Name = 'FN' then C.FormattedName := Unescape(P.Value)
      else if P.Name = 'N' then
      begin
        F := SplitStructured(P.Value, ';');
        C.Family := Part(F, 0);
        C.Given := Part(F, 1);
        C.Additional := Part(F, 2);
        C.Prefix := Part(F, 3);
        C.Suffix := Part(F, 4);
      end
      else if P.Name = 'NICKNAME' then C.Nickname := Unescape(P.Value)
      else if P.Name = 'ORG' then C.Org := Unescape(StringReplace(P.Value, ';', ' ', [rfReplaceAll]))
      else if P.Name = 'NOTE' then C.Note := Unescape(P.Value)
      else if P.Name = 'X-MANOT-ID' then C.ManotID := StrToIntDef(Trim(P.Value), 0)
      else if P.Name = 'X-MANOT-CONGREGATION' then C.CongCode := Trim(Unescape(P.Value))
      else if P.Name = 'EMAIL' then
      begin
        s := Trim(Unescape(P.Value));
        if LowerCase(Copy(s, 1, 7)) = 'mailto:' then Delete(s, 1, 7);
        if s <> '' then
        begin
          n := Length(C.Emails);
          SetLength(C.Emails, n + 1);
          C.Emails[n] := s;
        end;
      end
      else if P.Name = 'TEL' then
      begin
        s := Trim(Unescape(P.Value));
        if LowerCase(Copy(s, 1, 4)) = 'tel:' then Delete(s, 1, 4);
        if s <> '' then
        begin
          Tel.Number := s;
          Tel.Kinds := P.Kinds;
          n := Length(C.Tels);
          SetLength(C.Tels, n + 1);
          C.Tels[n] := Tel;
        end;
      end
      else if P.Name = 'ADR' then
      begin
        // PO box; extended; street; locality; region; postal code; country
        F := SplitStructured(P.Value, ';');
        Adr.Street := Part(F, 2);
        if Part(F, 1) <> '' then
        begin
          if Adr.Street <> '' then Adr.Street := Adr.Street + LineEnding;
          Adr.Street := Adr.Street + Part(F, 1);
        end;
        if (Adr.Street = '') and (Part(F, 0) <> '') then Adr.Street := 'PO Box ' + Part(F, 0);
        Adr.City := Part(F, 3);
        Adr.Region := Part(F, 4);
        Adr.Postal := Part(F, 5);
        Adr.Country := Part(F, 6);
        Adr.Kinds := P.Kinds;
        if (Adr.Street <> '') or (Adr.City <> '') then
        begin
          n := Length(C.Addrs);
          SetLength(C.Addrs, n + 1);
          C.Addrs[n] := Adr;
        end;
      end;
    end;
  finally
    Raw.Free;
    Lines.Free;
  end;
end;

function PhoneKey(const APhone: String): String;
begin
  Result := OnlyDigits(APhone);
  if (Length(Result) = 11) and (Result[1] = '1') then Delete(Result, 1, 1);
end;

function SplitGivenNames(const AGiven: String): TStringArray;
var
  s: String;
  Parts: TStringArray;
  k, n: Integer;
begin
  Result := nil;
  s := StringReplace(AGiven, ' and ', '&', [rfReplaceAll, rfIgnoreCase]);
  Parts := s.Split(['&', '+', '/']);
  for k := 0 to High(Parts) do
    if Trim(Parts[k]) <> '' then
    begin
      n := Length(Result);
      SetLength(Result, n + 1);
      Result[n] := Trim(Parts[k]);
    end;
end;

{ ---------------------------------------------------------------------------
  Import
  --------------------------------------------------------------------------- }

constructor TVCardImport.Create(AData: TManotData; AIndex: TSearchIndex);
begin
  inherited Create;
  FData := AData;
  FIndex := AIndex;
end;

procedure TVCardImport.Analyze;
var
  k, j, Unsure: Integer;
  How, Who: String;
  Shared: TIntArray;
begin
  for k := 0 to High(Rows) do
  begin
    Rows[k].HHID := MatchCard(Rows[k].Card, How, Unsure, Shared);
    Rows[k].MatchHow := How;
    if Length(Shared) > 1 then
    begin
      Who := '';
      for j := 0 to High(Shared) do
      begin
        if j > 0 then
          if j = High(Shared) then Who := Who + ' and ' else Who := Who + ', ';
        Who := Who + FIndex.DisplayOf(Shared[j]);
      end;
      Rows[k].Status := vsUnsure;
      Rows[k].Action := 'S';
      Rows[k].MatchHow := 'shared ' + How;
      Rows[k].Notes := 'this ' + How + ' belongs to ' + IntToStr(Length(Shared)) +
        ' households: ' + Who + '. Use "Match household" or "New household".';
      Continue;
    end;
    if Rows[k].HHID > 0 then
    begin
      Rows[k].Status := vsMatched;
      Rows[k].Action := 'U';
      Rows[k].Notes := PreviewUpdate(k);
      if Rows[k].Notes = '' then
      begin
        Rows[k].Notes := 'nothing new';
        Rows[k].Action := 'S';
      end;
    end
    else if Unsure > 0 then
    begin
      Rows[k].Status := vsUnsure;
      Rows[k].Action := 'S';
      Rows[k].Notes := 'perhaps ' + FIndex.DisplayOf(Unsure) + '? Use "Match household" or "New household".';
    end
    else
    begin
      Rows[k].Status := vsNew;
      Rows[k].Action := 'N';
      Rows[k].Notes := 'not found: will be a new household';
    end;
  end;
end;

function TVCardImport.Apply: String;
var
  k, Updated, Created, Skipped: Integer;
begin
  Updated := 0;
  Created := 0;
  Skipped := 0;
  for k := 0 to High(Rows) do
    case Rows[k].Action of
      'U':
        if (Rows[k].HHID > 0) and (UpdateHousehold(Rows[k].HHID, Rows[k].Card) <> '') then
          Inc(Updated)
        else
          Inc(Skipped);
      'N':
        begin
          Rows[k].HHID := NewHousehold(Rows[k].Card);
          Inc(Created);
        end;
    else
      Inc(Skipped);
    end;
  Result := ExtractFileName(FFileName) + ': ' + Plural(Created, 'new household', 'new households') +
    ', ' + Plural(Updated, 'household updated', 'households updated') + ', ' +
    Plural(Skipped, 'contact left as it was', 'contacts left as they were') + '.';
  FData.LogChange(tbHousehold, 0, 'Contacts imported: ' + Result);
end;

function TVCardImport.FromThisCongregation(const C: TVCard): Boolean;
begin
  if C.CongCode <> '' then
    Result := SameText(C.CongCode, FData.CongregationCode)
  else
    Result := (Trim(C.Org) <> '') and
      (UTF8CompareText(Trim(C.Org), Trim(FData.GetSetting('SYNAGOGUE'))) = 0);
end;

procedure TVCardImport.LoadFile(const AFileName: String);
var
  FS: TFileStream;
  s: String;
begin
  FFileName := AFileName;
  FS := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyNone);
  try
    SetLength(s, FS.Size);
    if FS.Size > 0 then FS.ReadBuffer(s[1], FS.Size);
  finally
    FS.Free;
  end;
  LoadText(DecodeVCardFile(s));
end;

procedure TVCardImport.LoadText(const AText: String);
var
  Cards: TVCardArray;
  k: Integer;
begin
  Cards := ParseVCards(AText);
  if Length(Cards) = 0 then
    raise Exception.Create('No contact cards (BEGIN:VCARD ... END:VCARD) were found in the file.');
  Rows := nil;
  SetLength(Rows, Length(Cards));
  for k := 0 to High(Cards) do
  begin
    Rows[k] := Default(TVCardRow);
    Rows[k].Card := Cards[k];
  end;
end;

function TVCardImport.MatchCard(const C: TVCard; out AHow: String; out AUnsure: Integer;
  out AShared: TIntArray): Integer;
var
  H, P: TDbf;
  k, n: Integer;
  Hits: TSearchHitArray;
  Phones: TStringList;
  EmailHH, PhoneHH: TIntArray;
  s: String;

  procedure Note(AHHID: Integer; const AEmail, APhone: String);
  var
    j: Integer;
    Key: String;
  begin
    if AHHID <= 0 then Exit;
    for j := 0 to High(C.Emails) do
      if (Trim(AEmail) <> '') and SameText(Trim(AEmail), C.Emails[j]) and
        not IntArrayContains(EmailHH, AHHID) then
        IntArrayAdd(EmailHH, AHHID);
    Key := PhoneKey(APhone);
    if (Key <> '') and (Phones.IndexOf(Key) >= 0) and not IntArrayContains(PhoneHH, AHHID) then
      IntArrayAdd(PhoneHH, AHHID);
  end;

begin
  Result := 0;
  AHow := '';
  AUnsure := 0;
  AShared := nil;
  if (C.ManotID > 0) and FromThisCongregation(C) then
  begin
    H := FData.OpenReader(tbHousehold);
    try
      if H.Locate('ID', C.ManotID, []) then
      begin
        AHow := 'manot ID';
        Exit(C.ManotID);
      end;
    finally
      H.Free;
    end;
  end;
  // email, then phone, on the household or any person in it. Two
  // households can share one (divorced parents keeping the family email, a
  // shared landline): then nothing is picked, and the volunteer chooses.
  EmailHH := nil;
  PhoneHH := nil;
  Phones := TStringList.Create;
  try
    for k := 0 to High(C.Tels) do
      if Length(PhoneKey(C.Tels[k].Number)) >= 7 then Phones.Add(PhoneKey(C.Tels[k].Number));
    H := FData.OpenReader(tbHousehold);
    try
      while not H.EOF do
      begin
        Note(H.FieldByName('ID').AsInteger, H.FieldByName('EMAIL').AsString,
          H.FieldByName('PHONE').AsString);
        H.Next;
      end;
    finally
      H.Free;
    end;
    P := FData.OpenReader(tbPeople);
    try
      while not P.EOF do
      begin
        Note(P.FieldByName('HHID').AsInteger, P.FieldByName('EMAIL').AsString,
          P.FieldByName('PHONE').AsString);
        P.Next;
      end;
    finally
      P.Free;
    end;
  finally
    Phones.Free;
  end;
  if Length(EmailHH) = 1 then
  begin
    AHow := 'email';
    Exit(EmailHH[0]);
  end;
  if Length(EmailHH) > 1 then
  begin
    AHow := 'email';
    AShared := EmailHH;
    AUnsure := EmailHH[0];
    Exit;
  end;
  if Length(PhoneHH) = 1 then
  begin
    AHow := 'phone';
    Exit(PhoneHH[0]);
  end;
  if Length(PhoneHH) > 1 then
  begin
    AHow := 'phone';
    AShared := PhoneHH;
    AUnsure := PhoneHH[0];
    Exit;
  end;
  // a clear name winner (as in the order-form import)
  s := DisplayName(C);
  if s = '' then Exit;
  Hits := FIndex.Search(s, 3, False);
  n := Length(NameWords(s));
  if n = 0 then n := 1;
  if ((Length(Hits) = 1) and (Hits[0].Score >= 80 * n)) or
    ((Length(Hits) > 1) and (Hits[0].Score >= 80 * n) and (Hits[0].Score >= Hits[1].Score + 50)) then
  begin
    Result := Hits[0].ID;
    AHow := 'name (' + Hits[0].Why + ')';
  end
  else if Length(Hits) > 0 then
    AUnsure := Hits[0].ID;
end;

function TVCardImport.PreviewUpdate(ARow: Integer): String;
var
  H, P, A: TDbf;
  C: TVCard;
  HEmail, HPhone, HNames: String;
  Have, HavePhones: TStringList;
  HasAddr: Boolean;
  k: Integer;
  Givens: TStringArray;
  Adds: TStringList;
begin
  Result := '';
  C := Rows[ARow].Card;
  if Rows[ARow].HHID = 0 then Exit;
  Have := TStringList.Create;
  HavePhones := TStringList.Create;
  Adds := TStringList.Create;
  try
    Have.CaseSensitive := False;
    H := FData.OpenReader(tbHousehold);
    try
      if not H.Locate('ID', Rows[ARow].HHID, []) then Exit;
      HEmail := Trim(H.FieldByName('EMAIL').AsString);
      HNames := UTF8LowerCase(H.FieldByName('LEGALNAME').AsString + ' ' + H.FieldByName('DONATEDBY').AsString);
      HPhone := PhoneKey(H.FieldByName('PHONE').AsString);
      if HEmail <> '' then Have.Add(HEmail);
      if HPhone <> '' then HavePhones.Add(HPhone);
    finally
      H.Free;
    end;
    P := FData.OpenReader(tbPeople);
    try
      while not P.EOF do
      begin
        if P.FieldByName('HHID').AsInteger = Rows[ARow].HHID then
        begin
          Have.Add('person:' + UTF8LowerCase(Trim(P.FieldByName('FIRSTNAME').AsString)));
          if Trim(P.FieldByName('EMAIL').AsString) <> '' then Have.Add(Trim(P.FieldByName('EMAIL').AsString));
          if PhoneKey(P.FieldByName('PHONE').AsString) <> '' then
            HavePhones.Add(PhoneKey(P.FieldByName('PHONE').AsString));
        end;
        P.Next;
      end;
    finally
      P.Free;
    end;
    HasAddr := False;
    A := FData.OpenReader(tbAddresses);
    try
      while not A.EOF and not HasAddr do
      begin
        if A.FieldByName('HHID').AsInteger = Rows[ARow].HHID then HasAddr := True;
        A.Next;
      end;
    finally
      A.Free;
    end;
    for k := 0 to High(C.Emails) do
      if Have.IndexOf(C.Emails[k]) < 0 then Adds.Add('email ' + C.Emails[k]);
    for k := 0 to High(C.Tels) do
      if (PhoneKey(C.Tels[k].Number) <> '') and (HavePhones.IndexOf(PhoneKey(C.Tels[k].Number)) < 0) then
        Adds.Add('phone ' + C.Tels[k].Number);
    Givens := SplitGivenNames(C.Given);
    for k := 0 to High(Givens) do
      // a name already in the household's own name counts as known
      if (Have.IndexOf('person:' + UTF8LowerCase(Givens[k])) < 0) and
        (Pos(UTF8LowerCase(Givens[k]), HNames) = 0) then Adds.Add('person ' + Givens[k]);
    if not HasAddr and (Length(C.Addrs) > 0) then
      Adds.Add('address ' + StringReplace(C.Addrs[0].Street, LineEnding, ', ', [rfReplaceAll]));
    if Adds.Count > 0 then
    begin
      Adds.Delimiter := ';';
      Result := 'adds ' + StringReplace(Adds.DelimitedText, ';', ', ', [rfReplaceAll]);
      Result := StringReplace(Result, '"', '', [rfReplaceAll]);
    end;
  finally
    Have.Free;
    HavePhones.Free;
    Adds.Free;
  end;
end;

procedure AddAddressRow(AData: TManotData; AHHID: Integer; const Adr: TVCardAddr);
var
  A: TDbf;
  Lines: TStringArray;
begin
  Lines := Adr.Street.Split([LineEnding]);
  A := AData.Table(tbAddresses);
  A.Append;
  A.FieldByName('ID').AsInteger := AData.NextID(tbAddresses);
  A.FieldByName('HHID').AsInteger := AHHID;
  A.FieldByName('ADDRTYPE').AsString := 'H';
  if Length(Lines) > 0 then AData.SetStr(A.FieldByName('ADDR1'), Trim(Lines[0]));
  if Length(Lines) > 1 then AData.SetStr(A.FieldByName('ADDR2'), Trim(Lines[1]));
  AData.SetStr(A.FieldByName('CITY'), Adr.City);
  AData.SetStr(A.FieldByName('STATE'), Adr.Region);
  AData.SetStr(A.FieldByName('ZIP'), Adr.Postal);
  AData.SetStr(A.FieldByName('COUNTRY'), Adr.Country);
  A.FieldByName('FORBILL').AsBoolean := True;
  A.FieldByName('FORDELIV').AsBoolean := True;
  A.Post;
end;

procedure AddPersonRow(AData: TManotData; AHHID: Integer; const AFirst, ALast, AEmail, APhone: String);
var
  P: TDbf;
begin
  P := AData.Table(tbPeople);
  P.Append;
  P.FieldByName('ID').AsInteger := AData.NextID(tbPeople);
  P.FieldByName('HHID').AsInteger := AHHID;
  AData.SetStr(P.FieldByName('FIRSTNAME'), AFirst);
  AData.SetStr(P.FieldByName('LASTNAME'), ALast);
  P.FieldByName('ROLE').AsString := 'A';
  AData.SetStr(P.FieldByName('EMAIL'), AEmail);
  AData.SetStr(P.FieldByName('PHONE'), APhone);
  P.Post;
end;

function TVCardImport.NewHousehold(const C: TVCard): Integer;
var
  Legal, CardName, Email, Phone: String;
  Givens: TStringArray;
  k: Integer;
  H: TDbf;
begin
  Givens := SplitGivenNames(C.Given);
  if Trim(C.Family) <> '' then
  begin
    Legal := Trim(C.Family);
    if Length(Givens) > 0 then Legal := Legal + ', ' + String.Join(' & ', Givens);
  end
  else
    Legal := DisplayName(C);
  CardName := DisplayName(C);
  Email := '';
  if Length(C.Emails) > 0 then Email := C.Emails[0];
  Result := FData.AddHousehold(Legal, CardName, Email, 'M');
  Phone := '';
  if Length(C.Tels) > 0 then Phone := C.Tels[0].Number;
  if Phone <> '' then
  begin
    H := FData.Table(tbHousehold);
    if FData.LocateID(tbHousehold, Result) then
    begin
      H.Edit;
      FData.SetStr(H.FieldByName('PHONE'), Phone);
      H.Post;
    end;
  end;
  for k := 0 to High(Givens) do
    if (k = 1) and (Length(C.Emails) > 1) then
      AddPersonRow(FData, Result, Givens[k], C.Family, C.Emails[1], '')
    else
      AddPersonRow(FData, Result, Givens[k], C.Family, '', '');
  if Length(C.Addrs) > 0 then AddAddressRow(FData, Result, C.Addrs[0]);
end;

function TVCardImport.UpdateHousehold(AHHID: Integer; const C: TVCard): String;
var
  H: TDbf;
  k, Row, NextEmail, NextPhone: Integer;
  Givens: TStringArray;
  NewEmails, NewPhones: TStringList;
  Email, Phone: String;
begin
  // the preview says what this household is missing
  Row := -1;
  for k := 0 to High(Rows) do
    if (Rows[k].HHID = AHHID) and (DisplayName(Rows[k].Card) = DisplayName(C)) then Row := k;
  if Row < 0 then Exit('');
  Result := PreviewUpdate(Row);
  if Result = '' then Exit;
  NewEmails := TStringList.Create;
  NewPhones := TStringList.Create;
  try
    for k := 0 to High(C.Emails) do
      if Pos('email ' + C.Emails[k], Result) > 0 then NewEmails.Add(C.Emails[k]);
    for k := 0 to High(C.Tels) do
      if Pos('phone ' + C.Tels[k].Number, Result) > 0 then NewPhones.Add(C.Tels[k].Number);
    NextEmail := 0;
    NextPhone := 0;
    // the household's own email and phone, when blank
    H := FData.Table(tbHousehold);
    if FData.LocateID(tbHousehold, AHHID) then
      if ((Trim(H.FieldByName('EMAIL').AsString) = '') and (NewEmails.Count > 0)) or
        ((Trim(H.FieldByName('PHONE').AsString) = '') and (NewPhones.Count > 0)) then
      begin
        H.Edit;
        if (Trim(H.FieldByName('EMAIL').AsString) = '') and (NewEmails.Count > 0) then
        begin
          FData.SetStr(H.FieldByName('EMAIL'), NewEmails[0]);
          NextEmail := 1;
        end;
        if (Trim(H.FieldByName('PHONE').AsString) = '') and (NewPhones.Count > 0) then
        begin
          FData.SetStr(H.FieldByName('PHONE'), NewPhones[0]);
          NextPhone := 1;
        end;
        H.Post;
      end;
    // new people, each taking the next unused email and phone
    Givens := SplitGivenNames(C.Given);
    for k := 0 to High(Givens) do
      if Pos('person ' + Givens[k], Result) > 0 then
      begin
        Email := '';
        Phone := '';
        if NextEmail < NewEmails.Count then
        begin
          Email := NewEmails[NextEmail];
          Inc(NextEmail);
        end;
        if NextPhone < NewPhones.Count then
        begin
          Phone := NewPhones[NextPhone];
          Inc(NextPhone);
        end;
        AddPersonRow(FData, AHHID, Givens[k], C.Family, Email, Phone);
      end;
    // what is left over goes on the first adult without one
    if (NextEmail < NewEmails.Count) or (NextPhone < NewPhones.Count) then
    begin
      H := FData.Table(tbPeople);
      H.First;
      while not H.EOF and ((NextEmail < NewEmails.Count) or (NextPhone < NewPhones.Count)) do
      begin
        if H.FieldByName('HHID').AsInteger = AHHID then
          if ((NextEmail < NewEmails.Count) and (Trim(H.FieldByName('EMAIL').AsString) = '')) or
            ((NextPhone < NewPhones.Count) and (Trim(H.FieldByName('PHONE').AsString) = '')) then
          begin
            H.Edit;
            if (NextEmail < NewEmails.Count) and (Trim(H.FieldByName('EMAIL').AsString) = '') then
            begin
              FData.SetStr(H.FieldByName('EMAIL'), NewEmails[NextEmail]);
              Inc(NextEmail);
            end;
            if (NextPhone < NewPhones.Count) and (Trim(H.FieldByName('PHONE').AsString) = '') then
            begin
              FData.SetStr(H.FieldByName('PHONE'), NewPhones[NextPhone]);
              Inc(NextPhone);
            end;
            H.Post;
          end;
        H.Next;
      end;
    end;
    if (Pos('address ', Result) > 0) and (Length(C.Addrs) > 0) then
      AddAddressRow(FData, AHHID, C.Addrs[0]);
  finally
    NewEmails.Free;
    NewPhones.Free;
  end;
end;

end.
