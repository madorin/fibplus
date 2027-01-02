program ParallelLocalAttach;

{$APPTYPE CONSOLE}

uses
  System.SysUtils, System.Classes, System.SyncObjs, FIB, FIBDatabase;

type
  TConnector = class(TThread)
  private
    FDatabase: TFIBDatabase;
    FStart: TEvent;
    FReady: TEvent;
    FFailure: string;
  protected
    procedure Execute(); override;
  public
    constructor Create(const ADatabase: TFIBDatabase; const AStart: TEvent);
    destructor Destroy(); override;
    property Ready: TEvent read FReady;
    property Failure: string read FFailure;
  end;
  TArrayOfWorkers = array[0..1] of TConnector;

//------------------------------------------------------------------------------
// 2027-01-02: Ertan
// Use one connection per worker and release both workers at the same time.
constructor TConnector.Create(const ADatabase: TFIBDatabase; const AStart: TEvent);
begin
  inherited Create(True);
  FDatabase := ADatabase;
  FStart := AStart;
  FReady := TEvent.Create(nil, True, False, EmptyStr);
end;

//------------------------------------------------------------------------------
destructor TConnector.Destroy();
begin
  inherited Destroy();
  FReady.Free();
end;

//------------------------------------------------------------------------------
procedure TConnector.Execute();
begin
  try
    FReady.SetEvent();
    if FStart.WaitFor(30000) <> wrSignaled then
      raise Exception.Create('Start timed out');
    FDatabase.Open();
  except
    on E: EFIBError do
      FFailure := IntToStr(E.IBErrorCode) + ' ' + string(E.SQLState);
    on E: Exception do
      FFailure := E.ClassName;
  end;
end;

//------------------------------------------------------------------------------
procedure Run(const ARounds: Integer);
var
  LConnections: array[0..1] of TFIBDatabase;
  LWorkers: TArrayOfWorkers;
  LStart: TEvent;
  LOwner: TComponent;
  LErrors: Integer;
  LName: string;
begin
  LName := GetEnvironmentVariable('FIB_TEST_DATABASE');
  if LName.IsEmpty or
    GetEnvironmentVariable('FIB_TEST_CLIENT').IsEmpty then
    raise Exception.Create('Set FIB_TEST_DATABASE and FIB_TEST_CLIENT');
  LErrors := 0;
  LOwner := TComponent.Create(nil);
  try
    for var I := Low(LConnections) to High(LConnections) do
    begin
      LConnections[I] := TFIBDatabase.Create(LOwner);
      LConnections[I].LibraryName := GetEnvironmentVariable('FIB_TEST_CLIENT');
      LConnections[I].DBName := LName;
      LConnections[I].DBParams.Add('user_name=' + GetEnvironmentVariable('ISC_USER'));
      LConnections[I].DBParams.Add('password=' + GetEnvironmentVariable('ISC_PASSWORD'));
      LConnections[I].DBParams.Add('lc_ctype=UTF8');
      // Load the client and reject setup errors before testing parallel opens.
      LConnections[I].Open();
      LConnections[I].Close();
    end;

    LStart := TEvent.Create(nil, True, False, EmptyStr);
    try
      for var I := 1 to ARounds do
      begin
        LStart.ResetEvent();
        LWorkers := Default(TArrayOfWorkers);
        try
          for var I2 := Low(LWorkers) to High(LWorkers) do
          begin
            LWorkers[I2] := TConnector.Create(LConnections[I2], LStart);
            LWorkers[I2].Start();
          end;
          for var I2 := Low(LWorkers) to High(LWorkers) do
            if LWorkers[I2].Ready.WaitFor(30000) <> wrSignaled then
              raise Exception.Create('Worker timed out');
          LStart.SetEvent();
          for var I2 := Low(LWorkers) to High(LWorkers) do
          begin
            LWorkers[I2].WaitFor();
            if not string(LWorkers[I2].Failure).IsEmpty then
            begin
              Inc(LErrors);
              Writeln('open ', I, '/', I2, ' ', LWorkers[I2].Failure);
            end;
          end;
        finally
          LStart.SetEvent();
          for var I2 := Low(LWorkers) to High(LWorkers) do
            LWorkers[I2].Free();
        end;
        // Do not race detach against the other worker's attach.
        for var I2 := Low(LConnections) to High(LConnections) do
          LConnections[I2].Close();
      end;
    finally
      LStart.Free();
    end;
  finally
    LOwner.Free();
  end;
  Writeln('attempts=', ARounds * 2, ' failures=', LErrors);
  if LErrors > 0 then
    ExitCode := 1;
end;

begin
  try
    Run(60);
  except
    on E: Exception do
    begin
      Writeln('Setup or cleanup failed: ', E.ClassName);
      ExitCode := 2;
    end;
  end;
end.
