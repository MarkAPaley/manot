{ manot - uGeo.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

{ ==============================================================================
   uGeo

   Finding addresses on the map (phase 4), for route planning.

   manot uses the U.S. Census Bureau's free geocoder: no account, no key,
   no cost, up to 10,000 addresses per request, and it is the government's
   own service, so the only thing that leaves the PC is the list of street
   addresses (no names). Only US addresses can be found; others can be
   typed in by hand (latitude and longitude, from any map) in the
   Addresses grid.

     https://geocoding.geo.census.gov/geocoder/locations/addressbatch
     (multipart form: addressFile = CSV of id,street,city,state,zip;
      benchmark = Public_AR_Current)

   The request is made with curl, which comes with Windows 10 and 11 and
   every Linux, so manot needs no SSL libraries of its own.

   Each address row keeps LAT, LON, GEOSTAT (M exact, A approximate, T
   several candidates, N not found, H by hand, D demo) and GEOKEY, the
   fingerprint of the address it was found for: edit the address and the
   old location no longer counts.

   The synagogue's location (where the drivers start) is kept in the
   global setting DEPOTLOC as "lat,lon,geokey".
============================================================================== }

unit uGeo;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Dbf, uData, uPrint, uMUtils;

const
  CENSUS_BATCH_URL =
    'https://geocoding.geo.census.gov/geocoder/locations/addressbatch';
  CENSUS_ONE_URL =
    'https://geocoding.geo.census.gov/geocoder/locations/onelineaddress';
  GEO_BATCH_SIZE = 1000;
  // the service takes 10,000; smaller batches show progress

type
  TGeoProgress = procedure(const AMessage: String) of object;

  TGeoCounts = record
    Asked, Exact, Approx, Ties, NotFound, Skipped: Integer;
  end;

  TCensusRow = record
    ID: String;
    Status: char;           // M, A, T, N
    Lat, Lon: double;
    MatchedAddress: String;
  end;

function FindCurl: String;
// One line of the batch service's reply.
function ParseCensusLine(const ALine: String; out ARow: TCensusRow): Boolean;
// The located test for an address row: a usable status and (except for
// hand-typed and demo locations) the address unchanged since.
function RowLocated(ADbf: TDbf): Boolean;
function RowGeoKey(ADbf: TDbf): String;
function IsUSAddress(const ACountry: String): Boolean;

// Locates every US address that is not located yet (AOnlyNew) or every US
// address. False with AError when the service could not be reached.
function GeocodeAddresses(AData: TManotData; AOnlyNew: Boolean;
  AOnWait: TWaitCallback; AOnProgress: TGeoProgress;
  out ACounts: TGeoCounts; out AError: String): Boolean;
// One address, written on one line ("1 Temple Way, Springfield, NJ 07081").
function GeocodeOneLine(const AAddress: String; out ALat, ALon: double;
  out AError: String; AOnWait: TWaitCallback = nil): Boolean;

// Where drivers start: from DEPOTLOC when it was found for the address now
// in DEPOTADDR.
function DepotLocation(AData: TManotData; out ALat, ALon: double): Boolean;
procedure SetDepotLocation(AData: TManotData; ALat, ALon: double);
// Looks up DEPOTADDR when needed. False with AError when it cannot.
function EnsureDepotLocation(AData: TManotData; out ALat, ALon: double;
  out AError: String; AOnWait: TWaitCallback = nil): Boolean;

implementation

uses
  db, uDBF, fpjson, jsonparser, LazUTF8, Math;

function CsvQ(const s: String): String;
begin
  Result := '"' + StringReplace(StringReplace(s, '"', '''', [rfReplaceAll]),
    #10, ' ', [rfReplaceAll]) + '"';
end;

function DepotKey(AData: TManotData): String;
begin
  Result := AddressGeoKey(AData.GetSetting('DEPOTADDR'), '', '', '', '', '');
end;

function EnsureDepotLocation(AData: TManotData; out ALat, ALon: double;
  out AError: String; AOnWait: TWaitCallback): Boolean;
begin
  AError := '';
  if DepotLocation(AData, ALat, ALon) then Exit(True);
  Result := False;
  if Trim(AData.GetSetting('DEPOTADDR')) = '' then
  begin
    AError := 'The synagogue''s address (where drivers start) is not set.';
    Exit;
  end;
  if not GeocodeOneLine(AData.GetSetting('DEPOTADDR'), ALat,
    ALon, AError, AOnWait) then Exit;
  SetDepotLocation(AData, ALat, ALon);
  Result := True;
end;

function FindCurl: String;
var
  s: String;
begin
  {$IFDEF WINDOWS}
  s := CombinePath(CombinePath(GetEnvironmentVariable('SystemRoot'),
    'System32'), 'curl.exe');
  if FileExists(s) then Exit(s);
  Result := ExeSearch('curl.exe', GetEnvironmentVariable('PATH'));
  {$ELSE}
  s := '';
  Result := ExeSearch('curl', GetEnvironmentVariable('PATH'));
  {$ENDIF}
end;

function GeocodeOneLine(const AAddress: String; out ALat, ALon: double;
  out AError: String; AOnWait: TWaitCallback): Boolean;
var
  Curl, Reply, StdErr: String;
  J: TJSONData;
  JOwner: specialize TOwned<TJSONData>;
  M: TJSONArray;
  O: TJSONObject;
begin
  Result := False;
  ALat := 0;
  ALon := 0;
  AError := '';
  Curl := FindCurl;
  if Curl = '' then
  begin
    AError := 'curl was not found.';
    Exit;
  end;
  if RunCapture(Curl, ['-sS', '--fail', '--max-time', '60',
    '-G', CENSUS_ONE_URL, '--data-urlencode', 'address=' +
    AAddress, '--data-urlencode', 'benchmark=Public_AR_Current',
    '--data-urlencode', 'format=json'], Reply, StdErr, AError,
    90, AOnWait) <> 0 then
  begin
    if AError = '' then AError :=
        'The Census geocoder could not be reached: ' + Trim(StdErr);
    Exit;
  end;
  try
    J := JOwner.Own(GetJSON(Reply));
  except
    on E: Exception do
    begin
      AError := 'The Census geocoder''s reply could not be read: ' + E.Message;
      Exit;
    end;
  end;
  M := TJSONArray(J.FindPath('result.addressMatches'));
  if (M = nil) or (M.Count = 0) then
  begin
    AError := 'The Census geocoder did not find "' + AAddress + '".';
    Exit;
  end;
  O := M.Objects[0];
  ALon := O.FindPath('coordinates.x').AsFloat;
  ALat := O.FindPath('coordinates.y').AsFloat;
  Result := True;
end;

function IsUSAddress(const ACountry: String): Boolean;
var
  c: String;
begin
  c := UpperCase(Trim(ACountry));
  Result := (c = '') or (c = 'US') or (c = 'USA') or (c = 'U.S.') or
    (c = 'U.S.A.') or (c = 'UNITED STATES') or
    (c = 'UNITED STATES OF AMERICA');
end;

function NumOf(const s: String; out V: double): Boolean;
var
  FS: TFormatSettings;
begin
  FS := DefaultFormatSettings;
  FS.DecimalSeparator := '.';
  Result := TryStrToFloat(Trim(s), V, FS);
end;

function DepotLocation(AData: TManotData; out ALat, ALon: double): Boolean;
var
  Parts: TStringArray;
begin
  ALat := 0;
  ALon := 0;
  Result := False;
  if Trim(AData.GetSetting('DEPOTADDR')) = '' then Exit;
  Parts := AData.GetSetting('DEPOTLOC', 0).Split([',']);
  if Length(Parts) < 3 then Exit;
  if Parts[2] <> DepotKey(AData) then Exit;
  Result := NumOf(Parts[0], ALat) and NumOf(Parts[1], ALon);
end;

function RowGeoKey(ADbf: TDbf): String;
begin
  Result := AddressGeoKey(ADbf.FieldByName('ADDR1').AsString,
    ADbf.FieldByName('ADDR2').AsString, ADbf.FieldByName('CITY').AsString,
    ADbf.FieldByName('STATE').AsString, ADbf.FieldByName('ZIP').AsString,
    ADbf.FieldByName('COUNTRY').AsString);
end;

function RowLocated(ADbf: TDbf): Boolean;
var
  st: String;
begin
  st := ADbf.FieldByName('GEOSTAT').AsString;
  if (st = '') or not (st[1] in ['M', 'A', 'H', 'D']) then Exit(False);
  if ADbf.FieldByName('LAT').IsNull or ADbf.FieldByName('LON').IsNull then
    Exit(False);
  if (ADbf.FieldByName('LAT').AsFloat = 0) and
    (ADbf.FieldByName('LON').AsFloat = 0) then Exit(False);
  Result := (st[1] in ['H', 'D']) or
    (ADbf.FieldByName('GEOKEY').AsString = RowGeoKey(ADbf));
end;

function RunBatch(const ACurl, ACsvFile: String; out AReply: String;
  out AError: String; AOnWait: TWaitCallback): Boolean;
var
  StdErr: String;
  Code: Integer;
begin
  Code := RunCapture(ACurl, ['-sS', '--fail', '--max-time',
    '600', '--form', 'addressFile=@' + ACsvFile, '--form',
    'benchmark=Public_AR_Current', CENSUS_BATCH_URL], AReply,
    StdErr, AError, 660, AOnWait);
  Result := Code = 0;
  if not Result and (AError = '') then
    AError := 'The Census geocoder could not be reached: ' +
      Trim(StdErr) + ' (is this PC on the internet?)';
end;

procedure SetDepotLocation(AData: TManotData; ALat, ALon: double);
begin
  AData.SetSetting('DEPOTLOC', CssNum6(ALat) + ',' + CssNum6(ALon) +
    ',' + DepotKey(AData), 0);
end;

// Splits one CSV line (double-quoted fields, "" inside quotes).
function SplitCSV(const ALine: String): TStringArray;
var
  i, n: Integer;
  InQ: Boolean;
  Cur: String;
begin
  Result := nil;
  Cur := '';
  InQ := False;
  i := 1;
  while i <= Length(ALine) do
  begin
    if InQ then
    begin
      if ALine[i] = '"' then
      begin
        if (i < Length(ALine)) and (ALine[i + 1] = '"') then
        begin
          Cur := Cur + '"';
          Inc(i);
        end
        else
          InQ := False;
      end
      else
        Cur := Cur + ALine[i];
    end
    else if ALine[i] = '"' then InQ := True
    else if ALine[i] = ',' then
    begin
      n := Length(Result);
      SetLength(Result, n + 1);
      Result[n] := Cur;
      Cur := '';
    end
    else if not (ALine[i] in [#13, #10]) then Cur := Cur + ALine[i];
    Inc(i);
  end;
  n := Length(Result);
  SetLength(Result, n + 1);
  Result[n] := Cur;
end;

function ParseCensusLine(const ALine: String; out ARow: TCensusRow): Boolean;
var
  F: TStringArray;
  p: Integer;
  Lat, Lon: double;
begin
  // "id","input","Match","Exact","matched address","lon,lat","tiger id","side"
  // "id","input","No_Match"     "id","input","Tie"
  ARow := Default(TCensusRow);
  Result := False;
  if Trim(ALine) = '' then Exit;
  F := SplitCSV(ALine);
  if Length(F) < 3 then Exit;
  ARow.ID := Trim(F[0]);
  if ARow.ID = '' then Exit;
  Result := True;
  if SameText(F[2], 'Match') and (Length(F) >= 6) then
  begin
    p := Pos(',', F[5]);
    if (p > 0) and NumOf(Copy(F[5], 1, p - 1), Lon) and
      NumOf(Copy(F[5], p + 1, MaxInt), Lat) then
    begin
      ARow.Lat := Lat;
      ARow.Lon := Lon;
      if SameText(F[3], 'Exact') then
        ARow.Status := 'M' else ARow.Status := 'A';
      ARow.MatchedAddress := F[4];
      Exit;
    end;
    ARow.Status := 'N';
  end
  else if SameText(F[2], 'Tie') then ARow.Status := 'T'
  else
    ARow.Status := 'N';
end;

function StreetLine(const A1, A2: String): String;
begin
  Result := Trim(A1);
  // apartment/suite lines confuse the geocoder less when left off; keep
  // only a second line that looks like a street (starts with a digit)
  if (Trim(A2) <> '') and (Trim(A2)[1] in ['0'..'9']) and (Result = '') then
    Result := Trim(A2);
end;

function GeocodeAddresses(AData: TManotData; AOnlyNew: Boolean;
  AOnWait: TWaitCallback; AOnProgress: TGeoProgress;
  out ACounts: TGeoCounts; out AError: String): Boolean;
var
  Curl, CsvFile, Reply: String;
  R: TDbf;
  A: TDbf;
  Todo: TStringList;   // CSV lines; Objects = address ID
  TodoOwner: specialize TOwned<TStringList>;
  Batch, Lines: TStringList;
  BatchOwner, LinesOwner: specialize TOwned<TStringList>;
  k, b, J, ID: Integer;
  Row: TCensusRow;
  Keys: TStringList;   // address ID -> geokey asked for
  KeysOwner: specialize TOwned<TStringList>;
  st: String;
begin
  Result := False;
  AError := '';
  ACounts := Default(TGeoCounts);
  Curl := FindCurl;
  if Curl = '' then
  begin
    AError := 'curl was not found. It comes with Windows 10 and 11 (System32\curl.exe) and ' + 'with Linux; on an older PC install it from curl.se.';
    Exit;
  end;
  Todo := TodoOwner.Own(TStringList.Create);
  Keys := KeysOwner.Own(TStringList.Create);
  Batch := BatchOwner.Own(TStringList.Create);
  Lines := LinesOwner.Own(TStringList.Create);
  R := AData.OpenReader(tbAddresses);
  try
    while not R.EOF do
    begin
      st := R.FieldByName('GEOSTAT').AsString;
      if not IsUSAddress(R.FieldByName('COUNTRY').AsString) or
        (Trim(R.FieldByName('ADDR1').AsString) = '') then Inc(ACounts.Skipped)
      else if AOnlyNew and (RowLocated(R) or
        (((st = 'N') or (st = 'T')) and
        (R.FieldByName('GEOKEY').AsString = RowGeoKey(R)))) then
      // located, or already tried for exactly this address
      else if (st = 'H') or (st = 'D') then
      // typed by hand or demo: never overwritten
      else
      begin
        ID := R.FieldByName('ID').AsInteger;
        Todo.AddObject(sb([ID, ',',
          CsvQ(StreetLine(R.FieldByName('ADDR1').AsString,
          R.FieldByName('ADDR2').AsString)), ',',
          CsvQ(Trim(R.FieldByName('CITY').AsString)), ',',
          CsvQ(Trim(R.FieldByName('STATE').AsString)), ',',
          CsvQ(Trim(R.FieldByName('ZIP').AsString))]), TObject(PtrInt(ID)));
        Keys.Values[IntToStr(ID)] := RowGeoKey(R);
      end;
      R.Next;
    end;
  finally
    R.Free;
  end;
  ACounts.Asked := Todo.Count;
  if Todo.Count = 0 then Exit(True);
  CsvFile := CombinePath(GetTempDir(False), 'manot-geocode-' +
    IntToStr(GetProcessID) + '.csv');
  A := AData.Table(tbAddresses);
  b := 0;
  while b < Todo.Count do
  begin
    Batch.Clear;
    for k := b to Min(Todo.Count, b + GEO_BATCH_SIZE) - 1 do
      Batch.Add(Todo[k]);
    if Assigned(AOnProgress) then
      AOnProgress(sb(['Asking the Census geocoder about addresses ',
        b + 1, '-', b + Batch.Count, ' of ', Todo.Count, '...']));
    Batch.SaveToFile(CsvFile);
    try
      if not RunBatch(Curl, CsvFile, Reply, AError, AOnWait) then Exit;
    finally
      DeleteFile(CsvFile);
    end;
    Lines.Text := Reply;
    AData.BeginBulk;
    try
      for J := 0 to Lines.Count - 1 do
      begin
        if not ParseCensusLine(Lines[J], Row) then Continue;
        ID := StrToIntDef(Row.ID, 0);
        if (ID = 0) or not AData.LocateID(tbAddresses, ID) then Continue;
        A.Edit;
        A.FieldByName('GEOSTAT').AsString := Row.Status;
        A.FieldByName('GEOKEY').AsString := Keys.Values[IntToStr(ID)];
        if Row.Status in ['M', 'A'] then
        begin
          A.FieldByName('LAT').AsFloat := Row.Lat;
          A.FieldByName('LON').AsFloat := Row.Lon;
        end;
        A.Post;
        case Row.Status of
          'M': Inc(ACounts.Exact);
          'A': Inc(ACounts.Approx);
          'T': Inc(ACounts.Ties);
          else
            Inc(ACounts.NotFound);
        end;
      end;
    finally
      AData.EndBulk;
    end;
    Inc(b, Batch.Count);
  end;
  AData.LogChange(tbAddresses, 0,
    sb(['Addresses located on the map: ', ACounts.Exact, ' exact, ',
    ACounts.Approx, ' approximate, ', ACounts.Ties, ' unclear, ',
    ACounts.NotFound, ' not found']));
  Result := True;
end;

end.
