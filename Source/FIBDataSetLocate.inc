{***************************************************************}
{ FIBPlus - component library for direct access to Firebird and }
{ InterBase databases                                           }
{                                                               }
{    FIBPlus is based in part on the product                    }
{    Free IB Components, written by Gregory H. Deatz for        }
{    Hoagland, Longo, Moran, Dunst & Doukas Company.            }
{    mailto:gdeatz@hlmdd.com                                    }
{                                                               }
{    Copyright (c) 1998-2012 Devrace Ltd.                       }
{    Written by Serge Buzadzhy                                  }
{                                                               }
{  Please see the file License.txt for full license information }
{***************************************************************}
{$IFDEF FIB_INTERFACE}
   procedure  GetFieldDataPointer(Field:TField;RecNumber:integer; var IsString:boolean;var OutRes:Pointer);

{$ENDIF}

{$IFDEF FIB_IMPLEMENT}
// The TBcd of a calculated BCD field as the Int64 scaled by Scale that Locate compares; False when
// it doesn't fit
function LocateBcdToScaled(Bcd: TBcd; Scale: Integer; var Scaled: Int64): Boolean;
var
  BcdScale: Byte;
begin
  Result := BCDToInt64WithScale(Bcd, Scaled, BcdScale) and RescaleInt64(Scaled, BcdScale, Scale, Scaled);
end;

// A BCD field whose calculated value is a TBcd (a FIBPlus lookup field stores the scaled Int64)
function StoresCalculatedBcd(Field: TField): Boolean;
begin
  Result := (Field.DataType = ftBCD) and not ((Field is TFIBBCDField) and TFIBBCDField(Field).HasScaledData);
end;

procedure TFIBCustomDataSet.GetFieldDataPointer(Field:TField;RecNumber:integer; var  IsString:boolean;var OutRes:Pointer);
var
   P1:Pointer;
   fi:PFIBFieldDescr;
   fn:Integer;
   OutRes1:Pointer;   
begin

 case  FCacheModelOptions.CacheModelKind of
   cmkStandard:
   begin
    if FRecordCount<=RecNumber then
     FetchNext(RecNumber-FRecordCount+1);
    if  Unidirectional then
     RecNumber:=RecNumber mod FCacheModelOptions.FBufferChunks
   end;
   cmkLimitedBufferSize:
   begin
     RecNumber:=RecNumber mod FCacheModelOptions.FBufferChunks
   end;
  end;
  fn:=Field.FieldNo;

  if
  (fn<=0) and (not vCalcFieldsSavedCache
    or    not GetBit(PSavedRecordData(FRecordsCache.PRecBuffer(RecNumber+1,False))^.rdFlags,7))
  then
  begin
// NeedRecalcFields
    vInspectRecno:=RecNumber;
    try
      vTypeDispositionField:=dfRRecNumber;
      IsString:=False;
      if not GetFieldData(Field,PAnsiChar(OutRes)) then // ForceCalculate
       OutRes:=nil
      else if StoresCalculatedBcd(Field) then
      begin
        // a value beyond the range of the field matches no key
        if not LocateBcdToScaled(TBcd(OutRes^), Field.Size, PInt64(OutRes)^) then
          OutRes := nil;
      end;
     finally
      vTypeDispositionField:=dfNormal
     end;
  end;


    if fn>0 then
    begin
      fi:=vFieldDescrList.List.List[fn-1];
      IsString:=fi^.fdStrIndex>-1;

      if  IsString then
      begin

       OutRes:=FRecordsCache.GetStringFieldData(RecNumber,fi^.fdStrIndex);
       if PAnsiString(OutRes)^='' then
       begin
       // May be null, may be empty str
        P1:=FRecordsCache.PRecBuffer(RecNumber+1,False);
        if PSavedRecordData(P1).rdFields[fn].fdIsNull then
         OutRes:=nil;
       end;
      end
      else
      begin
        OutRes:=FRecordsCache.GetNonStringFieldData(RecNumber,fi^.fdDataOfs-DiffSizesRecData,P1);
        if PSavedRecordData(P1).rdFields[fn].fdIsNull then
         OutRes:=nil;
      end;
    end
    else
    if vCalcFieldsSavedCache then
    begin // Calc
     OutRes1:=FRecordsCache.GetNonStringFieldData(RecNumber, FBlockReadSize+Field.Offset,P1);
     if OutRes1<>nil then
      if not PBoolean(OutRes1)^ then
       OutRes:=nil
      else
      begin
        Inc(PAnsiChar(OutRes1),SizeOf(Boolean));
        IsString:=False;

        if not StoresCalculatedBcd(Field) then
          OutRes := OutRes1
        else if not LocateBcdToScaled(TBcd(OutRes1^), Field.Size, PInt64(OutRes)^) then
          OutRes := nil;
      end
    end;
