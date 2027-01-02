program LocateInlineText;

{$APPTYPE CONSOLE}

uses
  System.SysUtils, System.Classes, System.StrUtils, Data.DB,
  FIBDataSet, FIBDatabase, FIBProps;

//------------------------------------------------------------------------------
// 2027-01-02: Ertan
// A full UTF8 field has no spare byte for a terminator in the record cache.
procedure CheckLocate(const AData: TFIBDataSet);
const
  CQuery = '''
    select cast(rpad(_utf8 x'F09F8C8D', %0:d, _utf8 x'F09F8C8D') as %1:s(%0:d) character set utf8) as V,
           cast(%2:d as integer) as ADJACENT
      from rdb$database
    ''';
var
  LChecks: Integer;
  LFailures: Integer;

  //----------------------------------------------------------------------------
  procedure CheckField(const AType: string; const AWidth, AAdjacent: Integer);
  var
    LValue: string;

    //--------------------------------------------------------------------------
    procedure Expect(const ALabel, AKey: string; const AOptions: TLocateOptions; const AExpected: Boolean);
    begin
      Inc(LChecks);
      if AData.Locate('V', AKey, AOptions) <> AExpected then
      begin
        Inc(LFailures);
        Writeln(AType, '(', AWidth, ') adjacent=', AAdjacent, ' ', ALabel);
      end;
    end;

  begin
    LValue := DupeString('🌍', AWidth);
    AData.SelectSQL.Text := Format(CQuery, [AWidth, AType, AAdjacent]);
    AData.Open();
    try
      if (AData.FieldByName('V').AsString <> LValue) or
        (AData.FieldByName('ADJACENT').AsInteger <> AAdjacent) then
        raise Exception.Create('Unexpected field value');
      Expect('exact', LValue, [], True);
      Expect('case-insensitive', LValue, [loCaseInsensitive], True);
      Expect('prefix', LValue, [loPartialKey], True);
      // 65 in the next field must not supply an extra 'A'.
      Expect('longer', LValue + 'A', [], False);
      Expect('longer-prefix', LValue + 'A', [loPartialKey], False);
    finally
      AData.Close();
    end;
  end;

begin
  LChecks := 0;
  LFailures := 0;
  for var I := 1 to 6 do
    for var I2 in [0, 1, 65] do
    begin
      CheckField('char', I, I2);
      CheckField('varchar', I, I2);
    end;
  Writeln('checks=', LChecks, ' failures=', LFailures);
  if LFailures > 0 then
    ExitCode := 1;
end;

//------------------------------------------------------------------------------
procedure Run();
var
  LDb: TFIBDatabase;
  LTx: TFIBTransaction;
  LData: TFIBDataSet;
begin
  if GetEnvironmentVariable('FIB_TEST_DATABASE').IsEmpty or
    GetEnvironmentVariable('FIB_TEST_CLIENT').IsEmpty then
    raise Exception.Create('Set FIB_TEST_DATABASE and FIB_TEST_CLIENT');
  LDb := TFIBDatabase.Create(nil);
  try
    LDb.LibraryName := GetEnvironmentVariable('FIB_TEST_CLIENT');
    LDb.DBName := GetEnvironmentVariable('FIB_TEST_DATABASE');
    LDb.SQLDialect := 3;
    LDb.DBParams.Add('user_name=' + GetEnvironmentVariable('ISC_USER'));
    LDb.DBParams.Add('password=' + GetEnvironmentVariable('ISC_PASSWORD'));
    LDb.DBParams.Add('lc_ctype=UTF8');
    LDb.Open();
    LTx := TFIBTransaction.Create(LDb);
    LTx.DefaultDatabase := LDb;
    LTx.TPBMode := tpbDefault;
    LTx.TRParams.Add('read');
    LTx.StartTransaction();
    try
      LData := TFIBDataSet.Create(LDb);
      LData.Database := LDb;
      LData.Transaction := LTx;
      CheckLocate(LData);
    finally
      LTx.Rollback();
    end;
  finally
    LDb.Free();
  end;
end;

begin
  try
    Run();
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ' ', E.Message);
      ExitCode := 2;
    end;
  end;
end.
