{ manot - uImport.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

{ ==============================================================================
   uImport

   Importing order-form submissions exported from Tally (or any form service
   that exports CSV). The rules come from a real Tally export:

   * The file is UTF-8 with a byte-order mark; the BOM is stripped first, or
     the first column name would not match.
   * Every field is quoted; a real CSV parser (FPC's TCSVDocument) is used,
     so names containing commas are safe.
   * "Submitted at" is UTC; it is converted to local time.
   * Each row has a unique Submission ID. It is stored in IMPORTS, and a row
     already imported is skipped, so the same or an overlapping file can be
     imported twice without duplicating orders.
   * Two submissions with the same Respondent ID (same browser) are flagged:
     the later one usually REPLACES the earlier (people resubmit to change
     their order); the volunteer can choose to add it instead.
   * Column names are the question wording, which committees reword, so the
     mapping from columns to manot fields is guessed once and remembered.
   * Recipients are picked from a list whose entries end in the member ID,
     "Cohen, David & Sarah (#0142)", so every "(#nnnn)" in the recipient
     cell is taken, whatever separator the form service uses.

   The sender is matched by email, then by name (only when the search finds
   one clear winner); anything else waits for the volunteer, as does an
   email more than one household has.
============================================================================== }

unit uImport;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, uData, uSearch, uMUtils;

type
  TImportField = (ifSubmitID, ifRespID, ifSubmitted, ifName, ifEmail,
    ifDonatedBy, ifRecipients, ifGroups, ifReciproc, ifCap);

  TColumnMap = array[TImportField] of Integer; // column index, -1 = none

  TImportStatus = (isNew, isMatched, isUnmatched, isDuplicate, isReplacement, isNoOrders);

  // 'A' add orders, 'R' replace the respondent's earlier submission,
  // 'N' create a new household then add, 'S' skip.
  TImportRow = record
    Row: Integer;
    SubmitID, RespID: String;
    Submitted: TDateTime;
    Name, Email, DonatedBy, RecipText, GroupText, RecipYesNo, CapText: String;
    Recipients: TIntArray;
    UnknownIDs: TIntArray;
    Groups: TIntArray;
    Reciproc: Integer;   // -1 not answered, 0 no, 1 yes
    Cap: Currency;
    SenderID: Integer;
    MatchHow: String;
    Status: TImportStatus;
    Action: Char;
    Note: String;
  end;
  TImportRowArray = array of TImportRow;

  { TTallyImport }

  TTallyImport = class
  private
    FCells: array of TStringArray;
    FData: TManotData;
    FFileName: String;
    FHeaders: TStringList;
    FIndex: TSearchIndex;
    function Cell(ARow: Integer; AField: TImportField; const AMap: TColumnMap): String;

  public
    Map: TColumnMap;
    Rows: TImportRowArray;
    constructor Create(AData: TManotData; AIndex: TSearchIndex);
    // Builds Rows from the file using Map: matching, duplicates, actions.
    procedure Analyze;
    // Writes orders for every row whose Action is A, R or N. Returns a
    // one-paragraph summary.
    function Apply(ALate: Boolean): String;
    procedure GuessMap;
    function Headers: TStringList;
    // Reads the file; fills Headers; guesses (or recalls) the column map.
    procedure LoadFile(const AFileName: String);
    procedure SaveMap;
    destructor Destroy; override;
    property FileName: String read FFileName;
  end;

const
  IMPORT_FIELD_CAPTIONS: array[TImportField] of String = (
    'Submission ID', 'Respondent ID', 'Submitted at (UTC)', 'Sender name',
    'Sender email', 'Name for the cards (DONATEDBY)', 'Recipients (with #IDs)',
    'Groups', 'Reciprocate (yes/no)', 'Reciprocity cap');

  IMPORT_STATUS_CAPTIONS: array[TImportStatus] of String = (
    'New household?', 'Matched', 'Unmatched', 'Already imported',
    'Replaces earlier', 'No orders');

function ParseTallyTimestamp(const s: String): TDateTime;

implementation

uses
  csvdocument, DateUtils, LazUTF8, Dbf, uDBF, uEngine, uNames;

function ParseTallyTimestamp(const s: String): TDateTime;
var
  y, mo, d, h, mi, se: Integer;
  t: String;
begin
  Result := 0;
  t := Trim(s);
  if Length(t) < 16 then Exit;
  if not (TryStrToInt(Copy(t, 1, 4), y) and TryStrToInt(Copy(t, 6, 2), mo) and
    TryStrToInt(Copy(t, 9, 2), d) and TryStrToInt(Copy(t, 12, 2), h) and
    TryStrToInt(Copy(t, 15, 2), mi)) then Exit;
  if not TryStrToInt(Copy(t, 18, 2), se) then se := 0;
  if not TryEncodeDateTime(y, mo, d, h, mi, se, 0, Result) then Exit(0);
  Result := UniversalTimeToLocal(Result);
end;

{ TTallyImport }

constructor TTallyImport.Create(AData: TManotData; AIndex: TSearchIndex);
var
  f: TImportField;
begin
  inherited Create;
  FData := AData;
  FIndex := AIndex;
  FHeaders := TStringList.Create;
  for f := Low(TImportField) to High(TImportField) do Map[f] := -1;
end;

procedure TTallyImport.Analyze;
var
  r, k, n: Integer;
  Imp, H, P, G: TDbf;
  SeenSubmit, SeenResp, EmailToHH, GroupNames: TStringList;
  Hits: TSearchHitArray;
  IDs, Shared: TIntArray;
  Key, Lower, s: String;
  x: Integer;
begin
  Rows := nil;
  SeenSubmit := TStringList.Create;
  SeenSubmit.Sorted := True;
  SeenResp := TStringList.Create;   // RESPID=SUBMITID[,SUBMITID...] of earlier imports
  EmailToHH := TStringList.Create;
  EmailToHH.Sorted := True;
  GroupNames := TStringList.Create;
  Imp := nil;
  H := nil;
  P := nil;
  G := nil;
  try
    Imp := FData.OpenReader(tbImports);
    while not Imp.EOF do
    begin
      SeenSubmit.Add(Imp.FieldByName('SUBMITID').AsString);
      if (Imp.FieldByName('RESPID').AsString <> '') and
        (Imp.FieldByName('YEAR').AsInteger = FData.Year) then
      begin
        Key := Imp.FieldByName('RESPID').AsString;
        x := SeenResp.IndexOfName(Key);
        if x < 0 then
          SeenResp.Add(Key + '=' + Imp.FieldByName('SUBMITID').AsString)
        else
          SeenResp[x] := SeenResp[x] + ',' + Imp.FieldByName('SUBMITID').AsString;
      end;
      Imp.Next;
    end;
    Imp.Close;

    H := FData.OpenReader(tbHousehold);
    while not H.EOF do
    begin
      if Trim(H.FieldByName('EMAIL').AsString) <> '' then
        EmailToHH.Add(UTF8LowerCase(Trim(H.FieldByName('EMAIL').AsString)) + '=' +
          H.FieldByName('ID').AsString);
      H.Next;
    end;
    H.Close;
    P := FData.OpenReader(tbPeople);
    while not P.EOF do
    begin
      if Trim(P.FieldByName('EMAIL').AsString) <> '' then
        EmailToHH.Add(UTF8LowerCase(Trim(P.FieldByName('EMAIL').AsString)) + '=' +
          P.FieldByName('HHID').AsString);
      P.Next;
    end;
    P.Close;
    G := FData.OpenReader(tbGroups);
    while not G.EOF do
    begin
      GroupNames.Add(UTF8LowerCase(Trim(G.FieldByName('NAME').AsString)) + '=' +
        G.FieldByName('ID').AsString);
      G.Next;
    end;
    G.Close;

    SetLength(Rows, Length(FCells));
    for r := 0 to High(FCells) do
    begin
      Rows[r] := Default(TImportRow);
      with Rows[r] do
      begin
        Row := r + 2; // as a spreadsheet would number it (header = 1)
        SubmitID := Cell(r, ifSubmitID, Map);
        RespID := Cell(r, ifRespID, Map);
        Submitted := ParseTallyTimestamp(Cell(r, ifSubmitted, Map));
        Name := Cell(r, ifName, Map);
        Email := Cell(r, ifEmail, Map);
        DonatedBy := Cell(r, ifDonatedBy, Map);
        RecipText := Cell(r, ifRecipients, Map);
        GroupText := Cell(r, ifGroups, Map);
        RecipYesNo := Cell(r, ifReciproc, Map);
        CapText := Cell(r, ifCap, Map);
        if SubmitID = '' then SubmitID := 'row' + IntToStr(Row) + '-' +
          ExtractFileName(FFileName);

        // Recipients: every (#nnnn), checked against the households.
        IDs := ExtractMemberIDs(RecipText);
        for k := 0 to High(IDs) do
          if FIndex.DisplayOf(IDs[k]) <> '' then
            IntArrayAdd(Recipients, IDs[k])
          else
            IntArrayAdd(UnknownIDs, IDs[k]);
        // Groups: any group whose name appears in the cell.
        Lower := UTF8LowerCase(GroupText);
        for k := 0 to GroupNames.Count - 1 do
          if (GroupNames.Names[k] <> '') and (Pos(GroupNames.Names[k], Lower) > 0) then
            IntArrayAdd(Groups, StrToIntDef(GroupNames.ValueFromIndex[k], 0));

        s := UTF8LowerCase(Trim(RecipYesNo));
        if s = '' then Reciproc := -1
        else if (s[1] = 'y') or (Pos('yes', s) > 0) or (s = 'true') then Reciproc := 1
        else Reciproc := 0;
        Cap := ParseMoney(CapText, 0);

        // Sender: email first, then a clear name match.
        // An email two households share (divorced parents keeping the
        // family address) picks neither: the volunteer chooses.
        SenderID := 0;
        Shared := nil;
        if Email <> '' then
        begin
          Lower := UTF8LowerCase(Email);
          for x := 0 to EmailToHH.Count - 1 do
            if EmailToHH.Names[x] = Lower then
            begin
              n := StrToIntDef(EmailToHH.ValueFromIndex[x], 0);
              if (n > 0) and not IntArrayContains(Shared, n) then IntArrayAdd(Shared, n);
            end;
          if Length(Shared) = 1 then
          begin
            SenderID := Shared[0];
            MatchHow := 'email';
          end
          else if Length(Shared) > 1 then
            MatchHow := 'shared email';
        end;
        if (SenderID = 0) and (Length(Shared) < 2) and (Name <> '') then
        begin
          Hits := FIndex.Search(Name, 3, True);
          n := Length(NameWords(Name));
          if n = 0 then n := 1;
          if ((Length(Hits) = 1) and (Hits[0].Score >= 80 * n)) or
            ((Length(Hits) > 1) and (Hits[0].Score >= 80 * n) and
            (Hits[0].Score >= Hits[1].Score + 50)) then
          begin
            SenderID := Hits[0].ID;
            MatchHow := 'name (' + Hits[0].Why + ')';
          end;
        end;

        if SeenSubmit.IndexOf(SubmitID) >= 0 then
        begin
          Status := isDuplicate;
          Action := 'S';
          Note := 'already imported';
        end
        else if (RespID <> '') and (SeenResp.IndexOfName(RespID) >= 0) then
        begin
          Status := isReplacement;
          Action := 'R';
          Note := 'same browser sent an earlier form (' +
            SeenResp.Values[RespID] + ')';
        end
        else if SenderID <> 0 then
        begin
          Status := isMatched;
          Action := 'A';
        end
        else if Length(Shared) > 1 then
        begin
          Status := isUnmatched;
          Action := 'S';
          Note := 'this email belongs to ' + IntToStr(Length(Shared)) + ' households (';
          for x := 0 to High(Shared) do
          begin
            if x > 0 then Note := Note + ', ';
            Note := Note + FIndex.DisplayOf(Shared[x]);
          end;
          Note := Note + '): pick the household';
        end
        else
        begin
          Status := isUnmatched;
          Action := 'S';
          Note := 'pick the household, or choose New';
        end;
        if (Status in [isReplacement]) and (SenderID = 0) then
        begin
          Action := 'S';
          Note := Note + '; pick the household first';
        end;
        if (Length(Recipients) = 0) and (Length(Groups) = 0) and
          (Status in [isMatched, isUnmatched]) then
        begin
          Status := isNoOrders;
          Note := 'no recipients or groups picked; details still update';
        end;
        if Length(UnknownIDs) > 0 then
        begin
          if Note <> '' then Note := Note + '; ';
          Note := Note + Format('%d unknown member ID(s)', [Length(UnknownIDs)]);
        end;
      end;
      // Two rows from the same browser inside this one file: the later
      // one replaces the earlier.
      for k := 0 to r - 1 do
        if (Rows[r].RespID <> '') and (Rows[k].RespID = Rows[r].RespID) and
          (Rows[k].Status <> isDuplicate) and (Rows[r].Status <> isDuplicate) then
        begin
          Rows[r].Status := isReplacement;
          if Rows[r].SenderID <> 0 then Rows[r].Action := 'R';
          Rows[r].Note := 'replaces row ' + IntToStr(Rows[k].Row) + ' of this file';
        end;
    end;
  finally
    Imp.Free;
    H.Free;
    P.Free;
    G.Free;
    SeenSubmit.Free;
    SeenResp.Free;
    EmailToHH.Free;
    GroupNames.Free;
  end;
end;

function TTallyImport.Apply(ALate: Boolean): String;
var
  r, k, nOrders, nRows, nNew, nReplaced: Integer;
  PriceEach: Currency;
  O, Imp, H: TDbf;
  Earlier: TStringList;
  GroupPrice: Currency;
  OrigResp: String;
begin
  nOrders := 0;
  nRows := 0;
  nNew := 0;
  nReplaced := 0;
  PriceEach := FData.GetMoney('PRICEEACH');
  O := FData.Table(tbOrders);
  Imp := FData.Table(tbImports);
  H := FData.Table(tbHousehold);
  Earlier := TStringList.Create;
  try
    for r := 0 to High(Rows) do
      with Rows[r] do
      begin
        if not (Action in ['A', 'R', 'N']) then Continue;
        if Action = 'N' then
        begin
          if DonatedBy <> '' then
            SenderID := FData.AddHousehold(Name, DonatedBy, Email)
          else
            SenderID := FData.AddHousehold(Name, '', Email);
          Inc(nNew);
        end;
        if SenderID = 0 then Continue;

        if Action = 'R' then
        begin
          // Remove this respondent's earlier explicit orders (this year).
          Earlier.Clear;
          Earlier.CommaText := '';
          Imp.DisableControls;
          try
            Imp.First;
            while not Imp.EOF do
            begin
              OrigResp := Imp.FieldByName('RESPID').AsString;
              if (OrigResp = RespID) and (Imp.FieldByName('YEAR').AsInteger = FData.Year) then
                Earlier.Add(Imp.FieldByName('SUBMITID').AsString);
              Imp.Next;
            end;
          finally
            Imp.EnableControls;
          end;
          for k := 0 to r - 1 do
            if (Rows[k].RespID = RespID) and (Rows[k].Action in ['A', 'R', 'N']) then
              Earlier.Add(Rows[k].SubmitID);
          O.DisableControls;
          try
            O.First;
            while not O.EOF do
              if (O.FieldByName('YEAR').AsInteger = FData.Year) and
                (O.FieldByName('SOURCE').AsString = SRC_EXPLICIT) and
                (Earlier.IndexOf(O.FieldByName('SUBMITID').AsString) >= 0) then
              begin
                O.Delete;
                Inc(nReplaced);
              end
              else
                O.Next;
          finally
            O.EnableControls;
          end;
        end;

        // Update the sender's details from the form.
        if FData.LocateID(tbHousehold, SenderID) then
        begin
          H.Edit;
          if DonatedBy <> '' then FData.SetStr(H.FieldByName('DONATEDBY'), DonatedBy);
          if (Email <> '') and (Trim(H.FieldByName('EMAIL').AsString) = '') then
            FData.SetStr(H.FieldByName('EMAIL'), Email);
          if Reciproc >= 0 then H.FieldByName('RECIPROC').AsBoolean := Reciproc = 1;
          if (Reciproc = 1) and (Cap > 0) then H.FieldByName('RECIPCAP').AsFloat := Cap;
          H.Post;
        end;

        for k := 0 to High(Recipients) do
          if Recipients[k] <> SenderID then
          begin
            FData.AddOrder(SenderID, 0, Recipients[k], 0, PriceEach, SubmitID,
              ALate, Submitted);
            Inc(nOrders);
          end;
        for k := 0 to High(Groups) do
        begin
          GroupPrice := 0;
          if FData.Table(tbGroups).Locate('ID', Groups[k], []) then
            GroupPrice := RoundCents(FData.Table(tbGroups).FieldByName('PRICE').AsFloat);
          FData.AddOrder(SenderID, 0, 0, Groups[k], GroupPrice, SubmitID, ALate, Submitted);
          Inc(nOrders);
        end;

        Imp.Append;
        Imp.FieldByName('YEAR').AsInteger := FData.Year;
        FData.SetStr(Imp.FieldByName('SUBMITID'), SubmitID);
        FData.SetStr(Imp.FieldByName('RESPID'), RespID);
        Imp.FieldByName('HHID').AsInteger := SenderID;
        if Submitted <> 0 then Imp.FieldByName('SUBMITTED').AsDateTime := Submitted;
        Imp.FieldByName('IMPORTED').AsDateTime := Now;
        Imp.FieldByName('ACTION').AsString := Action;
        FData.SetStr(Imp.FieldByName('FILENAME'), ExtractFileName(FFileName));
        Imp.Post;
        Inc(nRows);
      end;
  finally
    Earlier.Free;
  end;
  SaveMap;
  Result := Format('Imported %d submission(s): %d order(s) added, %d earlier ' +
    'order(s) replaced, %d new household(s).', [nRows, nOrders, nReplaced, nNew]);
  FData.LogChange(tbImports, 0, ExtractFileName(FFileName) + ': ' + Result);
end;

function TTallyImport.Cell(ARow: Integer; AField: TImportField; const AMap: TColumnMap): String;
begin
  if (AMap[AField] < 0) or (AMap[AField] >= Length(FCells[ARow])) then
    Result := ''
  else
    Result := Trim(FCells[ARow][AMap[AField]]);
end;

procedure TTallyImport.GuessMap;
var
  f: TImportField;
  c, k: Integer;
  h, Saved: String;
  SavedMap: TStringList;

  function Has(const AText: String; const AParts: array of String): Boolean;
  var
    i: Integer;
  begin
    for i := Low(AParts) to High(AParts) do
      if Pos(AParts[i], AText) > 0 then Exit(True);
    Result := False;
  end;

begin
  for f := Low(TImportField) to High(TImportField) do Map[f] := -1;
  for c := 0 to FHeaders.Count - 1 do
  begin
    h := UTF8LowerCase(FHeaders[c]);
    if (Map[ifSubmitID] < 0) and Has(h, ['submission id']) then Map[ifSubmitID] := c
    else if (Map[ifRespID] < 0) and Has(h, ['respondent id']) then Map[ifRespID] := c
    else if (Map[ifSubmitted] < 0) and Has(h, ['submitted at', 'submitted', 'timestamp']) then Map[ifSubmitted] := c
    else if (Map[ifEmail] < 0) and Has(h, ['email', 'e-mail']) then Map[ifEmail] := c
    else if (Map[ifDonatedBy] < 0) and Has(h, ['appear', 'card', 'donated']) then Map[ifDonatedBy] := c
    else if (Map[ifRecipients] < 0) and Has(h, ['send mishloach', 'send to these', 'recipients', 'families']) then Map[ifRecipients] := c
    else if (Map[ifGroups] < 0) and Has(h, ['group']) then Map[ifGroups] := c
    else if (Map[ifCap] < 0) and Has(h, ['go over', 'cap', 'limit']) then Map[ifCap] := c
    else if (Map[ifReciproc] < 0) and Has(h, ['back', 'recipro']) then Map[ifReciproc] := c
    else if (Map[ifName] < 0) and Has(h, ['your name', 'name']) then Map[ifName] := c;
  end;
  // A recipients column not found by wording: the one holding "(#".
  if (Map[ifRecipients] < 0) and (Length(FCells) > 0) then
    for c := 0 to FHeaders.Count - 1 do
      for k := 0 to High(FCells) do
        if (Map[ifRecipients] < 0) and (Length(ExtractMemberIDs(FCells[k][c])) > 0) then
          Map[ifRecipients] := c;

  // A remembered mapping wins wherever its column name is present.
  Saved := FData.GetSetting('IMPORTMAP');
  if Saved <> '' then
  begin
    SavedMap := TStringList.Create;
    try
      SavedMap.Delimiter := #9;
      SavedMap.StrictDelimiter := True;
      SavedMap.DelimitedText := Saved;
      for f := Low(TImportField) to High(TImportField) do
      begin
        h := SavedMap.Values[IntToStr(Ord(f))];
        if h = '' then Continue;
        c := FHeaders.IndexOf(h);
        if c >= 0 then Map[f] := c;
      end;
    finally
      SavedMap.Free;
    end;
  end;
end;

function TTallyImport.Headers: TStringList;
begin
  Result := FHeaders;
end;

procedure TTallyImport.LoadFile(const AFileName: String);
var
  Doc: TCSVDocument;
  Raw: TStringList;
  r, c: Integer;
begin
  FFileName := AFileName;
  FHeaders.Clear;
  FCells := nil;
  Raw := TStringList.Create;
  Doc := TCSVDocument.Create;
  try
    Raw.LoadFromFile(AFileName);
    Doc.Delimiter := ',';
    Doc.QuoteChar := '"';
    Doc.CSVText := StripUTF8BOM(Raw.Text);
    if Doc.RowCount = 0 then
      raise Exception.Create('The file is empty.');
    for c := 0 to Doc.ColCount[0] - 1 do
      FHeaders.Add(Trim(Doc.Cells[c, 0]));
    for r := 1 to Doc.RowCount - 1 do
    begin
      if (Doc.ColCount[r] = 0) or ((Doc.ColCount[r] = 1) and (Trim(Doc.Cells[0, r]) = '')) then
        Continue;
      SetLength(FCells, Length(FCells) + 1);
      SetLength(FCells[High(FCells)], FHeaders.Count);
      for c := 0 to FHeaders.Count - 1 do
        FCells[High(FCells)][c] := Doc.Cells[c, r];
    end;
  finally
    Doc.Free;
    Raw.Free;
  end;
  GuessMap;
end;

procedure TTallyImport.SaveMap;
var
  f: TImportField;
  s: String;
begin
  s := '';
  for f := Low(TImportField) to High(TImportField) do
    if (Map[f] >= 0) and (Map[f] < FHeaders.Count) then
    begin
      if s <> '' then s := s + #9;
      s := s + IntToStr(Ord(f)) + '=' + FHeaders[Map[f]];
    end;
  FData.SetSetting('IMPORTMAP', s);
end;

destructor TTallyImport.Destroy;
begin
  FHeaders.Free;
  inherited Destroy;
end;

end.
