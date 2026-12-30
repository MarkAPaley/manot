program manottest;

{ Console tests for manot's non-visual units: names, the field names the
  code reads (checked against the table layouts), Hebrew calendar,
  engine, data layer, demo data, search, the Tally import, and (phase 3)
  checksums and encryption, zips, the season model, routes, cards, the
  print-outs and the archive, and (phase 4) contacts, the route planner and
  map locations (the live Census test needs curl and the internet). With a browser for printing (Edge, Chrome or
  Chromium, or MANOT_BROWSER), the PDFs are made too.
  Usage: manottest [path-to-a-Tally-CSV ...] }

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Classes, SysUtils, DateUtils, uMUtils, uNames, uHebCal, uDBF, uData, uEngine,
  uSearch, uImport, uDemo, uReport, LazUTF8, Dbf, zstream, zipper, sha1,
  uCrypt, uZipWrite, uPrint, uSeason, uCards, uPrintouts, uArchive, uDiet,
  uVCard, uRoute, uGeo, LConvEncoding;

var
  Failures: Integer = 0;
  DataDir: String = '';

procedure Check(ACond: Boolean; const AWhat: String);
begin
  if ACond then WriteLn('  ok    ', AWhat)
  else
  begin
    WriteLn('  FAIL  ', AWhat);
    Inc(Failures);
  end;
end;

type
  // Counts how many are alive.
  TCounted = class
  public
    class var Alive: Integer;
    constructor Create;
    destructor Destroy; override;
  end;

constructor TCounted.Create;
begin
  inherited Create;
  Inc(Alive);
end;

destructor TCounted.Destroy;
begin
  Dec(Alive);
  inherited Destroy;
end;

procedure TestOwned;

  procedure Leave(AHow: Integer);
  var
    A, B: TCounted;
    AOwner, BOwner, Unused: specialize TOwned<TCounted>;
  begin
    A := AOwner.Own(TCounted.Create);
    B := BOwner.Own(TCounted.Create);
    Check((A <> nil) and (B <> nil) and (TCounted.Alive = 2), 'TOwned hands back what it is given');
    case AHow of
      1: Exit;
      2: raise Exception.Create('on purpose');
      3:
        begin
          AOwner.FreeInstance;
          AOwner.FreeInstance;
          Check(TCounted.Alive = 1, 'TOwned.FreeInstance frees early, once');
        end;
      4:
        begin
          AOwner.Own(A);
          Check(TCounted.Alive = 2, 'TOwned keeps an object given to it again');
          AOwner.Own(TCounted.Create);
          Check(TCounted.Alive = 2, 'TOwned frees the object it held before');
          BOwner.Own(nil);
          Check(TCounted.Alive = 1, 'TOwned takes nil');
        end;
    end;
    Unused.FreeInstance;
  end;

var
  k: Integer;
begin
  WriteLn('Owned objects');
  for k := 0 to 4 do
  begin
    try
      Leave(k);
    except
      on E: Exception do Check(E.Message = 'on purpose', 'the exception comes through TOwned');
    end;
    Check(TCounted.Alive = 0, sb(['TOwned frees at the end of the routine, way ', k]));
  end;
end;

procedure TestNames;
begin
  WriteLn('Daitch-Mokotoff and names');
  Check(DaitchMokotoffStr('AUERBACH') = '097500|097400', 'AUERBACH');
  Check(DaitchMokotoffStr('LIPSHITZ') = '874400', 'LIPSHITZ');
  Check(DaitchMokotoffStr('Peterson') = '739460|734600', 'Peterson');
  Check(DaitchMokotoffStr('Moskowitz') = DaitchMokotoffStr('Moskovitz'), 'Moskowitz = Moskovitz');
  Check(DaitchMokotoffStr('Fargessen') = DaitchMokotoffStr('Ferguson'), 'Fargessen = Ferguson');
  Check(Pos('556000', DaitchMokotoffStr('Cohen')) > 0, 'Cohen has 556000');
  Check(DaitchMokotoff(HebrewToLatinSkeleton('כהן', True), False)[0] = '56', 'כהן skeleton 56');
  // Hebrew/English spelling, letter by letter.
  Check(HebrewLatinMatch('כהן', 'Cohen'), 'כהן = Cohen');
  Check(HebrewLatinMatch('כהן', 'Kohn'), 'כהן = Kohn');
  Check(HebrewLatinMatch('כוהן', 'Kohen'), 'כוהן = Kohen');
  Check(not HebrewLatinMatch('כהן', 'Hannah'), 'כהן <> Hannah');
  Check(not HebrewLatinMatch('כהן', 'Chana'), 'כהן <> Chana');
  Check(HebrewLatinMatch('חנה', 'Hannah'), 'חנה = Hannah');
  Check(HebrewLatinMatch('חנה', 'Chana'), 'חנה = Chana');
  Check(HebrewLatinMatch('לוי', 'Levi'), 'לוי = Levi');
  Check(HebrewLatinMatch('לוי', 'Levy'), 'לוי = Levy');
  Check(not HebrewLatinMatch('לוי', 'Leah'), 'לוי <> Leah');
  Check(not HebrewLatinMatch('לוי', 'Eli'), 'לוי <> Eli');
  Check(HebrewLatinMatch('לאה', 'Leah'), 'לאה = Leah');
  Check(not HebrewLatinMatch('לאה', 'Levi'), 'לאה <> Levi');
  Check(not HebrewLatinMatch('לאה', 'Eli'), 'לאה <> Eli');
  Check(not HebrewLatinMatch('לאה', 'Yael'), 'לאה <> Yael');
  Check(HebrewLatinMatch('יעל', 'Yael'), 'יעל = Yael');
  Check(not HebrewLatinMatch('כהן', 'Ocean'), 'כהן <> Ocean');
  Check(HebrewLatinMatch('ארי', 'Ari'), 'ארי = Ari');
  Check(HebrewLatinMatch('ואלי', 'Eli'), 'ואלי (and Eli) = Eli');
  Check(HebrewLatinMatch('בנימין', 'Benjamin'), 'בנימין = Benjamin');
  Check(HebrewLatinMatch('רבקה', 'Rivka'), 'רבקה = Rivka');
  Check(HebrewLatinMatch('מיכאל', 'Michael'), 'מיכאל = Michael');
  Check(HebrewLatinMatch('שוורץ', 'Schwartz'), 'שוורץ = Schwartz');
  Check(HebrewLatinMatch('שוורץ', 'Shvarts'), 'שוורץ = Shvarts');
  Check(HebrewLatinMatch('רוזנברג', 'Rosenberg'), 'רוזנברג = Rosenberg');
  Check(HebrewLatinMatch('ורחל', 'Rachel'), 'ורחל (and Rachel) = Rachel');
  Check(HebrewLatinMatch('מרים', 'Miriam'), 'מרים = Miriam');
  Check(HebrewLatinMatch('יצחק', 'Yitzchak'), 'יצחק = Yitzchak');
  Check(HebrewLatinMatch('אלי', 'Eli'), 'אלי = Eli');
  Check(HebrewLatinMatch('נח', 'Noah'), 'נח = Noah');
  Check(HebrewLatinMatch('דוד', 'David'), 'דוד = David');
  Check(not HebrewLatinMatch('דוד', 'Deborah'), 'דוד <> Deborah');
  Check(FoldToASCII('Zoë Müller') = 'ZOE MULLER', 'ASCII folding');
  Check(EditDistance('Rosenburg', 'Rosenberg') = 1, 'edit distance');
  Check(NormalizeHebrew('כֹּהֵן') = 'כהנ', 'Hebrew normalization');
  Check(TruncateUTF8Bytes('כהן', 5) = 'כה', 'UTF-8 safe truncation');
  Check(Length(ExtractMemberIDs('Cohen, David & Sarah (#0142), Kohen (#0143)')) = 2, 'member IDs');
end;

{ Field names are strings: a field renamed or dropped in uDBF's TableSpec
  still compiles, then fails with "Field not found" only when that screen
  or print-out runs. This scans the sources for the quoted names given to
  FieldByName, FindField and FieldValues and the grid columns given to
  SetColumns, and checks that each one is a field of some table. }

function IsIdentChar(c: Char): Boolean;
begin
  Result := c in ['A'..'Z', 'a'..'z', '0'..'9', '_'];
end;

// Adds "name=line" to ARefs for every field name AText refers to.
procedure FindFieldRefs(const AText: String; ARefs: TStrings);
const
  KEYS: array[0..2] of String = ('FIELDBYNAME(', 'FINDFIELD(', 'FIELDVALUES[');
