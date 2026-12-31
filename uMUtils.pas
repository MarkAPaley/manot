{ manot - uMUtils.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

{ ==============================================================================
   uMUtils

   Small, dependency-free helpers shared by every manot unit. Several are
   lean copies of filey's uUtils/uManagedUtils routines (TFilePath.Combine,
   CombinePath, the sb() string builders, ns()), kept here so manot does not
   drag in filey's zip, process, SSL and SynEdit dependencies.

   Nothing in this unit touches the LCL, so the console test program
   (tests/manottest.lpr) can use it too.
============================================================================== }

unit uMUtils;

{$mode objfpc}{$H+}
{$modeswitch advancedrecords}

interface

uses
  Classes, SysUtils;

const
  // Top or Left for a new aligned control that belongs after its siblings: the
  // LCL orders them by position, then moves them to where they really go. Keep
  // it small. Windows display scaling multiplies it (by up to 5), and the LCL
  // raises "Position range overflow" for a position above 32767.
  PLACE_LAST = 5000;

type
  { TFilePath (from filey's uManagedUtils, trimmed to what manot needs).
    Joins a directory and a file name with exactly one correct separator. }
  TFilePath = record
    Value: String; class operator := (const s: String): TFilePath;
    class operator := (const f: TFilePath): String;
    class function Combine(const APath, AFileName: String): TFilePath; static;
  end;

  TIntArray = array of Integer;

  { TOwned (from filey's uSmart). Frees an object when the routine it is
    declared in ends, however it ends: Exit, exception or the last line.

      var
        L: TStringList;
        LOwner: specialize TOwned<TStringList>;
      begin
        L := LOwner.Own(TStringList.Create);

    Several in one routine are freed in no particular order, so an object
    that another one needs while it is being freed still wants try..finally,
    as does a file that must be closed before the routine ends. Never copy
    one that holds an object: both copies would free it. }
  generic TOwned<T: class> = record
  private
    FInstance: T;
  public
    class operator Finalize(var ARecord: TOwned);
    class operator Initialize(var ARecord: TOwned);
    // Frees the object before the end of the routine. Safe to call twice.
    procedure FreeInstance;
    // Takes AValue, which may be nil, and returns it. Frees the object held
    // before.
    function Own(AValue: T): T;
  end;

// Always use this, never APath + AFileName (see the coding conventions).
function CombinePath(const APath, AFileName: String): String;

// String building (from filey's uUtils). sb([...]) joins a handful of
// pieces of any simple type; sb(Accum, [...]) appends in place.
function sb(const Args: array of const): String; overload;
procedure sb(var Accum: String; const Args: array of const); overload;
procedure sb(var Accum: String; const s: String); overload;

function ns(const AValue: Integer): String; inline; overload;
function ns(const AValue: int64): String; inline; overload;

// Money is held as Currency in memory and rounded to cents when stored.
function RoundCents(const AValue: double): currency;
function MoneyStr(const AValue: currency; const ASymbol: String = '$'): String;
// Accepts "$1,234.50", "1234.5", "18" etc.; '' or junk gives ADefault.
function ParseMoney(const s: String; const ADefault: currency = 0): currency;

// UTF-8 helpers. Byte limits matter because DBF character fields are sized
// in bytes and a Hebrew letter takes two.
function StripUTF8BOM(const s: String): String;
function TruncateUTF8Bytes(const s: String; AMaxBytes: Integer): String;
function OnlyDigits(const s: String): String;
// Every "(#nnnn)" member ID found in s, in order, without duplicates.
function ExtractMemberIDs(const s: String): TIntArray;
function MemberIDTag(AID: Integer): String; // 142 -> '(#0142)'

// ISO 8601 date helpers ('2027-03-23'), used for settings and CSV export.
function DateToISO(const ADate: TDateTime): String;
function ISOToDate(const s: String; const ADefault: TDateTime = 0): TDateTime;
// "MMDD" (as stored in ADDRESSES.FROMMMDD/TOMMDD) contains ADate's month
// and day? A range that wraps the new year (1215 to 0415) is handled.
function MMDDRangeContains(const AFrom, ATo: String;
  const ADate: TDateTime): Boolean;

// Very small log next to the data. Never raises.
procedure SetLogFile(const AFileName: String);
procedure DebugLog(const Msg: String);
procedure LogInfo(const Msg: String);
procedure LogError(const AMessage: String; AException: Exception = nil);

function IntArrayContains(const A: TIntArray; AValue: Integer): Boolean;
procedure IntArrayAdd(var A: TIntArray; AValue: Integer);

// Size of a file in bytes, -1 if it does not exist.
function FileBytes(const AFileName: String): int64;
// "1 card", "3 cards"
function Plural(N: Integer; const AOne, AMany: String): String;

implementation

uses
  LazUTF8, Variants;

  { TFilePath }

class operator TFilePath.:=(const s: String): TFilePath;
begin
  Result.Value := s;
end;

class operator TFilePath.:=(const f: TFilePath): String;
begin
  Result := f.Value;
end;

class function TFilePath.Combine(const APath, AFileName: String): TFilePath;
begin
  if APath = '' then Result.Value := AFileName
  else
    Result.Value := IncludeTrailingPathDelimiter(APath) + AFileName;
end;

{ TOwned }

class operator TOwned.Finalize(var ARecord: TOwned);
begin
  ARecord.FreeInstance;
end;

procedure TOwned.FreeInstance;
begin
  FreeAndNil(FInstance);
end;

class operator TOwned.Initialize(var ARecord: TOwned);
begin
  ARecord.FInstance := nil;
end;

function TOwned.Own(AValue: T): T;
begin
  if FInstance <> AValue then FreeInstance;
  FInstance := AValue;
  Result := AValue;
end;

function CombinePath(const APath, AFileName: String): String;
begin
  Result := TFilePath.Combine(APath, AFileName).Value;
end;

function DateToISO(const ADate: TDateTime): String;
begin
  if ADate = 0 then Exit('');
  Result := FormatDateTime('yyyy"-"mm"-"dd', ADate);
end;

function ExtractMemberIDs(const s: String): TIntArray;
var
  p, q, v: Integer;
begin
  Result := nil;
  p := Pos('(#', s);
  while p > 0 do
  begin
    q := p + 2;
    while (q <= Length(s)) and (s[q] in ['0'..'9']) do Inc(q);
    if (q <= Length(s)) and (s[q] = ')') and (q > p + 2) and
      TryStrToInt(Copy(s, p + 2, q - p - 2), v) then
      if not IntArrayContains(Result, v) then IntArrayAdd(Result, v);
    p := Pos('(#', s, p + 2);
  end;
end;

function ISOToDate(const s: String; const ADefault: TDateTime): TDateTime;
var
  y, m, d: Integer;
begin
  Result := ADefault;
  if Length(s) < 10 then Exit;
  if TryStrToInt(Copy(s, 1, 4), y) and TryStrToInt(Copy(s, 6, 2), m) and
    TryStrToInt(Copy(s, 9, 2), d) then
    if not TryEncodeDate(y, m, d, Result) then Result := ADefault;
end;

function MemberIDTag(AID: Integer): String;
begin
  Result := '(#' + Format('%.4d', [AID]) + ')';
end;

function MMDDRangeContains(const AFrom, ATo: String;
  const ADate: TDateTime): Boolean;
var
  y, m, d: word;
  f, T, x: Integer;
begin
  Result := False;
  if (Length(AFrom) <> 4) or (Length(ATo) <> 4) then Exit;
  if not (TryStrToInt(AFrom, f) and TryStrToInt(ATo, T)) then Exit;
  DecodeDate(ADate, y, m, d);
  x := m * 100 + d;
  if f <= T then Result := (x >= f) and (x <= T)
  else
    Result := (x >= f) or (x <= T); // wraps the new year
end;

function MoneyStr(const AValue: currency; const ASymbol: String): String;
var
  fs: TFormatSettings;
begin
  fs := DefaultFormatSettings;
  fs.ThousandSeparator := ',';
  fs.DecimalSeparator := '.';
  if AValue < 0 then Result :=
      '-' + ASymbol + FormatFloat('#,##0.00', -AValue, fs)
  else
    Result := ASymbol + FormatFloat('#,##0.00', AValue, fs);
end;

function ns(const AValue: Integer): String;
begin
  Result := IntToStr(AValue);
end;

function ns(const AValue: int64): String;
begin
  Result := IntToStr(AValue);
end;

function OnlyDigits(const s: String): String;
var
  i: Integer;
begin
  Result := '';
  for i := 1 to Length(s) do if s[i] in ['0'..'9'] then
      Result := Result + s[i];
end;

function ParseMoney(const s: String; const ADefault: currency): currency;
var
  i: Integer;
  T: String;
  d: double;
  fs: TFormatSettings;
  Neg: Boolean;
begin
  T := '';
  Neg := False;
  for i := 1 to Length(s) do case s[i] of
      '0'..'9', '.': T := T + s[i];
      '-': Neg := True;
    end;
  fs := DefaultFormatSettings;
  fs.DecimalSeparator := '.';
  if (T = '') or not TryStrToFloat(T, d, fs) then Exit(ADefault);
  Result := RoundCents(d);
  if Neg then Result := -Result;
end;

function RoundCents(const AValue: double): currency;
begin
  Result := Round(AValue * 100) / 100;
end;

function StripUTF8BOM(const s: String): String;
begin
  if (Length(s) >= 3) and (s[1] = #$EF) and (s[2] = #$BB) and
    (s[3] = #$BF) then Result := Copy(s, 4, MaxInt)
  else
    Result := s;
end;

function TruncateUTF8Bytes(const s: String; AMaxBytes: Integer): String;
var
  N: Integer;
begin
  if Length(s) <= AMaxBytes then Exit(s);
  N := AMaxBytes;
  // Step back over continuation bytes (10xxxxxx) so a character is never
  // cut in half; then drop the lead byte of the incomplete character.
  while (N > 0) and ((Ord(s[N + 1]) and $C0) = $80) do Dec(N);
  Result := Copy(s, 1, N);
end;

function VarRecToStr(const Arg: TVarRec): String;
begin
  case Arg.VType of
    vtAnsiString: Result := string(Arg.VAnsiString);
    vtUnicodeString: Result := UTF8Encode(unicodestring(Arg.VUnicodeString));
    vtWideString: Result := UTF8Encode(WideString(Arg.VWideString));
    vtString: Result := string(Arg.VString^);
    vtPChar: Result := string(Arg.VPChar);
    vtChar: Result := Arg.VChar;
    vtWideChar: Result := UTF8Encode(unicodestring(Arg.VWideChar));
    vtBoolean: Result := BoolToStr(Arg.VBoolean, True);
    vtInteger: Result := IntToStr(Arg.VInteger);
    vtInt64: Result := IntToStr(Arg.VInt64^);
    vtQWord: Result := IntToStr(Arg.VQWord^);
    vtExtended: Result := FloatToStr(Arg.VExtended^);
    vtCurrency: Result := CurrToStr(Arg.VCurrency^);
    vtVariant: Result := VarToStr(Arg.VVariant^);
    else
      Result := '';
  end;
end;

function sb(const Args: array of const): String;
var
  i: Integer;
begin
  Result := '';
  for i := Low(Args) to High(Args) do Result := Result + VarRecToStr(Args[i]);
end;

procedure sb(var Accum: String; const Args: array of const);
var
  i: Integer;
begin
  for i := Low(Args) to High(Args) do Accum := Accum + VarRecToStr(Args[i]);
end;

procedure sb(var Accum: String; const s: String);
begin
  Accum := Accum + s;
end;

var
  GLogFile: String = '';

function FileBytes(const AFileName: String): int64;
var
  SR: TSearchRec;
begin
  Result := -1;
  if FindFirst(AFileName, faAnyFile, SR) = 0 then
  begin
    Result := SR.Size;
    FindClose(SR);
  end;
end;

procedure IntArrayAdd(var A: TIntArray; AValue: Integer);
begin
  SetLength(A, Length(A) + 1);
  A[High(A)] := AValue;
end;

function IntArrayContains(const A: TIntArray; AValue: Integer): Boolean;
var
  i: Integer;
begin
  for i := 0 to High(A) do if A[i] = AValue then Exit(True);
  Result := False;
end;

function Plural(N: Integer; const AOne, AMany: String): String;
begin
  if N = 1 then Result := '1 ' + AOne else Result := IntToStr(N) + ' ' + AMany;
end;

procedure SetLogFile(const AFileName: String);
begin
  GLogFile := AFileName;
end;

procedure WriteLogLine(const s: String);
var
  f: TextFile;
begin
  if GLogFile = '' then Exit;
  try
    AssignFile(f, GLogFile);
    if FileExists(GLogFile) then Append(f) else Rewrite(f);
    try
      WriteLn(f, FormatDateTime('yyyy-mm-dd hh:nn:ss', Now), '  ', s);
    finally
      CloseFile(f);
    end;
  except
    // Logging must never take the program down.
  end;
end;

procedure DebugLog(const Msg: String);
begin
  {$IFDEF DEBUG}
  WriteLogLine(Msg);
  {$ENDIF}
end;

procedure LogError(const AMessage: String; AException: Exception);
begin
  if Assigned(AException) then
    WriteLogLine(sb(['ERROR ', AMessage, ': ', AException.ClassName,
      ': ', AException.Message]))
  else
    WriteLogLine('ERROR ' + AMessage);
end;

procedure LogInfo(const Msg: String);
begin
  WriteLogLine(Msg);
end;

end.
