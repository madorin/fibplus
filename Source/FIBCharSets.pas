{***************************************************************}
{ FIBPlus - component library for direct access to Firebird and }
{ InterBase databases                                           }
{                                                               }
{  Text of a character set to string and back, through the      }
{  code page of the character set.                              }
{                                                               }
{  Please see the file License.txt for full license information }
{***************************************************************}

unit FIBCharSets;

interface

{$I FIBPlus.inc}

uses
  FIBPlatforms;

const
  FIBCodePageSystem = 0;
  FIBCodePageUTF8 = 65001;

type
  // A character of a value that its code page lacks: an error, the closest character
  // (else '?'), always '?'. Before Delphi 2009 not used
  TFIBUnsupportedChars = (ucRaise, ucReplaceSimilar, ucReplace);

// FIBCodePageSystem for NONE, OCTETS and unknown IDs
function FirebirdCharSetCodePage(CharSetID: Integer): Word;
// '' for an unknown ID
function FirebirdCharSetName(CharSetID: Integer): string;

// Before Delphi 2009 only UTF-8 is converted
function DecodeString(Buffer: PAnsiChar; Length: Integer; CodePage: Word): string; overload;
function DecodeString(const Bytes: FIBByteString; CodePage: Word): string; overload;
// Text the server takes from its system: UTF-8 when the bytes are valid UTF-8 (Linux,
// Firebird 3+ names), else the system code page (Windows servers)
function DecodeServerText(Buffer: PAnsiChar; Length: Integer): string;
// False when CodePage lacks a character of S, only with ucRaise. Bytes are not tagged with
// CodePage: concatenating tagged AnsiStrings converts them
function TryEncodeString(const S: string; CodePage: Word; UnsupportedChars: TFIBUnsupportedChars;
  out Bytes: FIBByteString): Boolean;
// Names (Unicode Delphi) the first character of S that CodePage lacks; Name says where S goes
procedure UnsupportedCharError(const Name, S: string; CodePage: Word);
// TryEncodeString that raises, for names
function EncodeString(const S: string; CodePage: Word): FIBByteString;
// Statement text: a character CodePage lacks becomes its closest one or '?', instead of
// failing the statement for a literal or a comment
function EncodeSQLText(const S: string; CodePage: Word): FIBByteString;
// Bytes of S in CodePage, without the transliteration check of EncodeString
function EncodedLength(const S: string; CodePage: Word): Integer;
// Length of the first MaxChars characters of S; a surrogate pair is one character
// (before Delphi 2009 a character is a byte)
function LengthOfChars(const S: string; MaxChars: Integer): Integer;
function IsCodePageAvailable(CodePage: Word): Boolean;
// Before Delphi 2009 UTF-8 without the loss of DecodeString
function DecodeWideString(const Bytes: FIBByteString; CodePage: Word): WideString;
{$IFDEF D2009+}
procedure SetStringCodePage(var S: RawByteString; CodePage: Word);
function IsSystemCodePage(CodePage: Word): Boolean;
{$ENDIF}

implementation

uses
  SysUtils, fib, FIBConsts
{$IFNDEF D_XE}, Windows{$ENDIF};

type
  TFirebirdCharSet = record
    Name: string;
    CodePage: Word;
  end;

