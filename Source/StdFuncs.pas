{***************************************************************}
{ FIBPlus - component library for direct access to Firebird and }
{ InterBase databases                                           }
{                                                               }
{    FIBPlus is based in part on the product                    }
{    Free IB Components, written by Gregory H. Deatz for        }
{    Hoagland, Longo, Moran, Dunst & Doukas Company.            }
{    mailto:gdeatz@hlmdd.com                                    }
{                                                               }
{    Copyright (c) 1998-2007 Devrace Ltd.                       }
{    Written by Serge Buzadzhy                                  }
{                                                               }
{  Please see the file License.txt for full license information }
{***************************************************************}

(*
  * StdFuncs -
  *   A file chock full of functions that should exist in Delphi, but
  *   dont, like "Max", "GetTempFile", "Soundex", etc...
*)
unit StdFuncs;

{$I FIBPlus.inc}

interface

uses

  Classes, SysUtils, DB, FIBSafeTimer
{$IFDEF WINDOWS}, Windows {$ENDIF}
    , FMTBcd, Variants;

type
  EParserError = class(Exception);
  TCharSet = set of AnsiChar;
  TDynArray = array of variant;
  PDynArray = ^TDynArray;

  TFIBTimer = TFIBCustomTimer;

function ConvertFromBase(sNum: String; iBase: Integer; cDigits: String): Integer;
function ConvertToBase(iNum, iBase: Integer; cDigits: String): String;

function Max(n1, n2: Integer): Integer;
function MaxD(n1, n2: Double): Double;
function Min(n1, n2: Integer): Integer; {$IFDEF D2005+} inline; {$ENDIF}
function MinD(n1, n2: Double): Double;
function Signum(Arg: Integer): Integer; {$IFDEF D2005+} inline; {$ENDIF}
function RandomString(iLength: Integer): String;
// function RandomInteger(iLow, iHigh: Integer): Integer;
function Soundex(st: String): String;
function StripString(const st: String; const CharsToStrip: String): String;
function ClosestWeekday(const d: TDateTime): TDateTime;
function Year(d: TDateTime): Integer;
function Month(d: TDateTime): Integer;
function DayOfYear(d: TDateTime): Integer;
function DayOfMonth(d: TDateTime): Integer;

procedure WeekOfYear(d: TDateTime; var Year, Week: Integer);
function Degree10(Degree: Integer): Extended; {$IFDEF D2005+} inline; {$ENDIF}
function ExtPrecision(Value: Extended): Integer; {$IFDEF D2005+} inline; {$ENDIF}
function RoundExtend(Value: Extended; Decimals: Integer): Extended;

// Comp type stuff

function Int64WithScaleToStr(Value: Int64; Scale: Integer; DSep: Char): string; overload;
function ExtendedToBCD(const Value: Extended; NeedScale: Integer): TBCD;

// end Comp type stuff

function Int64ToBCD(Value: Int64; Scale: Integer; var BCD: TBCD): Boolean;
// {$IFDEF D2005+} inline;{$ENDIF}
// Value with FromScale decimals as ToScale decimals, rounded half away from zero (half to even with
// HalfToEven, as Round); False on overflow
function RescaleInt64(Value: Int64; FromScale, ToScale: Integer; var Rescaled: Int64;
  HalfToEven: Boolean = False): Boolean;
// Value * 10^Scale (Scale 0..18) rounded half away from zero; False when it doesn't fit Int64
function ExtendedToScaledInt64(Value: Extended; Scale: Integer; var Scaled: Int64): Boolean;
// Value * 10^Scale from its shortest decimal representation, rounded half away from zero;
// False for NaN, Infinity and overflow
function DoubleToScaledInt64(Value: Double; Scale: Integer; var Scaled: Int64): Boolean;
// CurrToStrF of a value scaled by Scale, rounded once to Digits; exact beyond the Currency range
function ScaledCurrToStrF(Value: Int64; Scale: Integer; Format: TFloatFormat; Digits: Integer): string;

function BCDToExtended(BCD: TBCD; var Value: Extended): Boolean;
function BCDToCompWithScale(BCD: TBCD; var Value: Int64; var Scale: byte): Boolean;
// Value scaled by Scale decimals (decimals beyond Int64 rounded half away from zero); False on overflow
function BCDToInt64WithScale(BCD: TBCD; var Value: Int64; var Scale: byte): Boolean;
function BCDToSQLStr(BCD: TBCD): String;
function CompareBCD(const BCD1, BCD2: TBCD): Integer; {$IFDEF D2005+} inline; {$ENDIF}
function fFormatBcd(const Format: string; BCD: TBCD): string;
function FormatNumericString(const Format, Source: string; OneSectionFormat: Boolean = False): string;

function TimeStamp(const aDate, aTime: Integer): TTimeStamp;
function CmpFullName(cmp: TComponent): string;
function CmpPropPath(Cmp: TComponent; const PropName: string): string;
function CmpInLoadedState(cmp: TComponent): Boolean; {$IFDEF D2005+} inline; {$ENDIF}
procedure FullClearStrings(aStrings: TStrings);

function HookTimeStampToMSecs(const TimeStamp: TTimeStamp): Int64;
function HookTimeStampToDateTime(const TimeStamp: TTimeStamp): TDateTime;
function IBStrToTime(const Str: string): TDateTime;

function IntDateToDateTime(aDate: Integer): TDateTime;
// DB rtns

function FieldOldValAsString(Field: TField; SQLFormat: Boolean): string;

function BCDFieldAsSQLString(Field: TField; OldVal: Boolean): variant;
function BCDFieldAsString(Field: TField; OldVal: Boolean): variant;
function GetBCDFieldData(Field: TField; OldVal: Boolean; var BCD: TBCD): Boolean;

function GetBit(InByte: byte; Index: byte): Boolean; {$IFDEF D2005+} inline; {$ENDIF}
function SetBit(InByte: byte; Index: byte; Value: Boolean): byte;

function HexStr2Int(const S: String): Integer;
function HexStr2IntStr(const S: String): string;

procedure InitFPU;

procedure StreamToVariant(Stream: TMemoryStream; var Value: variant);
procedure StreamToVariantArray(Stream: TMemoryStream; var Value: variant);
function VariantToStream(Value: variant; Stream: TStream): Integer;
{ Length of Blob }

// S uppercased and trimmed: fractional digits kept by a CURRENT_TIME[(n)], CURRENT_TIMESTAMP[(n)],
// LOCALTIME[(n)] or LOCALTIMESTAMP[(n)] default (server defaults 0 and 3, at most 3), -1 for other values
function DateTimeDefFunctionPrecision(const S: string): Integer;
// Precision 0..2 cuts the milliseconds to that many fractional digits
function TruncateDateTimePrecision(Value: TDateTime; Precision: Integer): TDateTime;
function StringIsDateTimeDefValue(const S: string): Boolean;