end;


function TFIBCustomDataSet.InternalLocate(const KeyFields: string;
  KeyValues:array of Variant; Options: TExtLocateOptions;FromBegin:boolean = False;
  LocateKind:TLocateKind = lkStandard; ResyncToCenter:boolean =False
  ): Boolean;

type
  TArrow=(arForward,arBackward);
var
  fl: TFIBList;
  fld_cnt: Integer;
  rc,rc1 :Integer;
  Arrow:TArrow;
  vIgnoreRecChecked:boolean;
  RecI: Integer;
  vSortInfos     : array of TSortFieldInfo;
  FinishSearch:boolean;
  NowInFetched:boolean;

  WideValue:WideString;
  WideKey:WideString;
  vCalcBuffer:PAnsiChar;
  CodePages: array of Word;
  DateAdjusted: array of Boolean;
  // 1 or -1: the BCD key is above or below the range of the field
  KeyOverflow: array of Integer;
  // a text key has a character that the code page of its field lacks: no row matches
  KeyUnsupported: Boolean;
  SavedCurrentRecord: Integer;

// To compare a string field as Unicode; 0: as bytes
function LocateCodePage(Field: TField): Word;
begin
  Result := 0;
  if not (Field.DataType in [ftString, ftWideString]) then
    Exit;
  if Field.FieldNo < 0 then
  begin
    if (Field.DataType = ftWideString) and Database.NeedUnicodeFieldsTranslation then
      Result := FIBCodePageUTF8;
    Exit;
  end;
  Result := StringFieldCodePage(Field);
{$IFDEF D2009+}
  // ftString of the system code page: as bytes
  if IsSystemCodePage(Result) then
    if Field.DataType = ftString then
      Result := 0
    else
      Result := DefaultSystemCodePage;
{$ELSE}
  if Result <> FIBCodePageUTF8 then
    Result := 0;
{$ENDIF}
end;

function IsVisibleRecord:boolean;
var
 vBuff:TRecordBuffer;
begin

  if drsInMoveRecord in FRunState then
  begin
   Result := True;
   Exit;
  end;

  if Filtered then
  begin
   vBuff:=AllocRecordBuffer;
   try
    FCurrentRecord:=RecI;
    ReadRecordCache(RecI, vBuff, False);
    Result:=IsVisible(vBuff);
   finally
    FreeMem(vBuff);
   end;
  end
  else
  if FCacheModelOptions.FCacheModelKind=cmkStandard then
  begin
    if UniDirectional then
     vBuff :=FRecordsCache.PRecBuffer((RecI mod BufferChunks) +1,False)-DiffSizesRecData
    else
     vBuff :=FRecordsCache.PRecBuffer(RecI+1,False)-DiffSizesRecData;
    Result:=IsVisibleStat(vBuff);
  end
  else
    Result:=True;  
end;


procedure AdjustOrders(L, R: Integer);
var
  I, J: Integer;
  P: Integer;
  T: TSortFieldInfo;
  P1:Pointer;
  v :Variant;
begin
  repeat
    I := L;
    J := R;
    P := vSortInfos[(L + R) shr 1].InOrderIndex;
    repeat
      while vSortInfos[I].InOrderIndex< P do
        Inc(I);
      while vSortInfos[J].InOrderIndex> P do
        Dec(J);
      if I <= J then
      begin
        if I<>J then
        begin
          T := vSortInfos[I];
          vSortInfos[I] := vSortInfos[J];
          vSortInfos[J] := T;
          P1:=fl.List^[I];
          fl.List^[I]:=fl.List^[J];
          fl.List^[J]:=P1;
          v :=KeyValues[I];
          KeyValues[I]:=KeyValues[J];
          KeyValues[J]:=v;
        end;
        Inc(I);
        Dec(J);
      end;
    until I > J;
    if L < J then
      AdjustOrders( L, J);
    L := I;
  until I >= R;
end;

function  InitSortInfos:boolean;
var
   i:integer;
   NeedAdjustOrder:boolean;
   vCallAsSorted:boolean;
begin
  vCallAsSorted:=eloInSortedDS in Options;
  if not vCallAsSorted then
  begin
    Result := False;
    Exit;
  end;
    
  NeedAdjustOrder:=False;
  SetLength(vSortInfos,fld_cnt);
  for i:=0 to fld_cnt-1 do
  begin
   if IsSortedField(TField(fl.List^[i]),vSortInfos[i]) then
   begin
    if vSortInfos[i].InOrderIndex<>Succ(i) then
       NeedAdjustOrder:=True;
   end
   else
   begin
     Result := False;
     Exit;
   end;
  end;

  if NeedAdjustOrder then
   AdjustOrders(0,fld_cnt-1);


  for i:=0 to fld_cnt-1 do
   if (vSortInfos[i].InOrderIndex<>Succ(i)) or
    ((TField(fl.List^[i]).DataType in [ftString,ftWideString,ftGuid]) and
      not (vCallAsSorted and not (eloCaseInsensitive in Options))
    )
   then
   begin
     Result := False;
     Exit;
   end;
  Result:=True;