const
  // By RDB$CHARACTER_SET_ID. ISO8859_1/9 as 1252/1254 (printable characters instead of the C1
  // controls), ASCII as the system code page, CYRL is CP1251
  FirebirdCharSets: array [0 .. 69] of TFirebirdCharSet = (
    (Name: 'NONE'; CodePage: FIBCodePageSystem), // 0
    (Name: 'OCTETS'; CodePage: FIBCodePageSystem),
    (Name: 'ASCII'; CodePage: FIBCodePageSystem),
    (Name: 'UNICODE_FSS'; CodePage: FIBCodePageUTF8),
    (Name: 'UTF8'; CodePage: FIBCodePageUTF8),
    (Name: 'SJIS_0208'; CodePage: 932),
    (Name: 'EUCJ_0208'; CodePage: 20932),
    (Name: ''; CodePage: FIBCodePageSystem),
    (Name: ''; CodePage: FIBCodePageSystem),
    (Name: 'DOS737'; CodePage: 737),
    (Name: 'DOS437'; CodePage: 437), // 10
    (Name: 'DOS850'; CodePage: 850),
    (Name: 'DOS865'; CodePage: 865),
    (Name: 'DOS860'; CodePage: 860),
    (Name: 'DOS863'; CodePage: 863),
    (Name: 'DOS775'; CodePage: 775),
    (Name: 'DOS858'; CodePage: 858),
    (Name: 'DOS862'; CodePage: 862),
    (Name: 'DOS864'; CodePage: 864),
    (Name: 'NEXT'; CodePage: FIBCodePageSystem),
    (Name: ''; CodePage: FIBCodePageSystem), // 20
    (Name: 'ISO8859_1'; CodePage: 1252),
    (Name: 'ISO8859_2'; CodePage: 28592),
    (Name: 'ISO8859_3'; CodePage: 28593),
    (Name: ''; CodePage: FIBCodePageSystem),
    (Name: ''; CodePage: FIBCodePageSystem),
    (Name: ''; CodePage: FIBCodePageSystem),
    (Name: ''; CodePage: FIBCodePageSystem),
    (Name: ''; CodePage: FIBCodePageSystem),
    (Name: ''; CodePage: FIBCodePageSystem),
    (Name: ''; CodePage: FIBCodePageSystem), // 30
    (Name: ''; CodePage: FIBCodePageSystem),
    (Name: ''; CodePage: FIBCodePageSystem),
    (Name: ''; CodePage: FIBCodePageSystem),
    (Name: 'ISO8859_4'; CodePage: 28594),
    (Name: 'ISO8859_5'; CodePage: 28595),
    (Name: 'ISO8859_6'; CodePage: 28596),
    (Name: 'ISO8859_7'; CodePage: 28597),
    (Name: 'ISO8859_8'; CodePage: 28598),
    (Name: 'ISO8859_9'; CodePage: 1254),
    (Name: 'ISO8859_13'; CodePage: 28603), // 40
    (Name: ''; CodePage: FIBCodePageSystem),
    (Name: ''; CodePage: FIBCodePageSystem),
    (Name: ''; CodePage: FIBCodePageSystem),
    (Name: 'KSC_5601'; CodePage: 949),
    (Name: 'DOS852'; CodePage: 852),
    (Name: 'DOS857'; CodePage: 857),
    (Name: 'DOS861'; CodePage: 861),
    (Name: 'DOS866'; CodePage: 866),
    (Name: 'DOS869'; CodePage: 869),
    (Name: 'CYRL'; CodePage: 1251), // 50
    (Name: 'WIN1250'; CodePage: 1250),
    (Name: 'WIN1251'; CodePage: 1251),
    (Name: 'WIN1252'; CodePage: 1252),
    (Name: 'WIN1253'; CodePage: 1253),
    (Name: 'WIN1254'; CodePage: 1254),
    (Name: 'BIG_5'; CodePage: 950),
    (Name: 'GB_2312'; CodePage: 936),
    (Name: 'WIN1255'; CodePage: 1255),
    (Name: 'WIN1256'; CodePage: 1256),
    (Name: 'WIN1257'; CodePage: 1257), // 60
    (Name: ''; CodePage: FIBCodePageSystem),
    (Name: ''; CodePage: FIBCodePageSystem),
    (Name: 'KOI8R'; CodePage: 20866),
    (Name: 'KOI8U'; CodePage: 21866),
    (Name: 'WIN1258'; CodePage: 1258),
    (Name: 'TIS620'; CodePage: 874),
    (Name: 'GBK'; CodePage: 936),
    (Name: 'CP943C'; CodePage: 932),
    (Name: 'GB18030'; CodePage: 54936));

function FirebirdCharSetCodePage(CharSetID: Integer): Word;
begin
  if (CharSetID >= Low(FirebirdCharSets)) and (CharSetID <= High(FirebirdCharSets)) then
    Result := FirebirdCharSets[CharSetID].CodePage
  else
    Result := FIBCodePageSystem;
end;

function FirebirdCharSetName(CharSetID: Integer): string;
begin
  if (CharSetID >= Low(FirebirdCharSets)) and (CharSetID <= High(FirebirdCharSets)) then
    Result := FirebirdCharSets[CharSetID].Name
  else
    Result := '';
end;

{$IFDEF D2009+}

const
  MB_ERR_INVALID_CHARS = 8;
  WC_NO_BEST_FIT_CHARS = $400;
  GB18030CodePage = 54936;

procedure CodePageError(CodePage: Word);
begin
  FIBErrorEx(SCodePageNotAvailable, [CodePage]);
end;

function ActualCodePage(CodePage: Word): Word;
begin
  if CodePage = FIBCodePageSystem then
    Result := DefaultSystemCodePage
  else
    Result := CodePage;
end;

