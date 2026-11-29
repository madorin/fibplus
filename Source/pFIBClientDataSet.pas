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

unit pFIBClientDataSet;

interface

{$I FIBPlus.inc}

uses
  pFIBInterfaces, SysUtils, Classes,
  Db, DbConsts, DBClient, Provider, DSIntf, MidConst, FMTBcd, Variants;

{$T-,H+,X+}

type

  TOnApplyUpdateKind = (aukBefore, aukAfter);

  TpFIBClientDataSet = class(TClientDataSet, ISQLObject)
  protected
    function ExecuteServerCommand(const Command: string): OleVariant;
    function GetFieldClass(FieldType: TFieldType): TFieldClass; override;
    procedure DataConvert(Field: TField; Source, Dest: Pointer; ToNative: Boolean); override;
    // ISQLObject
    function ParamCount: integer;
    function ParamName(ParamIndex: integer): string;
    function FieldsCount: integer;
    function FieldExist(const FieldName: string; var FieldIndex: integer): Boolean;
    function ParamExist(const ParamName: string; var ParamIndex: integer): Boolean;
    function FieldValue(const FieldName: string; Old: Boolean): variant; overload;
    function FieldValue(const FieldIndex: integer; Old: Boolean): variant; overload;
    function ParamValue(const ParamName: string): variant; overload;
    function ParamValue(const ParamIndex: integer): variant; overload;
    procedure SetParamValue(const ParamIndex: integer; aValue: variant);
    function FieldName(FieldIndex: integer): string;
    function IEof: Boolean;
    procedure INext;
    //
  public
    procedure OpenWP(ParamValues: array of variant);
    procedure Commit;
    procedure RollBack;
    function TransactionIsActive: Boolean;
  end;

  TpFIBClientBCDField = class(TBCDField)
  private
  protected
    function GetAsBCD: TBcd; override;
    procedure SetAsBCD(const Value: TBcd); override;
    function GetAsCurrency: Currency; override;
    function GetAsFloat: Double; override;

{$IFNDEF NO_USE_COMP}
    function GetAsComp: Comp; virtual;
    procedure SetAsComp(Value: Comp); virtual;
{$ENDIF}
    function GetAsExtended: Extended; {$IFNDEF D2009+} virtual{$ELSE} override
    {$ENDIF};
    function GetAsString: string; override;
    function GetAsInt64: Int64; virtual;
{$IFDEF D2010+}
    function GetAsLargeInt: Largeint; override;
    procedure SetAsLargeInt(Value: Largeint); override;
{$ENDIF}
    function GetAsVariant: variant; override;
    procedure SetAsFloat(Value: Double); override;

    procedure SetAsExtended(Value: Extended); {$IFNDEF D2009+} virtual{$ELSE} override {$ENDIF};
    procedure SetAsString(const Value: string); override;
    procedure SetAsCurrency(Value: Currency); override;
    procedure SetAsInt64(Value: Int64); virtual;
    procedure SetVarValue(const Value: variant); override;
    procedure GetText(var Text: string; DisplayText: Boolean); override;
  public
    procedure Assign(Source: TPersistent); override;
    property AsExtended: Extended read GetAsExtended write SetAsExtended;
    property AsInt64: Int64 read GetAsInt64 write SetAsInt64;
{$IFNDEF NO_USE_COMP}
    property AsComp: Comp read GetAsComp write SetAsComp;
{$ENDIF}
    property Value: Extended read GetAsExtended write SetAsExtended;
  end;

  TpFIBDataSetProvider = class(TDataSetProvider)
  protected
    function FindRecord(Source, Delta: TDataSet; UpdateMode: TUpdateMode): Boolean; {$IFDEF D2005+}override; {$ENDIF}
    procedure UpdateRecord(Source, Delta: TDataSet; BlobsOnly, KeyOnly: Boolean); override;
    function CreateResolver: TCustomResolver; override;
  end;