end;


// Converted to bytes, such a key would become similar text and find another value
function HasUnsupportedChars(const Key: Variant): Boolean;
var
  UnsupportedChars: TFIBUnsupportedChars;
  Bytes: FIBByteString;
begin
  if Assigned(Database) then
    UnsupportedChars := Database.UnsupportedChars
  else
    UnsupportedChars := ucRaise;
  Result := VarIsStr(Key) and (VarType(Key) <> varString) and
    not TryEncodeString(VarToStr(Key), FIBCodePageSystem, UnsupportedChars, Bytes);
end;

procedure  AdjustKeys;
var
      i:integer;
      CalcSize:integer;
      fdt  :TFieldType ;
      CurrencyKey: Currency;
      BcdKey: TBcd;
      ScaledKey: Int64;
      Scale: Byte;
      KeyFits, KeyNegative: Boolean;
      MSecsKey: Double;
begin
  CalcSize:=0;
  SetLength(CodePages, fl.Count);
  SetLength(DateAdjusted, fl.Count);
  SetLength(KeyOverflow, fl.Count);
  KeyUnsupported := False;
  for i:=Pred(fl.Count) downto 0 do
  begin
     CodePages[i] := LocateCodePage(TField(fl.List^[i]));

     if TField(fl.List^[i]).FieldKind in [fkCalculated, fkLookup] then
     begin
        Inc(CalcSize,TField(fl.List^[i]).DataSize)
     end;
     if VarIsNull(KeyValues[i]) or VarIsEmpty(KeyValues[i]) then
     begin
       KeyValues[i]:=null;
       Continue
     end
     else
     if VarType(KeyValues[i])= varBoolean then
      if KeyValues[i] then
       KeyValues[i]:=1
      else
       KeyValues[i]:=0;

     fdt  :=TField(fl.List^[i]).DataType ;
     if (fdt = ftString) and (CodePages[i] <> 0) then
       fdt := ftWideString;
     case fdt  of
      ftString  :
      begin
       if HasUnsupportedChars(KeyValues[i]) then
         KeyUnsupported := True;
       if eloCaseInsensitive in Options then
       begin
         KeyValues[i]:=AnsiUpperCase(KeyValues[i]);
        {$IFDEF D2009+}
         KeyValues[i]:=VarAsType(KeyValues[i],varString);
        {$ENDIF}
       end
       else
        KeyValues[i]:=VarAsType(KeyValues[i],varString);
      end;
      ftSmallint: KeyValues[i]:=VarAsType(KeyValues[i],varSmallInt);
      ftInteger : KeyValues[i]:=VarAsType(KeyValues[i],varInteger);
      ftBoolean : KeyValues[i]:=VarAsType(KeyValues[i],varByte);
      ftFloat   : KeyValues[i]:=VarAsType(KeyValues[i],varDouble);
      ftCurrency: KeyValues[i]:=VarAsType(KeyValues[i],varCurrency);
      ftWideString :
      begin
       if CodePages[i] <> 0 then
       begin
         if eloCaseInsensitive in Options then
         begin
          KeyValues[i]:=WideUpperCase(KeyValues[i]);
         end
         else
         begin
          KeyValues[i]:=VarAsType(KeyValues[i],varOleStr);
         end
       end
       else
       begin
         if eloCaseInsensitive in Options then
           KeyValues[i]:=AnsiUpperCase(KeyValues[i])
         else
          KeyValues[i]:=VarAsType(KeyValues[i],varString);
       end
      end;
      ftLargeint   : KeyValues[i]:=VarAsType(KeyValues[i],varInt64);
      ftBCD        :
        begin
          // exact, rounded half away from zero to the scale of the field as AsBCD
          if VarType(KeyValues[i]) = varCurrency then
          begin
            CurrencyKey := KeyValues[i];
            KeyNegative := CurrencyKey < 0;
            KeyFits := RescaleInt64(PInt64(@CurrencyKey)^, 4, TField(fl.List^[i]).Size, ScaledKey);
          end
          else
          begin
            BcdKey := VarToBcd(KeyValues[i]);
            KeyNegative := BcdKey.SignSpecialPlaces and $80 <> 0;
            KeyFits := BCDToInt64WithScale(BcdKey, ScaledKey, Scale) and
              RescaleInt64(ScaledKey, Scale, TField(fl.List^[i]).Size, ScaledKey);
          end;
          if not KeyFits then
          begin
            ScaledKey := 0;
            if KeyNegative then
              KeyOverflow[i] := -1
            else
              KeyOverflow[i] := 1;
          end;
          KeyValues[i] := ScaledKey;
        end;
      ftTime:
      begin
       KeyValues[i]:= VarAsType(KeyValues[i],varDate);
       KeyValues[i]:= DateTimeToTimeStamp(KeyValues[i]).Time
      end   ;
      ftDate:
      begin
       KeyValues[i]:= VarAsType(KeyValues[i],varDate);
       KeyValues[i]:= DateTimeToTimeStamp(KeyValues[i]).Date
      end;
      ftDateTime:
      begin
       // a text key has no milliseconds; a Double key (EncodeDate + EncodeTime) is a TDateTime
       if VarIsStr(KeyValues[i]) then
         DateAdjusted[i] := True;
       // compared in milliseconds: two TDateTime of the same instant can differ in the last bits
       MSecsKey := TimeStampToMSecs(DateTimeToTimeStamp(VarAsType(KeyValues[i], varDate)));
       KeyValues[i] := MSecsKey;
      end;
      ftGuid:
        KeyValues[i]:=VarAsType(KeyValues[i],varString);
      // converted once, VarToBcd of a FMTBcd variant in the compare is a copy
      ftFMTBcd:
        KeyValues[i]:=VarFMTBcdCreate(VarToBcd(KeyValues[i]));
     end;
  end;
  if CalcSize>0 then
   GetMem(vCalcBuffer,CalcSize)
  else
   vCalcBuffer:=nil
