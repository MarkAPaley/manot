{ manot - uRoute.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

{ ==============================================================================
   uRoute

   Delivery route planning (phase 4): given the stops' map locations and
   where the drivers start (the synagogue), split the stops into routes of
   at most N stops and put each route in a sensible driving order.

   1. Sweep. Stops are sorted by their direction from the synagogue, the
      circle is opened at the widest empty gap, and the stops are cut into
      equal routes. Each route is a slice of town, the classic starting
      point for this kind of problem (Gillett and Miller, 1974).
   2. Order. Each route starts with the nearest stop and keeps going to
      the nearest one not yet visited, then 2-opt removes crossings: any
      piece of the route whose reversal makes it shorter is reversed, until
      none does. Routes end at their last stop (drivers go home).
   3. Swap between routes. A stop moves to another route when that makes
      the total shorter and the other route has room. Then step 2 again.

   Distances are straight lines on a local flat projection (fine across a
   town); manot reports them times 1.3 as a rough driving distance. There
   is no road network here: a river with one bridge will fool it, which is
   why every route stays editable in the Households grid.

   Stops without a location join the route that already visits their
   street (next to the nearest house number), or else their ZIP code, or
   else the shortest route.

   No LCL, no data access: the planner works on an array, so the console
   tests can check it directly.
============================================================================== }

unit uRoute;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Math;

type
  TRouteStop = record
    Ref: Integer;            // the caller's own index or ID
    Lat, Lon: double;
    Located: Boolean;
    Zip, Street: String;     // for stops without a location
    Number: Integer;
    Route: Integer;          // out: 0-based route
    Order: Integer;          // out: 1-based stop number within the route
  end;
  TRouteStopArray = array of TRouteStop;

  TRoutePlan = record
    Routes: Integer;
    KmStraight: array of double; // per route, from the start along the stops
    Located, Unlocated: Integer;
    TotalKm: double;
  end;

const
  DRIVING_FACTOR = 1.3;        // straight line -> rough driving distance
  KM_PER_MILE = 1.609344;

function DistanceKm(ALat1, ALon1, ALat2, ALon2: double): double;
// great circle
// Fills Route and Order of every stop. AHaveStart False: routes start at
// the middle of the located stops.
function PlanRoutes(var AStops: TRouteStopArray; AStartLat, AStartLon: double;
  AHaveStart: Boolean; AStopsPerRoute: Integer): TRoutePlan;
// Straight-line length of one route in order (start included), km.
function RouteLengthKm(const AStops: TRouteStopArray; ARoute: Integer;
  AStartLat, AStartLon: double; AHaveStart: Boolean): double;

implementation

type
  TXY = record
    X, Y: double;
  end;

  TIntList = array of Integer;

var
  // local projection, set per planning run
  Lat0, CosLat0: double;

procedure DeleteAt(var P: TIntList; AIdx: Integer);
var
  k: Integer;
begin
  for k := AIdx to High(P) - 1 do P[k] := P[k + 1];
  SetLength(P, Length(P) - 1);
end;

function Dist(const A, B: TXY): double; inline;
begin
  Result := Sqrt(Sqr(A.X - B.X) + Sqr(A.Y - B.Y));
end;

// Cheapest place to put stop S into path P: returns the added length and
// the index it would take (0 = first).
function CheapestInsert(const Pts: array of TXY; const Start: TXY;
  const P: TIntList; S: Integer; out AAt: Integer): double;
var
  k: Integer;
  Prev: TXY;
  d: double;
begin
  AAt := 0;
  if Length(P) = 0 then Exit(Dist(Start, Pts[S]));
  // before P[0]
  Result := Dist(Start, Pts[S]) + Dist(Pts[S], Pts[P[0]]) -
    Dist(Start, Pts[P[0]]);
  for k := 1 to Length(P) do
  begin
    Prev := Pts[P[k - 1]];
    if k = Length(P) then d := Dist(Prev, Pts[S]) // at the end
    else
      d := Dist(Prev, Pts[S]) + Dist(Pts[S], Pts[P[k]]) -
        Dist(Prev, Pts[P[k]]);
    if d < Result then
    begin
      Result := d;
      AAt := k;
    end;
  end;
end;

function DistanceKm(ALat1, ALon1, ALat2, ALon2: double): double;
const
  R = 6371.0088;
var
  dLat, dLon, A: double;
begin
  dLat := DegToRad(ALat2 - ALat1);
  dLon := DegToRad(ALon2 - ALon1);
  A := Sqr(Sin(dLat / 2)) + Cos(DegToRad(ALat1)) * Cos(DegToRad(ALat2)) *
    Sqr(Sin(dLon / 2));
  Result := 2 * R * ArcSin(Min(1, Sqrt(A)));
end;

procedure InsertAt(var P: TIntList; AIdx, AValue: Integer);
var
  k: Integer;
begin
  SetLength(P, Length(P) + 1);
  for k := High(P) downto AIdx + 1 do P[k] := P[k - 1];
  P[AIdx] := AValue;
end;

procedure NearestNeighbour(const Pts: array of TXY; const Start: TXY;
  var P: TIntList);
var
  Done: array of Boolean;
  Res: TIntList;
  Cur: TXY;
  k, j, Best: Integer;
  d, BestD: double;
begin
  if Length(P) < 2 then Exit;
  Done := nil;
  SetLength(Done, Length(P));
  Res := nil;
  SetLength(Res, Length(P));
  Cur := Start;
  for k := 0 to High(P) do
  begin
    Best := -1;
    BestD := MaxDouble;
    for j := 0 to High(P) do if not Done[j] then
      begin
        d := Dist(Cur, Pts[P[j]]);
        if d < BestD then
        begin
          BestD := d;
          Best := j;
        end;
      end;
    Done[Best] := True;
    Res[k] := P[Best];
    Cur := Pts[P[Best]];
  end;
  P := Res;
end;

{ An open path: Start -> P[0] -> P[1] -> ... -> P[n-1]. }

function PathLen(const Pts: array of TXY; const Start: TXY;
  const P: TIntList): double;
var
  k: Integer;
begin
  Result := 0;
  if Length(P) = 0 then Exit;
  Result := Dist(Start, Pts[P[0]]);
  for k := 1 to High(P) do Result := Result + Dist(Pts[P[k - 1]], Pts[P[k]]);
end;

function Proj(ALat, ALon: double): TXY;
begin
  Result.X := ALon * CosLat0 * 111.32;
  Result.Y := (ALat - Lat0) * 110.574;
end;

// What taking P[AIdx] out saves.
function RemovalGain(const Pts: array of TXY; const Start: TXY;
  const P: TIntList; AIdx: Integer): double;
var
  Prev: TXY;
begin
  if AIdx = 0 then Prev := Start else Prev := Pts[P[AIdx - 1]];
  if AIdx = High(P) then Result := Dist(Prev, Pts[P[AIdx]])
  else
    Result := Dist(Prev, Pts[P[AIdx]]) + Dist(Pts[P[AIdx]], Pts[P[AIdx + 1]]) -
      Dist(Prev, Pts[P[AIdx + 1]]);
end;

function RouteLengthKm(const AStops: TRouteStopArray; ARoute: Integer;
  AStartLat, AStartLon: double; AHaveStart: Boolean): double;
var
  Ord: array of Integer;
  i, j, t: Integer;
  PrevLat, PrevLon: double;
  HavePrev: Boolean;
begin
  Result := 0;
  Ord := nil;
  for i := 0 to High(AStops) do
    if (AStops[i].Route = ARoute) and AStops[i].Located then
    begin
      SetLength(Ord, Length(Ord) + 1);
      Ord[High(Ord)] := i;
    end;
  for i := 1 to High(Ord) do
  begin
    t := Ord[i];
    j := i - 1;
    while (j >= 0) and (AStops[Ord[j]].Order > AStops[t].Order) do
    begin
      Ord[j + 1] := Ord[j];
      Dec(j);
    end;
    Ord[j + 1] := t;
  end;
  HavePrev := AHaveStart;
  PrevLat := AStartLat;
  PrevLon := AStartLon;
  for i := 0 to High(Ord) do
  begin
    if HavePrev then Result :=
        Result + DistanceKm(PrevLat, PrevLon, AStops[Ord[i]].Lat,
        AStops[Ord[i]].Lon);
    PrevLat := AStops[Ord[i]].Lat;
    PrevLon := AStops[Ord[i]].Lon;
    HavePrev := True;
  end;
end;

procedure TwoOpt(const Pts: array of TXY; const Start: TXY; var P: TIntList);
var
  i, j, n, t, A, B: Integer;
  Improved: Boolean;
  PrevI: TXY;
  Delta: double;
  Guard: Integer;
begin
  n := Length(P);
  if n < 3 then Exit;
  Guard := 0;
  repeat
    Improved := False;
    for i := 0 to n - 2 do
    begin
      if i = 0 then PrevI := Start else PrevI := Pts[P[i - 1]];
      for j := i + 1 to n - 1 do
      begin
        // reverse P[i..j]
        Delta := Dist(PrevI, Pts[P[j]]) - Dist(PrevI, Pts[P[i]]);
        if j < n - 1 then Delta :=
            Delta + Dist(Pts[P[i]], Pts[P[j + 1]]) -
            Dist(Pts[P[j]], Pts[P[j + 1]]);
        if Delta < -1E-9 then
        begin
          A := i;
          B := j;
          while A < B do
          begin
            t := P[A];
            P[A] := P[B];
            P[B] := t;
            Inc(A);
            Dec(B);
          end;
          Improved := True;
        end;
      end;
    end;
    Inc(Guard);
  until not Improved or (Guard > 200);
end;

function PlanRoutes(var AStops: TRouteStopArray; AStartLat, AStartLon: double;
  AHaveStart: Boolean; AStopsPerRoute: Integer): TRoutePlan;
var
  Pts: array of TXY;
  Start: TXY;
  Loc: TIntList;          // indexes of located stops
  Ang: array of double;
  Routes: array of TIntList;
  k, n, i, j, R, r2, t, At, BestR, BestAt, Pass, Gap, First: Integer;
  SumLat, SumLon, BestGap, g, Gain, Cost, BestCost: double;
  Moved: Boolean;
  Placed: Boolean;
  BestDiff: Integer;
begin
  Result := Default(TRoutePlan);
  if AStopsPerRoute < 1 then AStopsPerRoute := 15;
  n := Length(AStops);
  for i := 0 to n - 1 do
  begin
    AStops[i].Route := -1;
    AStops[i].Order := 0;
  end;
  Loc := nil;
  SumLat := 0;
  SumLon := 0;
  for i := 0 to n - 1 do if AStops[i].Located then
    begin
      SetLength(Loc, Length(Loc) + 1);
      Loc[High(Loc)] := i;
      SumLat := SumLat + AStops[i].Lat;
      SumLon := SumLon + AStops[i].Lon;
    end;
  Result.Located := Length(Loc);
  Result.Unlocated := n - Length(Loc);
  if not AHaveStart and (Length(Loc) > 0) then
  begin
    AStartLat := SumLat / Length(Loc);
    AStartLon := SumLon / Length(Loc);
  end;
  Lat0 := AStartLat;
  CosLat0 := Cos(DegToRad(AStartLat));
  Start := Proj(AStartLat, AStartLon);
  Pts := nil;
  SetLength(Pts, n);
  for i := 0 to n - 1 do if AStops[i].Located then
      Pts[i] := Proj(AStops[i].Lat, AStops[i].Lon);

  Routes := nil;
  if Length(Loc) > 0 then
  begin
    // 1. sweep
    Ang := nil;
    SetLength(Ang, Length(Loc));
    for i := 0 to High(Loc) do
      Ang[i] := ArcTan2(Pts[Loc[i]].Y - Start.Y, Pts[Loc[i]].X - Start.X);
    for i := 1 to High(Loc) do
    begin
      g := Ang[i];
      t := Loc[i];
      j := i - 1;
      while (j >= 0) and (Ang[j] > g) do
      begin
        Ang[j + 1] := Ang[j];
        Loc[j + 1] := Loc[j];
        Dec(j);
      end;
      Ang[j + 1] := g;
      Loc[j + 1] := t;
    end;
    // open the circle at the widest gap
    First := 0;
    BestGap := -1;
    for i := 0 to High(Loc) do
    begin
      if i = 0 then g := Ang[0] + 2 * Pi - Ang[High(Loc)]
      else g := Ang[i] - Ang[i - 1];
      if g > BestGap then
      begin
        BestGap := g;
        First := i;
      end;
    end;
    k := (Length(Loc) + AStopsPerRoute - 1) div AStopsPerRoute;
    SetLength(Routes, k);
    for i := 0 to High(Loc) do
    begin
      R := (i * k) div Length(Loc);
      SetLength(Routes[R], Length(Routes[R]) + 1);
      Routes[R][High(Routes[R])] := Loc[(First + i) mod Length(Loc)];
    end;
    // 2. order each route
    for R := 0 to k - 1 do
    begin
      NearestNeighbour(Pts, Start, Routes[R]);
      TwoOpt(Pts, Start, Routes[R]);
    end;
    // 3. move stops between routes while the total gets shorter
    Pass := 0;
    repeat
      Moved := False;
      for R := 0 to k - 1 do
      begin
        i := 0;
        while i < Length(Routes[R]) do
        begin
          if Length(Routes[R]) <= 1 then Break;
          Gain := RemovalGain(Pts, Start, Routes[R], i);
          BestCost := Gain - 1E-6;
          BestR := -1;
          BestAt := 0;
          for r2 := 0 to k - 1 do
          begin
            if (r2 = R) or (Length(Routes[r2]) >= AStopsPerRoute) then
              Continue;
            Cost := CheapestInsert(Pts, Start, Routes[r2], Routes[R][i], At);
            if Cost < BestCost then
            begin
              BestCost := Cost;
              BestR := r2;
              BestAt := At;
            end;
          end;
          if BestR >= 0 then
          begin
            t := Routes[R][i];
            DeleteAt(Routes[R], i);
            InsertAt(Routes[BestR], BestAt, t);
            Moved := True;
          end
          else
            Inc(i);
        end;
      end;
      if Moved then for R := 0 to k - 1 do TwoOpt(Pts, Start, Routes[R]);
      Inc(Pass);
    until not Moved or (Pass >= 30);
  end;

  // stops without a location
  for i := 0 to n - 1 do
  begin
    if AStops[i].Located then Continue;
    Placed := False;
    // same street: next to the nearest house number
    BestR := -1;
    BestAt := 0;
    BestDiff := MaxInt;
    for R := 0 to High(Routes) do
      if Length(Routes[R]) < AStopsPerRoute + 2 then
        // a neighbour may stretch a route a little
        for j := 0 to High(Routes[R]) do
          if (AStops[Routes[R][j]].Street <> '') and
            (AStops[Routes[R][j]].Street = AStops[i].Street) and
            (AStops[Routes[R][j]].Zip = AStops[i].Zip) and
            (Abs(AStops[Routes[R][j]].Number - AStops[i].Number) <
            BestDiff) then
          begin
            BestDiff := Abs(AStops[Routes[R][j]].Number - AStops[i].Number);
            BestR := R;
            BestAt := j + 1;
          end;
    if BestR >= 0 then
    begin
      InsertAt(Routes[BestR], BestAt, i);
      Placed := True;
    end;
    // same ZIP: the end of the route with most stops in that ZIP
    if not Placed and (AStops[i].Zip <> '') then
    begin
      BestR := -1;
      Gap := 0;
      for R := 0 to High(Routes) do
      begin
        if Length(Routes[R]) >= AStopsPerRoute then Continue;
        t := 0;
        for j := 0 to High(Routes[R]) do
          if AStops[Routes[R][j]].Zip = AStops[i].Zip then Inc(t);
        if t > Gap then
        begin
          Gap := t;
          BestR := R;
        end;
      end;
      if BestR >= 0 then
      begin
        InsertAt(Routes[BestR], Length(Routes[BestR]), i);
        Placed := True;
      end;
    end;
    if not Placed then
    begin
      // the shortest route, or a new one when all are full
      BestR := -1;
      for R := 0 to High(Routes) do
        if (Length(Routes[R]) < AStopsPerRoute) and
          ((BestR < 0) or (Length(Routes[R]) < Length(Routes[BestR]))) then
          BestR := R;
      if BestR < 0 then
      begin
        SetLength(Routes, Length(Routes) + 1);
        BestR := High(Routes);
      end;
      InsertAt(Routes[BestR], Length(Routes[BestR]), i);
    end;
  end;

  // number them, dropping routes the swaps emptied
  r2 := 0;
  for R := 0 to High(Routes) do
  begin
    if Length(Routes[R]) = 0 then Continue;
    for j := 0 to High(Routes[R]) do
    begin
      AStops[Routes[R][j]].Route := r2;
      AStops[Routes[R][j]].Order := j + 1;
    end;
    Inc(r2);
  end;
  Result.Routes := r2;
  SetLength(Result.KmStraight, r2);
  Result.TotalKm := 0;
  for R := 0 to r2 - 1 do
  begin
    Result.KmStraight[R] :=
      RouteLengthKm(AStops, R, AStartLat, AStartLon, True);
    Result.TotalKm := Result.TotalKm + Result.KmStraight[R];
  end;
end;

end.