implementation

uses
  StdFuncs;

type
  TpFIBDataSetResolver = class(TDataSetResolver)
  private
    procedure PutRecord(Tree: TUpdateTree);
  protected
    procedure InternalBeforeResolve(Tree: TUpdateTree); override;
    procedure DoUpdate(Tree: TUpdateTree); override;
    procedure DoDelete(Tree: TUpdateTree); override;
    procedure DoInsert(Tree: TUpdateTree); override;

  end;

  TpFIBSQLResolver = class(TSQLResolver)
  protected
  end;

  { TpFIBClientDataSet }

function TpFIBClientDataSet.ExecuteServerCommand(const Command: string): OleVariant;
var
  DummyOwnerData: OleVariant;
begin
  Result := Unassigned;
  if Assigned(AppServer) then
    AppServer.AS_Execute(ProviderName, Command, Result, DummyOwnerData);
end;

procedure TpFIBClientDataSet.Commit;
begin
  ExecuteServerCommand(FIBCommitCommand);
end;

procedure TpFIBClientDataSet.RollBack;
begin
  ExecuteServerCommand(FIBRollbackCommand);
end;

function TpFIBClientDataSet.TransactionIsActive: Boolean;
var
  OutParams: TParams;
begin
  Result := False;
  if not Assigned(AppServer) then
    Exit;
  OutParams := TParams.Create;
  try
    UnpackParams(ExecuteServerCommand(FIBInTransactionCommand), OutParams);
    Result := OutParams.ParamByName(FIBInTransactionParam).AsBoolean;
  finally
    OutParams.Free;
  end;
end;

procedure TpFIBClientDataSet.DataConvert(Field: TField; Source, Dest: Pointer; ToNative: Boolean);
var
  Scale: byte;
begin
  if (Field.DataType <> ftBCD) or (Field.Size = 4) then
    inherited DataConvert(Field, Source, Dest, ToNative)
  else if ToNative then
    Int64ToBCD(Int64(Source^), Field.Size, TBcd(Dest^))
  else if not BCDToInt64WithScale(TBcd(Source^), Int64(Dest^), Scale) or
    not RescaleInt64(Int64(Dest^), Scale, Field.Size, Int64(Dest^)) then
    raise EOverFlow.CreateFmt(SFieldOutOfRange, [Field.DisplayName]);

end;

function TpFIBClientDataSet.FieldExist(const FieldName: string; var FieldIndex: integer): Boolean;
var
  tf: TField;
begin
  tf := FindField(FieldName);
  Result := Assigned(tf);
  if Result then
    FieldIndex := tf.Index;
end;

function TpFIBClientDataSet.FieldName(FieldIndex: integer): string;
begin
  Result := Fields[FieldIndex].FieldName;
end;

function TpFIBClientDataSet.FieldsCount: integer;
begin
  Result := FieldCount
end;

function TpFIBClientDataSet.FieldValue(const FieldName: string; Old: Boolean): variant;
var
  tf: TField;
begin
  tf := FieldByName(FieldName);
  if Old then
    Result := tf.OldValue
  else
    Result := tf.Value
end;

function TpFIBClientDataSet.FieldValue(const FieldIndex: integer; Old: Boolean): variant;
var
  tf: TField;
begin
  tf := Fields[FieldIndex];
  if Old and (State <> dsInsert) then
    Result := tf.OldValue
  else
    Result := tf.Value
end;

function TpFIBClientDataSet.GetFieldClass(FieldType: TFieldType): TFieldClass;
begin
  case FieldType of
    ftBCD: Result := TpFIBClientBCDField;
  else
    Result := inherited GetFieldClass(FieldType)
  end
end;

function TpFIBClientDataSet.IEof: Boolean;
begin
  Result := Eof;
end;

procedure TpFIBClientDataSet.INext;
begin
  Next
end;