end;


procedure IsFinishSearch;
begin
  case LocateKind of
   lkStandard,lkNext:
   begin
     if FCacheModelOptions.FCacheModelKind=cmkStandard then
     begin
      FinishSearch:=RecI>=FRecordCount;
      if FinishSearch and not (eloInFetchedRecords in Options) then
        FinishSearch:=FetchNext(1)=0;
     end
     else
     begin
      FinishSearch:=RecI>vPartition.EndPartRecordNo
     end;
   end;
   lkPrior:
   begin
    if FCacheModelOptions.FCacheModelKind=cmkStandard then
     FinishSearch:=RecI<0
    else
     FinishSearch:=RecI<vPartition.BeginPartRecordNo
   end;
  end;
end;

var
 StrValue,sKey:Ansistring; // used in CompareValues



function CompareValues:boolean;
var
  i:integer;
  p:Pointer;
  vIsString:boolean;
  L:integer;
  cResult:shortInt;
  InitStrValue:boolean;
  ts:TTimeStamp;
  fi:PFIBFieldDescr;
  dv:Double;
  fn:Integer;
  vConv: TBcd; // Firebird 4 values converted for comparison
  fdt: TFieldType;
  CodePage: Word;
  function UDFCompStr(const s:Ansistring):integer;
  begin
   Result:=CompareFieldValues(TField(fl.List^[i]),KeyValues[i],s )
  end;

  function UDFCompWideStr(const s:Widestring):integer;
  begin
   Result:=CompareFieldValues(TField(fl.List^[i]),WideKey,s )
  end;

  procedure ChangeArrowInSorted;
  begin
          case fdt of
           ftString    :
           begin
            if not InitStrValue then
             StrValue:=PAnsiString(p)^;
             if eloCaseInsensitive in Options then
              StrValue:=AnsiUppercase(StrValue);
             Arrow:=TArrow(vSortInfos[i].Asc xor  (UDFCompStr(StrValue)>0))
           end;
           ftWideString:
           // WideKey and WideValue set by CompareValues
           begin
             if eloCaseInsensitive in Options then
              DoWideUppercase(WideValue);
              Arrow:=TArrow(vSortInfos[i].Asc xor  (UDFCompWideStr(WideValue)>0))
           end;
          else
           Arrow:=TArrow(vSortInfos[i].Asc xor (cResult< 0));
          end  ;
  end;


  function NonStrFieldCompare:boolean;
  begin
          // Firebird 4 types are cached in the server format,
          // convert them to the format of the field buffer
          if fi <> nil then
            case fi^.fdDataType of
              SQL_INT128, SQL_DEC16, SQL_DEC34:
              begin
                if not CacheToBcd(fi, p, vConv) then
                begin
                  // NaN, Infinity and values out of TBcd range are never equal
                  cResult := 1;
                  Result := False;
                  Exit;
                end;
                p := @vConv;
              end;
              SQL_TIME_TZ_EX:
              begin
                PInteger(@vConv)^ := FBTimeTZToMSecs(PISC_TIME_TZ_EX(p)^);
                p := @vConv;
              end;
              SQL_TIMESTAMP_TZ_EX:
              begin
                PDouble(@vConv)^ := FBTimeStampTZToMSecs(PISC_TIMESTAMP_TZ_EX(p)^);
                p := @vConv;
              end;
            end;
          // Non string fields compare
              case TField(fl.List^[i]).DataType of
               ftSmallInt:
                begin
                   if PSmallInt(P)^=TVarData(KeyValues[i]).VSmallInt then
                    cResult:=0
                   else
                   if PSmallInt(P)^>TVarData(KeyValues[i]).VSmallInt then
                    cResult:=1
                   else
                    cResult:=-1;
                end;
               ftInteger,ftDate,ftTime:
               begin
                 if (fi=nil) or (fi.fdDataSize=4) or (fi^.fdDataType = SQL_TIME_TZ_EX) then
                 begin
                   if PInteger(P)^=TVarData(KeyValues[i]).VInteger then
                    cResult:=0
                   else
                   if PInteger(P)^>TVarData(KeyValues[i]).VInteger then
                    cResult:=1
                   else
                    cResult:=-1;
                 end
                 else
                 begin
                   if PSmallInt(P)^=TVarData(KeyValues[i]).VInteger then
                    cResult:=0
                   else
                   if PSmallInt(P)^>TVarData(KeyValues[i]).VInteger then
                    cResult:=1
                   else
                    cResult:=-1;
                 end
               end;
               ftFloat  :
               begin
                 if fi=nil then
                 begin
                   if Abs(PDouble(P)^-TVarData(KeyValues[i]).VDouble)<1E-11  then
                    cResult:=0
                   else
                   if PDouble(P)^>TVarData(KeyValues[i]).VDouble then
                    cResult:=1
                   else
                    cResult:=-1;
                 end
                 else
                 begin
                  case fi^.fdDataType of
                   SQL_FLOAT:
                     dv:=PSingle(P)^;
                   SQL_LONG :
                     dv:=PLong(P)^/E10[-fi^.fdDataScale];
                   SQL_SHORT:
                     dv:=PShort(P)^/E10[-fi^.fdDataScale]
                  else
                   dv:=PDouble(P)^
                  end;

                   if Abs(dv-TVarData(KeyValues[i]).VDouble)<1E-11  then
                    cResult:=0
                   else
                   if dv>TVarData(KeyValues[i]).VDouble then
                    cResult:=1
                   else
                    cResult:=-1;
                 end
               end;

               ftBCD    :
               begin
                if KeyOverflow[i] <> 0 then
                 cResult := -KeyOverflow[i]
                else
                if Int64(P^)=TVarData(KeyValues[i]).VInt64 then
                 cResult:=0
                else
                if Int64(P^)>TVarData(KeyValues[i]).VInt64 then
                 cResult:=1
                else
                 cResult:=-1;
               end;
               ftBoolean:
               begin
                if Byte(P^)=TVarData(KeyValues[i]).VByte then
                 cResult:=0
                else
                if Byte(P^)>TVarData(KeyValues[i]).VByte then
                 cResult:=1
                else
                 cResult:=-1;
               end;
               ftDateTime :
               begin
                ts := MSecsToTimeStamp(Round(PDouble(P)^));
                if DateAdjusted[i] then
                  ts.Time := ts.Time - (ts.Time mod 1000);
                dv := TimeStampToMSecs(ts);
                if dv = TVarData(KeyValues[i]).VDouble then
                 cResult:=0
                else
                if dv > TVarData(KeyValues[i]).VDouble then
                 cResult:=1
                else
                 cResult:=-1
               end   ;
               ftLargeint:
                if Int64(P^)=TVarData(KeyValues[i]).VInt64 then
                 cResult:=0
                else
                if Int64(P^)>TVarData(KeyValues[i]).VInt64 then
                 cResult:=1
                else
                 cResult:=-1;
               ftGuid:
               begin
                cResult :=CompareStrAndGuid(PGuid(P),AnsiString(TVarData(KeyValues[i]).VString));
               end;
               ftFMTBcd:
                 cResult := BcdCompare(TBcd(p^), VarToBcd(KeyValues[i]));
              end;
              Result:=cResult=0
      end;