var
  TempPath: PAnsiChar;
  TempPathLength: Integer;

const
  E10: array [-18 .. 18] of Double = (1E-18, 1E-17, 1E-16, 1E-15, 1E-14, 1E-13,
    1E-12, 1E-11, 1E-10, 1E-9, 1E-8, 1E-7, 1E-6, 1E-5, 1E-4, 1E-3, 1E-2, 1E-1,
    1, 1E1, 1E2, 1E3, 1E4, 1E5, 1E6, 1E7, 1E8, 1E9, 1E10, 1E11, 1E12, 1E13,
    1E14, 1E15, 1E16, 1E17, 1E18);

  IE10: array [0 .. 18] of Int64 = (1, 10, 100, 1000, 10000, 100000, 1000000,
    10000000, 100000000, 1000000000, 10000000000, 100000000000, 1000000000000,
    10000000000000, 100000000000000, 1000000000000000, 10000000000000000,
    100000000000000000, 1000000000000000000);

const
  AppPathTemplate = '{APP_PATH}';

implementation

uses
  FIBConsts, StrUtil, FIBTypes;

procedure StreamToVariantArray(Stream: TMemoryStream; var Value: variant);
begin
  // a memory stream fits the address space
  if Stream.Size > 0 then
    Move(Stream.Memory^, TVarData(Value).VArray^.Data^, Stream.Size);
end;

procedure StreamToVariant(Stream: TMemoryStream; var Value: variant);
begin
  VarClear(Value);
  if Stream.Size > 0 then
  begin
    Stream.Position := 0;
    Value := VarArrayCreate([0, Stream.Size - 1], varByte);
    StreamToVariantArray(Stream, Value);
  end;
end;

function VariantToStream(Value: variant; Stream: TStream): Integer;
{ Length of Stream }
var
  B: TVarArrayBound;
  BufSize: Integer;
begin
  Result := 0;
  if not VarIsArray(Value) then
    Exit;
  if not Assigned(Stream) then
    Exit;
  if TVarData(Value).VArray <> nil then
  begin
    B := TVarData(Value).VArray^.Bounds[0];
    if B.ElementCount > 0 then
    begin
      BufSize := B.ElementCount * TVarData(Value).VArray^.ElementSize;
      Stream.Size := BufSize;
      Stream.Position := 0;
      Stream.Write(TVarData(Value).VArray^.Data^, BufSize);
      Result := Stream.Size;
    end;
  end;
end;

function DateTimeDefFunctionPrecision(const S: string): Integer;
var
  p, i: Integer;
  Name, Digits: string;
begin
  Result := -1;
  p := Pos('(', S);
  if p = 0 then
    Name := S
  else
    Name := Trim(Copy(S, 1, p - 1));
  if (Name = 'CURRENT_TIME') or (Name = 'LOCALTIME') then
    Result := 0
  else if (Name = 'CURRENT_TIMESTAMP') or (Name = 'LOCALTIMESTAMP') then
    Result := 3
  else
    Exit;
  if p = 0 then
    Exit;
  Result := -1;
  if S[Length(S)] <> ')' then
    Exit;
  Digits := Trim(Copy(S, p + 1, Length(S) - p - 1));
  if Digits = '' then
    Exit;
  for i := 1 to Length(Digits) do
    if (Digits[i] < '0') or (Digits[i] > '9') then
      Exit;
  Result := StrToIntDef(Digits, 3);
  // the value of the client keeps milliseconds
  if Result > 3 then
    Result := 3;
end;

function TruncateDateTimePrecision(Value: TDateTime; Precision: Integer): TDateTime;
const
  Divisors: array [0 .. 2] of Integer = (1000, 100, 10);
var
  Stamp: TTimeStamp;
begin
  if (Precision < 0) or (Precision > 2) then
  begin
    Result := Value;
    Exit;
  end;
  Stamp := DateTimeToTimeStamp(Value);
  Stamp.Time := Stamp.Time - Stamp.Time mod Divisors[Precision];
  Result := TimeStampToDateTime(Stamp);
end;

function StringIsDateTimeDefValue(const S: string): Boolean;
begin
  Result := DateTimeDefFunctionPrecision(S) >= 0;
  if not Result and (Length(S) > 0) then
    case S[1] of
      'C': Result := S = 'CURRENT_DATE';
      'N': Result := (S = 'NULL') or (S = 'NOW');
      'T': Result := (S = 'TODAY') or (S = 'TOMORROW');
      'Y': Result := S = 'YESTERDAY';
    end;
end;

type
  THackDS = class(TDataSet);

function FieldOldValAsString(Field: TField; SQLFormat: Boolean): string;
var
  OldState: TDataSetState;
begin
  OldState := Field.DataSet.State;
  try
    THackDS(Field.DataSet).SetTempState(dsOldValue);
    Result := Field.AsString;
  finally
    THackDS(Field.DataSet).RestoreState(OldState);
  end;
{$IFDEF D_XE3}with FormatSettings do {$ENDIF}
    if SQLFormat and (DecimalSeparator <> '.') then
      ReplaceStr(Result, DecimalSeparator, '.')
end;

function GetBCDFieldData(Field: TField; OldVal: Boolean; var BCD: TBCD): Boolean;
var
  OldState: TDataSetState;
begin
  OldState := Field.DataSet.State;
  with THackDS(Field.DataSet) do
    try
      if OldVal and (OldState <> dsOldValue) then
        SetTempState(dsOldValue);
      Result := GetFieldData(Field, @BCD);
    finally
      if OldVal and (OldState <> dsOldValue) then
        RestoreState(OldState);
    end;
end;

function InternalBCDFieldAsString(Field: TField; OldVal, SQLFormat: Boolean): variant;
var
  BCD: TBCD;
begin
  if GetBCDFieldData(Field, OldVal, BCD) then
  begin
    if SQLFormat then
      Result := BCDToSQLStr(BCD)
    else
      Result := BCDToStr(BCD);
  end
  else
  begin
    Result := UnAssigned;
  end;
end;

function BCDFieldAsSQLString(Field: TField; OldVal: Boolean): variant;
begin
  Result := InternalBCDFieldAsString(Field, OldVal, true)
end;

function BCDFieldAsString(Field: TField; OldVal: Boolean): variant;
begin
  Result := InternalBCDFieldAsString(Field, OldVal, False)
end;

