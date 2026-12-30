program UTF8StringFieldWrite;

{$APPTYPE CONSOLE}

// Build FIBPlus and this program with UNICODE_TO_STRING_FIELDS.
// Pass the path to Firebird 2.5 fbembed.dll. Only a new temporary database is used.

uses
  SysUtils, StrUtils, Variants, IOUtils, FIBDatabase, FIBDataSet;

var
  Failures: Integer;

//------------------------------------------------------------------------------
// 2026-12-30: Ertan
// Read the committed row through a separate query, outside the field buffer.
procedure CheckWrite(const AData: TFIBDataSet; const AColumn, AValue, AExpected: string; const AChars: Integer);
var
  LStored: Variant;
begin
  AData.SelectSQL.Text := Format('select %s from FIB_WRITE_TEST', [AColumn]);
  AData.UpdateSQL.Text := Format('update FIB_WRITE_TEST set %0:s = :%0:s', [AColumn]);
  AData.Transaction.StartTransaction();
  try
    AData.Open();
    if not (AData.Fields[0] is TFIBStringField) then
      raise Exception.Create('Rebuild FIBPlus with UNICODE_TO_STRING_FIELDS');
    AData.Edit();
    AData.Fields[0].AsString := AValue;
    AData.Post();
    AData.Close();
    AData.Transaction.Commit();
  finally
    if AData.Transaction.Active then
      AData.Transaction.Rollback();
  end;
  LStored := AData.Database.QueryValues(Format(
    'select %0:s, char_length(%0:s), octet_length(%0:s) from FIB_WRITE_TEST', [AColumn]));
  if (VarToStr(LStored[0]) <> AExpected) or
    (VarToStr(LStored[1]) <> IntToStr(AChars)) or
    (VarToStr(LStored[2]) <> IntToStr(TEncoding.UTF8.GetByteCount(AExpected))) then
  begin
    Inc(Failures);
    Writeln('FAIL ', AColumn, ' characters=', VarToStrDef(LStored[1], 'NULL'),
      ' bytes=', VarToStrDef(LStored[2], 'NULL'));
  end;
end;

//------------------------------------------------------------------------------
procedure Run();
var
  LDb: TFIBDatabase;
  LData: TFIBDataSet;
  LTransaction: TFIBTransaction;
  LText: string;
begin
  if (ParamCount() <> 1) or
    not FileExists(ParamStr(1)) then
    raise Exception.Create('Pass the path to fbembed.dll');
  LDb := TFIBDatabase.Create(nil);
  try
    LDb.LibraryName := ExpandFileName(ParamStr(1));
    LDb.DBName := TPath.Combine(TPath.GetTempPath(), TGUID.NewGuid.ToString() + '.fdb');
    LDb.SQLDialect := 3;
    LDb.DBParams.Text := 'user ''SYSDBA'' default character set utf8';
    LDb.CreateDatabase();
    try
      LDb.Close();
      LDb.DBParams.Text := 'user_name=SYSDBA' + sLineBreak + 'lc_ctype=UTF8';
      LDb.Open();
      LDb.Execute('create table fib_write_test (v1 varchar(1), c1 char(1), v16 varchar(16), v200 varchar(200))');
      LDb.Execute('insert into FIB_WRITE_TEST (V1) values (''x'')');
      LTransaction := TFIBTransaction.Create(LDb);
      LTransaction.DefaultDatabase := LDb;
      LData := TFIBDataSet.Create(LDb);
      LData.Database := LDb;
      LData.Transaction := LTransaction;
      CheckWrite(LData, 'V1', '🌍', '🌍', 1);
      CheckWrite(LData, 'C1', '🌍', '🌍', 1);
      LText := DupeString('🌍', 16);
      CheckWrite(LData, 'V16', LText, LText, 16);
      LText := '🌍' + StringOfChar('a', 198) + 'Ğ';
      CheckWrite(LData, 'V200', LText, LText, 200);
      LText := StringOfChar('a', 199) + '🌍';
      CheckWrite(LData, 'V200', LText, LText, 200);
      // Overlong input still keeps the longest complete prefix.
      CheckWrite(LData, 'V1', 'ab', 'a', 1);
      CheckWrite(LData, 'V1', '🌍x', '🌍', 1);
    finally
      if LDb.Connected then
        LDb.DropDatabase();
    end;
  finally
    LDb.Free();
  end;
end;

begin
  try
    Run();
    Writeln('Failures=', Failures);
    if Failures > 0 then
      ExitCode := 1;
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ' ', E.Message);
      ExitCode := 2;
    end;
  end;
end.
