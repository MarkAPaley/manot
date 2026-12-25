{ manot - uDBF.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

{ ==============================================================================
   uDBF

   The table layer: which tables manot keeps, each one's field layout and
   indexes, and TAccessDbf, the TDbf descendant every table is opened as.

   TAccessDbf and CheckDbfFileAccess come from filey's uDBF.pas, unchanged in
   behaviour: a table on read-only media is opened read-only with a reason,
   and a record another volunteer has locked is retried briefly, then
   reported in plain language instead of failing deep inside TDbf. Two
   volunteers sharing a data folder over the synagogue's network rely on
   exactly that.

   One manot addition: every TAccessDbf installs a raw OnTranslate handler.
   manot stores UTF-8 text (Hebrew included) as raw bytes. Without the
   handler TDbf would "translate" those bytes from the table's code page to
   the PC's ANSI code page whenever the two differ - harmless on an English
   Windows PC (both 1252), but on a Hebrew-locale PC (ANSI 1255) it would
   corrupt every non-ASCII character. With it, bytes are never touched.

   Schemas are data (TableSpec below), not one procedure per table, so the
   same description drives table creation, the on-disk header check and the
   automatic migration of a table written by an older manot.

   A note on indexes: only ID columns are indexed. TDbf removes a deleted
   row's key from every index, and in an index full of equal keys (a
   sender's 300 "everyone" gifts all share one SENDERID) each removal scans
   the duplicates, so Compute's delete-and-rewrite became quadratic: 30
   seconds for 3,000 rows, against half a second without those indexes.
   manot never searches through a secondary index (its scans are sequential
   and its search runs in memory), so they cost time and bought nothing.
   EnsureIndexes removes them from tables created by an earlier draft.

   Nothing here touches the LCL.
============================================================================== }

unit uDBF;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, db, Dbf;

type
  TTable = (tbHousehold, tbPeople, tbAddresses, tbGroups, tbGrpMemb,
    tbOrders, tbPayments, tbShipments, tbNameKeys, tbNickname, tbBaskets,
    tbBomItems, tbChangeLog, tbSettings, tbImports, tbCardLog);

  TFieldSpec = record
    Name: String[10];
    Kind: TFieldType;
    Size: Integer;
  end;
  TFieldSpecArray = array of TFieldSpec;

  TIndexSpec = record
    Name: String[10];
    Expr: String[40];
    Unique: Boolean;
  end;
  TIndexSpecArray = array of TIndexSpec;

  TTableSpec = record
    FileName: String;
    Caption: String;
    Fields: TFieldSpecArray;
    Indexes: TIndexSpecArray;
  end;

  TDbfFileAccess = (dfaWritable, dfaReadOnly, dfaUnopenable);

  EDbfReadOnly = class(EDatabaseError);
  EDbfRecordLocked = class(EDatabaseError);

  { TAccessDbf - see the unit header and filey's uDBF.pas. }
  TAccessDbf = class(TDbf)
  private
    FLockedRecNo: Integer;
    FLockReason: String;
    FLockRetries: Integer;
    FLockRetryDelayMS: Cardinal;
    FOnAccessChange: TNotifyEvent;
    FPhysicalReadOnly: Boolean;
    FReadOnlyReason: String;
    procedure DoAccessChange;
    function RawTranslate(Dbf: TDbf; Src, Dest: PChar; ToOem: Boolean): Integer;
  protected
    procedure DoAfterEdit; override;
    procedure DoAfterScroll; override;
    procedure DoBeforeDelete; override;
    procedure DoBeforeEdit; override;
    procedure DoBeforeInsert; override;
    procedure InternalEdit; override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure ClearRecordLock;
    function IsRecordLocked: Boolean;
    procedure MarkPhysicalReadOnly(const AReason: String);
    procedure RequireWritable(const AOperation: String);
    property LockedRecNo: Integer read FLockedRecNo;
    property LockReason: String read FLockReason;
    property LockRetries: Integer read FLockRetries write FLockRetries;
    property LockRetryDelayMS: Cardinal read FLockRetryDelayMS write FLockRetryDelayMS;
    property OnAccessChange: TNotifyEvent read FOnAccessChange write FOnAccessChange;
    property PhysicalReadOnly: Boolean read FPhysicalReadOnly;
    property ReadOnlyReason: String read FReadOnlyReason;
  end;

function TableSpec(ATable: TTable): TTableSpec;
// Sets aDbf.FieldDefs from the spec. Call right before CreateTable.
procedure ApplySchema(aDbf: TDbf; ATable: TTable);
// Reads AFileName's raw header (no TDbf involved, so a damaged file cannot
// crash the program) and reports whether its field NAMES, in order, are
// exactly the spec's. False for anything it cannot positively confirm.
function DbfHeaderMatchesSpec(const AFileName: String; ATable: TTable): Boolean;
// The field names actually present in AFileName's header ('' list if the
// header cannot be read). Used to migrate an older table.
function DbfHeaderFieldNames(const AFileName: String): TStringList;
function CheckDbfFileAccess(const AFileName: String; out AReason: String): TDbfFileAccess;

const
  // Byte widths. DBF character fields hold at most 254 bytes; a Hebrew
  // letter takes two, so names are sized generously.
  LEN_NAME = 120;
  LEN_LONG = 254;

implementation

uses
  dbf_common, dbf_str, LazFileUtils, uMUtils;

procedure ApplySchema(aDbf: TDbf; ATable: TTable);
var
  Spec: TTableSpec;
  k: Integer;
begin
  Spec := TableSpec(ATable);
  aDbf.FieldDefs.Clear;
  for k := 0 to High(Spec.Fields) do
    with Spec.Fields[k] do
      if Kind = ftString then
        aDbf.FieldDefs.Add(Name, Kind, Size, False)
      else
        aDbf.FieldDefs.Add(Name, Kind, 0, False);
end;

{ ---- raw header reading (pattern from filey's DbfHeaderMatches) ---- }

function DbfHeaderFieldNames(const AFileName: String): TStringList;
var
  Stream: TFileStream;
  VersionByte, b: Byte;
  DescSize, DescStart, k: Integer;
  HeaderLen: Word;
  Buf: array[0..47] of Byte;
  NameStr: String;
begin
  Result := TStringList.Create;
  if not FileExists(AFileName) then Exit;
  try
    Stream := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyNone);
    try
      if Stream.Size < 69 then Exit;
      VersionByte := Stream.ReadByte;
      if not (VersionByte in [$03, $83, $04, $8C]) then Exit;
      if VersionByte in [$04, $8C] then
      begin
        DescSize := 48;
        DescStart := 68;
      end
      else
      begin
        DescSize := 32;
        DescStart := 32;
      end;
      Stream.Position := 8;
      HeaderLen := Stream.ReadWord;
      if (HeaderLen < DescStart + 1) or (HeaderLen > Stream.Size) then Exit;
      Stream.Position := DescStart;
      while Stream.Position + DescSize <= HeaderLen do
      begin
        b := Stream.ReadByte;
        if b = $0D then Break;
        Stream.Position := Stream.Position - 1;
        FillChar(Buf, SizeOf(Buf), 0);
        if Stream.Read(Buf, DescSize) <> DescSize then Break;
        NameStr := '';
        for k := 0 to 10 do
        begin
          if Buf[k] = 0 then Break;
          if (Buf[k] < 32) or (Buf[k] > 126) then
          begin
            Result.Clear;
            Exit;
          end;
          NameStr := NameStr + Chr(Buf[k]);
        end;
        if NameStr = '' then Break;
        Result.Add(UpperCase(NameStr));
      end;
    finally
      Stream.Free;
    end;
  except
    Result.Clear;
  end;
end;

function DbfHeaderMatchesSpec(const AFileName: String; ATable: TTable): Boolean;
var
  Names: TStringList;
  NamesOwner: specialize TOwned<TStringList>;
  Spec: TTableSpec;
  k: Integer;
begin
  Result := False;
  Spec := TableSpec(ATable);
  Names := NamesOwner.Own(DbfHeaderFieldNames(AFileName));
  if Names.Count <> Length(Spec.Fields) then Exit;
  for k := 0 to High(Spec.Fields) do
    if Names[k] <> UpperCase(Spec.Fields[k].Name) then Exit;
  Result := True;
end;

function F(const AName: String; AKind: TFieldType; ASize: Integer = 0): TFieldSpec;
begin
  Result.Name := AName;
  Result.Kind := AKind;
  Result.Size := ASize;
end;

function I(const AName, AExpr: String; AUnique: Boolean = False): TIndexSpec;
begin
  Result.Name := AName;
  Result.Expr := AExpr;
  Result.Unique := AUnique;
end;

function TableSpec(ATable: TTable): TTableSpec;
begin
  Result.Fields := nil;
  Result.Indexes := nil;
  case ATable of
    tbHousehold:
      begin
        Result.FileName := 'HOUSEHLD.DBF';
        Result.Caption := 'Households';
        Result.Fields := [F('ID', ftInteger), F('MEMBERTYPE', ftString, 1),
          F('LEGALNAME', ftString, LEN_NAME), F('DONATEDBY', ftString, LEN_LONG),
          F('SORTKEY', ftString, 60), F('EMAIL', ftString, 100),
          F('PHONE', ftString, 30), F('STATUS', ftString, 1),
          F('DELIVMODE', ftString, 1), F('AWAYPOLICY', ftString, 1),
          F('DIETFLAGS', ftString, 10), F('RECIPROC', ftBoolean),
          F('RECIPCAP', ftFloat), F('LISTOPTOUT', ftBoolean),
          F('ROUTE', ftString, 10), F('STOPNO', ftInteger),
          F('NOTES', ftString, LEN_LONG),
          // STATUS L until this date (blank: until someone changes it)
          F('MOURNTO', ftDate),
          // a line printed under the household's name on cards, as typed
          F('INMEMORY', ftString, LEN_LONG)];
        Result.Indexes := [I('ID', 'ID', True)];
      end;
    tbPeople:
      begin
        Result.FileName := 'PEOPLE.DBF';
        Result.Caption := 'People';
        Result.Fields := [F('ID', ftInteger), F('HHID', ftInteger),
          F('FIRSTNAME', ftString, 60), F('LASTNAME', ftString, 60),
          F('HEBNAME', ftString, 80), F('ROLE', ftString, 1),
          F('EMAIL', ftString, 100), F('PHONE', ftString, 30)];
        Result.Indexes := [I('ID', 'ID', True)];
      end;
    tbAddresses:
      begin
        Result.FileName := 'ADDRESSES.DBF';
        Result.Caption := 'Addresses';
        Result.Fields := [F('ID', ftInteger), F('HHID', ftInteger),
          F('ADDRTYPE', ftString, 1), F('ADDR1', ftString, 100),
          F('ADDR2', ftString, 100), F('CITY', ftString, 60),
          F('STATE', ftString, 30), F('ZIP', ftString, 15),
          F('COUNTRY', ftString, 40), F('FROMMMDD', ftString, 4),
          F('TOMMDD', ftString, 4), F('FORBILL', ftBoolean),
          F('FORDELIV', ftBoolean),
          // map location (phase 4): degrees; GEOSTAT M exact match, A
          // approximate, T several candidates, N not found, H typed in by
          // hand, D demo; GEOKEY = AddressGeoKey of the address it was
          // found for, so an edited address shows as not yet located
          F('LAT', ftFloat), F('LON', ftFloat), F('GEOSTAT', ftString, 1),
          F('GEOKEY', ftString, 12)];
        Result.Indexes := [I('ID', 'ID', True)];
      end;
    tbGroups:
      begin
        Result.FileName := 'GROUPS.DBF';
        Result.Caption := 'Groups';
        Result.Fields := [F('ID', ftInteger), F('NAME', ftString, 80),
          F('KIND', ftString, 1), F('PRICE', ftFloat),
          F('ONEBASKET', ftBoolean), F('CANSEND', ftBoolean)];
        Result.Indexes := [I('ID', 'ID', True)];
      end;
    tbGrpMemb:
      begin
        Result.FileName := 'GRPMEMB.DBF';
        Result.Caption := 'Group members';
        Result.Fields := [F('GROUPID', ftInteger), F('HHID', ftInteger)];
        // No indexes: see the note on indexes below.
      end;
    tbOrders:
      begin
        Result.FileName := 'ORDERS.DBF';
        Result.Caption := 'Orders';
        Result.Fields := [F('ID', ftInteger), F('YEAR', ftInteger),
          F('SENDERID', ftInteger), F('SENDGRPID', ftInteger),
          F('RCPTHHID', ftInteger), F('RCPTGRPID', ftInteger),
          F('SOURCE', ftString, 1), F('STATUS', ftString, 1),
          F('PRICE', ftFloat), F('SHIPFEE', ftFloat),
          F('ENTERED', ftDateTime), F('ENTEREDBY', ftString, 30),
          F('SUBMITID', ftString, 30), F('LATE', ftBoolean)];
        Result.Indexes := [I('ID', 'ID', True)];
      end;
    tbPayments:
      begin
        Result.FileName := 'PAYMENTS.DBF';
        Result.Caption := 'Payments';
        Result.Fields := [F('ID', ftInteger), F('YEAR', ftInteger),
          F('HHID', ftInteger), F('AMOUNT', ftFloat), F('METHOD', ftString, 12),
          F('REF', ftString, 40), F('PAIDDATE', ftDate),
          F('NOTE', ftString, 100)];
        Result.Indexes := [I('ID', 'ID', True)];
      end;
    tbShipments:
      begin
        Result.FileName := 'SHIPMENTS.DBF';
        Result.Caption := 'Shipments';
        Result.Fields := [F('ID', ftInteger), F('YEAR', ftInteger),
          F('RCPTHHID', ftInteger), F('ADDRID', ftInteger),
          F('PAIDBY', ftInteger), F('FEE', ftFloat), F('SHIPPED', ftDate),
          F('TRACKING', ftString, 40)];
        Result.Indexes := [I('ID', 'ID', True)];
      end;
    tbNameKeys:
      begin
        Result.FileName := 'NAMEKEYS.DBF';
        Result.Caption := 'Search keys';
        Result.Fields := [F('HHID', ftInteger), F('KEYTYPE', ftString, 4),
          F('NAMEKEY', ftString, 40)];
        // No indexes: see the note on indexes below.
      end;
    tbNickname:
      begin
        Result.FileName := 'NICKNAME.DBF';
        Result.Caption := 'Nicknames';
        Result.Fields := [F('NAME', ftString, 40), F('EQUIV', ftString, 40)];
      end;
    tbBaskets:
      begin
        Result.FileName := 'BASKETS.DBF';
        Result.Caption := 'Basket types';
        Result.Fields := [F('ID', ftInteger), F('NAME', ftString, 60),
          F('SHIPPABLE', ftBoolean), F('NOTES', ftString, 100)];
        Result.Indexes := [I('ID', 'ID', True)];
      end;
    tbBomItems:
      begin
        Result.FileName := 'BOMITEMS.DBF';
        Result.Caption := 'Basket contents';
        Result.Fields := [F('BASKETID', ftInteger), F('ITEM', ftString, 80),
          F('UNITCOST', ftFloat), F('QTY', ftFloat)];
      end;
    tbChangeLog:
      begin
        Result.FileName := 'CHANGELOG.DBF';
        Result.Caption := 'Change log';
        Result.Fields := [F('WHEN', ftDateTime), F('WHO', ftString, 30),
          F('TBL', ftString, 10), F('RECID', ftInteger),
          F('CHANGE', ftString, LEN_LONG)];
      end;
    tbSettings:
      begin
        Result.FileName := 'SETTINGS.DBF';
        Result.Caption := 'Settings';
        Result.Fields := [F('YEAR', ftInteger), F('SKEY', ftString, 30),
          F('SVALUE', ftString, LEN_LONG)];
      end;
    tbImports:
      begin
        Result.FileName := 'IMPORTS.DBF';
        Result.Caption := 'Imported submissions';
        Result.Fields := [F('YEAR', ftInteger), F('SUBMITID', ftString, 30),
          F('RESPID', ftString, 30), F('HHID', ftInteger),
          F('SUBMITTED', ftDateTime), F('IMPORTED', ftDateTime),
          F('ACTION', ftString, 1), F('FILENAME', ftString, LEN_NAME)];
      end;
    tbCardLog:
      begin
        // One row per card printed as final (Cards tab), with a fingerprint
        // of what was on it, so corrected cards can be found and reprinted
        // and the master PDF can list them.
        Result.FileName := 'CARDLOG.DBF';
        Result.Caption := 'Cards printed';
        Result.Fields := [F('YEAR', ftInteger), F('CARDKEY', ftString, 12),
          F('PRINTED', ftDateTime), F('PRINTEDBY', ftString, 30),
          F('BATCH', ftInteger), F('FPRINT', ftString, 16),
          F('SENDERS', ftInteger), F('ROUTECODE', ftString, 16),
          F('RECIPIENT', ftString, LEN_NAME)];
      end;
  end;
end;

{ TAccessDbf }

constructor TAccessDbf.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FLockRetries := 3;
  FLockRetryDelayMS := 200;
  OnTranslate := @RawTranslate;
end;

procedure TAccessDbf.ClearRecordLock;
begin
  if FLockedRecNo = 0 then Exit;
  FLockedRecNo := 0;
  FLockReason := '';
  DoAccessChange;
end;

procedure TAccessDbf.DoAccessChange;
begin
  if Assigned(FOnAccessChange) then FOnAccessChange(Self);
end;

procedure TAccessDbf.DoAfterEdit;
begin
  if FLockedRecNo <> 0 then ClearRecordLock;
  inherited DoAfterEdit;
end;

procedure TAccessDbf.DoAfterScroll;
begin
  if (FLockedRecNo <> 0) and (PhysicalRecNo <> FLockedRecNo) then
  begin
    FLockedRecNo := 0;
    FLockReason := '';
  end;
  inherited DoAfterScroll;
end;

procedure TAccessDbf.DoBeforeDelete;
begin
  RequireWritable('delete this record');
  inherited DoBeforeDelete;
end;

procedure TAccessDbf.DoBeforeEdit;
begin
  RequireWritable('edit this record');
  inherited DoBeforeEdit;
end;

procedure TAccessDbf.DoBeforeInsert;
begin
  RequireWritable('add a record');
  inherited DoBeforeInsert;
end;

procedure TAccessDbf.InternalEdit;
var
  Attempt, LRecNo: Integer;
begin
  LRecNo := PhysicalRecNo;
  Attempt := 0;
  repeat
    try
      inherited InternalEdit;
      Exit;
    except
      on E: EDbfError do
      begin
        if E.Message <> STRING_RECORD_LOCKED then raise;
        if Attempt >= FLockRetries then
        begin
          FLockedRecNo := LRecNo;
          FLockReason := Format('Record %d of %s is being changed by another ' +
            'volunteer or program. Try again in a moment.', [LRecNo, TableName]);
          DoAccessChange;
          raise EDbfRecordLocked.Create(FLockReason);
        end;
      end;
    end;
    Inc(Attempt);
    Sleep(FLockRetryDelayMS);
  until False;
end;

function TAccessDbf.IsRecordLocked: Boolean;
begin
  Result := (FLockedRecNo <> 0) and Active and (PhysicalRecNo = FLockedRecNo);
end;

procedure TAccessDbf.MarkPhysicalReadOnly(const AReason: String);
begin
  FPhysicalReadOnly := True;
  FReadOnlyReason := AReason;
end;

function TAccessDbf.RawTranslate(Dbf: TDbf; Src, Dest: PChar; ToOem: Boolean): Integer;
begin
  // Copy unchanged; -1 tells TDbf to measure the result itself.
  if Src <> Dest then StrCopy(Dest, Src);
  Result := -1;
end;

procedure TAccessDbf.RequireWritable(const AOperation: String);
begin
  if FPhysicalReadOnly then
    raise EDbfReadOnly.CreateFmt('Cannot %s: %s is read-only because %s.',
      [AOperation, TableName, FReadOnlyReason]);
end;

function CheckDbfFileAccess(const AFileName: String; out AReason: String): TDbfFileAccess;
var
  H: THandle;
  WriteErr, ReadErr: Integer;
begin
  AReason := '';
  H := FileOpen(AFileName, fmOpenReadWrite or fmShareDenyNone);
  if H <> feInvalidHandle then
  begin
    FileClose(H);
    Exit(dfaWritable);
  end;
  WriteErr := GetLastOSError;
  H := FileOpen(AFileName, fmOpenRead or fmShareDenyNone);
  if H = feInvalidHandle then
  begin
    ReadErr := GetLastOSError;
    AReason := 'it cannot be read (' + SysErrorMessage(ReadErr) + ')';
    Exit(dfaUnopenable);
  end;
  FileClose(H);
  Result := dfaReadOnly;
  if not DirectoryIsWritable(ExtractFileDir(AFileName)) then
    AReason := 'its folder cannot be written to (read-only disc, share or ' +
      'folder permissions)'
  else
    AReason := 'it cannot be opened for writing (' + SysErrorMessage(WriteErr) + ')';
end;

end.
