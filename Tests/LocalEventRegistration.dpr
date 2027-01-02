program LocalEventRegistration;

{$APPTYPE CONSOLE}

// 2027-01-02: Ertan
// Build with the FIBPlus Source directory on the search path. Use two names
// for the same disposable database: FIB_TEST_DATABASE (local path, XNET)
// and FIB_TEST_TCP (loopback TCP). Set FIB_TEST_CLIENT, ISC_USER and ISC_PASSWORD.
// LocalEventRegistration [rounds] [sync|async]. A timing-sensitive regression test.

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.SyncObjs,
  System.Diagnostics, FIBDatabase, FIBEventAlerter;

type
  TProbe = class
  private
    FListener: TFIBDatabase;
    FControl: TFIBDatabase;
    FPublisher: TFIBDatabase;
    FOther: TFIBDatabase;
    FStarted: TEvent;
    FFinished: Integer;
    FEvent: string;
    FReceived: Integer;
    FConfirmed: Integer;
    FErrors: Integer;
    FMissed: Integer;
    FOverlap: Integer;
    function Connection(const AVariable: string): TFIBDatabase;
    function Subscribe(const ADatabase: TFIBDatabase; const ASync: Boolean): TFIBEventAlerter;
    procedure Alert(Sender: TObject; EventName: string; EventCount: Integer);
    procedure Failed(Sender: TObject; E: Exception);
    procedure Race(const AListener: TFIBEventAlerter; const ADelay: Integer);
    procedure Round(const ADelay: Integer; const ASync: Boolean);
  public
    constructor Create();
    destructor Destroy(); override;
    procedure Run(const ARounds: Integer; const ASync: Boolean);
  end;

//------------------------------------------------------------------------------
function Required(const AName: string): string;
begin
  Result := GetEnvironmentVariable(AName);
  if Result.IsEmpty then
    raise Exception.Create('Missing ' + AName);
end;

//------------------------------------------------------------------------------
function TProbe.Connection(const AVariable: string): TFIBDatabase;
begin
  Result := TFIBDatabase.Create(nil);
  try
    Result.LibraryName := Required('FIB_TEST_CLIENT');
    Result.DBName := Required(AVariable);
    Result.SQLDialect := 3;
    Result.DBParams.Add('user_name=' + Required('ISC_USER'));
    Result.DBParams.Add('password=' + Required('ISC_PASSWORD'));
    Result.DBParams.Add('lc_ctype=UTF8');
  except
    Result.Free();
    raise;
  end;
end;

//------------------------------------------------------------------------------
constructor TProbe.Create();
begin
  inherited Create();
  FStarted := TEvent.Create(nil, True, False, EmptyStr);
  FListener := Connection('FIB_TEST_DATABASE');
  FPublisher := Connection('FIB_TEST_DATABASE');
  FOther := Connection('FIB_TEST_DATABASE');
  FControl := Connection('FIB_TEST_TCP');
  FControl.Open();
  FPublisher.Open();
  FOther.Open();
  FOther.Close();
end;

//------------------------------------------------------------------------------
destructor TProbe.Destroy();
begin
  FControl.Free();
  FOther.Free();
  FPublisher.Free();
  FListener.Free();
  FStarted.Free();
  inherited Destroy();
end;

//------------------------------------------------------------------------------
function TProbe.Subscribe(const ADatabase: TFIBDatabase; const ASync: Boolean): TFIBEventAlerter;
begin
  Result := TFIBEventAlerter.Create(nil);
  try
    Result.Database := ADatabase;
    Result.VCLSynchronize := ASync;
    Result.OnEventAlert := Alert;
    Result.OnError := Failed;
    Result.Events.Add(FEvent);
  except
    Result.Free();
    raise;
  end;
end;

//------------------------------------------------------------------------------
procedure TProbe.Alert(Sender: TObject; EventName: string; EventCount: Integer);
begin
  if (EventName <> FEvent) or
    (EventCount <> 1) then
    TInterlocked.Increment(FErrors);
  if TFIBEventAlerter(Sender).Database = FControl then
    TInterlocked.Increment(FConfirmed)
  else
    TInterlocked.Increment(FReceived);
end;

//------------------------------------------------------------------------------
procedure TProbe.Failed(Sender: TObject; E: Exception);
begin
  TInterlocked.Increment(FErrors);
end;

//------------------------------------------------------------------------------
procedure TProbe.Race(const AListener: TFIBEventAlerter; const ADelay: Integer);
var
  LThread: TThread;
  LStart: Int64;
  LWait: Int64;