//
function RoundExtend(Value: Extended; Decimals: Integer): Extended;
begin
  Result := System.Int(Value) + Round(Frac(Value) * E10[Decimals]) / E10[Decimals];
end;

function TimeStamp(const aDate, aTime: Integer): TTimeStamp;
begin
  with Result do
  begin
    Time := aTime;
    Date := aDate;
  end;
end;

function HookTimeStampToMSecs(const TimeStamp: TTimeStamp): Int64;
var
  t: TTimeStamp;
  c: Comp;
begin
  if TimeStamp.Date = 0 then
  begin
    t.Date := 1;
    t.Time := TimeStamp.Time;
    c := TimeStampToMSecs(t) - 86400000;
  end
  else
    c := TimeStampToMSecs(TimeStamp);
  Result := PInt64(@c)^
end;

function HookTimeStampToDateTime(const TimeStamp: TTimeStamp): TDateTime;
var
  t: TTimeStamp;
begin
  if TimeStamp.Date = 0 then
  begin
    t.Date := 1;
    t.Time := TimeStamp.Time;
    Result := TimeStampToDateTime(t) - 1;
  end
  else
    Result := TimeStampToDateTime(TimeStamp)
end;

function IBStrToTime(const Str: string): TDateTime;
var
  t: TTimeStamp;
begin
  Result := StrToTime(Str);
  t := DateTimeToTimeStamp(Result);
  t.Date := 0;
  Result := HookTimeStampToDateTime(t);
end;

function IntDateToDateTime(aDate: Integer): TDateTime;
var
  t: TTimeStamp;
begin
  t.Date := aDate;
  t.Time := 0;
  Result := HookTimeStampToDateTime(t);
end;

function CmpFullName(cmp: TComponent): string;
begin
  Result := '';
  while cmp <> nil do
    with cmp do
    begin
      if Name <> '' then
        if Result = '' then
          Result := Name
        else
          Result := Name + '.' + Result;
      cmp := Owner;
    end;
end;

// PropName prefixed with the component path, without a leading dot for an unnamed component
function CmpPropPath(Cmp: TComponent; const PropName: string): string;
begin
  Result := CmpFullName(Cmp);
  if Result = '' then
    Result := PropName
  else
    Result := Result + '.' + PropName;
end;

function CmpInLoadedState(cmp: TComponent): Boolean;
var
  tmpCmp: TComponent;
begin
  tmpCmp := cmp;
  while ((tmpCmp <> nil) and not(csLoading in tmpCmp.ComponentState)) do
  begin
    tmpCmp := tmpCmp.Owner;
  end;
  Result := tmpCmp <> nil;
end;

procedure FullClearStrings(aStrings: TStrings);
var
  j: Integer;
begin
  with aStrings do
    for j := 0 to Pred(aStrings.Count) do
    begin
      if Objects[j] <> nil then
        Objects[j].Free;
    end;
  aStrings.Clear;
end;

function Degree10(Degree: Integer): Extended;
begin
  Result := E10[Degree]
end;

function ExtPrecision(Value: Extended): Integer;
var
  L, H, i: Integer;
  c: Comp;
  a: Comp;
begin
  L := 0;
  H := 18;
  a := Abs(Int(Value));
  while L <= H do
  begin
    i := (L + H) shr 1;
    c := E10[i] - a;
    if c < 0 then
      L := i + 1
    else
    begin
      H := i - 1;
      if c = 0 then
      begin
        L := i + 1;
        Break
      end;
    end;
  end;
  Result := L
end;

// Comp type stuff

function ExtendedToBCD(const Value: Extended; NeedScale: Integer): TBCD;
var
  // Pr:Integer;
  c: Comp;
begin
  // Pr:=ExtPrecision(Value);
  c := Value * E10[NeedScale];
  Int64ToBCD(PInt64(@c)^, NeedScale, Result);
end;

procedure PutTwoBcdDigits(const Nibble1, Nibble2: byte; var BCD: TBCD; Digit: Integer);
var
  B: byte;
begin
  B := Nibble1 SHL 4;
  B := B OR (Nibble2 AND 15);
  BCD.Fraction[Digit div 2] := B;
end;

{$IFDEF D_XE2}
// CUT FROM Delphi XE

function CurrToBCD(const Curr: Currency; var BCD: TBCD; Precision: Integer = 32; Decimals: Integer = 4): Boolean;
var
  Temp: Currency;
  BcdIndex, StrIndex, StartPos, Digits: Integer;
  B1, B2, DotPos: byte;
  BcdStr: string;
  Dot: Char;

  function GetNextByte(): byte;
  begin
    Result := 0;
    if BcdIndex < StartPos then
      Exit;
    if (StrIndex <= Digits) and (BcdStr[StrIndex] = Dot) then
      Inc(StrIndex);
    if StrIndex <= Digits then
    begin
      Result := byte(BcdStr[StrIndex]) - 48;
      Inc(StrIndex);
    end;
  end;

begin
  Dot := FormatSettings.DecimalSeparator;
  BCD.Precision := Precision;
  BCD.SignSpecialPlaces := Decimals;
  for BcdIndex := 0 to 31 do
    BCD.Fraction[BcdIndex] := 0;
  if Curr = 0 then
  begin
    Result := true;
    Exit;
  end;
  if Curr < 0 then
    Temp := -Curr
  else
    Temp := Curr;
  BcdStr := CurrToStr(Temp);
  Digits := Length(BcdStr);
  DotPos := Pos(Dot, BcdStr);
  if DotPos > 0 then
    StartPos := Precision - ((DotPos - 1) + Decimals)
  else
    StartPos := Precision - (Digits + Decimals);
  StrIndex := 1;
  BcdIndex := 0;
  while BcdIndex < Precision do
  begin
    B1 := GetNextByte();
    Inc(BcdIndex);
    B2 := GetNextByte();
    PutTwoBcdDigits(B1, B2, BCD, BcdIndex - 1);
    Inc(BcdIndex);
  end;
  if Curr < 0 then
    BCD.SignSpecialPlaces := (BCD.SignSpecialPlaces and 63) or (1 shl 7);
  Result := true;
end;

function GetBcdDigit(const BCD: TBCD; Digit: Integer): byte;
begin
  if Digit mod 2 = 0 then
    Result := byte((BCD.Fraction[Digit div 2]) SHR 4)
  else
    Result := byte(byte((BCD.Fraction[Digit div 2]) AND 15));
end;

const
  DValue: array [-10 .. 20] of Currency = (0, 0, 0, 0, 0, 0, 0, 0.0001, 0.001,
    0.01, 0.1, 1, 10, 100, 1000, 10000, 100000, 1000000, 10000000, 100000000,
    1000000000, 10000000000, 100000000000, 1000000000000, 10000000000000,
    100000000000000, 0, 0, 0, 0, 0);

  { Currency Value of a Byte for a specific digit column }
