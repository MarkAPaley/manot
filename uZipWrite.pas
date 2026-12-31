{ manot - uZipWrite.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

{ ==============================================================================
   uZipWrite

   A small zip writer for the yearly archive. FPC's TZipper cannot encrypt,
   and the office copy of the master PDF holds names, addresses, phone
   numbers and payments, so this writes zips itself:

   * Entries are deflated (paszlib's raw deflate), or stored when that is
     not smaller. Names are UTF-8 (general-purpose flag bit 11), so Hebrew
     file names survive.
   * With a password, every entry is encrypted with AES-256 in the WinZip
     "AE-2" format: PBKDF2-HMAC-SHA1 (1000 rounds) from a random 16-byte
     salt gives the AES key, an HMAC key and a 2-byte password check; the
     data is AES-CTR encrypted and followed by a 10-byte HMAC-SHA1
     authentication code. 7-Zip, WinZip, WinRAR, PeaZip, Keka, macOS's
     "Archive Utility" (recent versions) and Python's pyzipper open it.
     The weak old "ZipCrypto" scheme is deliberately not offered.

   Usage:
     Z := TZipWriter.Create(FileName);
     Z.Password := 'secret';        // optional
     Z.AddFile(CombinePath(Dir, 'ORDERS.DBF'), 'tables/ORDERS.DBF');
     Z.AddString('README.txt', '...');
     Z.Finish;                      // writes the central directory
     Z.Free;
============================================================================== }

unit uZipWrite;

{$mode objfpc}{$H+}
// Hash and cipher arithmetic wraps by design, and byte extraction relies on
// truncation: range and overflow checks stay off in this unit.
{$R-}{$Q-}

interface

uses
  Classes, SysUtils, uCrypt;

type
  TZipEntryInfo = record
    Name: String;
    CRC: cardinal;
    CompSize, UncompSize: cardinal;
    Method: word;        // 0 stored, 8 deflate, 99 AES (actual method in extra)
    RealMethod: word;
    Flags: word;
    DosTime, DosDate: word;
    Offset: cardinal;
    Extra: TBytesArray;
  end;

  { TZipWriter }

  TZipWriter = class
  private
    FEntries: array of TZipEntryInfo;
    FFinished: Boolean;
    FPassword: String;
    FStream: TFileStream;
    procedure AddData(const AName: String; const AData: TBytesArray;
      const ATime: TDateTime);
    procedure WriteDWord(d: cardinal);
    procedure WriteWord(w: word);

  public
    constructor Create(const AFileName: String);
    procedure AddFile(const ASourceFile, ANameInZip: String);
    procedure AddString(const ANameInZip, AContent: String);
    procedure Finish;
    destructor Destroy; override;
    property Password: String read FPassword write FPassword;
  end;

implementation

uses
  CRC, zstream, sha1, DateUtils, uMUtils;

const
  AES_ITERATIONS = 1000;
  AES_SALT_LEN = 16;   // AES-256
  AES_KEY_LEN = 32;
  AES_MAC_LEN = 10;

// AES-CTR as WinZip uses it: a 16-byte little-endian counter starting at 1.
procedure AESCTR(const K: TAES256Key; var AData: TBytesArray);
var
  Counter: QWord;
  Block: TAESBlock;
  i, j, n: Integer;
begin
  Counter := 1;
  i := 0;
  while i < Length(AData) do
  begin
    FillChar(Block, SizeOf(Block), 0);
    for j := 0 to 7 do Block[j] := byte(Counter shr (8 * j));
    AES256EncryptBlock(K, Block);
    n := Length(AData) - i;
    if n > 16 then n := 16;
    for j := 0 to n - 1 do AData[i + j] := AData[i + j] xor Block[j];
    Inc(i, n);
    Inc(Counter);
  end;
end;

procedure DateTimeToDos(const ADate: TDateTime; out ATime, ADay: word);
var
  y, m, d, h, n, s, ms: word;
begin
  DecodeDateTime(ADate, y, m, d, h, n, s, ms);
  if y < 1980 then
  begin
    y := 1980; m := 1; d := 1; h := 0; n := 0; s := 0;
  end;
  ATime := (h shl 11) or (n shl 5) or (s div 2);
  ADay := ((y - 1980) shl 9) or (m shl 5) or d;
end;

function Deflate(const AData: TBytesArray): TBytesArray;
var
  ms: TMemoryStream;
  MSOwner: specialize TOwned<TMemoryStream>;
  CS: TCompressionStream;
begin
  Result := nil;
  ms := MSOwner.Own(TMemoryStream.Create);
  CS := TCompressionStream.Create(clMax, ms, True);
  // raw deflate, no zlib header
  try
    if Length(AData) > 0 then CS.WriteBuffer(AData[0], Length(AData));
  finally
    CS.Free; // flushes
  end;
  SetLength(Result, ms.Size);
  if ms.Size > 0 then Move(ms.Memory^, Result[0], ms.Size);
end;

{ TZipWriter }

constructor TZipWriter.Create(const AFileName: String);
begin
  inherited Create;
  FStream := TFileStream.Create(AFileName, fmCreate);
  FEntries := nil;
  FFinished := False;
end;

procedure TZipWriter.AddData(const AName: String; const AData: TBytesArray;
  const ATime: TDateTime);
var
  E: TZipEntryInfo;
  Body, Deflated, Salt, Keys, PwdBytes: TBytesArray;
  AESKey: TAES256Key;
  Mac: TSHA1Digest;
  MacKey: TBytesArray;
  Name: String;
  K: Integer;
begin
  if FFinished then raise Exception.Create('The zip is already finished');
  Name := StringReplace(AName, '\', '/', [rfReplaceAll]);
  E.Name := Name;
  E.UncompSize := Length(AData);
  if Length(AData) > 0 then
    E.CRC := crc32(crc32(0, nil, 0), @AData[0], Length(AData))
  else
    E.CRC := 0;
  Deflated := Deflate(AData);
  if Length(Deflated) < Length(AData) then
  begin
    Body := Deflated;
    E.RealMethod := 8;
  end
  else
  begin
    Body := Copy(AData, 0, Length(AData));
    E.RealMethod := 0;
  end;
  E.Flags := 1 shl 11; // UTF-8 names
  DateTimeToDos(ATime, E.DosTime, E.DosDate);
  E.Extra := nil;

  if FPassword <> '' then
  begin
    E.Flags := E.Flags or 1;
    E.Method := 99;
    // AE-2: no CRC (the HMAC protects the data instead)
    E.CRC := 0;
    Salt := RandomBytes(AES_SALT_LEN);
    PwdBytes := StrToBytes(FPassword);
    Keys := PBKDF2SHA1(PwdBytes, Salt, AES_ITERATIONS, 2 * AES_KEY_LEN + 2);
    AES256ExpandKey(Copy(Keys, 0, AES_KEY_LEN), AESKey);
    AESCTR(AESKey, Body);
    MacKey := Copy(Keys, AES_KEY_LEN, AES_KEY_LEN);
    Mac := HMACSHA1Bytes(MacKey, Body);
    Deflated := nil;
    SetLength(Deflated, AES_SALT_LEN + 2 + Length(Body) + AES_MAC_LEN);
    Move(Salt[0], Deflated[0], AES_SALT_LEN);
    Deflated[AES_SALT_LEN] := Keys[2 * AES_KEY_LEN];
    Deflated[AES_SALT_LEN + 1] := Keys[2 * AES_KEY_LEN + 1];
    if Length(Body) > 0 then
      Move(Body[0], Deflated[AES_SALT_LEN + 2], Length(Body));
    Move(Mac, Deflated[AES_SALT_LEN + 2 + Length(Body)], AES_MAC_LEN);
    Body := Deflated;
    // Extra field 0x9901: version 2 (AE-2), vendor "AE", strength 3, method.
    SetLength(E.Extra, 11);
    E.Extra[0] := $01; E.Extra[1] := $99;
    E.Extra[2] := 7; E.Extra[3] := 0;
    E.Extra[4] := 2; E.Extra[5] := 0;
    E.Extra[6] := Ord('A'); E.Extra[7] := Ord('E');
    E.Extra[8] := 3;
    E.Extra[9] := byte(E.RealMethod); E.Extra[10] := 0;
    for K := 0 to High(Keys) do Keys[K] := 0;
  end
  else
    E.Method := E.RealMethod;
  E.CompSize := Length(Body);
  E.Offset := FStream.Position;

  WriteDWord($04034b50);
  if FPassword <> '' then WriteWord(51) else WriteWord(20);
  WriteWord(E.Flags);
  WriteWord(E.Method);
  WriteWord(E.DosTime);
  WriteWord(E.DosDate);
  WriteDWord(E.CRC);
  WriteDWord(E.CompSize);
  WriteDWord(E.UncompSize);
  WriteWord(Length(Name));
  WriteWord(Length(E.Extra));
  if Name <> '' then FStream.WriteBuffer(Name[1], Length(Name));
  if Length(E.Extra) > 0 then FStream.WriteBuffer(E.Extra[0], Length(E.Extra));
  if Length(Body) > 0 then FStream.WriteBuffer(Body[0], Length(Body));

  K := Length(FEntries);
  SetLength(FEntries, K + 1);
  FEntries[K] := E;
end;

procedure TZipWriter.AddFile(const ASourceFile, ANameInZip: String);
var
  FS: TFileStream;
  Data: TBytesArray;
  Age: TDateTime;
begin
  Data := nil;
  FS := TFileStream.Create(ASourceFile, fmOpenRead or fmShareDenyNone);
  try
    SetLength(Data, FS.Size);
    if FS.Size > 0 then FS.ReadBuffer(Data[0], FS.Size);
  finally
    FS.Free;
  end;
  if not FileAge(ASourceFile, Age) then Age := Now;
  AddData(ANameInZip, Data, Age);
end;

procedure TZipWriter.AddString(const ANameInZip, AContent: String);
begin
  AddData(ANameInZip, StrToBytes(AContent), Now);
end;

procedure TZipWriter.Finish;
var
  CDStart, CDSize: cardinal;
  K: Integer;
  E: TZipEntryInfo;
  NeedVer: word;
begin
  if FFinished then Exit;
  CDStart := FStream.Position;
  for K := 0 to High(FEntries) do
  begin
    E := FEntries[K];
    if E.Method = 99 then NeedVer := 51 else NeedVer := 20;
    WriteDWord($02014b50);
    WriteWord(63);        // made by: zip spec 6.3, MS-DOS attributes
    WriteWord(NeedVer);
    WriteWord(E.Flags);
    WriteWord(E.Method);
    WriteWord(E.DosTime);
    WriteWord(E.DosDate);
    WriteDWord(E.CRC);
    WriteDWord(E.CompSize);
    WriteDWord(E.UncompSize);
    WriteWord(Length(E.Name));
    WriteWord(Length(E.Extra));
    WriteWord(0);         // comment
    WriteWord(0);         // disk
    WriteWord(0);         // internal attributes
    WriteDWord(0);        // external attributes
    WriteDWord(E.Offset);
    if E.Name <> '' then FStream.WriteBuffer(E.Name[1], Length(E.Name));
    if Length(E.Extra) > 0 then
      FStream.WriteBuffer(E.Extra[0], Length(E.Extra));
  end;
  CDSize := FStream.Position - CDStart;
  WriteDWord($06054b50);
  WriteWord(0);
  WriteWord(0);
  WriteWord(Length(FEntries));
  WriteWord(Length(FEntries));
  WriteDWord(CDSize);
  WriteDWord(CDStart);
  WriteWord(0);
  FFinished := True;
end;

procedure TZipWriter.WriteDWord(d: cardinal);
var
  b: array[0..3] of byte;
begin
  b[0] := byte(d);
  b[1] := byte(d shr 8);
  b[2] := byte(d shr 16);
  b[3] := byte(d shr 24);
  FStream.WriteBuffer(b, 4);
end;

procedure TZipWriter.WriteWord(w: word);
var
  b: array[0..1] of byte;
begin
  b[0] := byte(w);
  b[1] := byte(w shr 8);
  FStream.WriteBuffer(b, 2);
end;

destructor TZipWriter.Destroy;
begin
  if not FFinished then try
    Finish;
  except
    // a half-written zip is better than an exception in a destructor
  end;
  FStream.Free;
  inherited Destroy;
end;

end.