procedure TpFIBClientDataSet.OpenWP(ParamValues: array of variant);
var
  i: integer;
  pc: integer;
begin
  // Exec Query with ParamValues
  if High(ParamValues) < Pred(Params.Count) then
    pc := High(ParamValues)
  else
    pc := Pred(Params.Count);
  for i := Low(ParamValues) to pc do
    Params[i].Value := ParamValues[i];
  Open
end;

function TpFIBClientDataSet.ParamCount: integer;
begin
  Result := Params.Count
end;

function TpFIBClientDataSet.ParamExist(const ParamName: string; var ParamIndex: integer): Boolean;
var
  par: TParam;
begin
  par := Params.FindParam(ParamName);
  Result := par <> nil;
  if Result then
    ParamIndex := par.Index
end;

function TpFIBClientDataSet.ParamName(ParamIndex: integer): string;
begin
  Result := Params[ParamIndex].Name;
end;

function TpFIBClientDataSet.ParamValue(const ParamIndex: integer): variant;
begin
  Result := Params[ParamIndex].Value
end;

function TpFIBClientDataSet.ParamValue(const ParamName: string): variant;
begin
  Result := Params.ParamByName(ParamName).Value
end;

procedure TpFIBClientDataSet.SetParamValue(const ParamIndex: integer; aValue: variant);
begin
  Params[ParamIndex].Value := aValue;
end;

{ TpFIBClientBCDField }

procedure TpFIBClientBCDField.Assign(Source: TPersistent);
begin
  if Source = nil then
    Clear
  else if Source is TField then
    // the variant, not the Extended Value of this class
    AsVariant := TField(Source).Value
  else
    inherited Assign(Source);
end;

{$IFNDEF NO_USE_COMP}

function TpFIBClientBCDField.GetAsComp: Comp;
begin
  Result := GetAsExtended
end;

procedure TpFIBClientBCDField.SetAsComp(Value: Comp);
begin
  SetData(@Value, False)
end;

{$ENDIF}

// Exact (TBCDField goes through Currency)
function TpFIBClientBCDField.GetAsBCD: TBcd;
var
  C: Int64;
begin
  if GetData(@C, False) then
    Int64ToBCD(C, Size, Result)
  else
    Result := NullBcd;
end;

// Exact, rounded half away from zero to Size decimals (TBCDField goes through Currency)
procedure TpFIBClientBCDField.SetAsBCD(const Value: TBcd);
var
  C: Int64;
  Scale: Byte;
begin
  if not BCDToInt64WithScale(Value, C, Scale) or not RescaleInt64(C, Scale, Size, C) then
    raise EOverflow.CreateFmt(SFieldOutOfRange, [DisplayName]);
  SetData(@C, False);
end;

function TpFIBClientBCDField.GetAsCurrency: Currency;
var
  C: Int64;
begin
  if not GetData(@C, False) then
    Result := 0
  else if not RescaleInt64(C, Size, 4, PInt64(@Result)^) then
    raise EOverflow.CreateFmt(SFieldOutOfRange, [DisplayName]);
end;

function TpFIBClientBCDField.GetAsExtended: Extended;
var
  C: Int64;
begin
  if GetData(@C, False) then
    // the nearest Double: 10^-Size is not exact
    Result := C / IE10[Size]
  else
    Result := 0;
end;

function TpFIBClientBCDField.GetAsFloat: Double;
var
  C: Int64;
begin
  if GetData(@C, False) then
    Result := C / IE10[Size]
  else
    Result := 0;
end;

// Rounded half to even, as Round
function TpFIBClientBCDField.GetAsInt64: Int64;
begin
  if GetData(@Result, False) then
    RescaleInt64(Result, Size, 0, Result, True)
  else
    Result := 0;
end;

{$IFDEF D2010+}
function TpFIBClientBCDField.GetAsLargeInt: Largeint;
begin
  Result := GetAsInt64;
end;