function PutCurrencyDigit(Value: byte; Digit: Integer): Currency;
begin
  Result := DValue[Digit] * Value;
end;

function BCDToCurr(const BCD: TBCD; var Curr: Currency): Boolean;
var
  Scale, i: Integer;
  Negative: Boolean;
  B: byte;
begin
  Curr := 0;
  Negative := (BCD.SignSpecialPlaces and (1 shl 7)) <> 0;
  Scale := (BCD.SignSpecialPlaces and 63);
  for i := 0 to BCD.Precision - 1 do
  begin
    B := GetBcdDigit(BCD, i);
    if B <> 0 then
      Curr := Curr + PutCurrencyDigit(B, BCD.Precision - (Scale + i));
  end;
  if Scale > 4 then
  begin { 0.12345 = 0.1234, but 0.123450000001 is rounded up to 0.1235 }
    B := GetBcdDigit(BCD, 4 + (BCD.Precision - Scale));
    if B >= 5 then
      if B > 5 then
        Curr := Curr + 0.0001
      else
        for i := 5 + (BCD.Precision - Scale) to BCD.Precision - 1 do
          if GetBcdDigit(BCD, i) <> 0 then
          begin
            Curr := Curr + 0.0001;
            Break;
          end;
  end;
  if Negative then
    Curr := -Curr;
  Result := true;
end;

{$ENDIF}

function Int64ToBCD(Value: Int64; Scale: Integer; var BCD: TBCD): Boolean;
var
  Rest: Int64;
  Digit, Index: Integer;
begin
  // 32 digits, right-aligned; Rest keeps the sign, so Low(Int64) needs no negation
  FillChar(BCD, SizeOf(BCD), 0);
  BCD.Precision := 32;
  Rest := Value;
  Index := 31;
  while Rest <> 0 do
  begin
    Digit := Abs(Rest mod 10);
    if Odd(Index) then
      BCD.Fraction[Index shr 1] := Digit
    else
      BCD.Fraction[Index shr 1] := BCD.Fraction[Index shr 1] or (Digit shl 4);
    Rest := Rest div 10;
    Dec(Index);
  end;
  BCD.SignSpecialPlaces := Byte(Scale);
  if Value < 0 then
    BCD.SignSpecialPlaces := BCD.SignSpecialPlaces or $80;
  Result := True;
end;

function ExtendedToScaledInt64(Value: Extended; Scale: Integer; var Scaled: Int64): Boolean;
const
  // 2^63, exact in floating point
  Int64Limit = 9223372036854775808.0;
var
  Product, IntegerPart: Extended;
begin
  Product := Value * E10[Scale];
  Result := (Product > -2 * Int64Limit) and (Product < 2 * Int64Limit);
  if not Result then
    Exit;
  IntegerPart := Int(Product);
  if Product - IntegerPart >= 0.5 then
    IntegerPart := IntegerPart + 1
  else if Product - IntegerPart <= -0.5 then
    IntegerPart := IntegerPart - 1;
  Result := (IntegerPart >= -Int64Limit) and (IntegerPart < Int64Limit);
  if Result then
    Scaled := Trunc(IntegerPart);
end;

function DoubleToScaledInt64(Value: Double; Scale: Integer; var Scaled: Int64): Boolean;
var
  Bcd: TBcd;
  BcdScale: Byte;
begin
  Result := FBDecimalToBcd(DoubleToFBDecimal(Value), Bcd) and
    BCDToInt64WithScale(Bcd, Scaled, BcdScale) and
    RescaleInt64(Scaled, BcdScale, Scale, Scaled);
end;

// The format of CurrToStrF for FormatNumericString
function CurrToStrFFormat(Format: TFloatFormat; Digits: Integer): string;
var
  Number, Symbol, Positive, Negative: string;
begin
  Number := '0';
  if Digits > 0 then
    Number := Number + '.' + StringOfChar('0', Digits);
  if Format <> ffCurrency then
  begin
    Result := Number;
    Exit;
  end;
  Number := '#,##' + Number;
{$IFDEF D_XE3}with FormatSettings do {$ENDIF}
  begin
    if Pos('"', CurrencyString) = 0 then
      Symbol := '"' + CurrencyString + '"'
    else
      Symbol := '''' + CurrencyString + '''';
    case CurrencyFormat of
      0: Positive := Symbol + Number;
      1: Positive := Number + Symbol;
      2: Positive := Symbol + ' ' + Number;
    else
      Positive := Number + ' ' + Symbol;
    end;
    case NegCurrFormat of
      0: Negative := '(' + Symbol + Number + ')';
      2: Negative := Symbol + '-' + Number;
      3: Negative := Symbol + Number + '-';
      4: Negative := '(' + Number + Symbol + ')';
      5: Negative := '-' + Number + Symbol;
      6: Negative := Number + '-' + Symbol;
      7: Negative := Number + Symbol + '-';
      8: Negative := '-' + Number + ' ' + Symbol;
      9: Negative := '-' + Symbol + ' ' + Number;
      10: Negative := Number + ' ' + Symbol + '-';
      11: Negative := Symbol + ' ' + Number + '-';
      12: Negative := Symbol + ' -' + Number;
      13: Negative := Number + '- ' + Symbol;
      14: Negative := '(' + Symbol + ' ' + Number + ')';
      15: Negative := '(' + Number + ' ' + Symbol + ')';
    else
      Negative := '-' + Symbol + Number;
    end;
  end;
  Result := Positive + ';' + Negative;
end;

function ScaledCurrToStrF(Value: Int64; Scale: Integer; Format: TFloatFormat; Digits: Integer): string;
var
  Rounded: Int64;
  Places: Integer;
begin
  // half to even, as CurrToStrF
  Places := Digits;
  if Places < 0 then
    Places := 0
  else if Places > 4 then
    Places := 4;
  if Scale > Places then
    RescaleInt64(Value, Scale, Places, Rounded, True)
  else
  begin
    Rounded := Value;
    Places := Scale;
  end;
  // Currency has 4 decimals
  if ((Digits <= 4) or (Scale <= 4)) and RescaleInt64(Rounded, Places, 4, Rounded) then
    Result := CurrToStrF(PCurrency(@Rounded)^, Format, Digits)
  else
{$IFDEF D_XE3}with FormatSettings do {$ENDIF}
    Result := FormatNumericString(CurrToStrFFormat(Format, Digits),
      Int64WithScaleToStr(Value, Scale, DecimalSeparator));
