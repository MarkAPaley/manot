program samplegen;
{ manot - samplegen.lpr
  Copyright (C) 2026–2027 Mark A Paley. GNU GPL version 2 or later.

  Regenerates the files in samples/ from the demo congregation, through the
  same routines the program's menus and buttons call:
    File > Create a demo congregation      (GenerateDemoData, 300 households)
    File > Export all households as contacts -> demo-households.vcf
    new-contacts.vcf: a new family, household 1 matched by email (adds a
      phone) and the first household matched cleanly by name (adds an
      email), each checked with the contacts importer
    Print > Plan routes, by map, 15 stops   -> the routes
    Print > Driver sheets                   -> driver-sheets-by-map.pdf
    Print > Show route map                  -> <data>/print/<year>/route-map.html
                                               (copy it with its assets and
                                               fonts folders to samples/route-map)

    fpc -Mobjfpc -Fu. -Fu<lazarus>/components/lazutils/lib/<cpu>-<os> \
        -FUlib tests/samplegen.lpr
    USERNAME=volunteer USER=volunteer MANOT_RESOURCES=. \
        tests/samplegen <empty data folder> <output folder>

  (USERNAME/USER: the change log and the program's status bar show the
  person running it.) The screenshots in samples/screenshots are then taken
  from the program on that data folder, window 1250 x 810, run the same way:
  the File menu; the Print tab; new-contacts.vcf copied into the watched
  folder (its prompt); answering Yes (the contacts review; cancel it); and
  route-map.html in a browser at 1200 x 812 (the streets need the internet). }

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Classes, SysUtils, LazUTF8, uMUtils, uDBF, uData, uDemo, uSearch, uVCard, uRoute,
  uGeo, uSeason, uPrintouts, uPrint;

var
  D: TManotData;
  Idx: TSearchIndex;
  DataDir, OutDir, PrintDir, F, Info, Br, Err, Text, Html, Stamp: String;
  Cards: TVCardArray;
  Imp: TVCardImport;
  n, k: Integer;
  Lat, Lon: Double;
  S: TSeason;
  L: TStringList;
  EmailCard, NameCard: String;
  Found: Boolean;

procedure Die(const AMsg: String);
begin
  WriteLn(StdErr, 'samplegen: ', AMsg);
  Halt(1);
end;

function VCardText(const AFN, AFamily, AGiven, AEmail, ATel: String): String;
begin
  Result := 'BEGIN:VCARD'#13#10'VERSION:3.0'#13#10'FN:' + AFN + #13#10 +
    'N:' + AFamily + ';' + AGiven + ';;;'#13#10;
  if AEmail <> '' then Result := Result + 'EMAIL:' + AEmail + #13#10;
  if ATel <> '' then Result := Result + 'TEL;TYPE=CELL:' + ATel + #13#10;
  Result := Result + 'END:VCARD'#13#10;
end;

function FirstGiven(const AGiven: String): String;
var
  G: TStringArray;
begin
  G := SplitGivenNames(AGiven);
  if Length(G) > 0 then Result := G[0] else Result := AGiven;
end;

// Imports AText into a fresh analysis; True when its one row is what AWant says.
function Check1(const AText: String; AWantHH: Integer; const AHow, ANote: String;
  out ARow: TVCardRow): Boolean;
begin
  Imp := TVCardImport.Create(D, Idx);
  try
    Imp.LoadText(AText);
    Imp.Analyze;
    ARow := Imp.Rows[0];
    Result := (ARow.Status = vsMatched) and (ARow.HHID = AWantHH) and (ARow.Action = 'U') and
      (Pos(AHow, ARow.MatchHow) > 0) and (Pos(ANote, ARow.Notes) > 0);
  finally
    Imp.Free;
  end;
end;

var
  Row: TVCardRow;
  NewFamily: String;