procedure SetStringCodePage(var S: RawByteString; CodePage: Word);
begin
  SetCodePage(S, ActualCodePage(CodePage), False);
end;

function IsSystemCodePage(CodePage: Word): Boolean;
begin
  Result := ActualCodePage(CodePage) = DefaultSystemCodePage;
end;

function ToUnicode(CodePage: Word; Flags: Cardinal; Buffer: PAnsiChar; Length: Integer; Dest: PWideChar;
  DestLength: Integer): Integer;
begin
{$IFDEF D_XE}
  Result := UnicodeFromLocaleChars(CodePage, Flags, Buffer, Length, Dest, DestLength);
{$ELSE}
  Result := MultiByteToWideChar(CodePage, Flags, Buffer, Length, Dest, DestLength);
{$ENDIF}
end;

function FromUnicode(CodePage: Word; Source: PWideChar; Length: Integer; Dest: PAnsiChar; DestLength: Integer;
  UsedDefault: PLongBool; BestFit: Boolean = False): Integer;
var
  Flags: Cardinal;
begin
  // UTF-8 and GB18030 accept no flags; no best fit for values: U+0219 must not become 's'
  if (CodePage = FIBCodePageUTF8) or (CodePage = GB18030CodePage) then
  begin
    Flags := 0;
    UsedDefault := nil;
  end
  else if BestFit then
    Flags := 0
  else
    Flags := WC_NO_BEST_FIT_CHARS;
{$IFDEF D_XE}
  Result := LocaleCharsFromUnicode(CodePage, Flags, Source, Length, Dest, DestLength, nil, UsedDefault);
{$ELSE}
  Result := WideCharToMultiByte(CodePage, Flags, Source, Length, Dest, DestLength, nil, UsedDefault);
{$ENDIF}
end;

function DecodeString(Buffer: PAnsiChar; Length: Integer; CodePage: Word): string;
var
  L: Integer;
begin
  Result := '';
  if Length <= 0 then
    Exit;
  CodePage := ActualCodePage(CodePage);
  // never more UTF-16 units than bytes
  SetLength(Result, Length);
  L := ToUnicode(CodePage, 0, Buffer, Length, PWideChar(Result), Length);
  if L = 0 then
    CodePageError(CodePage);
  SetLength(Result, L);
end;

function TryEncodeString(const S: string; CodePage: Word; UnsupportedChars: TFIBUnsupportedChars;
  out Bytes: FIBByteString): Boolean;
var
  L: Integer;
  BestFit: Boolean;
  UsedDefault: LongBool;
begin
  Bytes := '';
  Result := True;
  if S = '' then
    Exit;
  CodePage := ActualCodePage(CodePage);
  BestFit := UnsupportedChars = ucReplaceSimilar;
  UsedDefault := False;
  L := FromUnicode(CodePage, PWideChar(S), Length(S), nil, 0, @UsedDefault, BestFit);
  if L = 0 then
    CodePageError(CodePage);
  Result := (UnsupportedChars <> ucRaise) or not UsedDefault;
  if Result then
  begin
    SetLength(Bytes, L);
    FromUnicode(CodePage, PWideChar(S), Length(S), PAnsiChar(Bytes), L, nil, BestFit);
  end;
end;

procedure UnsupportedCharError(const Name, S: string; CodePage: Word);
var
  i, Count, CharCode: Integer;
  Character: string;
  Bytes: FIBByteString;