end;

function BCDToCompWithScale(BCD: TBCD; var Value: Int64; var Scale: byte): Boolean;
begin
  Result := BCDToInt64WithScale(BCD, Value, Scale)
end;

function RescaleInt64(Value: Int64; FromScale, ToScale: Integer; var Rescaled: Int64;
  HalfToEven: Boolean): Boolean;
const
  HalfOf1E19 = 5000000000000000000;
var
  Divisor, Remainder: Int64;
  RoundHalfAway: Boolean;
begin
  Result := True;
  if ToScale = FromScale then
    Rescaled := Value
  else if ToScale > FromScale then
  begin
    if Value = 0 then
      Rescaled := 0
    else if ToScale - FromScale > High(IE10) then
      Result := False
    else
    begin
      Divisor := IE10[ToScale - FromScale];
      Result := (Value <= High(Int64) div Divisor) and (Value >= Low(Int64) div Divisor);
      if Result then
        Rescaled := Value * Divisor;
    end;
  end
  else if FromScale - ToScale > High(IE10) + 1 then
    Rescaled := 0
  else if FromScale - ToScale = High(IE10) + 1 then
  begin
    // |Value| < 1E19
    if (Value > HalfOf1E19) or (Value = HalfOf1E19) and not HalfToEven then
      Rescaled := 1
    else if (Value < -HalfOf1E19) or (Value = -HalfOf1E19) and not HalfToEven then
      Rescaled := -1
    else
      Rescaled := 0;
  end
  else
  begin
    Divisor := IE10[FromScale - ToScale];
    Rescaled := Value div Divisor;
    Remainder := (Value mod Divisor) * 2;
    RoundHalfAway := not HalfToEven or Odd(Rescaled);
    if (Remainder > Divisor) or (Remainder = Divisor) and RoundHalfAway then
      Inc(Rescaled)
    else if (Remainder < -Divisor) or (Remainder = -Divisor) and RoundHalfAway then
      Dec(Rescaled);
  end;
end;

function BCDToInt64WithScale(BCD: TBCD; var Value: Int64; var Scale: byte): Boolean;
var
  Places, FirstDecimal, I, Digit: Integer;

  // Low(Int64) with one decimal less, rounded half away from zero
  function DropLastDecimal: Boolean;
  begin
    Result := Scale > 0;
    if Result then
    begin
      Value := Low(Int64) div 10 - 1;
      Dec(Scale);
    end;
  end;

begin
  Result := True;
  Value := 0;
  Scale := 0;
  // Zero precision or null
  if (BCD.Precision = 0) or (BCD.SignSpecialPlaces and $40 <> 0) then
    Exit;
  Places := BCD.SignSpecialPlaces and $3F;
  Scale := Byte(Places);
  FirstDecimal := BCD.Precision - Places;
  // Accumulated negative, so that Low(Int64) fits
  for I := 0 to BCD.Precision - 1 do
  begin
    if Odd(I) then
      Digit := BCD.Fraction[I div 2] and $0F
    else
      Digit := BCD.Fraction[I div 2] shr 4;
    if Value >= (Low(Int64) + Digit) div 10 then
      Value := Value * 10 - Digit
    else if I < FirstDecimal then
    begin
      Result := False;
      Exit;
    end
    else
    begin
      // The decimals that don't fit: rounded half away from zero at this digit
      Scale := Byte(I - FirstDecimal);
      if Digit >= 5 then
        if Value > Low(Int64) then
          Dec(Value)
        else if not DropLastDecimal then
        begin
          Result := False;
          Exit;
        end;
      Break;
    end;
  end;
  if BCD.SignSpecialPlaces and $80 = 0 then
    if (Value > Low(Int64)) or DropLastDecimal then
      Value := -Value
    else
      Result := False;
end;

function BCDToSQLStr(BCD: TBCD): String;
var
  pd: Integer;
begin
  Result := BCDToStr(BCD);
{$IFDEF D_XE3}with FormatSettings do {$ENDIF}
    if DecimalSeparator <> '.' then
    begin
      pd := Pos(DecimalSeparator, Result);
      if pd > 0 then
        Result[pd] := '.';
    end;
end;

const
  ZeroStr = '000000000000000000';

function IsZero(const Str: string): Boolean;
var
  i: Integer;
begin
  Result := False;
{$IFDEF D_XE3}with FormatSettings do {$ENDIF}
    for i := 1 to Length(Str) do
    begin
      Result := (Str[i] = '0') or (Str[i] = DecimalSeparator);
      if not Result then
        Exit;
    end;
end;

// Value rounded half up to Decimals digits, keeping them (1.296 -> 1.30, 9.996 -> 10.00); no
// decimal separator for 0 decimals, no sign when the result is zero
function RoundDecimalString(const Value: string; Decimals: Integer; DecimalSeparator: Char): string;
var
  Sign: string;
  SeparatorPos, I: Integer;
  Carry: Boolean;
begin
  if (Value <> '') and (Value[1] = '-') then
  begin
    Sign := '-';
    Result := Copy(Value, 2, MaxInt);
  end
  else
  begin
    Sign := '';
    Result := Value;
  end;
  SeparatorPos := Pos(DecimalSeparator, Result);
  if (SeparatorPos = 0) or (Length(Result) - SeparatorPos <= Decimals) then
  begin
    Result := Value;
    Exit;
  end;
  Carry := Result[SeparatorPos + Decimals + 1] >= '5';
  if Decimals = 0 then
    SetLength(Result, SeparatorPos - 1)
  else
    SetLength(Result, SeparatorPos + Decimals);
  I := Length(Result);
  while Carry and (I > 0) do
  begin
    if (Result[I] >= '0') and (Result[I] <= '9') then
      if Result[I] < '9' then
      begin
        Result[I] := Succ(Result[I]);
        Carry := False;
      end
      else
        Result[I] := '0';
    Dec(I);
  end;
  if Carry then
    Result := '1' + Result;
  for I := 1 to Length(Result) do
    if (Result[I] >= '1') and (Result[I] <= '9') then
    begin
      Result := Sign + Result;
      Exit;
    end;
end;

// Number of '0' and '#' decimal places of a one section numeric format
function FormatDecimalCount(const Format: string): Integer;
var
  SeparatorPos, I: Integer;
begin
  Result := 0;
  SeparatorPos := PosCh('.', Format);
  if SeparatorPos > 0 then
    for I := SeparatorPos + 1 to Length(Format) do
      if CharInSet(Format[I], ['0', '#']) then
        Inc(Result);
end;