// TBCDField goes through Currency, which overflows beyond 9.2E14
procedure TpFIBClientBCDField.SetAsLargeInt(Value: Largeint);
begin
  SetAsInt64(Value);
end;
{$ENDIF}

function TpFIBClientBCDField.GetAsString: string;
var
  C: Int64;
begin
{$IFDEF D_XE3}with FormatSettings do {$ENDIF}
    if GetData(@C, False) then
      Result := Int64WithScaleToStr(C, Size, DecimalSeparator)
    else
      Result := '';
end;

function TpFIBClientBCDField.GetAsVariant: variant;
var
  C: Int64;
  CurrencyValue: System.Currency;
begin
  if not GetData(@C, False) then
    Result := Null
  else if Size = 0 then
    Result := C
  else if (Size <= 4) and RescaleInt64(C, Size, 4, PInt64(@CurrencyValue)^) then
    Result := CurrencyValue
  else
  begin
    // exact, as TFIBBCDField
    VarFMTBcdCreate(Result, GetAsBCD);
{$IFDEF D_XE}
{$IFNDEF D_XE2}
    Result := Result + 0; // Avoid bug BCD in XE
{$ENDIF}
{$ENDIF}
  end;
end;

procedure TpFIBClientBCDField.GetText(var Text: string; DisplayText: Boolean);
var
  Format: TFloatFormat;
  Digits: integer;
  FmtStr: string;
  C: Int64;
begin
{$IFDEF D_XE3}with FormatSettings do {$ENDIF}
    try
      if GetData(@C, False) then
      begin
        if DisplayText or (EditFormat = '') then
          FmtStr := DisplayFormat
        else
          FmtStr := EditFormat;
        if FmtStr = '' then
        begin
          if Currency then
          begin
            Digits := CurrencyDecimals;
            if DisplayText then
              Format := ffCurrency
            else
              Format := ffFixed;
            Text := ScaledCurrToStrF(C, Size, Format, Digits);
          end
          else
          begin
            Digits := Size;
            Text := Int64WithScaleToStr(C, Digits, DecimalSeparator)
          end;
        end
        else if Size = 4 then
          Text := FormatCurr(FmtStr, PCurrency(@C)^)
        else
        begin
          Text := FormatNumericString(FmtStr, Int64WithScaleToStr(C, Size, DecimalSeparator));
        end;
      end
      else
        Text := '';
    except
      on E: Exception do
        Text := SBCDOverflow;
    end;
end;

procedure TpFIBClientBCDField.SetAsCurrency(Value: Currency);
var
  C: Int64;
begin
  // exact, rounded half away from zero as AsBCD and AsString
  if not RescaleInt64(PInt64(@Value)^, 4, Size, C) then
    raise EOverflow.CreateFmt(SFieldOutOfRange, [DisplayName]);
  SetData(@C, False);
end;

procedure TpFIBClientBCDField.SetAsExtended(Value: Extended);
var
  C: Int64;
begin
  // a Double is rounded as AsFloat
  if Extended(Double(Value)) = Value then
    SetAsFloat(Value)
  else if ExtendedToScaledInt64(Value, Size, C) then
    SetData(@C, False)
  else
    raise EOverflow.CreateFmt(SFieldOutOfRange, [DisplayName]);
end;

procedure TpFIBClientBCDField.SetAsFloat(Value: Double);
var
  C: Int64;
begin
  if not DoubleToScaledInt64(Value, Size, C) then
    raise EOverflow.CreateFmt(SFieldOutOfRange, [DisplayName]);
  SetData(@C, False);
end;

procedure TpFIBClientBCDField.SetAsInt64(Value: Int64);
var
  C: Int64;
begin
  // The stored value is scaled by Size
  if not RescaleInt64(Value, 0, Size, C) then
    raise EOverflow.CreateFmt(SFieldOutOfRange, [DisplayName]);
  SetData(@C, False);
end;