var
  Up, Col: String;
  k, p, q, At: Integer;

  function LineOf(APos: Integer): Integer;
  var
    i: Integer;
  begin
    Result := 1;
    for i := 1 to APos - 1 do
      if AText[i] = #10 then Inc(Result);
  end;

  function Commented(APos: Integer): Boolean;
  var
    LineStart: Integer;
  begin
    LineStart := APos;
    while (LineStart > 1) and (AText[LineStart - 1] <> #10) do Dec(LineStart);
    Result := Pos('//', Copy(AText, LineStart, APos - LineStart)) > 0;
  end;

  function SkipSpaces(APos: Integer): Integer;
  begin
    Result := APos;
    while (Result <= Length(AText)) and (AText[Result] in [' ', #9, #10, #13]) do Inc(Result);
  end;

  // The quoted string whose opening quote is at APos; q ends up after it.
  function Quoted(APos: Integer): String;
  begin
    q := APos + 1;
    while (q <= Length(AText)) and (AText[q] <> '''') do Inc(q);
    Result := Copy(AText, APos + 1, q - APos - 1);
    Inc(q);
  end;

  // A Pascal string at APos, where '' inside stands for one quote, and
  // further pieces joined with + are part of it; q ends up after it. (A
  // column hint such as 'The household''s number' must not end at the
  // apostrophe.)
  function PascalString(APos: Integer): String;
  begin
    Result := '';
    q := APos;
    while (q <= Length(AText)) and (AText[q] = '''') do
    begin
      Inc(q);
      while q <= Length(AText) do
      begin
        if AText[q] = '''' then
        begin
          if (q < Length(AText)) and (AText[q + 1] = '''') then
          begin
            Result := Result + '''';
            Inc(q, 2);
            Continue;
          end;
          Break;
        end;
        Result := Result + AText[q];
        Inc(q);
      end;
      Inc(q);
      // 'piece' + 'piece'
      if (SkipSpaces(q) <= Length(AText)) and (AText[SkipSpaces(q)] = '+') then
        q := SkipSpaces(SkipSpaces(q) + 1)
      else
        Break;
    end;
  end;

  procedure Add(const AName: String; APos: Integer);
  begin
    // '' is this test's own doubled quotes, not a field name
    if AName <> '' then ARefs.Add(AName + '=' + IntToStr(LineOf(APos)));
  end;

begin
  Up := UpperCase(AText);
  for k := Low(KEYS) to High(KEYS) do
  begin
    p := Pos(KEYS[k], Up);
    while p > 0 do
    begin
      if ((p = 1) or not (IsIdentChar(Up[p - 1]) or (Up[p - 1] = ''''))) and not Commented(p) then
      begin
        q := SkipSpaces(p + Length(KEYS[k]));
        if (q <= Length(AText)) and (AText[q] = '''') then Add(Quoted(q), p);
      end;
      p := Pos(KEYS[k], Up, p + 1);
    end;
  end;
  // SetColumns(grid, ['FIELD:Caption:width', ...])
  p := Pos('SETCOLUMNS(', Up);
  while p > 0 do
  begin
    if ((p = 1) or not (IsIdentChar(Up[p - 1]) or (Up[p - 1] = ''''))) and not Commented(p) then
    begin
      q := SkipSpaces(p + Length('SETCOLUMNS('));
      while (q <= Length(AText)) and IsIdentChar(AText[q]) do Inc(q);
      q := SkipSpaces(q);
      if (q <= Length(AText)) and (AText[q] = ',') then
      begin
        q := SkipSpaces(q + 1);
        if (q <= Length(AText)) and (AText[q] = '[') then
        begin
          q := SkipSpaces(q + 1);
          while (q <= Length(AText)) and (AText[q] = '''') do
          begin
            At := q;
            Col := PascalString(At);
            if Pos(':', Col) > 0 then Col := Copy(Col, 1, Pos(':', Col) - 1);
            Add(Col, At);
            q := SkipSpaces(q);
            if (q <= Length(AText)) and (AText[q] = ',') then q := SkipSpaces(q + 1);
          end;
        end;
      end;
    end;
    p := Pos('SETCOLUMNS(', Up, p + 1);
  end;
end;

procedure TestFieldNames;
var
  Schema, Refs, Files, Text: TStringList;
  t: TTable;
  Spec: TTableSpec;
  i, k, Checked, Bad: Integer;
  SrcDir, Dir: String;
  SR: TSearchRec;

  procedure AddFiles(const AMask: String);
  begin
    if FindFirst(AMask, faAnyFile, SR) = 0 then
      try
        repeat
          Files.Add(ExtractFilePath(AMask) + SR.Name);
        until FindNext(SR) <> 0;
      finally
        FindClose(SR);
      end;
  end;

begin
  WriteLn('Field names used in the code');
  Schema := TStringList.Create;
  Refs := TStringList.Create;
  Files := TStringList.Create;
  Text := TStringList.Create;
  try
    Schema.Sorted := True;
    Schema.Duplicates := dupIgnore;
    Schema.CaseSensitive := False;   // TDbf looks field names up ignoring case
    for t := Low(TTable) to High(TTable) do
    begin
      Spec := TableSpec(t);
      for i := 0 to High(Spec.Fields) do Schema.Add(Spec.Fields[i].Name);
    end;

    // (a match right after a quote is a string like this test's own search
    // words, not a call)
    // the scanner itself: a made-up typo must be caught, a real field not
    FindFieldRefs('x := T.FieldByName(''CITY'').AsString;' + LineEnding +
      '// T.FieldByName(''OLDNAME'')' + LineEnding +
      'y := T.FindField( ''CITTY'');' + LineEnding +
      'SetColumns(gridX, [''ZIP:ZIP:70:The household''''s ZIP'' +' + LineEnding +
      '  '' code.'', ''ZIPP:Zip:70'']);', Refs);
    Check((Refs.Count = 4) and (Refs.Names[0] = 'CITY') and (Refs.Names[1] = 'CITTY') and
      (Refs.ValueFromIndex[1] = '3') and (Refs.Names[2] = 'ZIP') and (Refs.Names[3] = 'ZIPP'),
      'the scanner finds FieldByName, FindField and SetColumns names, skipping // comments');
    Check((Schema.IndexOf('CITY') >= 0) and (Schema.IndexOf('city') >= 0) and
      (Schema.IndexOf('CITTY') < 0) and (Schema.IndexOf('ZIPP') < 0),
      'and the table layouts tell a real field from a typo');

    // the sources: the folder above this program's, or the current folder
    SrcDir := '';
    for Dir in [ExpandFileName(ExtractFilePath(ParamStr(0)) + '..'), GetCurrentDir] do
      if (SrcDir = '') and FileExists(CombinePath(Dir, 'uDBF.pas')) then SrcDir := Dir;
    if SrcDir = '' then
    begin
      WriteLn('  skip  sources not found (run from the source folder)');
      Exit;
    end;
    AddFiles(CombinePath(SrcDir, '*.pas'));
    AddFiles(CombinePath(CombinePath(SrcDir, 'tests'), '*.lpr'));
    Checked := 0;
    Bad := 0;
    for k := 0 to Files.Count - 1 do
    begin
      Text.LoadFromFile(Files[k]);
      Refs.Clear;
      FindFieldRefs(Text.Text, Refs);
      for i := 0 to Refs.Count - 1 do
      begin
        Inc(Checked);
        if Schema.IndexOf(Refs.Names[i]) < 0 then
        begin
          Inc(Bad);
          Check(False, Format('%s:%s uses field "%s", which no table has',
            [ExtractFileName(Files[k]), Refs.ValueFromIndex[i], Refs.Names[i]]));
        end;
      end;
    end;
    Check((Checked > 500) and (Bad = 0), Format('%d field references in %d files all name ' +
      'a field of some table', [Checked, Files.Count]));
  finally
    Schema.Free;
    Refs.Free;
    Files.Free;
    Text.Free;
  end;
end;

procedure TestCalendar;
begin
  WriteLn('Hebrew calendar');
  Check(PurimDate(2024) = EncodeDate(2024, 3, 24), 'Purim 2024');
  Check(PurimDate(2025) = EncodeDate(2025, 3, 14), 'Purim 2025');
  Check(PurimDate(2026) = EncodeDate(2026, 3, 3), 'Purim 2026');
  Check(PurimDate(2027) = EncodeDate(2027, 3, 23), 'Purim 2027 (Adar II 5787)');
  Check(HebrewDateStr(EncodeDate(2026, 10, 21)) = '10 Marheshvan 5787', '21 Oct 2026');
  Check(DefaultSeasonYear(EncodeDate(2026, 10, 24)) = 2027, 'season year');
end;

procedure TestEngine;
var
  I: TEngineInput;
  R: TEngineResult;

  procedure HH(AID: Integer; ARecip: Boolean; ACap: Currency);
  var
    k: Integer;
  begin
    k := Length(I.Households);
    SetLength(I.Households, k + 1);
    I.Households[k].ID := AID;
    I.Households[k].Name := 'H' + IntToStr(AID);
    I.Households[k].MemberType := 'M';
    I.Households[k].Status := 'A';
    I.Households[k].Reciproc := ARecip;
    I.Households[k].RecipCap := ACap;
    I.Households[k].AwayAction := ' ';
  end;

  procedure Ord(AID, AFrom, ATo, AGroup: Integer; APrice: Currency; ADay: Integer);
  var
    k: Integer;
  begin
    k := Length(I.Orders);
    SetLength(I.Orders, k + 1);
    I.Orders[k] := Default(TEngOrder);
    I.Orders[k].ID := AID;
    I.Orders[k].SenderID := AFrom;
    I.Orders[k].RcptHHID := ATo;
    I.Orders[k].RcptGroupID := AGroup;
    I.Orders[k].Source := 'E';
    I.Orders[k].Status := ' ';
    I.Orders[k].Price := APrice;
    I.Orders[k].Entered := EncodeDate(2027, 2, ADay);
  end;

begin
  WriteLn('Engine');
  I := Default(TEngineInput);
  I.Settings.ReciprocalPrice := 5;
  I.Settings.BasketCost := 12;
  I.Settings.GroupTriggersReciprocity := True;
  I.Settings.CapPolicy := 'C';
  HH(1, True, 0);   // reciprocates, no cap
  HH(2, False, 0);
  HH(3, True, 0);   // reciprocates
  HH(4, True, 10);  // reciprocates, cap $10 = two gifts
  HH(5, False, 0);
  SetLength(I.Groups, 1);
  I.Groups[0].ID := 9;
  I.Groups[0].Kind := 'A';
  I.Groups[0].Price := 360;
  Ord(1, 2, 1, 0, 5, 1);   // 2 -> 1 : 1 reciprocates to 2
  Ord(2, 1, 3, 0, 5, 2);   // 1 -> 3 : 3 reciprocates to 1
  Ord(3, 3, 1, 0, 5, 3);   // 3 -> 1 : already mutual with order 2
  Ord(4, 1, 4, 0, 5, 4);   // 1 -> 4 : 4 reciprocates (1st, $5)
  Ord(5, 2, 4, 0, 5, 5);   // 2 -> 4 : 4 reciprocates (2nd, $10)
  Ord(6, 5, 0, 9, 360, 6); // 5 -> everyone: 4 would exceed cap -> contact
  R := ComputeSeason(I);
  try
    // Group: 5 -> 1,2,3,4. Reciprocal: 1->2, 4->1, 4->2, 1->5, 3->5 accepted;
    // 4->5 would take 4 past its $10 cap, so it is held for contact.
    Check(Length(R.Computed) = 4 + 6, 'computed = 4 group gifts + 6 reciprocal records');
    Check(R.ReciprocalRevenue = 25, 'reciprocal revenue $25 (five accepted gifts)');
    Check(R.PendingRevenue = 5, 'one gift held over 4''s cap');
    Check(IntArrayContains(R.ContactHouseholds, 4), 'household 4 to be contacted');
    Check(R.ExplicitRevenue = 25 + 360, 'explicit revenue');
    Check(BasketCount(R) = 5, 'five households get baskets');
    Check(R.Charges[ChargeIndex(R, 1)].Reciprocal = 10, 'household 1 reciprocates to 2 and 5');
  finally
    R.Warnings.Free;
  end;
end;

procedure TestData(const ATallyFiles: array of String);
var
  D: TManotData;
  Dir: String;
  R: TEngineResult;
  Idx: TSearchIndex;
  Hits: TSearchHitArray;
  Imp: TTallyImport;
  k, n: Integer;
  T0: QWord;
  CSV, Rep: TStringList;
  EI: TEngineInput;
  F: String;
  Phones: TStringArray;

  function HasID(const AHits: TSearchHitArray; AID: Integer): Boolean;
  var
    j: Integer;
  begin
    for j := 0 to High(AHits) do
      if AHits[j].ID = AID then Exit(True);
    Result := False;
  end;

  procedure Show(const AQuery: String);
  var
    j: Integer;
  begin
    Hits := Idx.Search(AQuery, 4);
    Write('    "', AQuery, '": ');
    for j := 0 to High(Hits) do
      Write(Hits[j].Display, ' [', Hits[j].Score, ' ', Hits[j].Why, ']  ');
    WriteLn;
  end;

begin
  WriteLn('Data layer, demo data, search and import');
  Dir := CombinePath(GetTempDir(False), 'manot-test-' + IntToStr(GetProcessID));
  DataDir := Dir;
  D := TManotData.Create;
  Idx := TSearchIndex.Create;
  try
    D.Open(Dir);
    Check(D.Year = DefaultSeasonYear(Now), 'working year ' + IntToStr(D.Year));
    T0 := GetTickCount64;
    GenerateDemoData(D, 300);
    WriteLn('    demo data in ', GetTickCount64 - T0, ' ms');
    Check(D.Table(tbHousehold).RecordCount > 300, 'households created');
    Check(D.Table(tbOrders).RecordCount > 1000, 'orders created: ' +
      IntToStr(D.Table(tbOrders).RecordCount));

    // Hebrew round trip through a real table.
    D.LocateID(tbHousehold, 1);
    D.Table(tbHousehold).Edit;
    D.SetStr(D.Table(tbHousehold).FieldByName('NOTES'), 'בדיקה · test');
    D.Table(tbHousehold).Post;
    D.Close;
    D.Open(Dir);
    D.LocateID(tbHousehold, 1);
    Check(D.Table(tbHousehold).FieldByName('NOTES').AsString = 'בדיקה · test',
      'Hebrew survives close/reopen');

    T0 := GetTickCount64;
    EI := D.BuildEngineInput;
    WriteLn('    engine input read in ', GetTickCount64 - T0, ' ms');
    T0 := GetTickCount64;
    R := ComputeSeason(EI);
    WriteLn('    compute in ', GetTickCount64 - T0, ' ms: ', BasketCount(R),
      ' baskets, revenue ', MoneyStr(TotalRevenue(R)), ', cost ',
      MoneyStr(TotalCost(R)), ', ', R.Warnings.Count, ' warnings, ',
      Length(R.ContactHouseholds), ' to contact, ', Length(R.CardOnlyHouseholds),
      ' card-only, ', Length(R.ShippedHouseholds), ' shipped');
    T0 := GetTickCount64;
    D.SaveComputed(R);
    WriteLn('    computed orders saved in ', GetTickCount64 - T0, ' ms');
    n := 0;
    D.Table(tbOrders).First;
    while not D.Table(tbOrders).EOF do
    begin
      if D.Table(tbOrders).FieldByName('SOURCE').AsString = 'R' then Inc(n);
      D.Table(tbOrders).Next;
    end;
    Check(n > 0, 'reciprocal orders saved: ' + IntToStr(n));
    R.Warnings.Free;
    // Computing twice must give the same number of computed orders.
    R := ComputeSeason(D.BuildEngineInput);
    D.SaveComputed(R);
    Rep := TStringList.Create;
    try
      T0 := GetTickCount64;
      BuildComputeReport(D, R, Rep);
      WriteLn('    report built in ', GetTickCount64 - T0, ' ms');
      Check(Rep.Count > 20, 'compute report has ' + IntToStr(Rep.Count) + ' lines');
      Check(FindInvalidUTF8Codepoint(PChar(Rep.Text), Length(Rep.Text)) = -1,
        'compute report is valid UTF-8');
      Rep.SaveToFile(CombinePath(Dir, 'compute-report.txt'));
    finally
      Rep.Free;
    end;
    k := 0;
    D.Table(tbOrders).First;
    while not D.Table(tbOrders).EOF do
    begin
      if D.Table(tbOrders).FieldByName('SOURCE').AsString = 'R' then Inc(k);
      D.Table(tbOrders).Next;
    end;
    Check(k = n, 'compute is repeatable');
    R.Warnings.Free;

    T0 := GetTickCount64;
    Idx.Build(D);
    WriteLn('    search index in ', GetTickCount64 - T0, ' ms, ', Idx.Count, ' households');
    Hits := Idx.Search('rosen');
    Check(Length(Hits) >= 3, 'rosen finds the Rosen families');
    Hits := Idx.Search('Rosenburg');
    Check((Length(Hits) > 0) and (Pos('Rosenberg', Hits[0].Display) > 0), 'Rosenburg -> Rosenberg');
    Hits := Idx.Search('Fargessen');
    Check((Length(Hits) > 0) and (Pos('Ferguson', Hits[0].Display) > 0), 'Fargessen -> Ferguson');
    Hits := Idx.Search('#0004');
    Check((Length(Hits) = 1) and (Hits[0].ID = 4), 'member ID search');
    // Phone numbers are found however they are typed.
    D.LocateID(tbHousehold, 1);
    F := D.Table(tbHousehold).FieldByName('PHONE').AsString; // "(201) 555-01nn"
    Phones := [F, Copy(F, 7, 8), '201-' + Copy(F, 7, 8), OnlyDigits(F),
      '+1 ' + F, '201.555.' + Copy(F, 11, 4)];
    for k := 0 to High(Phones) do
      Check(HasID(Idx.Search(Phones[k], 50), 1), 'phone search "' + Phones[k] + '"');
    // Hebrew finds its English spellings, and only those.
    Hits := Idx.Search('כהן', 50);
    n := 0;
    for k := 0 to High(Hits) do
    begin
      if Pos('Hannah', Hits[k].Display) > 0 then
        if (Pos('Cohen', Hits[k].Display) = 0) and (Pos('Kohen', Hits[k].Display) = 0) and
          (Pos('Cohn', Hits[k].Display) = 0) then Inc(n);
    end;
    Check(n = 0, 'כהן does not find unrelated Hannahs');
    n := 0;
    for k := 0 to High(Hits) do
      if (Pos('Cohen', Hits[k].Display) > 0) or (Pos('Kohen', Hits[k].Display) > 0) then Inc(n);
    Check(n >= 3, 'כהן finds the Cohens and Kohens: ' + IntToStr(n));
    Hits := Idx.Search('Cohen', 50);
    n := 0;
    for k := 0 to High(Hits) do
      if (Pos('Hannah', Hits[k].Display) > 0) and (Pos('Coh', Hits[k].Display) = 0) and
        (Pos('Kohen', Hits[k].Display) = 0) then Inc(n);
    Check(n = 0, 'Cohen does not find unrelated Hannahs');
    n := 0;
    for k := 0 to High(Hits) do
      if Pos('כהן', Hits[k].Display) > 0 then Inc(n);
    Check(n >= 2, 'Cohen finds the households entered as כהן');
    Hits := Idx.Search('לוי', 50);
    n := 0;
    for k := 0 to High(Hits) do
      if (Pos('Leah', Hits[k].Display) > 0) and (Pos('Lev', Hits[k].Display) = 0) then Inc(n);
    Check(n = 0, 'לוי does not find unrelated Leahs');
    Show('rosen');
    Show('Rosenburg');
    Show('Kohen');
    Show('כהן');
    Show('Cohen');
    Show('לוי');
    Show('Shvarts');
    Show('Bob');
    Show('maple');
    Show('ferguson4@');

    // A synthetic Tally export in the format of the real one.
    F := CombinePath(Dir, 'tally-test.csv');
    CSV := TStringList.Create;
    try
      CSV.Add(#$EF#$BB#$BF + '"Submission ID","Respondent ID","Submitted at","Your name","Email","How should your name appear on the cards?","Send Mishloach Manot to these families ($5 each)","Send to a whole group","Send a gift back to everyone who sends one to me?","If yes: don''t let my reciprocal gifts go over ($)"');
      CSV.Add('"aaa1","r1","2027-02-01 15:00:00","Ichabod Ferguson","","The Fergusons, and all our pets","' +
        Idx.DisplayOf(1) + ', ' + Idx.DisplayOf(2) + ', ' + Idx.DisplayOf(3) + '","Teachers ($18)","Yes, reciprocate","54"');
      CSV.Add('"aaa2","r2","2027-02-02 15:00:00","Nobody Known","nobody@example.net","","' + Idx.DisplayOf(5) + '","","No",""');
      CSV.Add('"aaa3","r1","2027-02-03 15:00:00","Ichabod Ferguson","","משפחת פרגוסון","' + Idx.DisplayOf(1) + '","","Yes, reciprocate",""');
      CSV.SaveToFile(F);
    finally
      CSV.Free;
    end;
    Imp := TTallyImport.Create(D, Idx);
    try
      Imp.LoadFile(F);
      Check(Imp.Map[ifRecipients] = 6, 'recipient column guessed');
      Imp.Analyze;
      Check(Imp.Rows[0].Status = isMatched, 'row 1 matched by name: ' + Imp.Rows[0].MatchHow);
      Check(Length(Imp.Rows[0].Recipients) = 3, 'row 1 has three recipients');
      Check(Length(Imp.Rows[0].Groups) = 1, 'row 1 has one group');
      Check(Imp.Rows[1].Status = isUnmatched, 'row 2 unmatched');
      Check(Imp.Rows[2].Status = isReplacement, 'row 3 replaces row 1 (same respondent)');
      WriteLn('    ', Imp.Apply(False));
    finally
      Imp.Free;
    end;
    Imp := TTallyImport.Create(D, Idx);
    try
      Imp.LoadFile(F);
      Imp.Analyze;
      Check(Imp.Rows[0].Status = isDuplicate, 're-import skips duplicates');
    finally
      Imp.Free;
    end;
    for k := 0 to High(ATallyFiles) do
    begin
      Imp := TTallyImport.Create(D, Idx);
      try
        Imp.LoadFile(ATallyFiles[k]);
        Imp.Analyze;
        WriteLn('    ', ExtractFileName(ATallyFiles[k]), ': ', Length(Imp.Rows),
          ' rows; first submitted ', DateTimeToStr(Imp.Rows[0].Submitted),
          ' local; status ', IMPORT_STATUS_CAPTIONS[Imp.Rows[0].Status]);
      finally
        Imp.Free;
      end;
    end;

    D.ExportAllCSV(CombinePath(Dir, 'csv'));
    Check(FileExists(CombinePath(CombinePath(Dir, 'csv'), 'HOUSEHLD.csv')), 'CSV export');
    WriteLn('    data left in ', Dir);
  finally
    Idx.Free;
    D.Free;
  end;
end;

function Hex(const B: array of Byte): String;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to High(B) do Result := Result + LowerCase(IntToHex(B[i], 2));
end;

procedure TestCrypto;
var
  K: TAES256Key;
  Blk: TAESBlock;
  Key: array[0..31] of Byte;
  i: Integer;
begin
  WriteLn('Checksums and encryption (published test vectors)');
  Check(SHA256Hex(SHA256String('abc')) =
    'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad', 'SHA-256 "abc"');
  Check(SHA256Hex(SHA256String('')) =
    'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855', 'SHA-256 empty');
  Check(SHA256Hex(SHA256String('abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq')) =
    '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1', 'SHA-256 two blocks');
  Check(SHA256Hex(SHA256String(StringOfChar('a', 1000000))) =
    'cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0', 'SHA-256 a million a''s');
  for i := 0 to 31 do Key[i] := i;
  for i := 0 to 15 do Blk[i] := (i shl 4) or i;
  AES256ExpandKey(Key, K);
  AES256EncryptBlock(K, Blk);
  Check(Hex(Blk) = '8ea2b7ca516745bfeafc49904b496089', 'AES-256 (FIPS-197 C.3)');
  Check(Hex(PBKDF2SHA1(StrToBytes('password'), StrToBytes('salt'), 1, 20)) =
    '0c60c80f961f0e71f3a9b524af6012062fe037a6', 'PBKDF2-HMAC-SHA1, 1 round (RFC 6070)');
  Check(Hex(PBKDF2SHA1(StrToBytes('password'), StrToBytes('salt'), 4096, 20)) =
    '4b007901b765489abead49d926f721d065a429c1', 'PBKDF2-HMAC-SHA1, 4096 rounds (RFC 6070)');
  Check(Hex(HMACSHA1Bytes(StrToBytes('key'), StrToBytes('The quick brown fox jumps over the lazy dog'))) =
    'de7c9b85b8b78aa6bc8a7a36f70a90701c9db4d9', 'HMAC-SHA1');
  Check(HebrewNumeral(787) = 'תשפ״ז', 'Hebrew year 787 = תשפ״ז');
  Check(HebrewNumeral(15) = 'ט״ו', '15 = ט״ו, not י״ה');
  Check(HebrewNumeral(5) = 'ה׳', '5 = ה׳');
  Check(HebrewNumeral(770) = 'תש״ע', '770 = תש״ע');
end;

// Reads the first entry of a WinZip AES zip the hard way, as 7-Zip would:
// password check, HMAC check, AES-CTR decryption, inflate.
function ReadAESEntry(const AZip, APassword: String; out AName: String; out AData: String;
  out AWhy: String): Boolean;
var
  FS: TFileStream;
  W: Word;
  D: Cardinal;
  CSize, USize: Cardinal;
  NLen, XLen: Word;
  Extra, Body, Salt, Keys, Enc, Mac: TBytesArray;
  RealMethod: Byte;
  K: TAES256Key;
  Blk: TAESBlock;
  Counter: QWord;
  i, j, n: Integer;
  Calc: TSHA1Digest;
  MS, OutS: TMemoryStream;
  DS: TDecompressionStream;
begin
  Result := False;
  AData := '';
  AWhy := '';
  FS := TFileStream.Create(AZip, fmOpenRead);
  try
    FS.ReadBuffer(D, 4);
    if D <> $04034b50 then begin AWhy := 'no local header'; Exit; end;
    FS.ReadBuffer(W, 2); FS.ReadBuffer(W, 2);
    if (W and 1) = 0 then begin AWhy := 'not encrypted'; Exit; end;
    FS.ReadBuffer(W, 2);
    if W <> 99 then begin AWhy := 'not AES'; Exit; end;
    FS.ReadBuffer(W, 2); FS.ReadBuffer(W, 2); FS.ReadBuffer(D, 4);
    FS.ReadBuffer(CSize, 4); FS.ReadBuffer(USize, 4);
    FS.ReadBuffer(NLen, 2); FS.ReadBuffer(XLen, 2);
    SetLength(AName, NLen);
    FS.ReadBuffer(AName[1], NLen);
    SetLength(Extra, XLen);
    FS.ReadBuffer(Extra[0], XLen);
    if (Extra[0] <> $01) or (Extra[1] <> $99) or (Extra[8] <> 3) then
      begin AWhy := 'AES extra field'; Exit; end;
    RealMethod := Extra[9];
    SetLength(Body, CSize);
    FS.ReadBuffer(Body[0], CSize);
  finally
    FS.Free;
  end;
  Salt := Copy(Body, 0, 16);
  Keys := PBKDF2SHA1(StrToBytes(APassword), Salt, 1000, 66);
  if (Keys[64] <> Body[16]) or (Keys[65] <> Body[17]) then begin AWhy := 'wrong password'; Exit; end;
  Enc := Copy(Body, 18, CSize - 28);
  Mac := Copy(Body, CSize - 10, 10);
  Calc := HMACSHA1Bytes(Copy(Keys, 32, 32), Enc);
  for i := 0 to 9 do
    if Calc[i] <> Mac[i] then begin AWhy := 'HMAC mismatch'; Exit; end;
  AES256ExpandKey(Copy(Keys, 0, 32), K);
  Counter := 1;
  i := 0;
  while i < Length(Enc) do
  begin
    FillChar(Blk, SizeOf(Blk), 0);
    for j := 0 to 7 do Blk[j] := Byte((Counter shr (8 * j)) and $FF);
    AES256EncryptBlock(K, Blk);
    n := Length(Enc) - i;
    if n > 16 then n := 16;
    for j := 0 to n - 1 do Enc[i + j] := Enc[i + j] xor Blk[j];
    Inc(i, n);
    Inc(Counter);
  end;
  if RealMethod = 0 then
  begin
    SetLength(AData, Length(Enc));
    if Length(Enc) > 0 then Move(Enc[0], AData[1], Length(Enc));
  end
  else
  begin
    MS := TMemoryStream.Create;
    OutS := TMemoryStream.Create;
    try
      MS.WriteBuffer(Enc[0], Length(Enc));
      MS.Position := 0;
      DS := TDecompressionStream.Create(MS, True);
      try
        OutS.CopyFrom(DS, USize);
      finally
        DS.Free;
      end;
      SetLength(AData, OutS.Size);
      if OutS.Size > 0 then Move(OutS.Memory^, AData[1], OutS.Size);
    finally
      MS.Free;
      OutS.Free;
    end;
  end;
  Result := Cardinal(Length(AData)) = USize;
  if not Result then AWhy := 'size mismatch';
end;

procedure TestZip;
var
  Dir, F, Name, Data, Why, Big: String;
  Z: TZipWriter;
  U: TUnZipper;
  L: TStringList;
begin
  WriteLn('Zip files');
  Dir := CombinePath(GetTempDir(False), 'manot-zip-' + IntToStr(GetProcessID));
  ForceDirectories(Dir);
  Big := 'Hello שלום ' + StringOfChar('x', 20000);
  F := CombinePath(Dir, 'plain.zip');
  Z := TZipWriter.Create(F);
  Z.AddString('שלום/hello.txt', Big);
  Z.AddString('empty.txt', '');
  Z.Finish;
  Z.Free;
  U := TUnZipper.Create;
  try
    U.FileName := F;
    U.OutputPath := CombinePath(Dir, 'out');
    U.UnZipAllFiles;
  finally
    U.Free;
  end;
  L := TStringList.Create;
  try
    L.LoadFromFile(CombinePath(CombinePath(CombinePath(Dir, 'out'), 'שלום'), 'hello.txt'));
    Check(L.Text = Big + LineEnding, 'plain zip opens in FPC''s own unzipper, Hebrew name intact');
  finally
    L.Free;
  end;
  F := CombinePath(Dir, 'secret.zip');
  Z := TZipWriter.Create(F);
  Z.Password := 'סיסמה-5787';
  Z.AddString('data.txt', Big);
  Z.Finish;
  Z.Free;
  Check(ReadAESEntry(F, 'סיסמה-5787', Name, Data, Why) and (Data = Big),
    'AES-256 zip: password check, HMAC, decrypt, inflate ' + Why);
  Check(not ReadAESEntry(F, 'wrong', Name, Data, Why) and (Why = 'wrong password'),
    'AES-256 zip: a wrong password is refused');
end;

procedure TestPrinting;
var
  D: TManotData;
  S: TSeason;
  k, i, e, Missing, n, Batch, BadOrder: Integer;
  Html, Br, Out, Err, Stamp: String;
  Codes: TStringList;
  Changed: TSeasonCardArray;
  Dsg: TCardDesign;
  Fits: TFitResultArray;
  T0: QWord;
  L: TStringList;
  Sums: TStringList;
  ShaZip: String;
  U: TUnZipper;
  Opt: TArchiveOptions;
  Res: TArchiveResult;
  Name, Data, Why: String;
  Total: Currency;
  Dbf: TDbf;
  Printed: TSeasonCardArray;

  function HasSender(const C: TSeasonCard; AHH, AGroup: Integer): Boolean;
  var
    j: Integer;
  begin
    for j := 0 to High(C.Senders) do
      if (C.Senders[j].HHID = AHH) and (C.Senders[j].GroupID = AGroup) then Exit(True);
    Result := False;
  end;

begin
  WriteLn('Season, routes, cards, print-outs and archive');
  D := TManotData.Create;
  L := TStringList.Create;
  Codes := TStringList.Create;
  try
    D.Open(DataDir);
    D.SetSetting('UNPAIDCARD', 'Y');
    T0 := GetTickCount64;
    S := TSeason.Create(D);
    try
      WriteLn('    season model in ', GetTickCount64 - T0, ' ms: ', Length(S.Cards), ' cards, ',
        Length(S.PrintedCards), ' printed, ', Length(S.EmailCards), ' by email');
      Check(Length(S.Cards) = BasketCount(S.R) + Length(S.R.CardOnlyHouseholds),
        'one card per basket plus one per emailed card');
      Missing := 0;
      for e := 0 to High(S.R.Edges) do
      begin
        if S.R.Edges[e].RcptHH > 0 then i := S.CardIndex('h' + IntToStr(S.R.Edges[e].RcptHH))
        else i := S.CardIndex('g' + IntToStr(S.R.Edges[e].RcptGroup));
        if (i < 0) or not HasSender(S.Cards[i], S.R.Edges[e].SenderHH, S.R.Edges[e].SenderGroup) then
          Inc(Missing);
      end;
      Check(Missing = 0, 'every gift appears on its recipient''s card');
      Check(Length(S.WorstCaseKeys) = 2, 'worst-case cards found');
      Check(HebrewNumeral(S.HebYear) = 'תשפ״ז', 'season year 5787');
    finally
      S.Free;
    end;

    n := AssignRoutes(D, 12, False);
    Check(n > 200, 'routes numbered: ' + IntToStr(n) + ' households');
    Check(AssignRoutes(D, 12, True) = 0, 'numbering again "only new" changes nothing');
    S := TSeason.Create(D);
    try
      Printed := S.PrintedCards;
      BadOrder := 0;
      for k := 0 to High(Printed) do
      begin
        if Codes.IndexOf(Printed[k].RouteCode) >= 0 then Inc(BadOrder);
        Codes.Add(Printed[k].RouteCode);
        if (Printed[k].Delivery = DLV_DELIVER) and ((Printed[k].Stop < 1) or (Printed[k].Stop > 12)) then
          Inc(BadOrder);
      end;
      Check(BadOrder = 0, 'route codes are unique and routes have at most 12 stops');
      Check((Printed[0].RouteCode = 'R1-1') and (Printed[1].RouteCode = 'R1-2'),
        'cards come out in route order (R1-1, R1-2, ...)');

      EnsureDesigns(D);
      Check(FileExists(DesignFileName(D, 'Festive')), 'built-in designs written');
      Dsg := LoadDesign(D, 'Classic');
      Dsg.Headline := 'Line one' + LineEnding + 'שורה שתיים';
      Dsg.Name := 'Test design';
      SaveDesign(D, Dsg);
      Dsg := LoadDesign(D, 'Test design');
      Check((Dsg.Headline = 'Line one' + LineEnding + 'שורה שתיים') and (Dsg.Layout = 4),
        'a design survives saving and loading (two-line Hebrew headline)');

      Out := CombinePath(DataDir, 'printtest');
      PrepareOutputDir(Out);
      Check(FileExists(CombinePath(CombinePath(Out, 'fonts'), 'manot-fonts.css')) and
        FileExists(CombinePath(CombinePath(Out, 'assets'), 'manot-cards.js')),
        'output folder gets the fonts and scripts');
      Html := CardDocumentHTML(D, S, Dsg, Printed, crmPrint, Out);
      Check(FindInvalidUTF8Codepoint(PChar(Html), Length(Html)) < 0, 'card page is valid UTF-8');
      Check((Pos(' & ', Html) = 0) and (Pos('&amp;', Html) > 0), 'names with "&" are escaped');
      n := 0;
      for k := 0 to High(Printed) do
        if Pos('id="card-' + Printed[k].Key + '"', Html) > 0 then Inc(n);
      Check(n = Length(Printed), 'every printed card is in the page');

      Stamp := ReportStamp(S.HebYear, 'Test');
      Html := LabelsHTML(S, Printed, lkBaskets, FindLabelSpec('5160'), 1, 0, 0);
      Check(Pos('class="lsheet"', Html) > 0, 'labels');
      Html := PackingListHTML(S, Stamp);
      Check(Pos('Route R1', Html) > 0, 'packing list has route sections');
      Html := DriverSheetsHTML(S, Stamp);
      Check(Pos('google.com/maps/dir', StringReplace(Html, '&amp;', '&', [rfReplaceAll])) > 0,
        'driver sheets have map links');
      Html := StatementsHTML(S, False, Stamp, n);
      Total := 0;
      for k := 0 to High(S.R.Charges) do
        if (S.R.Charges[k].Explicit + S.R.Charges[k].Reciprocal + S.R.Charges[k].Shipping) > 0 then
          Total := Total + 1;
      Check(n >= Total, 'a statement for every household charged (' + IntToStr(n) + ')');

      // final print, then a correction
      Batch := NextPrintBatch(D);
      RecordCardsPrinted(D, Printed, Batch);
      Check(Length(ChangedCards(D, Printed)) = 0, 'nothing changed right after a final print');
      Check(NextPrintBatch(D) = Batch + 1, 'print batches are numbered');
    finally
      S.Free;
    end;
    // change one sender's name on cards
    D.LocateID(tbHousehold, 1);
    D.Table(tbHousehold).Edit;
    D.SetStr(D.Table(tbHousehold).FieldByName('DONATEDBY'), 'Adam & Sarah Rosenbaum (corrected)');
    D.Table(tbHousehold).Post;
    S := TSeason.Create(D);
    try
      Changed := ChangedCards(D, S.PrintedCards);
      // the cards household 1 is named on: as a sender, and its own card
      n := 0;
      for k := 0 to High(S.PrintedCards) do
        if HasSender(S.PrintedCards[k], 1, 0) or (S.PrintedCards[k].RcptHH = 1) then Inc(n);
      Check((Length(Changed) = n) and (n > 0), sb(['a corrected name marks exactly the ', n,
        ' cards it is on as changed']));
      RecordCardsPrinted(D, Changed, NextPrintBatch(D));
      Check(Length(ChangedCards(D, S.PrintedCards)) = 0, 'after reprinting them nothing is changed');

      // snapshot
      Sums := TStringList.Create;
      try
        ShaZip := MakeSnapshot(D, CombinePath(Out, 'snap.zip'), CombinePath(Out, 'work'), Sums);
        Check(Length(ShaZip) = 64, 'snapshot zip and its SHA-256');
        U := TUnZipper.Create;
        try
          U.FileName := CombinePath(Out, 'snap.zip');
          U.OutputPath := CombinePath(Out, 'snap');
          U.UnZipAllFiles;
        finally
          U.Free;
        end;
        n := 0;
        for k := 0 to Sums.Count - 1 do
        begin
          Name := Copy(Sums[k], 67, MaxInt);
          if SHA256FileHex(CombinePath(CombinePath(Out, 'snap'), Name)) = Copy(Sums[k], 1, 64) then
            Inc(n);
        end;
        Check((n = Sums.Count) and (n >= 2 * 16), sb(['all ', n, ' files in the snapshot match their checksums']));
      finally
        Sums.Free;
      end;

      Br := FindBrowser('');
      if Br = '' then
        WriteLn('    (no Edge/Chrome/Chromium: PDF tests skipped; set MANOT_BROWSER to run them)')
      else
      begin
        WriteLn('    printing with ', Br);
        Dsg := LoadDesign(D, 'Classic');
        L.Text := CardDocumentHTML(D, S, Dsg, S.PrintedCards, crmPrint, Out);
        L.SaveToFile(CombinePath(Out, 'cards.html'));
        T0 := GetTickCount64;
        Check(RenderHTML(Br, CombinePath(Out, 'cards.html'), CombinePath(Out, 'cards.pdf'), rkPDF, Err),
          'cards PDF ' + Err);
        WriteLn('    ', Length(S.PrintedCards), ' cards to PDF in ', GetTickCount64 - T0, ' ms');
        Check(RenderHTML(Br, CombinePath(Out, 'cards.html'), CombinePath(Out, 'cards.dom'), rkDOM, Err),
          'fit check ' + Err);
        Fits := ParseFitReport(CombinePath(Out, 'cards.dom'));
        Check(Length(Fits) = Length(S.PrintedCards), 'the fit report covers every card');
        n := 0;
        for k := 0 to High(Fits) do
          if (Fits[k].Size < Dsg.NamesMin - 0.01) or (Fits[k].Size > Dsg.NamesMax + 0.01) then Inc(n);
        Check(n = 0, 'every card''s names are between the smallest and full size');
        Opt := Default(TArchiveOptions);
        Opt.Final := True;
        Opt.Password := 'purim-5787';
        Opt.IncludeTables := True;
        T0 := GetTickCount64;
        Check(BuildArchive(D, Br, Opt, nil, nil, Res, Err), 'archive ' + Err);
        WriteLn('    archive in ', GetTickCount64 - T0, ' ms');
        Check(FileExists(Res.OfficeZip) and FileExists(Res.PublicPDF) and (Res.MasterPDF = ''),
          'office zip and public summary made; unencrypted master removed');
        Check(D.GetSetting('ARCHMASTER', D.Year) = Res.MasterSHA, 'master checksum kept in SETTINGS');
        Check(ReadAESEntry(Res.OfficeZip, 'purim-5787', Name, Data, Why) and
          (Name = 'manot-' + IntToStr(D.Year) + '-master.pdf') and
          (SHA256Hex(SHA256String(Data)) = Res.MasterSHA),
          'the office zip decrypts to the master PDF with the recorded checksum ' + Why);
        Check(Copy(Data, 1, 5) = '%PDF-', 'and it is a PDF');
      end;
    finally
      S.Free;
    end;
  finally
    Codes.Free;
    L.Free;
    D.Free;
  end;
end;

procedure TestVCards;
const
  GOOGLE =
    'BEGIN:VCARD'#13#10'VERSION:3.0'#13#10'FN:Ruth Klein'#13#10'N:Klein;Ruth;;;'#13#10 +
    'EMAIL;TYPE=INTERNET;TYPE=HOME:ruth.klein@example.org'#13#10 +
    'TEL;TYPE=CELL:+1 (201) 555-0177'#13#10 +
    'ADR;TYPE=HOME:;;12 Maple Ave\nApt 3;Springfield;NJ;07001;USA'#13#10 +
    'NOTE:Likes \, commas\; and semicolons'#13#10'END:VCARD'#13#10;
  IPHONE =
    'BEGIN:VCARD'#10'VERSION:3.0'#10'PRODID:-//Apple Inc.//iPhone OS 17.0//EN'#10 +
    'N:Goldberg;Avi & Susan;;;'#10'FN:Avi & Susan Goldberg'#10 +
    'item1.EMAIL;type=INTERNET;type=pref:avi@example.org'#10'item1.X-ABLabel:_$!<Other>!$_'#10 +
    'TEL;type=CELL;type=VOICE;type=pref:(973) 555-0100'#10 +
    'PHOTO;ENCODING=b;TYPE=JPEG:/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsL'#10 +
    ' DBkSEw8UHRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDL/2wBDAQkJCQwLDBgN'#10 +
    'END:VCARD'#10;
  V4 =
    'BEGIN:VCARD'#13#10'VERSION:4.0'#13#10'FN:Dina Levy'#13#10'N:Levy;Dina;;;'#13#10 +
    'TEL;VALUE=uri;TYPE="voice,home":tel:+1-201-555-0123'#13#10 +
    'EMAIL;TYPE=work:dina@exam'#13#10' ple.org'#13#10'END:VCARD'#13#10;
var
  Cards: TVCardArray;
  Outlook, U16, s: String;
  W: UnicodeString;
  i: Integer;
begin
  WriteLn('Contacts (vCard)');
  Cards := ParseVCards(GOOGLE + IPHONE + V4);
  Check(Length(Cards) = 3, 'three cards in one file');
  Check((Cards[0].Family = 'Klein') and (Cards[0].Given = 'Ruth') and
    (Cards[0].Emails[0] = 'ruth.klein@example.org') and (PhoneKey(Cards[0].Tels[0].Number) = '2015550177'),
    'Google: name, email, phone');
  Check((Cards[0].Addrs[0].Street = '12 Maple Ave' + LineEnding + 'Apt 3') and
    (Cards[0].Addrs[0].City = 'Springfield') and (Cards[0].Addrs[0].Postal = '07001'),
    'Google: address with a second line');
  Check(Cards[0].Note = 'Likes , commas; and semicolons', 'escaped commas and semicolons');
  Check((Cards[1].Emails[0] = 'avi@example.org') and (Length(SplitGivenNames(Cards[1].Given)) = 2),
    'iPhone: grouped email, photo skipped, two given names');
  Check((PhoneKey(Cards[2].Tels[0].Number) = '2015550123') and (Cards[2].Emails[0] = 'dina@example.org'),
    'vCard 4.0: tel: URI and a folded line');
  // Outlook 2.1: quoted-printable, Windows Hebrew, soft line breaks
  s := ConvertEncoding('משפחת כהן', EncodingUTF8, 'cp1255');
  Outlook := 'BEGIN:VCARD'#13#10'VERSION:2.1'#13#10'N;CHARSET=windows-1255;ENCODING=QUOTED-PRINTABLE:';
  for i := 1 to Length(s) do Outlook := Outlook + '=' + IntToHex(Ord(s[i]), 2);
  Outlook := Outlook + ';;;;'#13#10'FN;ENCODING=QUOTED-PRINTABLE:David =3D Cohen and a long na=' +
    #13#10'me'#13#10'TEL;HOME;VOICE:201.555.0199'#13#10'EMAIL;PREF;INTERNET:dc@example.org'#13#10 +
    'END:VCARD'#13#10;
  Cards := ParseVCards(Outlook);
  Check((Length(Cards) = 1) and (Cards[0].Family = 'משפחת כהן'), 'Outlook 2.1: Hebrew in windows-1255, quoted-printable');
  Check(Cards[0].FormattedName = 'David = Cohen and a long name', 'Outlook 2.1: soft line break');
  Check(PhoneKey(Cards[0].Tels[0].Number) = '2015550199', 'Outlook 2.1: bare TEL parameters');
  W := UTF8Decode(GOOGLE);
  SetLength(U16, 2 + Length(W) * 2);
  U16[1] := #$FF;
  U16[2] := #$FE;
  Move(W[1], U16[3], Length(W) * 2);
  Cards := ParseVCards(DecodeVCardFile(U16));
  Check((Length(Cards) = 1) and (Cards[0].Family = 'Klein'), 'a file saved as UTF-16');
end;

procedure TestRoutePlanner;
var
  St: TRouteStopArray;
  Plan: TRoutePlan;
  k, r, Bad: Integer;
  Count: array of Integer;
  Seen: array of array of Boolean;
  Naive: Double;
begin
  WriteLn('Route planner');
  RandSeed := 42;
  SetLength(St, 103);
  for k := 0 to High(St) do
  begin
    St[k].Ref := k;
    St[k].Lat := 40.70 + (Random - 0.5) * 0.04;
    St[k].Lon := -74.32 + (Random - 0.5) * 0.05;
    St[k].Located := k < 100;
    St[k].Zip := '0700' + IntToStr(k mod 3);
    St[k].Street := 'STREET ' + IntToStr(k mod 7);
    St[k].Number := k;
  end;
  Naive := 0;
  for k := 1 to 99 do Naive := Naive + DistanceKm(St[k - 1].Lat, St[k - 1].Lon, St[k].Lat, St[k].Lon);
  Plan := PlanRoutes(St, 40.70, -74.32, True, 12);
  Check(Plan.Routes = 9, 'about 100 stops at 12 per route: 9 routes (' + IntToStr(Plan.Routes) + ')');
  SetLength(Count, Plan.Routes);
  SetLength(Seen, Plan.Routes, 20);
  Bad := 0;
  for k := 0 to High(St) do
  begin
    r := St[k].Route;
    if (r < 0) or (r >= Plan.Routes) or (St[k].Order < 1) or (St[k].Order > 14) then
    begin
      Inc(Bad);
      Continue;
    end;
    Inc(Count[r]);
    if Seen[r][St[k].Order] then Inc(Bad);
    Seen[r][St[k].Order] := True;
  end;
  for r := 0 to Plan.Routes - 1 do
    if Count[r] > 14 then Inc(Bad);
  Check(Bad = 0, 'every stop in exactly one route, stop numbers 1, 2, 3 ... with no repeats');
  Check(Plan.Unlocated = 3, 'stops without a location are placed by street and ZIP');
  Check(Plan.TotalKm < Naive * 0.6, Format('planned routes (%.1f km) are much shorter than visiting ' +
    'in list order (%.1f km)', [Plan.TotalKm, Naive]));
  Check(Abs(DistanceKm(38.8977, -77.0365, 38.8895, -77.0353) - 0.91) < 0.05,
    'great-circle distance (White House to Washington Monument, about 0.9 km)');
end;

procedure TestGeo;
var
  Row: TCensusRow;
  D: TManotData;
  Dir, Err, s: String;
  A: TAccessDbf;
  Counts: TGeoCounts;
  Lat, Lon: Double;
  R: TDbf;
  n: Integer;
begin
  WriteLn('Map locations');
  Check(ParseCensusLine('"7","4600 Silver Hill Rd, Washington, DC, 20233","Match","Exact",' +
    '"4600 SILVER HILL RD, WASHINGTON, DC, 20233","-76.92836638093,38.84505589808","657091557","L"', Row) and
    (Row.ID = '7') and (Row.Status = 'M') and (Abs(Row.Lat - 38.845) < 0.001) and (Abs(Row.Lon + 76.928) < 0.001),
    'Census reply: an exact match');
  Check(ParseCensusLine('"8","12 Nowhere Blvd, Springfield, NJ, 07001","No_Match"', Row) and
    (Row.Status = 'N'), 'Census reply: not found');
  Check(ParseCensusLine('"9","1 Main St, X, NJ, 07000","Tie"', Row) and (Row.Status = 'T'), 'Census reply: a tie');
  Check(AddressGeoKey('12 Maple  Ave', '', 'Springfield', 'NJ', '07001', '') =
    AddressGeoKey('12 MAPLE AVE', '', 'springfield', 'NJ', '07001', ''), 'address fingerprint ignores case and spacing');
  if FindCurl = '' then
  begin
    WriteLn('    (no curl: live geocoding skipped)');
    Exit;
  end;
  if not GeocodeOneLine('4600 Silver Hill Rd, Washington, DC 20233', Lat, Lon, Err) then
  begin
    WriteLn('    (Census geocoder not reachable: live geocoding skipped: ', Err, ')');
    Exit;
  end;
  Check((Abs(Lat - 38.845) < 0.01) and (Abs(Lon + 76.928) < 0.01), 'live: one address (Census Bureau headquarters)');
  Dir := CombinePath(GetTempDir(False), 'manot-geo-' + IntToStr(GetProcessID));
  D := TManotData.Create;
  try
    D.Open(Dir);
    D.AddHousehold('Test, One', 'Test One', '');
    D.AddHousehold('Test, Two', 'Test Two', '');
    A := D.Table(tbAddresses);
    for s in ['1600 Pennsylvania Ave NW|Washington|DC|20500', '12 Nowhere Imaginary Blvd|Springfield|NJ|07001'] do
    begin
      A.Append;
      A.FieldByName('ID').AsInteger := D.NextID(tbAddresses);
      A.FieldByName('HHID').AsInteger := A.FieldByName('ID').AsInteger;
      A.FieldByName('ADDRTYPE').AsString := 'H';
      A.FieldByName('ADDR1').AsString := s.Split(['|'])[0];
      A.FieldByName('CITY').AsString := s.Split(['|'])[1];
      A.FieldByName('STATE').AsString := s.Split(['|'])[2];
      A.FieldByName('ZIP').AsString := s.Split(['|'])[3];
      A.Post;
    end;
    Check(GeocodeAddresses(D, True, nil, nil, Counts, Err), 'live: batch request ' + Err);
    Check((Counts.Asked = 2) and (Counts.Exact + Counts.Approx = 1) and (Counts.NotFound + Counts.Ties = 1),
      Format('live: one found, one not (%d exact, %d approx, %d not found)', [Counts.Exact, Counts.Approx, Counts.NotFound]));
    Check(GeocodeAddresses(D, True, nil, nil, Counts, Err) and (Counts.Asked = 0),
      'live: asking again sends nothing (found, or already tried for the same address)');
    n := 0;
    R := D.OpenReader(tbAddresses);
    try
      while not R.EOF do
      begin
        if RowLocated(R) and (Abs(R.FieldByName('LAT').AsFloat - 38.8977) < 0.01) then Inc(n);
        R.Next;
      end;
    finally
      R.Free;
    end;
    Check(n = 1, 'live: the White House is where it should be');
    // editing the address makes the old location stale
    D.LocateID(tbAddresses, 1);
    A.Edit;
    A.FieldByName('ADDR1').AsString := '1650 Pennsylvania Ave NW';
    A.Post;
    R := D.OpenReader(tbAddresses);
    try
      R.Locate('ID', 1, []);
      Check(not RowLocated(R), 'an edited address is no longer counted as located');
    finally
      R.Free;
    end;
  finally
    D.Free;
  end;
end;

procedure TestContactsAndRoutes;
var
  D: TManotData;
  Idx: TSearchIndex;
  Imp: TVCardImport;
  F, Info, Email1: String;
  n, k, Bad, Matched, NewID: Integer;
  Cards: TVCardArray;
  S: TSeason;
  Printed: TSeasonCardArray;
  Lat, Lon: Double;
begin
  WriteLn('Contacts and routes on the demo congregation');
  D := TManotData.Create;
  Idx := TSearchIndex.Create;
  try
    D.Open(DataDir);
    Idx.Build(D);
    F := CombinePath(DataDir, 'households.vcf');
    n := ExportVCards(D, nil, F);
    Check(n > 280, IntToStr(n) + ' households exported as contacts');
    Imp := TVCardImport.Create(D, Idx);
    try
      Imp.LoadFile(F);
      Check(Length(Imp.Rows) = n, 'they read back');
      Imp.Analyze;
      Matched := 0;
      for k := 0 to High(Imp.Rows) do
        if (Imp.Rows[k].Status = vsMatched) and (Imp.Rows[k].MatchHow = 'manot ID') and
          (Imp.Rows[k].Action = 'S') then Inc(Matched);
      Check(Matched = n, 'importing them back matches every one by manot ID, with nothing new to add');
    finally
      Imp.Free;
    end;
    // a new family, and an update to an existing one (matched by email).
    // Household 1's email comes from the data rather than being written in here,
    // so the test keeps working if the demo names or the seed change.
    Email1 := Trim(D.LookupField(tbHousehold, 'ID', 1, 'EMAIL'));
    Check(Email1 <> '', 'household 1 has an email: ' + Email1);
    Imp := TVCardImport.Create(D, Idx);
    try
      Imp.LoadText('BEGIN:VCARD'#10'VERSION:3.0'#10'FN:Noa & Ari Brand-New'#10'N:Brand-New;Noa & Ari;;;'#10 +
        'EMAIL:noa@brandnew.example'#10'TEL:201-555-0999'#10 +
        'ADR;TYPE=HOME:;;77 Willow Way;Springfield;NJ;07001;'#10'END:VCARD'#10 +
        'BEGIN:VCARD'#10'VERSION:3.0'#10'FN:Somebody'#10'N:Rosenbaum;Adam;;;'#10 +
        'EMAIL:' + Email1 + #10'TEL:973-555-0101'#10'END:VCARD'#10);
      Imp.Analyze;
      Check((Imp.Rows[0].Status = vsNew) and (Imp.Rows[0].Action = 'N'), 'an unknown family is offered as new');
      Check((Imp.Rows[1].HHID = 1) and (Imp.Rows[1].MatchHow = 'email') and
        (Pos('phone 973-555-0101', Imp.Rows[1].Notes) > 0), 'a known email matches, and the new phone is offered: ' +
        Imp.Rows[1].Notes);
      Imp.Apply;
      NewID := Imp.Rows[0].HHID;
    finally
      Imp.Free;
    end;
    Idx.Build(D);
    Check((NewID > 0) and (Length(Idx.Search('Brand-New', 3)) > 0) and (Idx.Search('Brand-New', 3)[0].ID = NewID),
      'the new household is found by search');
    Cards := ParseVCards(HouseholdVCard(D, NewID));
    Check((Length(Cards) = 1) and (Length(SplitGivenNames(Cards[0].Given)) = 2) and
      (Cards[0].Addrs[0].Street = '77 Willow Way') and (Cards[0].Emails[0] = 'noa@brandnew.example'),
      'with both people, its address and email');
    Cards := ParseVCards(HouseholdVCard(D, 1));
    Check(Length(Cards[0].Tels) >= 1, 'household 1 got the phone from the card');

    // routes by map on the demo town
    Check(DepotLocation(D, Lat, Lon), 'the demo synagogue is on the map');
    n := AssignRoutes(D, 15, False, True, Info);
    WriteLn('    ', Info);
    S := TSeason.Create(D);
    try
      Printed := S.PrintedCards;
      Bad := 0;
      for k := 0 to High(Printed) do
        if (Printed[k].Delivery in [DLV_DELIVER, DLV_HOMEBOUND]) and
          ((Printed[k].Route = '') or (Printed[k].Route[1] <> 'R') or (Printed[k].Stop < 1) or
          (Printed[k].Stop > 17)) then Inc(Bad);
      Check(Bad = 0, 'every delivery has a route and a stop number by map');
      Check(Pos('google.com/maps', StringReplace(DriverSheetsHTML(S, 'x'), '&amp;', '&', [rfReplaceAll])) > 0,
        'driver sheets still have map links');
      Check(Pos('of driving', DriverSheetsHTML(S, 'x')) > 0, 'and the driving distance of each route');
      Check(Pos('L.polyline', RouteMapHTML(S)) > 0, 'route map page');
    finally
      S.Free;
    end;
  finally
    Idx.Free;
    D.Free;
  end;
end;

procedure TestIDsAndCongregation;
var
  D: TManotData;
  Idx: TSearchIndex;
  Imp: TVCardImport;
  Code, Card1, Org, F: String;
  Cards: TVCardArray;
  A, B, C, P1, P2, E1, E2, HH: Integer;
  CSV: TStringList;
  Tally: TTallyImport;
begin
  WriteLn('IDs and the congregation code');
  D := TManotData.Create;
  Idx := TSearchIndex.Create;
  try
    D.Open(DataDir);
    Idx.Build(D);
    Code := D.CongregationCode;
    Check((Length(Code) = 6) and (Code = UpperCase(Code)) and (Pos('0', Code) = 0) and
      (Pos('O', Code) = 0) and (Pos('1', Code) = 0) and (Pos('I', Code) = 0),
      'the data folder has a congregation code: ' + Code);
    D.Close;
    D.Open(DataDir);
    Check(D.CongregationCode = Code, 'and keeps it');

    // exported contacts carry it
    Card1 := HouseholdVCard(D, 1);
    Cards := ParseVCards(Card1);
    Check((Length(Cards) = 1) and (Cards[0].CongCode = Code) and (Cards[0].ManotID = 1),
      'an exported contact carries the code with its manot ID');
    Org := D.GetSetting('SYNAGOGUE');

    // only this congregation's IDs are trusted
    Imp := TVCardImport.Create(D, Idx);
    try
      Imp.LoadText(
        // 0: this congregation's
        'BEGIN:VCARD'#10'VERSION:3.0'#10'FN:Nobody Here'#10'N:Here;Nobody;;;'#10 +
        'X-MANOT-ID:1'#10'X-MANOT-CONGREGATION:' + Code + #10'END:VCARD'#10 +
        // 1: another congregation's household #1
        'BEGIN:VCARD'#10'VERSION:3.0'#10'FN:Nobody Here'#10'N:Here;Nobody;;;'#10 +
        'X-MANOT-ID:1'#10'X-MANOT-CONGREGATION:ZZZZZZ'#10'END:VCARD'#10 +
        // 2: written before codes, by this synagogue
        'BEGIN:VCARD'#10'VERSION:3.0'#10'FN:Nobody Here'#10'N:Here;Nobody;;;'#10 +
        'ORG:' + Org + #10'X-MANOT-ID:1'#10'END:VCARD'#10 +
        // 3: written before codes, by another synagogue
        'BEGIN:VCARD'#10'VERSION:3.0'#10'FN:Nobody Here'#10'N:Here;Nobody;;;'#10 +
        'ORG:Temple Elsewhere'#10'X-MANOT-ID:1'#10'END:VCARD'#10);
      Imp.Analyze;
      Check((Imp.Rows[0].HHID = 1) and (Imp.Rows[0].MatchHow = 'manot ID'),
        'a card with this congregation''s code matches by manot ID');
      Check((Imp.Rows[1].MatchHow <> 'manot ID') and (Imp.Rows[1].HHID <> 1),
        'another congregation''s household #1 is not this one''s: ' + Imp.Rows[1].MatchHow);
      Check((Imp.Rows[2].HHID = 1) and (Imp.Rows[2].MatchHow = 'manot ID'),
        'an older card from this synagogue (ORG) still matches by manot ID');
      Check(Imp.Rows[3].MatchHow <> 'manot ID', 'an older card from another synagogue does not');
    finally
      Imp.Free;
    end;

    // IDs are never handed out twice, even after a delete and a pack
    A := D.AddHousehold('Testcase, Ada', '', '', 'M');
    B := D.AddHousehold('Testcase, Bea', '', '', 'M');
    Check(B = A + 1, 'new households get the next IDs');
    Check(D.LocateID(tbHousehold, B), 'the newest one is found');
    D.Table(tbHousehold).Delete;
    Check(D.LocateID(tbHousehold, A), 'and the one before');
    D.Table(tbHousehold).Delete;
    D.PackAll;
    Check(D.MaxID(tbHousehold) < A, 'both are gone after packing');
    C := D.AddHousehold('Testcase, Cal', '', '', 'M');
    Check(C = B + 1, 'the next household does not reuse a deleted one''s ID: ' + IntToStr(C));
    D.Close;
    D.Open(DataDir);
    P1 := D.AllocID(tbPayments);
    P2 := D.AllocID(tbPayments);
    Check(P2 = P1 + 1, 'IDs handed out but never used are not handed out again');
    Check(D.IDCounter(tbHousehold) = C + 1, 'the counter is kept in the data folder');

    // an email or phone two households share picks neither
    E1 := D.AddHousehold('Sharecase, Dana', '', 'family@shared.example', 'M');
    E2 := D.AddHousehold('Sharecase, Eli', '', 'family@shared.example', 'M');
    // (an array of the two, not [E1, E2]: that is a set, of bytes)
    for HH in TIntArray.Create(E1, E2) do
    begin
      Check(D.LocateID(tbHousehold, HH), 'test household ' + IntToStr(HH));
      D.Table(tbHousehold).Edit;
      D.Table(tbHousehold).FieldByName('PHONE').AsString := '201-555-0177';
      D.Table(tbHousehold).Post;
    end;
    Idx.Build(D);
    Imp := TVCardImport.Create(D, Idx);
    try
      Imp.LoadText(
        'BEGIN:VCARD'#10'VERSION:3.0'#10'FN:Dana Sharecase'#10'N:Sharecase;Dana;;;'#10 +
        'EMAIL:family@shared.example'#10'END:VCARD'#10 +
        'BEGIN:VCARD'#10'VERSION:3.0'#10'FN:Someone Else'#10'N:Else;Someone;;;'#10 +
        'TEL:(201) 555-0177'#10'END:VCARD'#10);
      Imp.Analyze;
      Check((Imp.Rows[0].HHID = 0) and (Imp.Rows[0].Status = vsUnsure) and
        (Imp.Rows[0].MatchHow = 'shared email') and (Imp.Rows[0].Action = 'S'),
        'a contact whose email two households share waits for the volunteer');
      WriteLn('      ', Imp.Rows[0].Notes);
      Check((Imp.Rows[1].HHID = 0) and (Imp.Rows[1].MatchHow = 'shared phone'),
        'and so does one whose phone they share');
    finally
      Imp.Free;
    end;
    F := CombinePath(DataDir, 'tally-shared.csv');
    CSV := TStringList.Create;
    try
      CSV.Add('"Submission ID","Respondent ID","Submitted at","Your name","Email","How should your name appear on the cards?","Send Mishloach Manot to these families ($5 each)","Send to a whole group","Send a gift back to everyone who sends one to me?","If yes: don''t let my reciprocal gifts go over ($)"');
      CSV.Add('"shr1","rs1","2027-02-05 15:00:00","Dana Sharecase","Family@Shared.example","","' +
        Idx.DisplayOf(1) + '","","No",""');
      CSV.SaveToFile(F);
    finally
      CSV.Free;
    end;
    Tally := TTallyImport.Create(D, Idx);
    try
      Tally.LoadFile(F);
      Tally.Analyze;
      Check((Tally.Rows[0].Status = isUnmatched) and (Tally.Rows[0].SenderID = 0) and
        (Tally.Rows[0].MatchHow = 'shared email'),
        'an order form from a shared email is not given to either household, nor matched by name');
      WriteLn('      ', Tally.Rows[0].Note);
    finally
      Tally.Free;
    end;
    DeleteFile(F);

    Check(D.LocateID(tbHousehold, C), 'tidy up');
    D.Table(tbHousehold).Delete;
    for HH in TIntArray.Create(E1, E2) do
      if D.LocateID(tbHousehold, HH) then D.Table(tbHousehold).Delete;
  finally
    Idx.Free;
    D.Free;
  end;
end;

// Families' names typed on a form instead of picked from a list.
procedure TestTypedNames;
var
  D: TManotData;
  Idx: TSearchIndex;
  Imp: TTallyImport;
  CSV: TStringList;
  Dir, F, Msg: String;
  Ferg, Levy, CohenD, CohenA, Rosen, Robert, Moved, Kids, Sender: Integer;
  T: TTypedNameArray;
  n: Integer;

  procedure Sure(const AText: String; AID: Integer);
  var
    M: TTypedMatch;
  begin
    M := Idx.MatchTyped(AText);
    Check(M.Sure and (M.ID = AID), 'typed "' + AText + '" is ' + Idx.DisplayOf(AID) +
      ' (' + M.Why + ')');
  end;

  // Not certain; AID is the family suggested, 0 = none, -1 = any.
  procedure Unsure(const AText: String; AID: Integer);
  var
    M: TTypedMatch;
  begin
    M := Idx.MatchTyped(AText);
    Check(not M.Sure and ((AID < 0) or (M.ID = AID)), 'typed "' + AText +
      '" waits for the volunteer (' + M.Why + ', suggests ' + Idx.DisplayOf(M.ID) + ')');
  end;

  function OrdersTo(AID: Integer): Integer;
  begin
    Result := 0;
    D.Table(tbOrders).First;
    while not D.Table(tbOrders).EOF do
    begin
      if (D.Table(tbOrders).FieldByName('SENDERID').AsInteger = Sender) and
        (D.Table(tbOrders).FieldByName('RCPTHHID').AsInteger = AID) then Inc(Result);
      D.Table(tbOrders).Next;
    end;
  end;

begin
  WriteLn('Names typed on an order form');
  Dir := CombinePath(GetTempDir(False), 'manot-typed-' + IntToStr(GetProcessID));
  D := TManotData.Create;
  Idx := TSearchIndex.Create;
  try
    D.Open(Dir);
    Ferg := D.AddHousehold('Ferguson, Robert & Leah', '', '');
    Levy := D.AddHousehold('Levy, Miriam', '', '');
    CohenD := D.AddHousehold('Cohen, David & Sarah', '', '');
    CohenA := D.AddHousehold('Cohen, Avi', '', '');
    Rosen := D.AddHousehold('Rosenberg, Hannah', '', '');
    Robert := D.AddHousehold('Robert, Anna', '', '');
    Moved := D.AddHousehold('Shapiro, Ezra', '', '');
    Kids := D.AddHousehold('Katz-Green, Tova', '', '');
    Sender := D.AddHousehold('Zilber, Noa', '', 'noa@example.net');
    D.LocateID(tbHousehold, Moved);
    D.Table(tbHousehold).Edit;
    D.Table(tbHousehold).FieldByName('STATUS').AsString := 'M';
    D.Table(tbHousehold).Post;
    D.Table(tbAddresses).Append;
    D.Table(tbAddresses).FieldByName('HHID').AsInteger := Levy;
    D.Table(tbAddresses).FieldByName('ADDR1').AsString := '12 Jordan Street';
    D.Table(tbAddresses).Post;
    Idx.Build(D);

    Sure('David & Sarah Cohen', CohenD);
    Sure('cohen, david', CohenD);
    Sure('Avi Cohen', CohenA);
    Sure('The Fergusons', Ferg);
    Sure('Bob Ferguson', Ferg);
    Sure('Ferguson''s', Ferg);
    Sure('the Levy family', Levy);
    Sure('Mrs. Miriam Levy', Levy);
    Sure('Tova Katz-Green', Kids);
    Unsure('the Cohens', -1);          // two of them
    Unsure('Cohen', -1);
    Unsure('Miriam', Levy);            // a first name alone
    Unsure('Rosenburg', Rosen);        // spelling
    Unsure('Rosen', Rosen);            // only the start of it
    Unsure('Katz', Kids);              // half a surname
    Unsure('Roberts', -1);         // maybe not a plural
    Unsure('M. Levy', Levy);           // an initial
    Unsure('Ezra Shapiro', Moved);     // moved away
    Unsure('Jordan', Levy);            // a street is not a name
    Unsure('12 Jordan Street', Levy);
    Unsure('noa@example.net', Sender);
    Unsure('Featherstonehaugh', 0);
    Unsure('', 0);

    T := ParseTypedNames('1. The Fergusons'#13#10#13#10'- Miriam Levy; Avi Cohen'#10, Idx);
    Check((Length(T) = 3) and T[0].Settled and T[1].Settled and T[2].Settled and
      (T[0].Text = 'The Fergusons') and (T[1].Text = 'Miriam Levy'),
      'lines, semicolons, numbers and bullets');
    T := ParseTypedNames('Cohen, David & Sarah', Idx);
    Check((Length(T) = 1) and T[0].Settled and (T[0].IDs[0] = CohenD), 'a comma inside one name');
    T := ParseTypedNames('Bob Ferguson, Miriam Levy, Avi Cohen', Idx);
    Check((Length(T) = 3) and T[0].Settled and T[1].Settled and T[2].Settled,
      'commas between full names');
    T := ParseTypedNames('Ferguson, Levy', Idx);
    Check((Length(T) = 2) and not T[0].Settled and not T[1].Settled and
      (T[0].Suggest = Ferg) and (T[1].Suggest = Levy), 'two bare surnames are two names to check');
    T := ParseTypedNames('Levy, Ploni', Idx);
    Check((Length(T) = 1) and not T[0].Settled, 'an unknown first name is not ignored');
    T := ParseTypedNames(Idx.DisplayOf(CohenD) + ', ' + Idx.DisplayOf(CohenA), Idx);
    Check(Length(T) = 0, 'names picked from a list are not typed names');
    T := ParseTypedNames(Idx.DisplayOf(CohenD) + ', the Fergusons', Idx);
    Check((Length(T) = 1) and T[0].Settled and (T[0].IDs[0] = Ferg),
      'a name typed after picked ones');

    F := CombinePath(Dir, 'typed.csv');
    CSV := TStringList.Create;
    try
      CSV.Add('"Submission ID","Respondent ID","Submitted at","Your name","Email","Who would you like to send to?"');
      CSV.Add('"t1","x1","2027-02-01 15:00:00","Noa Zilber","noa@example.net","The Fergusons');
      CSV.Add('Bob Ferguson');
      CSV.Add('the Cohens');
      CSV.Add('Featherstonehaugh"');
      CSV.SaveToFile(F);
    finally
      CSV.Free;
    end;
    Imp := TTallyImport.Create(D, Idx);
    try
      Imp.LoadFile(F);
      Check(Imp.Map[ifRecipients] = 5, 'the typed-names column is guessed');
      Imp.Analyze;
      Check((Length(Imp.Rows) = 1) and (Imp.Rows[0].Status = isMatched) and
        (Length(Imp.Rows[0].Typed) = 4), 'one form, four typed names');
      Check(Imp.Rows[0].Typed[2].Suggest = 0, 'with two Cohen families, neither is suggested');
      Check((Imp.Unsettled(0) = 2) and (Imp.UnsettledInAll = 2), 'two of them to check');
      // the volunteer picks both Cohens, and leaves the last one
      Imp.Rows[0].Typed[2].IDs := TIntArray.Create(CohenD, CohenA);
      Imp.Rows[0].Typed[2].Settled := True;
      Check(Length(Imp.AllRecipients(0)) = 3, 'the same family typed twice counts once');
      Msg := Imp.Apply(False);
      Check((OrdersTo(Ferg) = 1) and (OrdersTo(CohenD) = 1) and (OrdersTo(CohenA) = 1),
        'orders added for the typed names');
      Check(Pos('Featherstonehaugh', Msg) > 0, 'the unmatched name is reported');
      n := 0;
      D.Table(tbChangeLog).First;
      while not D.Table(tbChangeLog).EOF do
      begin
        if Pos('Featherstonehaugh', D.Table(tbChangeLog).FieldByName('CHANGE').AsString) > 0 then
          Inc(n);
        D.Table(tbChangeLog).Next;
      end;
      Check(n = 1, 'and logged');
    finally
      Imp.Free;
    end;
  finally
    Idx.Free;
    D.Free;
  end;
end;

procedure TestMourningAndMemory;
const
  LINE = 'In memory of Testcase Zalman';
var
  D: TManotData;
  S: TSeason;
  EI: TEngineInput;
  Printed: TSeasonCardArray;
  Html, Out: String;
  k, Sender: Integer;

  procedure SetMourning(AID: Integer; AUntil: TDateTime);
  var
    H: TAccessDbf;
  begin
    Check(D.LocateID(tbHousehold, AID), 'household ' + IntToStr(AID));
    H := D.Table(tbHousehold);
    H.Edit;
    H.FieldByName('STATUS').AsString := 'L';
    if AUntil = 0 then H.FieldByName('MOURNTO').Clear
    else H.FieldByName('MOURNTO').AsDateTime := AUntil;
    H.Post;
  end;

  function StatusOf(AID: Integer): String;
  begin
    D.LocateID(tbHousehold, AID);
    Result := D.Table(tbHousehold).FieldByName('STATUS').AsString;
  end;

  // every change-log entry for household AID, one per line
  function LoggedFor(AID: Integer): String;
  var
    R: TDbf;
  begin
    Result := '';
    R := D.OpenReader(tbChangeLog);
    try
      while not R.EOF do
      begin
        if (R.FieldByName('TBL').AsString = 'HOUSEHLD') and
          (R.FieldByName('RECID').AsInteger = AID) then
          Result := Result + R.FieldByName('CHANGE').AsString + LineEnding;
        R.Next;
      end;
    finally
      R.Free;
    end;
  end;

  function EngineStatus(AID: Integer): Char;
  var
    j: Integer;
  begin
    Result := '?';
    for j := 0 to High(EI.Households) do
      if EI.Households[j].ID = AID then Exit(EI.Households[j].Status);
  end;

begin
  WriteLn('Mourning and "In memory of"');
  D := TManotData.Create;
  try
    D.Open(DataDir);
    SetMourning(10, Date - 1);       // ended yesterday
    SetMourning(11, 0);              // no date: until someone changes it
    SetMourning(12, Date + 400);     // past next Purim
    D.Close;
    D.Open(DataDir);
    Check((StatusOf(10) = 'A') and D.Table(tbHousehold).FieldByName('MOURNTO').IsNull,
      'mourning whose date has passed ends by itself on opening');
    Check(StatusOf(11) = 'L', 'mourning with no date stays until changed');
    Check(StatusOf(12) = 'L', 'mourning with a later date stays');
    Check(Pos('STATUS: L -> A', LoggedFor(10)) > 0,
      'and the change is in the change log');

    Check(D.PurimDay - 1 > Date, 'Purim is still ahead in the test season');
    SetMourning(13, D.PurimDay - 1); // ends the day before Purim
    EI := D.BuildEngineInput;
    Check(EngineStatus(11) = 'L', 'Compute reviews gifts to a mourner with no date');
    Check(EngineStatus(12) = 'L', 'and to one still mourning at Purim');
    Check(EngineStatus(13) = 'A', 'but not to one whose mourning ends before Purim');
    // a household in mourning is still a member: its contact is exported
    Out := CombinePath(DataDir, 'mourning.vcf');
    ExportVCards(D, nil, Out);
    with TStringList.Create do
    try
      LoadFromFile(Out);
      Check(Pos('X-MANOT-ID:11' + LineEnding, Text) > 0, 'a household in mourning is in exported contacts');
      Check(Pos('X-MANOT-ID:6' + LineEnding, Text) = 0, 'a deceased one is not');
    finally
      Free;
    end;
    DeleteFile(Out);
    for k := 11 to 13 do
    begin
      D.LocateID(tbHousehold, k);
      D.Table(tbHousehold).Edit;
      D.Table(tbHousehold).FieldByName('STATUS').AsString := 'A';
      D.Table(tbHousehold).FieldByName('MOURNTO').Clear;
      D.Table(tbHousehold).Post;
    end;

    // the "In memory of" line goes under the sender's name on cards
    S := TSeason.Create(D);
    try
      Printed := S.PrintedCards;
      Sender := 0;
      for k := 0 to High(Printed[0].Senders) do
        if Printed[0].Senders[k].HHID > 0 then
        begin
          Sender := Printed[0].Senders[k].HHID;
          Break;
        end;
    finally
      S.Free;
    end;
    Check(Sender > 0, 'a household that sends a printed card');
    D.LocateID(tbHousehold, Sender);
    D.Table(tbHousehold).Edit;
    D.Table(tbHousehold).FieldByName('INMEMORY').AsString := LINE;
    D.Table(tbHousehold).Post;
    Out := CombinePath(DataDir, 'mem-cards');
    ForceDirectories(Out);
    S := TSeason.Create(D);
    try
      Html := CardDocumentHTML(D, S, BuiltInDesign('Classic'), S.PrintedCards, crmPrint, Out);
      Check(Pos('<span class="mem" dir="auto">' + LINE + '</span>', Html) > 0,
        'the line is printed with the sender''s name');
      Check(Pos('.card .names li .mem', Html) > 0, 'and styled');
    finally
      S.Free;
    end;
    D.LocateID(tbHousehold, Sender);
    D.Table(tbHousehold).Edit;
    D.Table(tbHousehold).FieldByName('INMEMORY').AsString := '';
    D.Table(tbHousehold).Post;
  finally
    D.Free;
  end;
end;

procedure TestDiet;
var
  D: TManotData;
  S: TSeason;
  Printed: TSeasonCardArray;
  c: String;
  k, Rcpt: Integer;

  procedure SetRaw(AID: Integer; const ADiet, ANotes: String);
  begin
    Check(D.LocateID(tbHousehold, AID), 'household ' + IntToStr(AID));
    D.Table(tbHousehold).Edit;
    D.Table(tbHousehold).FieldByName('DIETFLAGS').AsString := ADiet;
    D.Table(tbHousehold).FieldByName('NOTES').AsString := ANotes;
    D.Table(tbHousehold).Post;
  end;

  function Field(AID: Integer; const AName: String): String;
  begin
    D.LocateID(tbHousehold, AID);
    Result := D.Table(tbHousehold).FieldByName(AName).AsString;
  end;

  function CardsHtml: String;
  begin
    S := TSeason.Create(D);
    try
      Result := CardDocumentHTML(D, S, BuiltInDesign('Classic'), S.PrintedCards, crmPrint,
        CombinePath(DataDir, 'diet-cards'));
    finally
      S.Free;
    end;
  end;

begin
  WriteLn('Diet codes');
  Check(ParseDiet('nf gf', c) and (c = 'GF NF'), 'codes typed any way, kept in order');
  Check(ParseDiet('GFNF', c) and (c = 'GF NF'), 'codes typed without spaces');
  Check(ParseDiet('GF, LF', c) and (c = 'GF LF'), 'codes typed with a comma');
  Check(ParseDiet('lf df', c) and (c = 'DF'), 'dairy-free covers lactose-free');
  Check(ParseDiet('', c) and (c = ''), 'a blank is no codes');
  Check(not ParseDiet('N', c) and not ParseDiet('GF XX', c) and not ParseDiet('GF1', c),
    'anything else is refused');
  Check(DietHas('GF NF', 'NF') and not DietHas('GF', 'NF'), 'DietHas');
  Check(DietWords('NF') = 'nut-free', 'one diet in words');
  Check(DietWords('GF NF') = 'gluten-free and nut-free', 'two diets in words');
  Check(DietWords('GF DF NF') = 'gluten-free, dairy-free and nut-free', 'three diets in words');
  Check(not ConvertOldDiet('NG', c) and (c = 'GF NF'), 'old N and G become NF and GF');
  Check(ConvertOldDiet('V', c) and (c = ''), 'old V has no code: kept as a note');
  Check(DietFromStored('N') = 'NF', 'an unconverted N still means nut-free');

  ForceDirectories(CombinePath(DataDir, 'diet-cards'));
  D := TManotData.Create;
  try
    D.Open(DataDir);
    SetRaw(20, 'N', '');
    SetRaw(21, 'V', 'Ask first');
    SetRaw(22, 'NFGF', '');
    D.Close;
    D.Open(DataDir);
    Check(Field(20, 'DIETFLAGS') = 'NF', 'old N becomes NF on opening');
    Check((Field(21, 'DIETFLAGS') = '') and
      (Field(21, 'NOTES') = 'Ask first; Diet before manot 1.0.10: V'),
      'old letters with no code go to Notes');
    Check(Field(22, 'DIETFLAGS') = 'GF NF', 'codes are put in order');
    for k := 20 to 22 do SetRaw(k, '', '');

    // the diet note goes on the card that goes with the basket
    S := TSeason.Create(D);
    try
      Printed := S.PrintedCards;
      Rcpt := 0;
      for k := 0 to High(Printed) do
        if (Printed[k].RcptHH > 0) and not (Printed[k].Delivery in [DLV_EMAIL, DLV_DONATE]) then
        begin
          Rcpt := Printed[k].RcptHH;
          Break;
        end;
    finally
      S.Free;
    end;
    Check(Rcpt > 0, 'a household that gets a basket');
    for k := 0 to High(Printed) do
      if Printed[k].Diet <> '' then
      begin
        D.LocateID(tbHousehold, Printed[k].RcptHH);
        D.Table(tbHousehold).Edit;
        D.Table(tbHousehold).FieldByName('DIETFLAGS').AsString := '';
        D.Table(tbHousehold).Post;
      end;
    Check(Pos('<div class="dietnote"', CardsHtml) = 0, 'no diet note without a diet code');
    SetRaw(Rcpt, 'GF NF', '');
    Check(Pos('this basket gluten-free and nut-free, but', CardsHtml) > 0,
      'the diet note names the recipient''s diets');
    D.SetSetting('DIETNOTE', '');
    Check(Pos('<div class="dietnote"', CardsHtml) = 0, 'a blank diet note turns it off');
    D.SetSetting('DIETNOTE', D.SettingDef('DIETNOTE').Default);
    SetRaw(Rcpt, '', '');
  finally
    D.Free;
  end;
end;

var
  Files: array of String;
  k: Integer;
begin
  DefaultSystemCodePage := CP_UTF8;
  SetLength(Files, ParamCount);
  for k := 1 to ParamCount do Files[k - 1] := ParamStr(k);
  TestOwned;
  TestNames;
  TestFieldNames;
  TestCalendar;
  TestEngine;
  TestData(Files);
  TestCrypto;
  TestZip;
  TestPrinting;
  TestVCards;
  TestRoutePlanner;
  TestGeo;
  TestContactsAndRoutes;
  TestIDsAndCongregation;
  TestTypedNames;
  TestMourningAndMemory;
  TestDiet;
  WriteLn;
  if Failures = 0 then WriteLn('All tests passed.')
  else WriteLn(Failures, ' test(s) FAILED.');
  ExitCode := Failures;
end.
