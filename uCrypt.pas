{ manot - uCrypt.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

{ ==============================================================================
   uCrypt

   The little cryptography the yearly archive needs, written out because
   FPC 3.2.2's own packages stop at SHA-1 and MD5:

   * SHA-256 (FIPS 180-4), for the checksums stored in SETTINGS and printed
     in the master PDF, so a later reader can tell the archive is the one
     the committee made.
   * AES-256 encryption of one block (FIPS 197). Only the forward cipher is
     needed: WinZip's AES zip format runs AES in counter mode.
   * HMAC-SHA1 and PBKDF2-HMAC-SHA1 (RFC 2104 / RFC 8018), which the WinZip
     AES format uses to turn the password into keys.
   * Secure random bytes (/dev/urandom, or RtlGenRandom on Windows) for the
     salt.

   All of it is checked against published test vectors in
   tests/manottest.lpr.
============================================================================== }

unit uCrypt;

{$mode objfpc}{$H+}
// Hash and cipher arithmetic wraps by design, and byte extraction relies on
// truncation: range and overflow checks stay off in this unit.
{$R-}{$Q-}

interface

uses
  Classes, SysUtils, sha1;

type
  TSHA256Digest = array[0..31] of byte;

  TSHA256Context = record
    State: array[0..7] of cardinal;
    Buffer: array[0..63] of byte;
    BufLen: Integer;
    Length: QWord; // bytes so far
  end;

  TAESBlock = array[0..15] of byte;

  TAES256Key = record
    RoundKey: array[0..239] of byte; // 15 round keys x 16 bytes
  end;

  TBytesArray = array of byte;

procedure SHA256Init(out ctx: TSHA256Context);
procedure SHA256Update(var ctx: TSHA256Context; const Buf; BufLen: PtrUInt);
procedure SHA256Final(var ctx: TSHA256Context; out Digest: TSHA256Digest);
function SHA256String(const S: String): TSHA256Digest;
function SHA256File(const AFileName: String): TSHA256Digest;
function SHA256Hex(const D: TSHA256Digest): String;
function SHA256FileHex(const AFileName: String): String;

procedure AES256ExpandKey(const AKey: array of byte; out K: TAES256Key);
procedure AES256EncryptBlock(const K: TAES256Key; var B: TAESBlock);

function HMACSHA1Bytes(const AKey, AMessage: TBytesArray): TSHA1Digest;
// PBKDF2 with HMAC-SHA1, ALen output bytes.
function PBKDF2SHA1(const APassword, ASalt: TBytesArray;
  AIterations, ALen: Integer): TBytesArray;

function StrToBytes(const S: String): TBytesArray;
function RandomBytes(ACount: Integer): TBytesArray;

implementation

uses
  uMUtils;

{$IFDEF WINDOWS}
function RtlGenRandom(RandomBuffer: Pointer;
  RandomBufferLength: longword): bytebool;
  stdcall; external 'advapi32.dll' name 'SystemFunction036';
{$ENDIF}

{ ---------------------------------------------------------------------------
  SHA-256
  --------------------------------------------------------------------------- }

const
  K256: array[0..63] of cardinal = (
    $428a2f98, $71374491, $b5c0fbcf, $e9b5dba5, $3956c25b,
    $59f111f1, $923f82a4, $ab1c5ed5,
    $d807aa98, $12835b01, $243185be, $550c7dc3, $72be5d74,
    $80deb1fe, $9bdc06a7, $c19bf174,
    $e49b69c1, $efbe4786, $0fc19dc6, $240ca1cc, $2de92c6f,
    $4a7484aa, $5cb0a9dc, $76f988da,
    $983e5152, $a831c66d, $b00327c8, $bf597fc7, $c6e00bf3,
    $d5a79147, $06ca6351, $14292967,
    $27b70a85, $2e1b2138, $4d2c6dfc, $53380d13, $650a7354,
    $766a0abb, $81c2c92e, $92722c85,
    $a2bfe8a1, $a81a664b, $c24b8b70, $c76c51a3, $d192e819,
    $d6990624, $f40e3585, $106aa070,
    $19a4c116, $1e376c08, $2748774c, $34b0bcb5, $391c0cb3,
    $4ed8aa4a, $5b9cca4f, $682e6ff3,
    $748f82ee, $78a5636f, $84c87814, $8cc70208, $90befffa,
    $a4506ceb, $bef9a3f7, $c67178f2);

{$PUSH}{$R-}{$Q-}
function ROR32(x: cardinal; n: byte): cardinal; inline;
begin
  Result := (x shr n) or (x shl (32 - n));
end;

procedure SHA256Block(var ctx: TSHA256Context; const P: pbyte);
var
  W: array[0..63] of cardinal;
  a, B, c, D, e, f, g, h, t1, t2, s0, s1: cardinal;
  i: Integer;
begin
  for i := 0 to 15 do W[i] :=
      (cardinal(P[i * 4]) shl 24) or (cardinal(P[i * 4 + 1]) shl 16) or
      (cardinal(P[i * 4 + 2]) shl 8) or cardinal(P[i * 4 + 3]);
  for i := 16 to 63 do
  begin
    s0 := ROR32(W[i - 15], 7) xor ROR32(W[i - 15], 18) xor (W[i - 15] shr 3);
    s1 := ROR32(W[i - 2], 17) xor ROR32(W[i - 2], 19) xor (W[i - 2] shr 10);
    W[i] := W[i - 16] + s0 + W[i - 7] + s1;
  end;
  a := ctx.State[0]; B := ctx.State[1]; c := ctx.State[2]; D := ctx.State[3];
  e := ctx.State[4]; f := ctx.State[5]; g := ctx.State[6]; h := ctx.State[7];
  for i := 0 to 63 do
  begin
    s1 := ROR32(e, 6) xor ROR32(e, 11) xor ROR32(e, 25);
    t1 := h + s1 + ((e and f) xor ((not e) and g)) + K256[i] + W[i];
    s0 := ROR32(a, 2) xor ROR32(a, 13) xor ROR32(a, 22);
    t2 := s0 + ((a and B) xor (a and c) xor (B and c));
    h := g; g := f; f := e; e := D + t1;
    D := c; c := B; B := a; a := t1 + t2;
  end;
  Inc(ctx.State[0], a); Inc(ctx.State[1], B); Inc(ctx.State[2], c);
  Inc(ctx.State[3], D);
  Inc(ctx.State[4], e); Inc(ctx.State[5], f); Inc(ctx.State[6], g);
  Inc(ctx.State[7], h);
end;
{$POP}

function SHA256File(const AFileName: String): TSHA256Digest;
var
  ctx: TSHA256Context;
  FS: TFileStream;
  FSOwner: specialize TOwned<TFileStream>;
  Buf: array[0..65535] of byte;
  n: Integer;
begin
  SHA256Init(ctx);
  FS := FSOwner.Own(TFileStream.Create(AFileName, fmOpenRead or
    fmShareDenyNone));
  repeat
    n := FS.Read(Buf, SizeOf(Buf));
    if n > 0 then SHA256Update(ctx, Buf, n);
  until n <= 0;
  SHA256Final(ctx, Result);
end;

function SHA256FileHex(const AFileName: String): String;
begin
  Result := SHA256Hex(SHA256File(AFileName));
end;

procedure SHA256Final(var ctx: TSHA256Context; out Digest: TSHA256Digest);
var
  Bits: QWord;
  i: Integer;
begin
  Bits := ctx.Length * 8;
  ctx.Buffer[ctx.BufLen] := $80;
  Inc(ctx.BufLen);
  if ctx.BufLen > 56 then
  begin
    FillChar(ctx.Buffer[ctx.BufLen], 64 - ctx.BufLen, 0);
    SHA256Block(ctx, @ctx.Buffer[0]);
    ctx.BufLen := 0;
  end;
  FillChar(ctx.Buffer[ctx.BufLen], 56 - ctx.BufLen, 0);
  for i := 0 to 7 do ctx.Buffer[56 + i] := byte(Bits shr (56 - 8 * i));
  SHA256Block(ctx, @ctx.Buffer[0]);
  for i := 0 to 7 do
  begin
    Digest[i * 4] := byte(ctx.State[i] shr 24);
    Digest[i * 4 + 1] := byte(ctx.State[i] shr 16);
    Digest[i * 4 + 2] := byte(ctx.State[i] shr 8);
    Digest[i * 4 + 3] := byte(ctx.State[i]);
  end;
end;

function SHA256Hex(const D: TSHA256Digest): String;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to 31 do Result := Result + LowerCase(IntToHex(D[i], 2));
end;

procedure SHA256Init(out ctx: TSHA256Context);
begin
  ctx.State[0] := $6a09e667; ctx.State[1] := $bb67ae85;
  ctx.State[2] := $3c6ef372; ctx.State[3] := $a54ff53a;
  ctx.State[4] := $510e527f; ctx.State[5] := $9b05688c;
  ctx.State[6] := $1f83d9ab; ctx.State[7] := $5be0cd19;
  FillChar(ctx.Buffer, SizeOf(ctx.Buffer), 0);
  ctx.BufLen := 0;
  ctx.Length := 0;
end;

function SHA256String(const S: String): TSHA256Digest;
var
  ctx: TSHA256Context;
begin
  SHA256Init(ctx);
  if S <> '' then SHA256Update(ctx, S[1], Length(S));
  SHA256Final(ctx, Result);
end;

procedure SHA256Update(var ctx: TSHA256Context; const Buf; BufLen: PtrUInt);
var
  P: pbyte;
  n: PtrUInt;
begin
  P := @Buf;
  Inc(ctx.Length, BufLen);
  while BufLen > 0 do
  begin
    if (ctx.BufLen = 0) and (BufLen >= 64) then
    begin
      SHA256Block(ctx, P);
      Inc(P, 64);
      Dec(BufLen, 64);
      Continue;
    end;
    n := 64 - ctx.BufLen;
    if n > BufLen then n := BufLen;
    Move(P^, ctx.Buffer[ctx.BufLen], n);
    Inc(ctx.BufLen, n);
    Inc(P, n);
    Dec(BufLen, n);
    if ctx.BufLen = 64 then
    begin
      SHA256Block(ctx, @ctx.Buffer[0]);
      ctx.BufLen := 0;
    end;
  end;
end;

{ ---------------------------------------------------------------------------
  AES-256 (encryption direction only)
  --------------------------------------------------------------------------- }

const
  SBOX: array[0..255] of byte = (
    $63, $7c, $77, $7b, $f2, $6b, $6f, $c5, $30, $01, $67, $2b,
    $fe, $d7, $ab, $76,
    $ca, $82, $c9, $7d, $fa, $59, $47, $f0, $ad, $d4, $a2, $af,
    $9c, $a4, $72, $c0,
    $b7, $fd, $93, $26, $36, $3f, $f7, $cc, $34, $a5, $e5, $f1,
    $71, $d8, $31, $15,
    $04, $c7, $23, $c3, $18, $96, $05, $9a, $07, $12, $80, $e2,
    $eb, $27, $b2, $75,
    $09, $83, $2c, $1a, $1b, $6e, $5a, $a0, $52, $3b, $d6, $b3,
    $29, $e3, $2f, $84,
    $53, $d1, $00, $ed, $20, $fc, $b1, $5b, $6a, $cb, $be, $39,
    $4a, $4c, $58, $cf,
    $d0, $ef, $aa, $fb, $43, $4d, $33, $85, $45, $f9, $02, $7f,
    $50, $3c, $9f, $a8,
    $51, $a3, $40, $8f, $92, $9d, $38, $f5, $bc, $b6, $da, $21,
    $10, $ff, $f3, $d2,
    $cd, $0c, $13, $ec, $5f, $97, $44, $17, $c4, $a7, $7e, $3d,
    $64, $5d, $19, $73,
    $60, $81, $4f, $dc, $22, $2a, $90, $88, $46, $ee, $b8, $14,
    $de, $5e, $0b, $db,
    $e0, $32, $3a, $0a, $49, $06, $24, $5c, $c2, $d3, $ac, $62,
    $91, $95, $e4, $79,
    $e7, $c8, $37, $6d, $8d, $d5, $4e, $a9, $6c, $56, $f4, $ea,
    $65, $7a, $ae, $08,
    $ba, $78, $25, $2e, $1c, $a6, $b4, $c6, $e8, $dd, $74, $1f,
    $4b, $bd, $8b, $8a,
    $70, $3e, $b5, $66, $48, $03, $f6, $0e, $61, $35, $57, $b9,
    $86, $c1, $1d, $9e,
    $e1, $f8, $98, $11, $69, $d9, $8e, $94, $9b, $1e, $87, $e9,
    $ce, $55, $28, $df,
    $8c, $a1, $89, $0d, $bf, $e6, $42, $68, $41, $99, $2d, $0f,
    $b0, $54, $bb, $16);

  RCON: array[1..7] of byte = ($01, $02, $04, $08, $10, $20, $40);

procedure AES256ExpandKey(const AKey: array of byte; out K: TAES256Key);
var
  i: Integer;
  t: array[0..3] of byte;
  tmp: byte;
begin
  if Length(AKey) <> 32 then
    raise Exception.Create('AES-256 needs a 32-byte key');
  for i := 0 to 31 do K.RoundKey[i] := AKey[i];
  // 60 words of 4 bytes; word i depends on words i-1 and i-8.
  for i := 8 to 59 do
  begin
    t[0] := K.RoundKey[(i - 1) * 4];
    t[1] := K.RoundKey[(i - 1) * 4 + 1];
    t[2] := K.RoundKey[(i - 1) * 4 + 2];
    t[3] := K.RoundKey[(i - 1) * 4 + 3];
    if i mod 8 = 0 then
    begin
      tmp := t[0];
      t[0] := SBOX[t[1]] xor RCON[i div 8];
      t[1] := SBOX[t[2]];
      t[2] := SBOX[t[3]];
      t[3] := SBOX[tmp];
    end
    else if i mod 8 = 4 then
    begin
      t[0] := SBOX[t[0]];
      t[1] := SBOX[t[1]];
      t[2] := SBOX[t[2]];
      t[3] := SBOX[t[3]];
    end;
    K.RoundKey[i * 4] := K.RoundKey[(i - 8) * 4] xor t[0];
    K.RoundKey[i * 4 + 1] := K.RoundKey[(i - 8) * 4 + 1] xor t[1];
    K.RoundKey[i * 4 + 2] := K.RoundKey[(i - 8) * 4 + 2] xor t[2];
    K.RoundKey[i * 4 + 3] := K.RoundKey[(i - 8) * 4 + 3] xor t[3];
  end;
end;

{ ---------------------------------------------------------------------------
  HMAC-SHA1 and PBKDF2
  --------------------------------------------------------------------------- }

function HMACSHA1Bytes(const AKey, AMessage: TBytesArray): TSHA1Digest;
var
  Key: array[0..63] of byte;
  Pad: array[0..63] of byte;
  ctx: TSHA1Context;
  Inner: TSHA1Digest;
  i: Integer;
begin
  FillChar(Key, SizeOf(Key), 0);
  if Length(AKey) > 64 then
  begin
    Inner := SHA1Buffer(AKey[0], Length(AKey));
    Move(Inner, Key, 20);
  end
  else if Length(AKey) > 0 then Move(AKey[0], Key, Length(AKey));
  for i := 0 to 63 do Pad[i] := Key[i] xor $36;
  SHA1Init(ctx);
  SHA1Update(ctx, Pad, 64);
  if Length(AMessage) > 0 then SHA1Update(ctx, AMessage[0], Length(AMessage));
  SHA1Final(ctx, Inner);
  for i := 0 to 63 do Pad[i] := Key[i] xor $5c;
  SHA1Init(ctx);
  SHA1Update(ctx, Pad, 64);
  SHA1Update(ctx, Inner, 20);
  SHA1Final(ctx, Result);
end;

function PBKDF2SHA1(const APassword, ASalt: TBytesArray;
  AIterations, ALen: Integer): TBytesArray;
var
  BlockNo, i, j, n, Pos: Integer;
  Msg: TBytesArray;
  U, t: TSHA1Digest;
begin
  Result := nil;
  SetLength(Result, ALen);
  Pos := 0;
  BlockNo := 1;
  while Pos < ALen do
  begin
    Msg := nil;
    SetLength(Msg, Length(ASalt) + 4);
    if Length(ASalt) > 0 then Move(ASalt[0], Msg[0], Length(ASalt));
    Msg[Length(ASalt)] := byte(BlockNo shr 24);
    Msg[Length(ASalt) + 1] := byte(BlockNo shr 16);
    Msg[Length(ASalt) + 2] := byte(BlockNo shr 8);
    Msg[Length(ASalt) + 3] := byte(BlockNo);
    U := HMACSHA1Bytes(APassword, Msg);
    t := U;
    SetLength(Msg, 20);
    for i := 2 to AIterations do
    begin
      Move(U, Msg[0], 20);
      U := HMACSHA1Bytes(APassword, Msg);
      for j := 0 to 19 do t[j] := t[j] xor U[j];
    end;
    n := ALen - Pos;
    if n > 20 then n := 20;
    Move(t, Result[Pos], n);
    Inc(Pos, n);
    Inc(BlockNo);
  end;
end;

function RandomBytes(ACount: Integer): TBytesArray;
  {$IFNDEF WINDOWS}
var
  FS: TFileStream;
  i: Integer;
  {$ENDIF}
begin
  Result := nil;
  SetLength(Result, ACount);
  if ACount = 0 then Exit;
  {$IFDEF WINDOWS}
  if not RtlGenRandom(@Result[0], ACount) then
    raise Exception.Create('The system could not supply random numbers');
  {$ELSE}
  try
    FS := TFileStream.Create('/dev/urandom', fmOpenRead or fmShareDenyNone);
    try
      FS.ReadBuffer(Result[0], ACount);
    finally
      FS.Free;
    end;
  except
    // Extremely unlikely on Linux; fall back to the RTL generator, which is
    // still unique per run though not cryptographic.
    Randomize;
    for i := 0 to ACount - 1 do Result[i] := Byte(Random(256));
  end;
  {$ENDIF}
end;

function StrToBytes(const S: String): TBytesArray;
begin
  Result := nil;
  SetLength(Result, Length(S));
  if S <> '' then Move(S[1], Result[0], Length(S));
end;

function XTime(B: byte): byte; inline;
begin
  if (B and $80) <> 0 then Result := byte((B shl 1) xor $1b)
  else
    Result := byte(B shl 1);
end;

procedure AES256EncryptBlock(const K: TAES256Key; var B: TAESBlock);
var
  round, i, c: Integer;
  t: TAESBlock;
  a0, a1, a2, a3, all: byte;
begin
  for i := 0 to 15 do B[i] := B[i] xor K.RoundKey[i];
  for round := 1 to 14 do
  begin
    // SubBytes + ShiftRows (state is column-major: B[col*4 + row])
    for c := 0 to 3 do for i := 0 to 3 do
        t[c * 4 + i] := SBOX[B[((c + i) mod 4) * 4 + i]];
    // MixColumns, except in the last round
    if round < 14 then for c := 0 to 3 do
      begin
        a0 := t[c * 4]; a1 := t[c * 4 + 1]; a2 := t[c * 4 + 2];
        a3 := t[c * 4 + 3];
        all := a0 xor a1 xor a2 xor a3;
        t[c * 4] := a0 xor all xor XTime(a0 xor a1);
        t[c * 4 + 1] := a1 xor all xor XTime(a1 xor a2);
        t[c * 4 + 2] := a2 xor all xor XTime(a2 xor a3);
        t[c * 4 + 3] := a3 xor all xor XTime(a3 xor a0);
      end;
    for i := 0 to 15 do B[i] := t[i] xor K.RoundKey[round * 16 + i];
  end;
end;

end.
