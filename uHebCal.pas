{ manot - uHebCal.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

{ ==============================================================================
   uHebCal

   The arithmetic Hebrew calendar, following Reingold & Dershowitz,
   "Calendrical Calculations". FPC has no Hebrew calendar, and manot needs
   one to know when Purim falls: that date decides which of a snowbird's
   addresses is in effect and anchors the season's timeline.

   Dates are exchanged as TDateTime. Internally the R.D. ("Rata Die") fixed
   day number is used, where R.D. 1 is 1 January of year 1 (Gregorian) and
   TDateTime 0 (30 December 1899) is R.D. 693594.

   Hebrew months are numbered as in the book: Nisan = 1 ... Elul = 6,
   Tishri = 7 ... Adar = 12, and Adar II = 13 in a leap year.
============================================================================== }

unit uHebCal;

{$mode objfpc}{$H+}

interface

uses
  SysUtils;

const
  NISAN = 1;
  TISHRI = 7;
  ADAR = 12;
  ADAR_II = 13;

function HebrewLeapYear(AYear: Integer): Boolean;
function LastMonthOfHebrewYear(AYear: Integer): Integer;
function HebrewToDate(AYear, AMonth, ADay: Integer): TDateTime;
procedure DateToHebrew(const ADate: TDateTime;
  out AYear, AMonth, ADay: Integer);
// The Hebrew year whose Purim falls in Gregorian year AGregYear.
function HebrewYearOfPurim(AGregYear: Integer): Integer;
// Purim (14 Adar, or 14 Adar II in a leap year) in Gregorian year AGregYear.
function PurimDate(AGregYear: Integer): TDateTime;
// Shushan Purim (15 Adar / Adar II), kept in Jerusalem.
function ShushanPurimDate(AGregYear: Integer): TDateTime;
function HebrewMonthName(AYear, AMonth: Integer): String;
// e.g. '14 Adar II 5787'
function HebrewDateStr(const ADate: TDateTime): String;

implementation

const
  RD_OF_TDATETIME_ZERO = 693594;
  HEBREW_EPOCH = -1373427;
  // R.D. of 1 Tishri A.M. 1 (7 Oct 3761 B.C.E. Julian)

function DateFromFixed(AFixed: int64): TDateTime;
begin
  Result := AFixed - RD_OF_TDATETIME_ZERO;
end;

function FixedFromDate(const ADate: TDateTime): int64;
begin
  Result := Trunc(ADate) + RD_OF_TDATETIME_ZERO;
end;

function FloorDiv(a, b: int64): int64;
begin
  Result := a div b;
  if ((a mod b) <> 0) and ((a < 0) <> (b < 0)) then Dec(Result);
end;

function FloorMod(a, b: int64): int64;
begin
  Result := a - b * FloorDiv(a, b);
end;

function CalendarElapsedDays(AYear: Integer): int64;
var
  MonthsElapsed, PartsElapsed, Days: int64;
begin
  MonthsElapsed := FloorDiv(235 * int64(AYear) - 234, 19);
  PartsElapsed := 12084 + 13753 * MonthsElapsed;
  Days := 29 * MonthsElapsed + FloorDiv(PartsElapsed, 25920);
  if FloorMod(3 * (Days + 1), 7) < 3 then Result := Days + 1
  else
    Result := Days;
end;

function HebrewDateStr(const ADate: TDateTime): String;
var
  y, m, d: Integer;
begin
  DateToHebrew(ADate, y, m, d);
  Result := IntToStr(d) + ' ' + HebrewMonthName(y, m) + ' ' + IntToStr(y);
end;

function HebrewLeapYear(AYear: Integer): Boolean;
begin
  Result := FloorMod(7 * int64(AYear) + 1, 19) < 7;
end;

function HebrewMonthName(AYear, AMonth: Integer): String;
const
  NAMES: array[1..13] of String = ('Nisan', 'Iyyar', 'Sivan', 'Tammuz', 'Av',
    'Elul', 'Tishri', 'Marheshvan', 'Kislev', 'Tevet', 'Shevat',
    'Adar', 'Adar II');
begin
  if (AMonth < 1) or (AMonth > 13) then Exit('');
  if (AMonth = ADAR) and HebrewLeapYear(AYear) then Exit('Adar I');
  Result := NAMES[AMonth];
end;

function HebrewYearOfPurim(AGregYear: Integer): Integer;
begin
  // Purim (late winter) falls in the Hebrew year that began the previous
  // autumn: Gregorian year + 3760.
  Result := AGregYear + 3760;
end;

function LastMonthOfHebrewYear(AYear: Integer): Integer;
begin
  if HebrewLeapYear(AYear) then Result := ADAR_II else Result := ADAR;
end;

function PurimDate(AGregYear: Integer): TDateTime;
var
  hy: Integer;
begin
  hy := HebrewYearOfPurim(AGregYear);
  Result := HebrewToDate(hy, LastMonthOfHebrewYear(hy), 14);
end;

function ShushanPurimDate(AGregYear: Integer): TDateTime;
begin
  Result := PurimDate(AGregYear) + 1;
end;

function YearLengthCorrection(AYear: Integer): Integer;
var
  ny0, ny1, ny2: int64;
begin
  ny0 := CalendarElapsedDays(AYear - 1);
  ny1 := CalendarElapsedDays(AYear);
  ny2 := CalendarElapsedDays(AYear + 1);
  if ny2 - ny1 = 356 then Result := 2
  else if ny1 - ny0 = 382 then Result := 1
  else Result := 0;
end;

function HebrewNewYear(AYear: Integer): int64;
begin
  Result := HEBREW_EPOCH + CalendarElapsedDays(AYear) +
    YearLengthCorrection(AYear);
end;

function DaysInHebrewYear(AYear: Integer): Integer;
begin
  Result := HebrewNewYear(AYear + 1) - HebrewNewYear(AYear);
end;

function LongMarheshvan(AYear: Integer): Boolean;
begin
  Result := DaysInHebrewYear(AYear) mod 10 = 5;
end;

function ShortKislev(AYear: Integer): Boolean;
begin
  Result := DaysInHebrewYear(AYear) mod 10 = 3;
end;

function LastDayOfHebrewMonth(AYear, AMonth: Integer): Integer;
begin
  if (AMonth in [2, 4, 6, 10, 13]) or ((AMonth = 12) and not
    HebrewLeapYear(AYear)) or ((AMonth = 8) and not LongMarheshvan(AYear)) or
    ((AMonth = 9) and ShortKislev(AYear)) then Result := 29
  else
    Result := 30;
end;

function FixedFromHebrew(AYear, AMonth, ADay: Integer): int64;
var
  m: Integer;
begin
  Result := HebrewNewYear(AYear) + ADay - 1;
  if AMonth < TISHRI then
  begin
    for m := TISHRI to LastMonthOfHebrewYear(AYear) do
      Inc(Result, LastDayOfHebrewMonth(AYear, m));
    for m := NISAN to AMonth - 1 do
      Inc(Result, LastDayOfHebrewMonth(AYear, m));
  end
  else
    for m := TISHRI to AMonth - 1 do
      Inc(Result, LastDayOfHebrewMonth(AYear, m));
end;

procedure DateToHebrew(const ADate: TDateTime;
  out AYear, AMonth, ADay: Integer);
var
  Fixed, Approx: int64;
  y, m, Start: Integer;
begin
  Fixed := FixedFromDate(ADate);
  // Mean year length 35975351/98496 days; the estimate is never too high.
  Approx := FloorDiv(98496 * (Fixed - HEBREW_EPOCH), 35975351) + 1;
  y := Approx - 1;
  while HebrewNewYear(y + 1) <= Fixed do Inc(y);
  if Fixed < FixedFromHebrew(y, NISAN, 1) then
    Start := TISHRI else Start := NISAN;
  m := Start;
  while Fixed > FixedFromHebrew(y, m, LastDayOfHebrewMonth(y, m)) do Inc(m);
  AYear := y;
  AMonth := m;
  ADay := Fixed - FixedFromHebrew(y, m, 1) + 1;
end;

function HebrewToDate(AYear, AMonth, ADay: Integer): TDateTime;
begin
  Result := DateFromFixed(FixedFromHebrew(AYear, AMonth, ADay));
end;

end.
