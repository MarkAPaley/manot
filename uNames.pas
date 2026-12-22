{ manot - uNames.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

{ ==============================================================================
   uNames

   Name normalization and sound-alike coding for the household search box.

   * FoldToASCII: upper-cases and strips accents (Muller from Müller,
     ZOE from Zoë), keeping only A-Z, digits and single spaces.

   * DaitchMokotoff: Daitch-Mokotoff Soundex (Gary Mokotoff and Randy
     Daitch, 1985), designed for Jewish and Eastern European surnames. Unlike
     classic Soundex it codes letter groups (SCH, SZ, CZ, TSCH, ZH ...), does
     not anchor on the first letter (Cohen = Kohen), and an ambiguous name
     gets several codes. The rules table and the "similar adjacent codes are
     written once" behaviour follow the published table and the widely used
     Apache Commons Codec implementation; a vowel between two consonants
     with the same code lets both be written (Rosenberg -> 946795).

   * Skeleton codes (DaitchMokotoff with AVowelsSeparate = False): the same
     digits, but vowels no longer separate repeats. This is the bridge to
     Hebrew script, which mostly omits vowels: Cohen and כהן both give 56.

   * Hebrew: NormalizeHebrew removes vowel points and cantillation and turns
     final letters into regular ones; HebrewToLatinSkeleton writes the
     consonants out in Latin letters so they can be skeleton-coded.

   * HebrewLatinMatch: the stricter bridge used by the search box. Skeleton
     digits lump K, KH and H together (Cohen = Hannah = 56), so it instead
     lines the Hebrew letters up with the Latin consonants one by one, each
     Hebrew letter accepting only its usual spellings.

   * EditDistance: Damerau-Levenshtein (optimal string alignment), for typos
     such as Rosenburg / Rosenberg.

   All functions take and return UTF-8 Strings and are Unicode-safe.
============================================================================== }

unit uNames;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

function FoldToASCII(const s: String): String;
// Daitch-Mokotoff codes for one name (several when the name is ambiguous),
// each six digits. AVowelsSeparate = False gives the shorter "skeleton"
// codes described above (not padded). '' input gives an empty array.
function DaitchMokotoff(const AName: String; AVowelsSeparate: Boolean = True): TStringArray;
function DaitchMokotoffStr(const AName: String): String; // codes joined by '|'

function ContainsHebrew(const s: String): Boolean;
function NormalizeHebrew(const s: String; ADropVavYud: Boolean = False): String;
function HebrewToLatinSkeleton(const s: String; AKeepVav: Boolean): String;
// True when the Latin word is a plausible spelling of the Hebrew word, letter
// by letter: Cohen, Kohn = כהן; Levi = לוי; Hannah, Chana = חנה; but not
// Hannah = כהן or Leah = לוי. See the implementation for the rules.
function HebrewLatinMatch(const AHebrew, ALatin: String): Boolean;

function EditDistance(const A, B: String): Integer;

// Splits on anything that is not a letter or digit (UTF-8 aware), drops
// empty pieces and the joining words AND / & / ו (Hebrew "and" prefix is
// left alone; only the stand-alone word is dropped).
function NameWords(const s: String): TStringArray;

// Built-in nickname pairs, "NICK=FORMAL", used to seed NICKNAME.DBF.
function DefaultNicknames: TStringArray;

implementation

uses
  LazUTF8;

type
  TDMRule = record
    Pat: String;
    AtStart, BeforeVowel, Other: String; // '|' separates alternatives; '' = not coded
  end;

const
  DM_RULES: array[0..119] of TDMRule = (
    (Pat: 'AI'; AtStart: '0'; BeforeVowel: '1'; Other: ''),
    (Pat: 'AJ'; AtStart: '0'; BeforeVowel: '1'; Other: ''),
    (Pat: 'AY'; AtStart: '0'; BeforeVowel: '1'; Other: ''),
    (Pat: 'AU'; AtStart: '0'; BeforeVowel: '7'; Other: ''),
    (Pat: 'A'; AtStart: '0'; BeforeVowel: ''; Other: ''),
    (Pat: 'B'; AtStart: '7'; BeforeVowel: '7'; Other: '7'),
    (Pat: 'CHS'; AtStart: '5'; BeforeVowel: '54'; Other: '54'),
    (Pat: 'CH'; AtStart: '5|4'; BeforeVowel: '5|4'; Other: '5|4'),
    (Pat: 'CK'; AtStart: '5|45'; BeforeVowel: '5|45'; Other: '5|45'),
    (Pat: 'CSZ'; AtStart: '4'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'CZS'; AtStart: '4'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'CZ'; AtStart: '4'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'CS'; AtStart: '4'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'C'; AtStart: '5|4'; BeforeVowel: '5|4'; Other: '5|4'),
    (Pat: 'DRZ'; AtStart: '4'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'DRS'; AtStart: '4'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'DSH'; AtStart: '4'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'DSZ'; AtStart: '4'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'DS'; AtStart: '4'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'DZH'; AtStart: '4'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'DZS'; AtStart: '4'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'DZ'; AtStart: '4'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'DT'; AtStart: '3'; BeforeVowel: '3'; Other: '3'),
    (Pat: 'D'; AtStart: '3'; BeforeVowel: '3'; Other: '3'),
    (Pat: 'EI'; AtStart: '0'; BeforeVowel: '1'; Other: ''),
    (Pat: 'EJ'; AtStart: '0'; BeforeVowel: '1'; Other: ''),
    (Pat: 'EY'; AtStart: '0'; BeforeVowel: '1'; Other: ''),
    (Pat: 'EU'; AtStart: '1'; BeforeVowel: '1'; Other: ''),
    (Pat: 'E'; AtStart: '0'; BeforeVowel: ''; Other: ''),
    (Pat: 'FB'; AtStart: '7'; BeforeVowel: '7'; Other: '7'),
    (Pat: 'F'; AtStart: '7'; BeforeVowel: '7'; Other: '7'),
    (Pat: 'G'; AtStart: '5'; BeforeVowel: '5'; Other: '5'),
    (Pat: 'H'; AtStart: '5'; BeforeVowel: '5'; Other: ''),
    (Pat: 'IA'; AtStart: '1'; BeforeVowel: ''; Other: ''),
    (Pat: 'IE'; AtStart: '1'; BeforeVowel: ''; Other: ''),
    (Pat: 'IO'; AtStart: '1'; BeforeVowel: ''; Other: ''),
    (Pat: 'IU'; AtStart: '1'; BeforeVowel: ''; Other: ''),
    (Pat: 'I'; AtStart: '0'; BeforeVowel: ''; Other: ''),
    (Pat: 'J'; AtStart: '1|4'; BeforeVowel: '|4'; Other: '|4'),
    (Pat: 'KS'; AtStart: '5'; BeforeVowel: '54'; Other: '54'),
    (Pat: 'KH'; AtStart: '5'; BeforeVowel: '5'; Other: '5'),
    (Pat: 'K'; AtStart: '5'; BeforeVowel: '5'; Other: '5'),
    (Pat: 'L'; AtStart: '8'; BeforeVowel: '8'; Other: '8'),
    (Pat: 'MN'; AtStart: '66'; BeforeVowel: '66'; Other: '66'),
    (Pat: 'M'; AtStart: '6'; BeforeVowel: '6'; Other: '6'),
    (Pat: 'NM'; AtStart: '66'; BeforeVowel: '66'; Other: '66'),
    (Pat: 'N'; AtStart: '6'; BeforeVowel: '6'; Other: '6'),
    (Pat: 'OI'; AtStart: '0'; BeforeVowel: '1'; Other: ''),
    (Pat: 'OJ'; AtStart: '0'; BeforeVowel: '1'; Other: ''),
    (Pat: 'OY'; AtStart: '0'; BeforeVowel: '1'; Other: ''),
    (Pat: 'O'; AtStart: '0'; BeforeVowel: ''; Other: ''),
    (Pat: 'PF'; AtStart: '7'; BeforeVowel: '7'; Other: '7'),
    (Pat: 'PH'; AtStart: '7'; BeforeVowel: '7'; Other: '7'),
    (Pat: 'P'; AtStart: '7'; BeforeVowel: '7'; Other: '7'),
    (Pat: 'Q'; AtStart: '5'; BeforeVowel: '5'; Other: '5'),
    (Pat: 'RZ'; AtStart: '94|4'; BeforeVowel: '94|4'; Other: '94|4'),
    (Pat: 'RS'; AtStart: '94|4'; BeforeVowel: '94|4'; Other: '94|4'),
    (Pat: 'R'; AtStart: '9'; BeforeVowel: '9'; Other: '9'),
    (Pat: 'SCHTSCH'; AtStart: '2'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'SCHTSH'; AtStart: '2'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'SCHTCH'; AtStart: '2'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'SHTCH'; AtStart: '2'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'SHCH'; AtStart: '2'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'SHTSH'; AtStart: '2'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'SCHT'; AtStart: '2'; BeforeVowel: '43'; Other: '43'),
    (Pat: 'SCHD'; AtStart: '2'; BeforeVowel: '43'; Other: '43'),
    (Pat: 'SHT'; AtStart: '2'; BeforeVowel: '43'; Other: '43'),
    (Pat: 'SCH'; AtStart: '4'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'STCH'; AtStart: '2'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'STSCH'; AtStart: '2'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'STRZ'; AtStart: '2'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'STRS'; AtStart: '2'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'STSH'; AtStart: '2'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'SZCZ'; AtStart: '2'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'SZCS'; AtStart: '2'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'SZT'; AtStart: '2'; BeforeVowel: '43'; Other: '43'),
    (Pat: 'SHD'; AtStart: '2'; BeforeVowel: '43'; Other: '43'),
    (Pat: 'SZD'; AtStart: '2'; BeforeVowel: '43'; Other: '43'),
    (Pat: 'SD'; AtStart: '2'; BeforeVowel: '43'; Other: '43'),
    (Pat: 'SH'; AtStart: '4'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'SC'; AtStart: '2'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'ST'; AtStart: '2'; BeforeVowel: '43'; Other: '43'),
    (Pat: 'SZ'; AtStart: '4'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'S'; AtStart: '4'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'TTSCH'; AtStart: '4'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'TSCH'; AtStart: '4'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'TTCH'; AtStart: '4'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'TCH'; AtStart: '4'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'TH'; AtStart: '3'; BeforeVowel: '3'; Other: '3'),
    (Pat: 'TRZ'; AtStart: '4'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'TRS'; AtStart: '4'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'TSH'; AtStart: '4'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'TTSZ'; AtStart: '4'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'TTS'; AtStart: '4'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'TTZ'; AtStart: '4'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'TZS'; AtStart: '4'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'TSZ'; AtStart: '4'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'TS'; AtStart: '4'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'TC'; AtStart: '4'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'TZ'; AtStart: '4'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'T'; AtStart: '3'; BeforeVowel: '3'; Other: '3'),
    (Pat: 'UI'; AtStart: '0'; BeforeVowel: '1'; Other: ''),
    (Pat: 'UJ'; AtStart: '0'; BeforeVowel: '1'; Other: ''),
    (Pat: 'UY'; AtStart: '0'; BeforeVowel: '1'; Other: ''),
    (Pat: 'UE'; AtStart: '0'; BeforeVowel: ''; Other: ''),
    (Pat: 'U'; AtStart: '0'; BeforeVowel: ''; Other: ''),
    (Pat: 'V'; AtStart: '7'; BeforeVowel: '7'; Other: '7'),
    (Pat: 'W'; AtStart: '7'; BeforeVowel: '7'; Other: '7'),
    (Pat: 'X'; AtStart: '5'; BeforeVowel: '54'; Other: '54'),
    (Pat: 'Y'; AtStart: '1'; BeforeVowel: ''; Other: ''),
    (Pat: 'ZHDZH'; AtStart: '2'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'ZDZH'; AtStart: '2'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'ZDZ'; AtStart: '2'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'ZHD'; AtStart: '2'; BeforeVowel: '43'; Other: '43'),
    (Pat: 'ZD'; AtStart: '2'; BeforeVowel: '43'; Other: '43'),
    (Pat: 'ZSCH'; AtStart: '4'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'ZSH'; AtStart: '4'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'ZH'; AtStart: '4'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'ZS'; AtStart: '4'; BeforeVowel: '4'; Other: '4'),
    (Pat: 'Z'; AtStart: '4'; BeforeVowel: '4'; Other: '4')
  );

  DM_MAX_BRANCHES = 32;
  DM_CODE_LEN = 6;

{ ---- ASCII folding ---- }

function FoldChar(c: UnicodeChar): String;
begin
  case c of
    'A'..'Z', '0'..'9': Result := String(c);
    'a'..'z': Result := UpCase(Char(c));
    #$00C0..#$00C5, #$00E0..#$00E5, #$0100..#$0105: Result := 'A';
    #$00C6, #$00E6: Result := 'AE';
    #$00C7, #$00E7, #$0106..#$010D: Result := 'C';
    #$00D0, #$00F0, #$010E..#$0111: Result := 'D';
    #$00C8..#$00CB, #$00E8..#$00EB, #$0112..#$011B: Result := 'E';
    #$011C..#$0123: Result := 'G';
    #$0124..#$0127: Result := 'H';
    #$00CC..#$00CF, #$00EC..#$00EF, #$0128..#$0131: Result := 'I';
    #$0134, #$0135: Result := 'J';
    #$0136, #$0137: Result := 'K';
    #$0139..#$0142: Result := 'L';
    #$00D1, #$00F1, #$0143..#$0148: Result := 'N';
    #$00D2..#$00D6, #$00D8, #$00F2..#$00F6, #$00F8, #$014C..#$0151: Result := 'O';
    #$0152, #$0153: Result := 'OE';
    #$0154..#$0159: Result := 'R';
    #$015A..#$0161: Result := 'S';
    #$00DF: Result := 'SS';
    #$0162..#$0167: Result := 'T';
    #$00D9..#$00DC, #$00F9..#$00FC, #$0168..#$0173: Result := 'U';
    #$0174, #$0175: Result := 'W';
    #$00DD, #$00FD, #$00FF, #$0176..#$0178: Result := 'Y';
    #$0179..#$017E: Result := 'Z';
    else
      Result := ' ';
  end;
end;

function FoldToASCII(const s: String): String;
var
  u: UnicodeString;
  i: Integer;
  piece: String;
begin
  u := UTF8Decode(s);
  Result := '';
  for i := 1 to Length(u) do
  begin
    piece := FoldChar(u[i]);
    if (piece = ' ') and ((Result = '') or (Result[Length(Result)] = ' ')) then
      Continue;
    Result := Result + piece;
  end;
  Result := Trim(Result);
end;

{ ---- Daitch-Mokotoff ---- }

type
  TDMBranch = record
    Code: String;
    Last: String;
    HasLast: Boolean;
  end;
  TDMBranchArray = array of TDMBranch;

procedure AddBranch(var AList: TDMBranchArray; const B: TDMBranch);
var
  k: Integer;
begin
  for k := 0 to High(AList) do
    if (AList[k].Code = B.Code) and (AList[k].Last = B.Last) and
      (AList[k].HasLast = B.HasLast) then Exit;
  if Length(AList) >= DM_MAX_BRANCHES then Exit;
  SetLength(AList, Length(AList) + 1);
  AList[High(AList)] := B;
end;

{ ---- Hebrew ---- }

function ContainsHebrew(const s: String): Boolean;
var
  u: UnicodeString;
  i: Integer;
begin
  u := UTF8Decode(s);
  for i := 1 to Length(u) do
    if (u[i] >= #$05D0) and (u[i] <= #$05EA) then Exit(True);
  Result := False;
end;

function DaitchMokotoffStr(const AName: String): String;
var
  Codes: TStringArray;
  k: Integer;
begin
  Result := '';
  Codes := DaitchMokotoff(AName, True);
  for k := 0 to High(Codes) do
  begin
    if k > 0 then Result := Result + '|';
    Result := Result + Codes[k];
  end;
end;

function DefaultNicknames: TStringArray;
const
  PAIRS: array[0..95] of String = (
    'BOB=ROBERT', 'BOBBY=ROBERT', 'ROB=ROBERT', 'ROBBIE=ROBERT',
    'BILL=WILLIAM', 'BILLY=WILLIAM', 'WILL=WILLIAM', 'LIAM=WILLIAM',
    'ZEV=WILLIAM', 'JIM=JAMES', 'JIMMY=JAMES', 'JAMIE=JAMES',
    'JOE=JOSEPH', 'JOEY=JOSEPH', 'YOSEF=JOSEPH', 'YOSSI=JOSEPH',
    'MIKE=MICHAEL', 'MICKEY=MICHAEL', 'MICHA=MICHAEL', 'MIKHAEL=MICHAEL',
    'DAVE=DAVID', 'DAVEY=DAVID', 'DUDI=DAVID', 'DOVID=DAVID',
    'SAM=SAMUEL', 'SAMMY=SAMUEL', 'SHMUEL=SAMUEL', 'SHMULIK=SAMUEL',
    'BEN=BENJAMIN', 'BENNY=BENJAMIN', 'BINYAMIN=BENJAMIN', 'BENJI=BENJAMIN',
    'DAN=DANIEL', 'DANNY=DANIEL', 'ABE=ABRAHAM', 'AVI=ABRAHAM',
    'AVRAHAM=ABRAHAM', 'AVRUMI=ABRAHAM', 'IKE=ISAAC', 'YITZCHAK=ISAAC',
    'YITZHAK=ISAAC', 'IZZY=ISRAEL', 'YISRAEL=ISRAEL', 'SRULY=ISRAEL',
    'JAKE=JACOB', 'YAAKOV=JACOB', 'YANKEL=JACOB', 'KOBI=JACOB',
    'MOSHE=MOSES', 'MOE=MOSES', 'MORRIS=MOSES', 'MOISHE=MOSES',
    'CHAIM=HYMAN', 'HAIM=HYMAN', 'HY=HYMAN', 'CHAYA=IDA',
    'HAYA=IDA', 'SALLY=SARAH', 'SARA=SARAH', 'SURI=SARAH',
    'RIVKA=REBECCA', 'RIVKAH=REBECCA', 'BECKY=REBECCA', 'REBEKAH=REBECCA',
    'LEA=LEAH', 'MIMI=MIRIAM', 'CHANA=HANNAH', 'HANNA=HANNAH',
    'DEBBIE=DEBORAH', 'DEVORAH=DEBORAH', 'DEB=DEBORAH', 'DVORA=DEBORAH',
    'LIZ=ELIZABETH', 'BETH=ELIZABETH', 'BETSY=ELIZABETH', 'ELISHEVA=ELIZABETH',
    'ELI=ELIJAH', 'ELIYAHU=ELIJAH', 'JON=JONATHAN', 'YONATAN=JONATHAN',
    'NATE=NATHAN', 'NATAN=NATHAN', 'TOVA=TOBY', 'TOVAH=TOBY',
    'JUDY=JUDITH', 'YEHUDIT=JUDITH', 'SUE=SUSAN', 'SUSIE=SUSAN',
    'SHOSHANA=SUSAN', 'LARRY=LAWRENCE', 'LENNY=LEONARD', 'ARYEH=ARI',
    'ED=EDWARD', 'TED=EDWARD', 'RICK=RICHARD', 'DICK=RICHARD');
var
  k: Integer;
begin
  Result := nil;
  SetLength(Result, Length(PAIRS));
  for k := 0 to High(PAIRS) do Result[k] := PAIRS[k];
end;

{ ---- edit distance ---- }

{ ---- Hebrew / Latin spelling match ----

  The Latin word is cut into consonant tokens (vowels only separate them;
  SCH, CH, KH, SH, PH, TH, TZ, TS, CK, SZ, ZH count as one; a doubled letter
  counts once; a soft C is an S). A final H after a vowel (Leah, Noah) and a
  Y that is not the first letter may be skipped; so may a leading vav ("and"). A word starting with a
  vowel must be a Hebrew word starting with alef, ayin or yud, and the
  other way round; a word-initial kaf or bet is only K or B. The Hebrew letters (doubled vav and yud counted once) must then
  consume the tokens in order, each letter only a token it is usually
  written as. Alef and ayin are silent; he, vav and yud may be silent too,
  free at the end of the word, otherwise at a cost of 1. A match costs at
  most 1, and a word with a single consonant (Leah, Eli) must cost 0, so
  Leah = לאה but Leah <> לוי. }

type
  THLToken = record
    T: String;
    Optional: Boolean;
  end;
  THLTokens = array of THLToken;

function EditDistance(const A, B: String): Integer;
var
  ua, ub: UnicodeString;
  d: array of array of Integer;
  i, j, cost, la, lb: Integer;
begin
  ua := UTF8Decode(UTF8UpperCase(A));
  ub := UTF8Decode(UTF8UpperCase(B));
  la := Length(ua);
  lb := Length(ub);
  if la = 0 then Exit(lb);
  if lb = 0 then Exit(la);
  SetLength(d, la + 1, lb + 1);
  for i := 0 to la do d[i, 0] := i;
  for j := 0 to lb do d[0, j] := j;
  for i := 1 to la do
    for j := 1 to lb do
    begin
      if ua[i] = ub[j] then cost := 0 else cost := 1;
      d[i, j] := d[i - 1, j] + 1;
      if d[i, j - 1] + 1 < d[i, j] then d[i, j] := d[i, j - 1] + 1;
      if d[i - 1, j - 1] + cost < d[i, j] then d[i, j] := d[i - 1, j - 1] + cost;
      if (i > 1) and (j > 1) and (ua[i] = ub[j - 1]) and (ua[i - 1] = ub[j]) and
        (d[i - 2, j - 2] + cost < d[i, j]) then
        d[i, j] := d[i - 2, j - 2] + cost;
    end;
  Result := d[la, lb];
end;

function HebrewToLatinSkeleton(const s: String; AKeepVav: Boolean): String;
var
  u: UnicodeString;
  i: Integer;
  c, nextc: UnicodeChar;
begin
  u := UTF8Decode(NormalizeHebrew(s, False));
  Result := '';
  for i := 1 to Length(u) do
  begin
    c := u[i];
    if i < Length(u) then nextc := u[i + 1] else nextc := ' ';
    case c of
      #$05D1: Result := Result + 'B';
      #$05D2: Result := Result + 'G';
      #$05D3: Result := Result + 'D';
      #$05D4: if not ((nextc = ' ') or (i = Length(u))) then Result := Result + 'H'; // word-final he is a vowel
      #$05D5: if AKeepVav then Result := Result + 'V';
      #$05D6: Result := Result + 'Z';
      #$05D7: Result := Result + 'KH';
      #$05D8: Result := Result + 'T';
      #$05DB: Result := Result + 'K';
      #$05DC: Result := Result + 'L';
      #$05DE: Result := Result + 'M';
      #$05E0: Result := Result + 'N';
      #$05E1: Result := Result + 'S';
      #$05E4: Result := Result + 'P';
      #$05E6: Result := Result + 'TZ';
      #$05E7: Result := Result + 'K';
      #$05E8: Result := Result + 'R';
      #$05E9: Result := Result + 'SH';
      #$05EA: Result := Result + 'T';
      ' ': Result := Result + ' ';
      // alef, ayin and yud are (mostly) vowels here: not written
    end;
  end;
  Result := Trim(Result);
end;

// Does Hebrew letter C (final forms already folded) spell token T? At the
// start of a word kaf and bet have a dagesh: K and B, never CH or V.
function HLAccepts(C: UnicodeChar; const T: String; AInitial: Boolean): Boolean;

  function OneOf(const AList: array of String): Boolean;
  var
    k: Integer;
  begin
    for k := 0 to High(AList) do
      if AList[k] = T then Exit(True);
    Result := False;
  end;

begin
  if AInitial and (C = #$05D1) then Exit(T = 'B');
  if AInitial and (C = #$05DB) then Exit(OneOf(['K', 'C', 'CK', 'Q']));
  case C of
    #$05D1: Result := OneOf(['B', 'V', 'W']);                    // bet
    #$05D2: Result := OneOf(['G', 'J']);                         // gimel
    #$05D3: Result := OneOf(['D']);                              // dalet
    #$05D4: Result := OneOf(['H']);                              // he
    #$05D5: Result := OneOf(['V', 'W']);                         // vav
    #$05D6: Result := OneOf(['Z', 'S', 'ZH']);                   // zayin
    #$05D7: Result := OneOf(['CH', 'KH', 'H']);                  // het
    #$05D8: Result := OneOf(['T', 'TH']);                        // tet
    #$05D9: Result := OneOf(['Y', 'J']);                         // yud
    #$05DB: Result := OneOf(['K', 'C', 'CH', 'KH', 'CK', 'Q']);  // kaf
    #$05DC: Result := OneOf(['L']);                              // lamed
    #$05DE: Result := OneOf(['M']);                              // mem
    #$05E0: Result := OneOf(['N']);                              // nun
    #$05E1: Result := OneOf(['S', 'C', 'Z']);                    // samekh
    #$05E4: Result := OneOf(['P', 'F', 'PH']);                   // pe
    #$05E6: Result := OneOf(['TZ', 'TS', 'Z', 'C', 'TSCH', 'CH']); // tsadi
    #$05E7: Result := OneOf(['K', 'C', 'Q', 'CK']);              // qof
    #$05E8: Result := OneOf(['R']);                              // resh
    #$05E9: Result := OneOf(['SH', 'S', 'SCH', 'SZ']);           // shin
    #$05EA: Result := OneOf(['T', 'TH', 'S']);                   // tav
  else
    Result := False;
  end;
end;

function HLLatinTokens(const ALatin: String): THLTokens;
const
  DIGRAPHS: array[0..11] of String = ('TSCH', 'SCH', 'CH', 'KH', 'SH', 'PH',
    'TH', 'TZ', 'TS', 'CK', 'SZ', 'ZH');
var
  f, s, t: String;
  i, k, n: Integer;
  AfterVowel: Boolean;
begin
  Result := nil;
  f := FoldToASCII(ALatin);
  s := '';
  for i := 1 to Length(f) do
    if f[i] in ['A'..'Z'] then s := s + f[i];
  i := 1;
  AfterVowel := False;
  while i <= Length(s) do
  begin
    if s[i] in ['A', 'E', 'I', 'O', 'U'] then
    begin
      AfterVowel := True;
      Inc(i);
      Continue;
    end;
    t := s[i];
    // A soft C (Cecil, Lucy) is an S.
    if (t = 'C') and (i < Length(s)) and (s[i + 1] in ['E', 'I', 'Y']) then
      t := 'S'
    else
    for k := 0 to High(DIGRAPHS) do
      if Copy(s, i, Length(DIGRAPHS[k])) = DIGRAPHS[k] then
      begin
        t := DIGRAPHS[k];
        Break;
      end;
    n := Length(Result);
    // Doubled letters (Hannah, Rossi) are one sound.
    if (n > 0) and not AfterVowel and (Result[n - 1].T = t) then
    begin
      Inc(i, Length(t));
      Continue;
    end;
    SetLength(Result, n + 1);
    Result[n].T := t;
    // Y is often a vowel (Levy), but not at the start (Yael).
    Result[n].Optional := ((t = 'Y') and (i > 1)) or
      ((t = 'H') and AfterVowel and (i = Length(s)));
    AfterVowel := False;
    Inc(i, Length(t));
  end;
end;

function HebrewLatinMatch(const AHebrew, ALatin: String): Boolean;
const
  NONE = 99;
var
  u, h: UnicodeString;
  Tok: THLTokens;
  Cost: array of array of Integer;
  i, j, m, n, Silent, Needed: Integer;
  c: UnicodeChar;
  LatinVowel: Boolean;
begin
  Result := False;
  u := UTF8Decode(NormalizeHebrew(AHebrew, False));
  h := '';
  for i := 1 to Length(u) do
  begin
    c := u[i];
    if (c < #$05D0) or (c > #$05EA) then Continue;
    if (h <> '') and (c = h[Length(h)]) and ((c = #$05D5) or (c = #$05D9)) then
      Continue; // וו and יי are one letter
    h := h + c;
  end;
  Tok := HLLatinTokens(ALatin);
  m := Length(h);
  n := Length(Tok);
  Needed := 0;
  for j := 0 to n - 1 do
    if not Tok[j].Optional then Inc(Needed);
  if (m = 0) or (Needed = 0) then Exit;
  // A word that starts with a vowel (Ari, Ocean) is written with alef, ayin
  // or yud first (ארי), and one that starts with alef or ayin (אלי) is
  // spelled with a vowel first (Eli). A vav in front is "and" (ואלי).
  LatinVowel := FoldToASCII(ALatin) <> '';
  if LatinVowel then
    LatinVowel := FoldToASCII(ALatin)[1] in ['A', 'E', 'I', 'O', 'U'];
  i := 1;
  if (m > 1) and (h[1] = #$05D5) then i := 2;
  if LatinVowel and not ((h[i] = #$05D0) or (h[i] = #$05E2) or (h[i] = #$05D9)) then Exit;
  if not LatinVowel and ((h[i] = #$05D0) or (h[i] = #$05E2)) then Exit;

  // Cost[i][j]: cheapest way for the first i letters to spell the first j tokens.
  SetLength(Cost, m + 1, n + 1);
  for i := 0 to m do
    for j := 0 to n do
      Cost[i][j] := NONE;
  Cost[0][0] := 0;
  for i := 0 to m do
    for j := 0 to n do
    begin
      if Cost[i][j] = NONE then Continue;
      // skip an optional Latin token
      if (j < n) and Tok[j].Optional and (Cost[i][j] < Cost[i][j + 1]) then
        Cost[i][j + 1] := Cost[i][j];
      if i = m then Continue;
      c := h[i + 1];
      // the letter spells the next token
      if (j < n) and HLAccepts(c, Tok[j].T, i = 0) and (Cost[i][j] < Cost[i + 1][j + 1]) then
        Cost[i + 1][j + 1] := Cost[i][j];
      // the letter is silent
      case c of
        #$05D0, #$05E2: Silent := 0;                    // alef, ayin
        #$05D4, #$05D5, #$05D9:                         // he, vav, yud
          // free at the end, and a vav in front ("and") is free too
          if (i + 1 = m) or ((i = 0) and (c = #$05D5)) then Silent := 0 else Silent := 1;
      else
        Silent := NONE;
      end;
      if (Silent < NONE) and (Cost[i][j] + Silent < Cost[i + 1][j]) then
        Cost[i + 1][j] := Cost[i][j] + Silent;
    end;
  if Needed <= 1 then
    Result := Cost[m][n] = 0
  else
    Result := Cost[m][n] <= 1;
end;

function IsDMVowel(c: Char): Boolean; inline;
begin
  Result := c in ['A', 'E', 'I', 'O', 'U'];
end;

function DaitchMokotoff(const AName: String; AVowelsSeparate: Boolean): TStringArray;
var
  Input, Folded, Alts, Repl: String;
  Branches, NewBranches: TDMBranchArray;
  i, r, Best, BestLen, k, b, p: Integer;
  AltList: TStringList;
  NB: TDMBranch;
  Append: Boolean;
begin
  Result := nil;
  // Letters only; spaces and punctuation are ignored.
  Input := '';
  Folded := FoldToASCII(AName);
  for i := 1 to Length(Folded) do
    if Folded[i] in ['A'..'Z'] then Input := Input + Folded[i];
  if Input = '' then Exit;

  SetLength(Branches, 1);
  Branches[0].Code := '';
  Branches[0].Last := '';
  Branches[0].HasLast := False;
  AltList := TStringList.Create;
  try
    AltList.Delimiter := '|';
    AltList.StrictDelimiter := True;
    i := 1;
    while i <= Length(Input) do
    begin
      Best := -1;
      BestLen := 0;
      for r := 0 to High(DM_RULES) do
        if (Length(DM_RULES[r].Pat) > BestLen) and
          (Copy(Input, i, Length(DM_RULES[r].Pat)) = DM_RULES[r].Pat) then
        begin
          Best := r;
          BestLen := Length(DM_RULES[r].Pat);
        end;
      if Best < 0 then
      begin
        Inc(i);
        Continue;
      end;
      if i = 1 then
        Alts := DM_RULES[Best].AtStart
      else if (i + BestLen <= Length(Input)) and IsDMVowel(Input[i + BestLen]) then
        Alts := DM_RULES[Best].BeforeVowel
      else
        Alts := DM_RULES[Best].Other;
      AltList.DelimitedText := Alts;
      if AltList.Count = 0 then AltList.Add('');
      NewBranches := nil;
      for b := 0 to High(Branches) do
        for k := 0 to AltList.Count - 1 do
        begin
          NB := Branches[b];
          Repl := AltList[k];
          if Repl = '' then
          begin
            // A vowel (not coded): it separates repeats unless we are
            // building skeleton codes.
            if AVowelsSeparate then
            begin
              NB.Last := '';
              NB.HasLast := True;
            end;
          end
          else
          begin
            p := Length(NB.Last) - Length(Repl) + 1;
            Append := (not NB.HasLast) or (p < 1) or
              (Copy(NB.Last, p, Length(Repl)) <> Repl);
            if Append then NB.Code := NB.Code + Repl;
            NB.Last := Repl;
            NB.HasLast := True;
          end;
          AddBranch(NewBranches, NB);
        end;
      Branches := NewBranches;
      Inc(i, BestLen);
    end;
  finally
    AltList.Free;
  end;

  for b := 0 to High(Branches) do
  begin
    Repl := Branches[b].Code;
    if AVowelsSeparate then
    begin
      Repl := Copy(Repl, 1, DM_CODE_LEN);
      while Length(Repl) < DM_CODE_LEN do Repl := Repl + '0';
    end;
    if Repl = '' then Continue;
    Append := True;
    for k := 0 to High(Result) do
      if Result[k] = Repl then Append := False;
    if Append then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := Repl;
    end;
  end;
end;

{ ---- words ---- }

function NameWords(const s: String): TStringArray;
var
  u, w: UnicodeString;
  i: Integer;
  c: UnicodeChar;

  procedure Flush;
  var
    t: String;
  begin
    if w = '' then Exit;
    t := UTF8Encode(w);
    w := '';
    if (UTF8UpperCase(t) = 'AND') or (t = #$D7#$95) then Exit;
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)] := t;
  end;

begin
  Result := nil;
  u := UTF8Decode(s);
  w := '';
  for i := 1 to Length(u) do
  begin
    c := u[i];
    if ((c >= 'A') and (c <= 'Z')) or ((c >= 'a') and (c <= 'z')) or
      ((c >= '0') and (c <= '9')) or (c = '''') or
      ((Ord(c) >= $00C0) and not ((Ord(c) >= $2000) and (Ord(c) <= $206F)) and
      (c <> #$05BE) and (c <> #$00D7) and (c <> #$00F7)) then
      w := w + c
    else
      Flush;
  end;
  Flush;
end;

function NormalizeHebrew(const s: String; ADropVavYud: Boolean): String;
var
  u, o: UnicodeString;
  i: Integer;
  c: UnicodeChar;
begin
  u := UTF8Decode(s);
  o := '';
  for i := 1 to Length(u) do
  begin
    c := u[i];
    case c of
      #$0591..#$05BD, #$05BF, #$05C1, #$05C2, #$05C4, #$05C5, #$05C7,
      #$05F3, #$05F4: Continue; // points, cantillation, geresh, gershayim
      #$05BE: c := ' ';          // maqaf (Hebrew hyphen)
      #$05DA: c := #$05DB;       // final kaf
      #$05DD: c := #$05DE;       // final mem
      #$05DF: c := #$05E0;       // final nun
      #$05E3: c := #$05E4;       // final pe
      #$05E5: c := #$05E6;       // final tsadi
    end;
    if ADropVavYud and ((c = #$05D5) or (c = #$05D9)) and (o <> '') and
      (o[Length(o)] <> ' ') then Continue;
    o := o + c;
  end;
  Result := Trim(UTF8Encode(o));
end;

end.