function FormatNumericString(const Format, Source: string; OneSectionFormat: Boolean = False): string;
type
  TPosType = (pBegin, pBeforeDecimalSep, pAfterDecimalSep, pEnd);

  TLiteral = record
    lBody: string;
    lPos: Integer;
    lPosType: TPosType;
  end;
var
  L, i: Integer;
  NeedDecimalCount: Integer;
  CanHaveDecimalCount: Integer;
  PosDecSepInFormat: Integer;
  PosDecSepInString: Integer;
  vLiterals: array of TLiteral;
  PositiveFormat, NegativeFormat, ZeroFormat, SectionFormat: string;
  UnsignedSource: string;
  UseNegativeSection: Boolean;
const
  cFormatChars = ['#', '0', ',', '.'];

begin
  if Length(Source) = 0 then
  begin
    Result := '';
    Exit;
  end;

  if not OneSectionFormat then
  begin
    i := PosCh(';', Format);
    if i > 0 then
    begin
      // As FormatFloat: an empty section falls back to the first one (keeping the sign for a
      // negative value), and a value that rounds to zero is formatted as 0 by the zero section
      PositiveFormat := FastCopy(Format, 1, i - 1);
      NegativeFormat := FastCopy(Format, i + 1, MaxInt);
      ZeroFormat := '';
      L := PosCh(';', NegativeFormat);
      if L > 0 then
      begin
        ZeroFormat := FastCopy(NegativeFormat, L + 1, MaxInt);
        SetLength(NegativeFormat, L - 1);
      end;
      if CharInSet(Source[1], ['+', '-']) then
        UnsignedSource := FastCopy(Source, 2, MaxInt)
      else
        UnsignedSource := Source;
      UseNegativeSection := (Source[1] = '-') and (NegativeFormat <> '');
      if UseNegativeSection then
        SectionFormat := NegativeFormat
      else
        SectionFormat := PositiveFormat;
{$IFDEF D_XE3}with FormatSettings do {$ENDIF}
        if IsZero(RoundDecimalString(UnsignedSource, FormatDecimalCount(SectionFormat), DecimalSeparator)) then
        begin
          if ZeroFormat <> '' then
            SectionFormat := ZeroFormat
          else
            SectionFormat := PositiveFormat;
          Result := FormatNumericString(SectionFormat, '0', True);
        end
        else
          Result := FormatNumericString(SectionFormat, Source, UseNegativeSection);
      Exit;
    end;
  end;

  Result := Source;
  L := Length(Format);
{$IFDEF D_XE3}with FormatSettings do {$ENDIF}
    if L > 0 then
    begin
      while (L > 0) and CharInSet(Format[L], [#9, ' ', ';']) do
        Dec(L);
      if L = 0 then
      begin
        Result := '';
        Exit;
      end;
      if not CharInSet(Format[L], cFormatChars) then
      begin
        SetLength(vLiterals, 1);
        vLiterals[0].lBody := '';
        vLiterals[0].lPosType := pEnd;
        i := L;
        while (i > 0) and not CharInSet(Format[i], cFormatChars) do
        begin
          Dec(i);
        end;
        if i = 0 then
        begin
          Result := FastCopy(Format, i + 1, L - i);
          Exit;
        end
        else
          vLiterals[0].lBody := FastCopy(Format, i + 1, L - i);
      end;

      i := 1;
      if (i < L) and not CharInSet(Format[1], cFormatChars) then
      begin
        SetLength(vLiterals, 2);
        vLiterals[1].lBody := '';
        vLiterals[1].lPosType := pBegin;
        while (i < L) and not CharInSet(Format[i], cFormatChars) do
          Inc(i);
        vLiterals[1].lBody := FastCopy(Format, 1, i - 1);
      end;

      PosDecSepInFormat := PosCh('.', Format);
      NeedDecimalCount := 0;
      CanHaveDecimalCount := 0;
      if PosDecSepInFormat > 0 then
        for i := L downto PosDecSepInFormat do
        begin
          if CharInSet(Format[i], ['0', '#']) then
            Inc(CanHaveDecimalCount);
          if (NeedDecimalCount = 0) and (Format[i] = '0') then
          begin
            NeedDecimalCount := i - PosDecSepInFormat;
          end
          else if NeedDecimalCount <> 0 then
            if not CharInSet(Format[i], cFormatChars) then
              Dec(NeedDecimalCount);
        end;

      i := PosDecSepInFormat - 1;
      if (i > 1) and not CharInSet(Format[i], cFormatChars) then
      begin
        SetLength(vLiterals, 3);
        vLiterals[2].lPosType := pBeforeDecimalSep;
        while (i > 1) and not CharInSet(Format[i], cFormatChars) do
          Dec(i);
        if i > 1 then
          vLiterals[2].lBody := FastCopy(Format, i + 1, PosDecSepInFormat - i - 1)
        else
          vLiterals[2].lBody := ''
      end;

      i := PosDecSepInFormat + 1;
      if (PosDecSepInFormat > 0) and (i < L) and not CharInSet(Format[i], cFormatChars) then
      begin
        SetLength(vLiterals, 4);
        vLiterals[3].lPosType := pAfterDecimalSep;
        while (i < L) and not CharInSet(Format[i], cFormatChars) do
          Inc(i);
        if i < L then
          vLiterals[3].lBody := FastCopy(Format, PosDecSepInFormat + 1, i - PosDecSepInFormat - 1)
        else
          vLiterals[3].lBody := ''
      end;

      PosDecSepInString := Pos(DecimalSeparator, Result);
      if (PosDecSepInString = 0) and (NeedDecimalCount > 0) then
      begin
        Result := Result + DecimalSeparator;
        PosDecSepInString := Length(Result)
      end;
      if (PosDecSepInString > 0) then
      begin
        if Length(Result) - PosDecSepInString < NeedDecimalCount then
        begin
          if NeedDecimalCount > 0 then
            Result := Result + FastCopy(ZeroStr, 1, NeedDecimalCount - (Length(Result) - PosDecSepInString))
        end
        else if Length(Result) - PosDecSepInString > CanHaveDecimalCount then
        begin
          Result := RoundDecimalString(Result, CanHaveDecimalCount, DecimalSeparator);
          PosDecSepInString := Pos(DecimalSeparator, Result);
        end;
        // The zeros of the optional '#' decimals
        if PosDecSepInString > 0 then
          while (Length(Result) - PosDecSepInString > NeedDecimalCount) and (Result[Length(Result)] = '0') do
            SetLength(Result, Length(Result) - 1);
      end;
      //
      if Length(vLiterals) > 3 then
      begin
        Result := FastCopy(Result, 1, PosDecSepInString) + vLiterals[3].lBody +
          FastCopy(Result, PosDecSepInString + 1, MaxInt);
      end;

      if Length(vLiterals) > 2 then
      begin
        if PosDecSepInString > 0 then
          Result := FastCopy(Result, 1, PosDecSepInString - 1) + vLiterals[2]
            .lBody + FastCopy(Result, PosDecSepInString, MaxInt)
        else
          Result := Result + vLiterals[2].lBody;
      end;

      if PosCh(',', Format) > 0 then
      begin
        L := 1;
        i := PosDecSepInString - 1;
        if i < 0 then
          i := Length(Result);
{$IFDEF D_XE3}with FormatSettings do {$ENDIF}
          while i > 1 do
          begin
            if L = 3 then
            begin
              if (i <> 2) or not CharInSet(Result[1], ['+', '-']) then
                Result := FastCopy(Result, 1, i - 1) + ThousandSeparator + FastCopy(Result, i, MaxInt);
              L := 0
            end
            else
            begin
              Dec(i);
              Inc(L)
            end;
          end;
      end;
      if Length(vLiterals) > 1 then
        PosDecSepInFormat := PosDecSepInFormat - Length(vLiterals[1].lBody);
      if (PosDecSepInFormat = 1) then
      begin
        if (PosDecSepInString = 2) and (Result[1] = '0') then
          Delete(Result, 1, 1)
        else if (PosDecSepInString = 3) and (Result[1] = '-') and (Result[2] = '0') then
          Delete(Result, 2, 1);
      end;
{$IFDEF D_XE3}with FormatSettings do {$ENDIF}
        if Result[Length(Result)] = DecimalSeparator then
          SetLength(Result, Length(Result) - 1);
      if OneSectionFormat and (Result[1] = '-') then
        Delete(Result, 1, 1);
      if Length(vLiterals) > 0 then
      begin
        Result := Result + vLiterals[0].lBody;
        if Length(vLiterals) > 1 then
        begin
          // The sign goes before the leading literal, as FormatFloat puts it
          if Result[1] = '-' then
            Result := '-' + vLiterals[1].lBody + FastCopy(Result, 2, MaxInt)
          else
            Result := vLiterals[1].lBody + Result;
        end;
      end;
    end;
end;

function fFormatBcd(const Format: string; BCD: TBCD): string;
begin
  Result := FormatNumericString(Format, BCDToStr(BCD));
end;

function BCDToExtended(BCD: TBCD; var Value: Extended): Boolean;
var
  c: Int64;
  Scale: byte;
  Places, I: Integer;
begin
  Result := True;
  if BCDToInt64WithScale(BCD, c, Scale) then
  begin
    Value := c;
    Places := Scale;
  end
  else
  begin
    // The integer part doesn't fit Int64: all digits, approximate
    Value := 0;
    for I := 0 to BCD.Precision - 1 do
      if Odd(I) then
        Value := Value * 10 + (BCD.Fraction[I div 2] and $0F)
      else
        Value := Value * 10 + (BCD.Fraction[I div 2] shr 4);
    if BCD.SignSpecialPlaces and $80 <> 0 then
      Value := -Value;
    Places := BCD.SignSpecialPlaces and $3F;
  end;
  // E10 holds 18 decimals; Value / 10^n rounds once, Value * 10^-n twice (3 * 0.1 <> 0.3)
  while Places > High(E10) do
  begin
    Value := Value / E10[High(E10)];
    Dec(Places, High(E10));
  end;
  Value := Value / E10[Places];
end;

function CompareBCD(const BCD1, BCD2: TBCD): Integer;
begin
  Result := BcdCompare(BCD1, BCD2);
end;

function Int64WithScaleToStr(Value: Int64; Scale: Integer; DSep: Char): string;
var
  i, j: Integer;
  IntStr, DecStr: string;
  Sign: string;
begin
  if Value = 0 then
  begin
    Result := '0';
    Exit;
  end;
  Result := IntToStr(Value);
  if Scale > 0 then
  begin
    if Result[1] = '-' then
    begin
      Sign := '-';
      Delete(Result, 1, 1);
    end
    else
      Sign := '';
    j := Length(Result) - Scale;
    if j > 0 then
    begin
      IntStr := Sign + FastCopy(Result, 1, j);
      DecStr := FastCopy(Result, j + 1, Length(Result));
    end
    else
    begin
      IntStr := Sign + '0';
      DecStr := MakeStr('0', -j) + Result;
    end;
    Result := IntStr + DSep + DecStr;
    i := Length(Result);
    while Result[i] = '0' do
    begin
      Dec(i);
      if Result[i] = DSep then
      begin
        Dec(i);
        Break;
      end;
    end;
    Delete(Result, i + 1, Length(Result));
  end;
end;

//
function ConvertFromBase(sNum: String; iBase: Integer; cDigits: String): Integer;
var
  i: Integer;

  function GetValue(c: Char): Integer;
  var
    i: Integer;
  begin
    Result := 0;
    for i := 1 to Length(cDigits) do
      if (cDigits[i] = c) then
      begin
        Result := i - 1;
        Exit;
      end;
  end;

begin
  Result := 0;
  for i := 1 to Length(sNum) do
    Result := (Result * iBase) + GetValue(sNum[i]);
end;

function ConvertToBase(iNum, iBase: Integer; cDigits: String): String;
var
  i, r: Integer;
  S: String;
const
  iLength = 16;
begin
  Result := '';
  SetString(S, nil, iLength);
  i := 0;
  repeat
    r := iNum mod iBase;
    Inc(i);
    if (i > iLength) then
      SetString(S, PChar(S), Length(S) + iLength);
    S[i] := cDigits[r + 1];
    iNum := iNum div iBase;
  until iNum = 0;
  SetString(Result, nil, i);
  for r := 1 to i do
    Result[r] := S[i - r + 1];
end;

function Max(n1, n2: Integer): Integer;
begin
  if (n1 > n2) then
    Result := n1
  else
    Result := n2;
end;

function MaxD(n1, n2: Double): Double;
begin
  if (n1 > n2) then
    Result := n1
  else
    Result := n2;
end;

function Min(n1, n2: Integer): Integer;
begin
  if (n1 < n2) then
    Result := n1
  else
    Result := n2;
end;

function Signum(Arg: Integer): Integer;
begin
  if Arg > 0 then
    Result := 1
  else if Arg < 0 then
    Result := -1
  else
    Result := 0;
end;

function MinD(n1, n2: Double): Double;
begin
  if (n1 < n2) then
    Result := n1
  else
    Result := n2;
end;

function RandomInteger(iLow, iHigh: Integer): Integer;
begin
  Result := Trunc(Random(iHigh - iLow)) + iLow;
end;

function RandomString(iLength: Integer): String;
begin
  Result := '';
  while Length(Result) < iLength do
    Result := Result + IntToStr(RandomInteger(0, High(Integer)));
  if Length(Result) > iLength then
    Result := FastCopy(Result, 1, iLength);
end;

function Soundex(st: String): String;
var
  code: Char;
  i, j, len: Integer;
begin
  Result := ' 0000';
  if (st = '') then
    Exit;
  Result[1] := UpCase(st[1]);
  j := 2;
  i := 2;
  len := Length(st);
  while (i <= len) and (j < 6) do
  begin
    case st[i] of
      'B', 'F', 'P', 'V', 'b', 'f', 'p', 'v': code := '1';
      'C', 'G', 'J', 'K', 'Q', 'S', 'X', 'Z', 'c', 'g', 'j', 'k', 'q', 's', 'x', 'z': code := '2';
      'D', 'T', 'd', 't': code := '3';
      'L', 'l': code := '4';
      'M', 'N', 'm', 'n': code := '5';
      'R', 'r': code := '6';
    else
      code := '0';
    end; { case }

    if (code <> '0') and (code <> Result[j - 1]) then
    begin
      Result[j] := code;
      Inc(j);
    end;
    Inc(i);
  end;
end;

function StripString(const st: String; const CharsToStrip: String): String;
{ var
  i: Integer; }
begin
  if Pos(CharsToStrip, st) = 0 then
    Result := st
  else
    Result := ReplaceStr(st, CharsToStrip, '');
end;

function ClosestWeekday(const d: TDateTime): TDateTime;
begin
  if (DayOfWeek(d) = 1) then
    Result := d + 1
  else if (DayOfWeek(d) = 7) then
    Result := d + 2
  else
    Result := d;
end;

function Year(d: TDateTime): Integer;
var
  y, m, day: Word;
begin
  DecodeDate(d, y, m, day);
  Result := y;
end;

function Month(d: TDateTime): Integer;
var
  yr, mn, dy: Word;
begin
  DecodeDate(d, yr, mn, dy);
  Result := mn;
end;

function DayOfYear(d: TDateTime): Integer;
var
  yr, mn, dy: Word;
  B: TDateTime;
begin
  DecodeDate(d, yr, mn, dy);
  B := EncodeDate(yr, 1, 1);
  Result := Trunc(d - B);
end;

function DayOfMonth(d: TDateTime): Integer;
var
  yr, mn, dy: Word;
begin
  DecodeDate(d, yr, mn, dy);
  Result := dy;
end;

procedure WeekOfYear(d: TDateTime; var Year, Week: Integer);
var
  yr, mn, dy: Word;
  dow_ybeg: Integer;
  ThisLeapYear, LastLeapYear: Boolean;
begin
  DecodeDate(d, yr, mn, dy);
  // When did the year begin?
  Year := yr;
  dow_ybeg := SysUtils.DayOfWeek(EncodeDate(yr, 1, 1));
  ThisLeapYear := IsLeapYear(yr);
  LastLeapYear := IsLeapYear(yr - 1);
  // Get the Sunday beginning this week.
  Week := (DayOfYear(d) - DayOfWeek(d) + 1);
  (*
    * If the Sunday beginning this week was last year, then
    *   if this year begins on a Wednesday or previous, then
    *     this is most certainly the first week of the year.
    *   if this year begins on a thursday or
    *     last year was a leap year and this year begins on a friday, then
    *     this week is 53 of last year.
    *   Otherwise this week is 52 of last year.
  *)
  if Week <= 0 then
  begin
    if (dow_ybeg <= 4) then
      Week := 1
    else if (dow_ybeg = 5) or (LastLeapYear and (dow_ybeg = 6)) then
    begin
      Week := 53;
      Dec(Year);
    end
    else
    begin
      Week := 52;
      Dec(Year);
    end;
    (* If the Sunday beginning this week falls in this year!!! Yeah
      *   if the year begins on a Sun, Mon, Tue or Wed then
      *     This week # is (Week + 7) div 7
      *   otherwise this week is
      *     Week div 7 + 1.
      *   if the week is > 52 then
      *     if this year began on a wed or this year is leap year and it
      *       began on a tuesday, then set the week to 53.
      *     otherwise set the week to 1 of *next* year.
    *)
  end
  else
  begin
    if (dow_ybeg <= 4) then
      Week := (Week + 6 + dow_ybeg) div 7
    else
      Week := (Week div 7) + 1;
    if Week > 52 then
    begin
      if (dow_ybeg = 4) or (ThisLeapYear and (dow_ybeg = 3)) then
        Week := 53
      else
      begin
        Week := 1;
        Inc(Year);
      end;
    end;
  end;
end;

procedure InitFPU;
var
  Default8087CW: Word;
  asm
    FSTCW Default8087CW
    OR Default8087CW, 0300h
    FLDCW Default8087CW
end;

const
  Hexez: array ['A' .. 'F'] of byte = (10, 11, 12, 13, 14, 15);
  HexezDecimal: array ['0' .. '9'] of byte = (0, 1, 2, 3, 4, 5, 6, 7, 8, 9);

function HexStr2Int(const S: String): Integer;
var
  j: LongInt;
  PStart, pEnd: PChar;
begin
  Result := 0;
  j := 1;
  PStart := Pointer(S);
  pEnd := Pointer(S);
  Inc(pEnd, Length(S) - 1);
  while pEnd >= PStart do
  begin
    case pEnd^ of
      '0': ;
      '1': Inc(Result, j);
      '2': Inc(Result, j * 2);
      '3' .. '9': Inc(Result, j * HexezDecimal[pEnd^]);
      'A' .. 'F': Inc(Result, j * Hexez[pEnd^]);
      'a' .. 'f': Inc(Result, j * (Ord(pEnd^) - Ord('a') + 10));
    end;
    j := j * 16;
    Dec(pEnd)
  end;
end;

function HexStr2IntStr(const S: String): string;
begin
  Result := IntToStr(HexStr2Int(S))
end;

var
  vBits: array [0 .. 7] of byte = (
    1,
    2,
    4,
    8,
    16,
    32,
    64,
    128
  );

function GetBit(InByte: byte; Index: byte): Boolean;
begin
  Result := Boolean(InByte shr Index and 1)
end;

function SetBit(InByte: byte; Index: byte; Value: Boolean): byte;
begin
  if Value then
    Result := InByte or vBits[Index]
  else
    Result := InByte and not vBits[Index]
end;

initialization

Randomize;

end.