begin
  FStarted.ResetEvent();
  TInterlocked.Exchange(FFinished, 0);
  LThread := TThread.CreateAnonymousThread(
    procedure
    begin
      FStarted.SetEvent();
      try
        FOther.Open();
      finally
        TInterlocked.Exchange(FFinished, 1);
      end;
    end);
  LThread.FreeOnTerminate := False;
  try
    LThread.Start();
    if FStarted.WaitFor(10000) <> wrSignaled then
      raise Exception.Create('Open did not start');
    LWait := ADelay * TStopwatch.Frequency div 1000000;
    LStart := TStopwatch.GetTimeStamp();
    while TStopwatch.GetTimeStamp() - LStart < LWait do
      TThread.SpinWait(1);
    if TInterlocked.CompareExchange(FFinished, 0, 0) = 0 then
      Inc(FOverlap);
    AListener.RegisterEvents();
    LThread.WaitFor();
    if Assigned(LThread.FatalException) or
      not AListener.Registered then
      raise Exception.Create('Open or registration failed');
  finally
    LThread.Free();
    FOther.Close();
  end;
end;

//------------------------------------------------------------------------------
procedure TProbe.Round(const ADelay: Integer; const ASync: Boolean);
var
  LListener: TFIBEventAlerter;
  LControl: TFIBEventAlerter;
  LStart: UInt64;
begin
  FEvent := 'QA' + Copy(StringReplace(TGUID.NewGuid.ToString, '-', EmptyStr, [rfReplaceAll]), 2, 24);
  TInterlocked.Exchange(FReceived, 0);
  TInterlocked.Exchange(FConfirmed, 0);
  // Use a fresh local attachment so this registration opens an event channel.
  FListener.Open();
  LListener := nil;
  LControl := nil;
  try
    LControl := Subscribe(FControl, False);
    LControl.RegisterEvents();
    if not LControl.Registered then
      raise Exception.Create('TCP control registration failed');
    LListener := Subscribe(FListener, ASync);
    Race(LListener, ADelay);
    LStart := GetTickCount64();
    repeat
      CheckSynchronize(1);
      Sleep(1);
    until GetTickCount64() - LStart >= 50;
    FPublisher.Execute(Format('execute block as begin post_event %s; end', [QuotedStr(FEvent)]));
    LStart := GetTickCount64();
    repeat
      CheckSynchronize(1);
      if (TInterlocked.CompareExchange(FReceived, 0, 0) > 0) and
        (TInterlocked.CompareExchange(FConfirmed, 0, 0) > 0) then
        Break;
      Sleep(1);
    until GetTickCount64() - LStart >= 4000;
    LListener.UnRegisterEvents();
    LControl.UnRegisterEvents();
    if FConfirmed <> 1 then
      raise Exception.Create('TCP control did not receive exactly one event');
    if FReceived = 0 then
      Inc(FMissed)
    else
    if FReceived <> 1 then
      raise Exception.Create('Duplicate event');
  finally
    LListener.Free();
    LControl.Free();
    FListener.Close();
  end;
end;

//------------------------------------------------------------------------------
procedure TProbe.Run(const ARounds: Integer; const ASync: Boolean);
var
  I: Integer;
begin
  for I := 1 to ARounds do
    Round(((I - 1) mod 30) * 50, ASync);
  Writeln('rounds=', ARounds, ' overlap=', FOverlap, ' missed=', FMissed, ' errors=', FErrors);
  if (FOverlap = 0) or
    (FMissed <> 0) or
    (FErrors <> 0) then
    ExitCode := 1;
end;

var
  LProbe: TProbe;
  LRounds: Integer;

begin
  try
    LRounds := 120;
    if ParamCount() > 0 then
      LRounds := StrToInt(ParamStr(1));
    if (LRounds < 1) or
      (ParamCount() > 2) or
      ((ParamCount() = 2) and (ParamStr(2) <> 'sync') and (ParamStr(2) <> 'async')) then
      raise Exception.Create('Usage: LocalEventRegistration [rounds] [sync|async]');
    LProbe := TProbe.Create();
    try
      LProbe.Run(LRounds, ParamStr(2) <> 'async');
    finally
      LProbe.Free();
    end;
  except
    on E: Exception do
    begin
      Writeln('Failed ', E.ClassName, ' ', E.Message);
      ExitCode := 2;
    end;
  end;
end.