begin
  DefaultSystemCodePage := CP_UTF8;
  if ParamCount <> 2 then Die('usage: samplegen <empty data folder> <output folder>');
  DataDir := ParamStr(1);
  OutDir := ParamStr(2);
  ForceDirectories(DataDir);
  ForceDirectories(OutDir);
  if FileExists(CombinePath(DataDir, 'HOUSEHLD.DBF')) then Die(DataDir + ' already holds data');

  D := TManotData.Create;
  Idx := TSearchIndex.Create;
  try
    // File > Create a demo congregation
    D.Open(DataDir);
    GenerateDemoData(D, 300);
    Idx.Build(D);
    WriteLn('demo: ', D.GetSetting('SYNAGOGUE'), ', ', D.Table(tbHousehold).RecordCount, ' households');

    // File > Export all households as contacts
    F := CombinePath(OutDir, 'demo-households.vcf');
    n := ExportVCards(D, nil, F);
    WriteLn('demo-households.vcf: ', n, ' contacts');

    // new-contacts.vcf: a new family, one matching by email (adds a phone),
    // one matching by name (adds an email). Each is checked with the importer.
    L := TStringList.Create;
    try
      L.LoadFromFile(F);
      Cards := ParseVCards(L.Text);
    finally
      L.Free;
    end;
    NewFamily := VCardText('Noa & Ari Brand-New', 'Brand-New', 'Noa & Ari', 'noa@brandnew.example', '201-555-0999');
    NewFamily := StringReplace(NewFamily, 'END:VCARD', 'ADR;TYPE=HOME:;;77 Willow Way;Springfield;NJ;07001;USA'#13#10'END:VCARD', []);
    Imp := TVCardImport.Create(D, Idx);
    try
      Imp.LoadText(NewFamily);
      Imp.Analyze;
      if (Imp.Rows[0].Status <> vsNew) or (Imp.Rows[0].Action <> 'N') then Die('the new family matched someone');
    finally
      Imp.Free;
    end;

    EmailCard := '';
    for k := 0 to High(Cards) do
      if (Cards[k].ManotID = 1) and (Length(Cards[k].Emails) > 0) then
      begin
        EmailCard := VCardText(FirstGiven(Cards[k].Given) + ' ' + Cards[k].Family, Cards[k].Family,
          FirstGiven(Cards[k].Given), Cards[k].Emails[0], '973-555-0101');
        if not Check1(EmailCard, 1, 'email', 'phone 973-555-0101', Row) then
          Die('household 1 by email: ' + Row.MatchHow + ' / ' + Row.Notes);
        WriteLn('by email: household 1, ', Cards[k].FormattedName, ' -> ', Row.Notes);
        Break;
      end;
    if EmailCard = '' then Die('household 1 has no email');

    NameCard := '';
    Found := False;
    for k := 0 to High(Cards) do
      if (k > 0) and (Cards[k].ManotID > 1) and
        (Cards[k].Family <> '') and (Cards[k].Given <> '') and
        (Pos(' ', Cards[k].Family) = 0) and (UTF8Length(Cards[k].Family) = Length(Cards[k].Family)) then
      begin
        Text := LowerCase(Copy(FirstGiven(Cards[k].Given), 1, 1) + Copy(Cards[k].Family, 1, 1)) + '@another.example';
        NameCard := VCardText(FirstGiven(Cards[k].Given) + ' ' + Cards[k].Family, Cards[k].Family,
          FirstGiven(Cards[k].Given), Text, '');
        if Check1(NameCard, Cards[k].ManotID, 'name', 'email ' + Text, Row) then
        begin
          WriteLn('by name: household ', Cards[k].ManotID, ', ', Cards[k].FormattedName, ' -> ', Row.Notes);
          Found := True;
          Break;
        end;
      end;
    if not Found then Die('no household matched cleanly by name');
    L := TStringList.Create;
    try
      L.Text := NewFamily + EmailCard + NameCard;
      L.TextLineBreakStyle := tlbsCRLF;
      L.WriteBOM := False;
      L.SaveToFile(CombinePath(OutDir, 'new-contacts.vcf'));
    finally
      L.Free;
    end;

    // Print tab: Plan routes, by map, with the default stops per route
    if not DepotLocation(D, Lat, Lon) then Die('the demo synagogue is not on the map');
    n := AssignRoutes(D, StrToIntDef(D.GetSetting('ROUTESIZE'), 15), False, True, Info);
    WriteLn('routes: ', n, ' households. ', Info);

    S := TSeason.Create(D);
    try
      PrintDir := CombinePath(CombinePath(D.Dir, 'print'), IntToStr(D.Year));
      PrepareOutputDir(PrintDir);
      // Print tab: Show route map
      L := TStringList.Create;
      try
        L.Text := RouteMapHTML(S);
        L.SaveToFile(CombinePath(PrintDir, 'route-map.html'));
      finally
        L.Free;
      end;
      // Print tab: Driver sheets
      Stamp := ReportStamp(S.HebYear, 'Working copy');
      Html := DriverSheetsHTML(S, Stamp);
      L := TStringList.Create;
      try
        L.Text := Html;
        L.SaveToFile(CombinePath(PrintDir, 'driver-sheets.html'));
      finally
        L.Free;
      end;
    finally
      S.Free;
    end;
    Br := FindBrowser(D.GetSetting('BROWSER'));
    if Br = '' then Die('no browser to print with');
    if not RenderHTML(Br, CombinePath(PrintDir, 'driver-sheets.html'),
      CombinePath(OutDir, 'driver-sheets-by-map.pdf'), rkPDF, Err) then Die('driver sheets: ' + Err);
    WriteLn('driver-sheets-by-map.pdf made with ', BrowserDisplayName(Br));
    WriteLn('print folder: ', PrintDir);
  finally
    Idx.Free;
    D.Free;
  end;
end.