begin
  CharCode := 0;
  i := 1;
  while i <= Length(S) do
  begin
    Count := 1;
    CharCode := Ord(S[i]);
    // a surrogate pair is one character
    if (CharCode >= $D800) and (CharCode <= $DBFF) and (i < Length(S)) and
      (S[i + 1] >= #$DC00) and (S[i + 1] <= #$DFFF) then
    begin
      Count := 2;
      CharCode := (CharCode - $D800) shl 10 + (Ord(S[i + 1]) - $DC00) + $10000;
    end;
    Character := Copy(S, i, Count);
    if (CharCode >= $80) and not TryEncodeString(Character, CodePage, ucRaise, Bytes) then
      Break;
    Inc(i, Count);
  end;
  FIBErrorEx(SCannotTransliterate, [Character, IntToHex(CharCode, 4), i, Name, ActualCodePage(CodePage)]);
end;

function EncodeString(const S: string; CodePage: Word): FIBByteString;
begin
  if not TryEncodeString(S, CodePage, ucRaise, Result) then
    UnsupportedCharError('"' + Copy(S, 1, 100) + '"', S, CodePage);
end;

function EncodeSQLText(const S: string; CodePage: Word): FIBByteString;
begin
  // as the RTL converts a string to AnsiString
  TryEncodeString(S, CodePage, ucReplaceSimilar, Result);
end;

function EncodedLength(const S: string; CodePage: Word): Integer;
begin
  if S = '' then
    Result := 0
  else
  begin
    Result := FromUnicode(ActualCodePage(CodePage), PWideChar(S), Length(S), nil, 0, nil);
    if Result = 0 then
      CodePageError(CodePage);
  end;
end;

function LengthOfChars(const S: string; MaxChars: Integer): Integer;
begin
  // never more characters than UTF-16 units
  if Length(S) <= MaxChars then
    Exit(Length(S));
  Result := 0;
  while (Result < Length(S)) and (MaxChars > 0) do
  begin
    Inc(Result);
    if (S[Result] >= #$D800) and (S[Result] <= #$DBFF) and (Result < Length(S)) and
      (S[Result + 1] >= #$DC00) and (S[Result + 1] <= #$DFFF) then
      Inc(Result);
    Dec(MaxChars);
  end;
end;

function IsCodePageAvailable(CodePage: Word): Boolean;
const
  Probe: string = 'A';
begin
  Result := FromUnicode(ActualCodePage(CodePage), PWideChar(Probe), 1, nil, 0, nil) > 0;
end;

function DecodeServerText(Buffer: PAnsiChar; Length: Integer): string;
var
  L: Integer;
begin
  Result := '';
  if Length <= 0 then
    Exit;
  SetLength(Result, Length);
  L := ToUnicode(FIBCodePageUTF8, MB_ERR_INVALID_CHARS, Buffer, Length, PWideChar(Result), Length);
  if L > 0 then
    SetLength(Result, L)
  else
    Result := DecodeString(Buffer, Length, FIBCodePageSystem);
end;

{$ELSE}

function DecodeString(Buffer: PAnsiChar; Length: Integer; CodePage: Word): string;
begin
  SetString(Result, Buffer, Length);
  if CodePage = FIBCodePageUTF8 then
    Result := UTF8Decode(Result);
end;

function EncodeString(const S: string; CodePage: Word): FIBByteString;
begin
  if CodePage = FIBCodePageUTF8 then
    Result := UTF8Encode(S)
  else
    Result := S;
end;

function TryEncodeString(const S: string; CodePage: Word; UnsupportedChars: TFIBUnsupportedChars;
  out Bytes: FIBByteString): Boolean;
begin
  Bytes := EncodeString(S, CodePage);
  Result := True;
end;

procedure UnsupportedCharError(const Name, S: string; CodePage: Word);
begin
  // TryEncodeString doesn't fail
end;

function EncodeSQLText(const S: string; CodePage: Word): FIBByteString;
begin
  Result := EncodeString(S, CodePage);
end;

function EncodedLength(const S: string; CodePage: Word): Integer;
begin
  if CodePage = FIBCodePageUTF8 then
    Result := Length(UTF8Encode(S))
  else
    Result := Length(S);
end;

function LengthOfChars(const S: string; MaxChars: Integer): Integer;
begin
  Result := Length(S);
  if Result > MaxChars then
    Result := MaxChars;
end;

function IsCodePageAvailable(CodePage: Word): Boolean;
begin
  Result := True;
end;

function DecodeServerText(Buffer: PAnsiChar; Length: Integer): string;
const
  MB_ERR_INVALID_CHARS = 8;
var
  L: Integer;
  Text: WideString;
begin
  Result := '';
  if Length <= 0 then
    Exit;
  SetString(Result, Buffer, Length);
  SetLength(Text, Length);
  L := MultiByteToWideChar(FIBCodePageUTF8, MB_ERR_INVALID_CHARS, Buffer, Length, PWideChar(Text), Length);
  if L > 0 then
  begin
    SetLength(Text, L);
    Result := Text;
  end;
end;

{$ENDIF}

function DecodeString(const Bytes: FIBByteString; CodePage: Word): string;
begin
  Result := DecodeString(PAnsiChar(Bytes), Length(Bytes), CodePage);
end;

function DecodeWideString(const Bytes: FIBByteString; CodePage: Word): WideString;
begin
{$IFDEF D2009+}
  Result := DecodeString(Bytes, CodePage);
{$ELSE}
  if CodePage = FIBCodePageUTF8 then
    Result := UTF8Decode(Bytes)
  else
    Result := Bytes;
{$ENDIF}
end;

end.