procedure TpFIBClientBCDField.SetAsString(const Value: string);
begin
  if Value = '' then
    Clear
  else if Size = 0 then
    SetAsInt64(StrToInt64(Value))
  else
    SetAsBCD(StrToBcd(Trim(Value)));
end;

procedure TpFIBClientBCDField.SetVarValue(const Value: variant);
begin
  case VarType(Value) of
    varEmpty, varNull: Clear;
    varString, varOleStr{$IFDEF D2009+}, varUString{$ENDIF} :
      AsString := Value;
    varSmallint, varInteger, varWord, varLongWord: AsInteger := Value;
    varInt64: AsInt64 := Value;
    varCurrency: AsCurrency := Value;
  else
    if VarIsFMTBcd(Value) then
      AsBCD := VarToBcd(Value)
    else
      AsExtended := Value;
  end
end;

{ TpFIBDataSetProvider }

function TpFIBDataSetProvider.CreateResolver: TCustomResolver;
begin
  if ResolveToDataSet then
    Result := TpFIBDataSetResolver.Create(Self)
  else
    Result := TpFIBSQLResolver.Create(Self);
end;

type
  TUnprotectedPacketDataSet = class(TPacketDataSet);

function TpFIBDataSetProvider.FindRecord(Source, Delta: TDataSet; UpdateMode: TUpdateMode): Boolean;

  procedure GetFieldList(DataSet: TDataSet; UpdateMode: TUpdateMode; List: TList);
  var
    i: integer;
  begin
    for i := 0 to DataSet.FieldCount - 1 do
      with DataSet.Fields[i] do
      begin
        if (DataType in [ftBytes, ftVarBytes]) or IsBlob or (DataSet.Fields[i] is TObjectField) then
          continue;
        case UpdateMode of
          upWhereKeyOnly:
            if pfInKey in ProviderFlags then
              List.Add(DataSet.Fields[i]);
          upWhereAll:
            if pfInWhere in ProviderFlags then
              List.Add(DataSet.Fields[i]);
          upWhereChanged:
            if (pfInKey in ProviderFlags) or (not VarIsEmpty(NewValue)) then
              List.Add(DataSet.Fields[i]);
        end;
      end;
  end;

var
  i: integer;
  KeyValues: variant;
  Fields: string;
  FieldList: TList;
  IsDelta: LongBool;
begin
  Result := False;
  TUnprotectedPacketDataSet(Delta).DSBase.GetProp(DSPROPISDELTA, @IsDelta);
  FieldList := TList.Create;
  try
    GetFieldList(Delta, UpdateMode, FieldList);
    if FieldList.Count > 1 then
    begin
      KeyValues := VarArrayCreate([0, FieldList.Count - 1], varVariant);
      Fields := '';
      for i := 0 to FieldList.Count - 1 do
        with TField(FieldList[i]) do
        begin
          if (TField(FieldList[i]) is TBCDField) and (TBCDField(FieldList[i]).Size <> 4) then
            KeyValues[i] := BCDFieldAsString(TField(FieldList[i]), IsDelta)
          else if IsDelta then
            KeyValues[i] := OldValue
          else
            KeyValues[i] := Value;
          if Fields <> '' then
            Fields := Fields + ';';
          Fields := Fields + FieldName;
        end;
      Result := Source.Locate(Fields, KeyValues, []);
    end
    else if FieldList.Count = 1 then
    begin
      with TField(FieldList[0]) do
        if IsDelta then
          Result := Source.Locate(FieldName, OldValue, [])
        else
          Result := Source.Locate(FieldName, Value, []);
    end
    else
      DatabaseError(SNoKeySpecified);
  finally
    FieldList.Free;
  end;
end;

procedure TpFIBDataSetProvider.UpdateRecord(Source, Delta: TDataSet; BlobsOnly, KeyOnly: Boolean);
var
  Field: TField;
  i: integer;
  UseUpMode: TUpdateMode;
  BcdValue: TBcd;
