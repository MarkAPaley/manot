{ manot - uDiet.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

{ ==============================================================================
   uDiet

   The diet codes a household's Diet field takes, in any combination:
     GF  gluten-free
     LF  lactose-free
     DF  dairy-free (no milk at all: lactose-free is not dairy-free)
     NF  nut-free (the household gets the nut-free basket)

   HOUSEHLD.DIETFLAGS holds them in that order, separated by spaces, as
   they are shown: "GF NF". Dairy-free is also lactose-free, so DF drops
   LF, and the most there can be, "GF DF NF", fits the field's 10
   characters. Before 1.0.10 the field held letters (N no nuts, G
   gluten-free, D dairy-free) and any other text as a note: ConvertOldDiet
   turns those into codes the way manot read them then.

   Nothing in this unit touches the LCL or the data, so the console test
   program can use it too.
============================================================================== }

unit uDiet;

{$mode objfpc}{$H+}

interface

type
  TDietCode = record
    Code: String;     // 'GF'
    Words: String;    // 'gluten-free', for the diet note on cards
    Badge: String;    // 'GLUTEN-FREE', for labels, packing lists and driver sheets
  end;

const
  DIET_CODES: array[0..3] of TDietCode = (
    (Code: 'GF'; Words: 'gluten-free'; Badge: 'GLUTEN-FREE'),
    (Code: 'LF'; Words: 'lactose-free'; Badge: 'LACTOSE-FREE'),
    (Code: 'DF'; Words: 'dairy-free'; Badge: 'DAIRY-FREE'),
    (Code: 'NF'; Words: 'nut-free'; Badge: 'NUT-FREE'));

  DIET_NUTFREE = 'NF';

  DIET_CAPTIONS = 'GF gluten-free, LF lactose-free, DF dairy-free, NF nut-free';

{ Codes typed any way ("nf gf", "GFNF", "GF, NF") to the stored form
  ("GF NF"); False if any of it is not a code. A blank is no codes. }
function ParseDiet(const AText: String; out ACodes: String): Boolean;
{ The codes in a stored Diet field, read as codes, or as letters from
  before 1.0.10 if it is not yet converted (a read-only data folder). }
function DietFromStored(const AStored: String): String;
{ True if the stored codes include ACode ('NF'). }
function DietHas(const ACodes, ACode: String): Boolean;
{ "gluten-free and nut-free", for the diet note on cards. }
function DietWords(const ACodes: String): String;
{ A Diet field from before 1.0.10 to codes: N nut-free, G gluten-free,
  D dairy-free, wherever they appear, as manot read them then. Returns
  True if anything else was there too (kept by the caller in Notes). }
function ConvertOldDiet(const AOld: String; out ACodes: String): Boolean;

implementation

uses
  SysUtils;

function CodeIndex(const ACode: String): Integer;
var
  k: Integer;
begin
  for k := 0 to High(DIET_CODES) do
    if DIET_CODES[k].Code = ACode then Exit(k);
  Result := -1;
end;

// The codes present in a set of flags, in the fixed order, separated by
// spaces; DF (no milk at all) covers LF.
function CodesOf(const AHave: array of Boolean): String;
var
  k: Integer;
begin
  Result := '';
  for k := 0 to High(DIET_CODES) do
    if AHave[k] and not ((DIET_CODES[k].Code = 'LF') and AHave[CodeIndex('DF')]) then
    begin
      if Result <> '' then Result := Result + ' ';
      Result := Result + DIET_CODES[k].Code;
    end;
end;

function ConvertOldDiet(const AOld: String; out ACodes: String): Boolean;
var
  Have: array[0..3] of Boolean;
  s: String;
  k: Integer;
begin
  for k := 0 to High(Have) do Have[k] := False;
  Result := False;
  s := UpperCase(AOld);
  for k := 1 to Length(s) do
    case s[k] of
      'N': Have[CodeIndex('NF')] := True;
      'G': Have[CodeIndex('GF')] := True;
      'D': Have[CodeIndex('DF')] := True;
      ' ', ',', '-', '/', '+', '.', ';': ;
    else
      Result := True;
    end;
  ACodes := CodesOf(Have);
end;

function DietFromStored(const AStored: String): String;
var
  s: String;
begin
  s := Trim(AStored);
  if not ParseDiet(s, Result) then ConvertOldDiet(s, Result);
end;

function DietHas(const ACodes, ACode: String): Boolean;
begin
  Result := Pos(' ' + ACode + ' ', ' ' + ACodes + ' ') > 0;
end;

function DietWords(const ACodes: String): String;
var
  W: array of String;
  k, n: Integer;
begin
  W := nil;
  for k := 0 to High(DIET_CODES) do
    if DietHas(ACodes, DIET_CODES[k].Code) then
    begin
      n := Length(W);
      SetLength(W, n + 1);
      W[n] := DIET_CODES[k].Words;
    end;
  Result := '';
  for k := 0 to High(W) do
  begin
    if k = 0 then
      Result := W[k]
    else if k = High(W) then
      Result := Result + ' and ' + W[k]
    else
      Result := Result + ', ' + W[k];
  end;
end;

function ParseDiet(const AText: String; out ACodes: String): Boolean;
var
  Have: array[0..3] of Boolean;
  s: String;
  k, i: Integer;
begin
  ACodes := '';
  for k := 0 to High(Have) do Have[k] := False;
  // only the letters count: spaces, commas and the like may separate codes
  s := '';
  for k := 1 to Length(AText) do
    if UpCase(AText[k]) in ['A'..'Z'] then s := s + UpCase(AText[k])
    else if not (AText[k] in [' ', ',', '/', '+', '.', ';', '-']) then Exit(False);
  if Length(s) mod 2 <> 0 then Exit(False);
  k := 1;
  while k < Length(s) do
  begin
    i := CodeIndex(Copy(s, k, 2));
    if i < 0 then Exit(False);
    Have[i] := True;
    Inc(k, 2);
  end;
  ACodes := CodesOf(Have);
  Result := True;
end;

end.