begin
      i := 0; cResult:=0;
      Result := True;
      Arrow :=arForward;
      while (Result  and (i < fld_cnt)) do
      begin
        InitStrValue:=False;
        p:=vCalcBuffer;
        GetFieldDataPointer(TField(fl.List^[i]),RecI,vIsString,p);
        fn:=TField(fl.List^[i]).FieldNo;
        if fn>=1 then
         fi:=vFieldDescrList[fn-1]
        else
         fi:=nil;


        if TVarData(KeyValues[i]).VType = varNull then // After cast. varByRef or varVariant can't be
        begin
          if p=nil then
          begin
            Inc(i);
            Continue;
          end
          else
          begin
            Result := False;
            if (eloInSortedDS in Options) then
             if FIsClientSorting then
              Arrow:=TArrow(vSortInfos[i].Asc)
             else
              Arrow:=TArrow(vSortInfos[i].NullsFirst);
            Exit;
          end;
        end
        else
        begin
          if p=nil then
          begin
            Result := False;
            if (eloInSortedDS in Options) then
             if FIsClientSorting then
              Arrow:=TArrow(not vSortInfos[i].Asc)
             else
              Arrow:=TArrow(not vSortInfos[i].NullsFirst);
            Exit;
          end;
        end;
        fdt  :=TField(fl.List^[i]).DataType;
        CodePage := CodePages[i];
        if (fdt = ftString) and (CodePage <> 0) then
          fdt := ftWideString;
        if Result then
        begin
          if  (Options-[eloInFetchedRecords]=[])
           and (CodePage = 0) and ((fdt = ftString) or (fdt = ftWideString))
          then
          begin
            sKey:=AnsiString(TVarData(KeyValues[i]).VString);

            if Options-[eloInFetchedRecords]=[] then
            begin
             if vIsString then
             begin
              if poTrimCharFields in Self.Options then
              begin
                 L:=Length(PAnsiString(p)^);
                 if (L>0) and (PAnsiString(p)^[L]=' ')  then
                 begin
                  while (L>0) and (PAnsiString(p)^[L]=' ') do
                   Dec(L);
                  Result :=(L=Length(sKey)) and CompareMem(@PAnsiString(p)^[1],@sKey[1],L);
                 end
                 else
                 begin
                  Result :=(L=Length(sKey)) and (sKey=PAnsiString(p)^)
                 end
              end
              else
              begin
               Result :=sKey=PAnsiString(p)^;
              end
             end
             else
             begin
              L:=StrScan(PAnsiChar(p),#0)-PAnsiChar(p);
              if L>TField(fl.List^[i]).Size then
               L:=TField(fl.List^[i]).Size;
              if poTrimCharFields in Self.Options then
               while (L>0) and (PAnsiChar(p)[L-1]=' ') do
                Dec(L);
              Result :=(L=Length(sKey)) and CompareMem(PAnsiChar(p),@sKey[1],L);
             end;
            end
          end
          else
//          case TField(fl.List^[i]).DataType  of
           case fdt  of

            ftString:
            begin
             sKey:=AnsiString(TVarData(KeyValues[i]).VString);
             InitStrValue:=True;
             if vIsString then
             begin
              StrValue:=PAnsiString(p)^;
              UniqueString (StrValue);
              if poTrimCharFields in Self.Options then
              begin
               L:=Length(StrValue) ;
               while (L>0) and (PAnsiChar(p)[L-1]=' ') do
                Dec(L);
               SetLength(StrValue,L)
              end;
          //      DoTrimRight(StrValue)
             end
             else
             begin
              L:=StrScan(PAnsiChar(p),#0)-PAnsiChar(p);
              if L>TField(fl.List^[i]).Size then
               L:=TField(fl.List^[i]).Size;

              if poTrimCharFields in Self.Options then
              while (L>0) and (PAnsiChar(p)[L-1]=' ') do
               Dec(L);
              SetString(StrValue,PAnsiChar(p),L);
             end;

             if (eloPartialKey in Options) then
             begin
              if (eloCaseInsensitive in Options) then
               {$IFDEF D2009+}
                DoAnsiUpperCase(StrValue)   ;
               {$ELSE}
                StrValue:=AnsiUpperCase(StrValue);
               {$ENDIF}
              Result :=IsBeginPartStr(sKey,StrValue)
             end
             else
             if  (eloWildCards in Options) then
             begin
              if (eloCaseInsensitive in Options) then
               {$IFDEF D2009+}
                DoAnsiUpperCase(StrValue)    ;
               {$ELSE}
                StrValue:=AnsiUpperCase(StrValue);
               {$ENDIF}
              Result:= SQLMaskCompareAA(StrValue,sKey)
             end
             else
             if (eloCaseInsensitive in Options) then
             begin //eloCaseInsensitive in Options
              {$IFDEF D2009+}
               Result:=AnsiCompareTextAA(sKey, StrValue)=0;
              {$ELSE}
               Result:=AnsiCompareText(sKey, StrValue)=0;
              {$ENDIF}
             end
             else
             // eloSorted
               Result:=sKey = StrValue
            end;
            ftWideString:
            begin
            // Options<>[]
              WideKey:=TVarData(KeyValues[i]).VOleStr;
              if CodePage = 0 then
                CodePage := FIBCodePageUTF8;
              begin
               if vIsString then
               begin
                WideValue := DecodeWideString(PFIBByteString(p)^, CodePage);
                if poTrimCharFields in Self.Options then
                   DoTrimRight(WideValue)
               end
               else
               begin
                if TField(fl.List^[i]).FieldNo<0 then
                begin
                  {$IFDEF D2009+}
                   {$IFDEF D_XE}
                    WideValue:=PWideChar(p)
                   {$ELSE}
                    WideValue:=UTF8ToString(PAnsiChar(P))
                   {$ENDIF}
          			 {$ELSE}
                    WideValue:=UTF8Decode(PChar(P))
			           {$ENDIF}
                    ;
//                  WideValue:=PWideChar(p);
                  if poTrimCharFields in Self.Options then
                   DoTrimRight(WideValue)
                end
                else
                begin
                  L:=StrScan(PAnsiChar(p),#0)-PAnsiChar(p);
                  if L>TField(fl.List^[i]).DataSize-1 then
                   L:=TField(fl.List^[i]).DataSize-1;

                  if poTrimCharFields in Self.Options then
                  while (L>0) and (PAnsiChar(p)[L-1]= ' ') do
                   Dec(L);
                  SetString(StrValue,PAnsiChar(p),L);
                  WideValue := DecodeWideString(StrValue, CodePage);
                end
               end;

               if (eloPartialKey in Options) then
               begin
                if (eloCaseInsensitive in Options) then
                 DoWideUpperCase(WideValue);
                Result :=IsBeginPartStr(WideKey,WideValue)
               end
               else
               if  (eloWildCards in Options) then
               begin
                if (eloCaseInsensitive in Options) then
                 DoWideUpperCase(WideValue);
                Result:= SQLMaskCompare(WideValue,WideKey)
               end
               else
                if (eloCaseInsensitive in Options) then
                 Result:=WideCompareText(WideValue,WideKey)=0 //eloCaseInsensitive in Options
                else
                 Result:=WideKey=WideValue

              end
            end       // ftWideString *)
            else
             Result:=NonStrFieldCompare
            end
          end;


         if not Result and (eloInSortedDS in Options) then
         begin
         // for sorted
          ChangeArrowInSorted;
          Exit;
        end;
        Inc(i);
      end;

end;

procedure FindFirst;
var
   GoodRec:Integer;
   sRecI  :Integer;
begin
  // Already find  record in sorted dataset
  // Goto first suitable record
  if (LocateKind<>lkStandard) or not (eloInSortedDS in Options) then
    Exit;
  sRecI:=RecI;
  if IsVisibleRecord and (RecI+1<>vIgnoreLocRecno) then
   GoodRec:=RecI
  else
   GoodRec:=-1;
  while Result and (RecI>0)  do
  begin
   Dec(RecI);
   if IsVisibleRecord and (RecI+1<>vIgnoreLocRecno)  then
   begin
    Result:=CompareValues;
    if Result then
     GoodRec:=RecI;
   end;
  end;
  if GoodRec>-1 then
  begin
    RecI:=GoodRec;
    Result := True;
    Exit;
  end
  else
  begin
   RecI:=sRecI;
   Result := True;
   while Result and(RecI<FRecordCount-1) do
   begin
    Inc(RecI);     
    if IsVisibleRecord and (RecI+1<>vIgnoreLocRecno) then
    begin
      Result:=CompareValues;
      if Result then
      begin
       GoodRec:=RecI;
       Break
      end;
    end;
   end;
   if GoodRec>-1 then
   begin
    RecI:=GoodRec;
    Result := True;
   end
   else
    Result :=False
  end;
end;

begin
  CheckActive;
  Result := False;
  vCalcBuffer:=nil;  
  if IsEmpty then
   Exit;
  rc:=-1;
  rc1:=-1;
  if State in [dsEdit,dsInsert] then
   Post;
  // the visibility check of a filtered dataset moves FCurrentRecord
  SavedCurrentRecord := FCurrentRecord;
  NowInFetched:=True;
  vIgnoreRecChecked  :=False;
  fl := TFIBList.Create;
  try
    GetFieldList(fl, KeyFields);
    fld_cnt     := fl.Count;
//    SetLength(wsA,fl.Count);
    if fl.Count=0 then
     Exit;


    Result      := False;

    AdjustKeys;
    // eloNearest still needs the position of the similar text
    if KeyUnsupported and not (eloNearest in Options) then
      Exit;
    if InitSortInfos then
      Include(Options,eloInSortedDS)   // Force use SortInfo
    else
      Exclude(Options,eloInSortedDS); // SortInfo not Valid

    if FromBegin then
    begin
     if FCacheModelOptions.FCacheModelKind=cmkStandard then
      RecI := 0
     else
      RecI :=vPartition.BeginPartRecordNo;
     if RecI+1=vIgnoreLocRecno then
     begin
       Inc(RecI);
       if RecI >= FRecordCount then
         Exit;
     end;
    end
    else
    case LocateKind of
     lkNext :
     begin
      RecI :=GetRealRecNo;
      if RecI+1=vIgnoreLocRecno then
       Inc(RecI);

      case FCacheModelOptions.CacheModelKind  of
       cmkStandard :
         if RecI >= FRecordCount then
          begin
           if FetchNext(RecI-FRecordCount+1)<RecI-FRecordCount+1 then
            Exit;
          end;
      else
       IsFinishSearch;
       if FinishSearch then
        Exit;
      end;
     end;
     lkPrior:
     begin
      RecI :=GetRealRecNo-2;
      if RecI+1=vIgnoreLocRecno then
       Dec(RecI);
     end;
     lkStandard:RecI :=0;
    end;
    if FCacheModelOptions.CacheModelKind=cmkStandard then
    begin
     if RecI >= FRecordCount then
      RecI := FRecordCount-1;
    end;
    if (eloInSortedDS in Options) then
    begin
      Result:= CompareValues;

      if  not Result then
      begin
        case LocateKind of
         lkStandard,lkNext :
            if Arrow=arBackward then
                   Exit;
         lkPrior: if Arrow=arForward then
                    Exit;
        end;
        RecI:=FRecordCount-1;
        if (RecI+1=vIgnoreLocRecno) then
        if RecI=0 then
         Exit 
        else
        begin
          Dec(RecI); 
          vIgnoreRecChecked:=True
        end;
        Result:=CompareValues;
      end;
      if Result then
      begin
        FindFirst;
        Exit;
      end;

      if Arrow=arForward then
      begin
//     Data no fetched yet
       NowInFetched:=False;
       RecI:=FRecordCount;
       if (eloInFetchedRecords in Options) or (FetchNext(1)= 0) then
        Exit;
      end
      else
      begin
       rc1:=RecI;
       RecI:=0;
       if (vIgnoreLocRecno=1) then
        if  not vIgnoreRecChecked  then
        begin
         Inc(RecI);
         vIgnoreRecChecked:=True
        end;
        rc:=RecI
      end;
    end;

    IsFinishSearch;

    while (not Result) and not FinishSearch do
    begin
      if (eloInSortedDS in Options) and NowInFetched then
      begin
       if rc=vIgnoreLocRecno then
        Inc(rc);
       if rc1=vIgnoreLocRecno then
        Dec(rc1);
       if  (rc>rc1) then
        Break;

       RecI:=((rc1+rc) div 2);
       if (RecI+1=vIgnoreLocRecno) then
       begin
         if  vIgnoreRecChecked then
          Exit
         else
         begin
          Inc(RecI);
          vIgnoreRecChecked:=True
         end;
       end;
      end;
      Result:=CompareValues;

      if Result then
      begin
       if (eloInSortedDS in Options) then
       begin
        FindFirst;
        Exit;
       end
       else
        Result:=IsVisibleRecord;
      end;

      if not Result then
       if (eloInFetchedRecords in Options) then
       begin
         case LocateKind of
          lkStandard,lkNext:
          begin
           Inc(RecI);
           IsFinishSearch;
          end;
          lkPrior:
          begin
           Dec(RecI);
           IsFinishSearch;
          end;
         end;
       end
       else
       if not (eloInSortedDS in Options) then
       begin
        if LocateKind=lkPrior then
        begin
           Dec(RecI);
           IsFinishSearch;
        end
        else
        begin
          Inc(RecI);
          IsFinishSearch;
        end;
       end
       else
// eloInSortedDS in Options
       if NowInFetched then
       begin
         case Arrow of
         arForward :
             begin
              if rc=RecI+1 then
                Break
              else
               rc:=RecI+1;
             end;
         else
          if rc1=RecI-1 then
           Break
          else
           rc1:=RecI-1;
         end
       end
       else
       begin
        case Arrow of
         arForward :
         begin
          Inc(RecI);
          IsFinishSearch;
         end;
         arBackward:
          Break
        end
       end
    end;

  finally
    fl.Free;
    FreeMem(vCalcBuffer);
    if Result then
    begin
       SetRealRecno(RecI+1,ResyncToCenter);
       CursorPosChanged;
       DataEvent(deDataSetChange,0)
    end
    else
    if (eloNearest in Options) and (eloInSortedDS in Options)
    then
    begin
       if  (Arrow=arForward) then
        SetRealRecno(RecI+2,ResyncToCenter)
       else
        SetRealRecno(RecI+1,ResyncToCenter);
       DataEvent(deDataSetChange,0);        
       CursorPosChanged;
    end
    else
      FCurrentRecord := SavedCurrentRecord;
  end;
end;
{$ENDIF}