begin
  if KeyOnly then
    UseUpMode := upWhereKeyOnly
  else
    UseUpMode := UpdateMode;
  if not FindRecord(Source, Delta, UseUpMode) then
    DatabaseError(SRecordChanged);
  begin
    if not FindRecord(Source, Delta, upWhereKeyOnly) then
      DatabaseError(SRecordChanged);
    with Delta do
    begin
      Edit;
      for i := 0 to FieldCount - 1 do
      begin
        Field := Source.FindField(Fields[i].FieldName);
        if (Field <> nil) and (not BlobsOnly or (Field.IsBlob and VarIsNull(Fields[i].NewValue))) then
          if Fields[i].DataType <> ftBCD then
            Fields[i].Assign(Field)
          else
          begin
            if GetBCDFieldData(Field, False, BcdValue) then
              Fields[i].SetData(@BcdValue)
            else
              Fields[i].Clear;
          end;
      end;
      Post;
    end;
  end;
end;

{ TpFIBDataSetResolver }

type
  TUnprotectedUpdateTree = class(TUpdateTree);

procedure TpFIBDataSetResolver.DoDelete(Tree: TUpdateTree);
begin
  with TUnprotectedUpdateTree(Tree) do
  begin
    if TpFIBDataSetProvider(Provider).FindRecord(Source, Delta, Provider.UpdateMode) then
      Source.Delete
    else
      DatabaseError(SRecordChanged);
  end;

end;

procedure TpFIBDataSetResolver.DoInsert(Tree: TUpdateTree);
begin
  TUnprotectedUpdateTree(Tree).Source.Append;
  PutRecord(Tree);
end;

procedure TpFIBDataSetResolver.DoUpdate(Tree: TUpdateTree);
begin
  with TUnprotectedUpdateTree(Tree) do
  begin
    if not TpFIBDataSetProvider(Provider).FindRecord(Source, Delta, Provider.UpdateMode) then
      DatabaseError(SRecordChanged);
    Source.Edit;
    PutRecord(Tree);
  end;
end;

procedure TpFIBDataSetResolver.InternalBeforeResolve(Tree: TUpdateTree);
begin
  with TUnprotectedUpdateTree(Tree) do
    TpFIBDataSetProvider(Provider).FindRecord(Source, Delta, Provider.UpdateMode);
end;

procedure TpFIBDataSetResolver.PutRecord(Tree: TUpdateTree);

procedure PutField(Src, Dest: TField); forward;

  procedure PutObjectField(Src, Dest: TObjectField);
  var
    i: integer;
  begin
    if VarIsNull(Src.NewValue) then
      Dest.Clear
    else
      for i := 0 to Src.FieldCount - 1 do
        if (not VarIsEmpty(Src.Fields[i].NewValue)) and (pfInUpdate in Src.Fields[i].ProviderFlags) then
          PutField(Src.Fields[i], Dest.Fields[i]);
  end;

  procedure PutField(Src, Dest: TField);
  begin
    if (Src.DataType in [ftArray, ftADT]) then
      PutObjectField(TObjectField(Src), TObjectField(Dest))
    else if (Src.DataType in [ftDataSet, ftReference]) then
      raise Exception.CreateRes(@SNoDataSets)
    else if (not VarIsEmpty(Src.NewValue)) and (pfInUpdate in Src.ProviderFlags) then
      Dest.Assign(Src);
  end;

var
  i: integer;
  Field: TField;
begin
  with TUnprotectedUpdateTree(Tree) do
    try
      for i := 0 to Delta.FieldCount - 1 do
      begin
        Field := Source.FindField(Delta.Fields[i].FieldName);
        if (Field <> nil) then
          PutField(Delta.Fields[i], Field);
      end;
      Source.Post;
    except
      Source.Cancel;
      raise;
    end;
end;

end.
