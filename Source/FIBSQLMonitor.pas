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

unit FIBSQLMonitor;

interface

{$I FIB.inc}
{$IFNDEF NO_MONITOR}
uses

  SysUtils, Windows, Messages, Classes, FIBQuery, ibase,
  FIBDataSet, FIBDatabase
{$IFDEF  INC_SERVICE_SUPPORT}
    , FIBServices
{$ENDIF}
    ;

const
  WM_MIN_FIBSQL_MONITOR = WM_USER;
  WM_MAX_FIBSQL_MONITOR = WM_USER + 512;
  WM_FIBSQL_SQL_EVENT   = WM_MIN_FIBSQL_MONITOR + 1;
  CM_RELEASE            = $B000 + 33; // cut from Controls

type
  TFIBCustomSQLMonitor = class;
  TFIBTraceFlag = (
    tfQPrepare,
    tfQExecute,
    tfQFetch,
    tfConnect,
    tfTransact,
    tfService,
    tfMisc
  );
  TFIBTraceFlags = set of TFIBTraceFlag;

  { TFIBSQLMonitor }
  TFIBSQLEvent = procedure(EventText: String; EventTime: TDateTime) of object;

  TFIBCustomSQLMonitor = class(TComponent)
  private
    FHWnd: HWND;
    FOnSQLEvent: TFIBSQLEvent;
    FTraceFlags: TFIBTraceFlags;
    FActive: Boolean;
    // the traces of the reader thread, from FTraceHead on, owned by the monitor
    FTraces: TList;
    FTraceHead: Integer;
    FTracesLock: TRTLCriticalSection;
    FNotifyPosted: Boolean;
    FDroppedTraces: Integer;
    // set by Destroy: OnSQL can free the monitor during the delivery
    FDestroyedFlag: PBoolean;
    procedure ClearTraces;
    function DequeueTrace: TObject;
    procedure DeliverTraces(var Destroyed: Boolean);
    procedure PostNotify;
    procedure QueueTrace(Trace: TObject);
    procedure MonitorWndProc(var Message: TMessage);
    procedure SetActive(const Value: Boolean);
    procedure SetTraceFlags(aTraceFlags: TFIBTraceFlags);
  protected
    property OnSQL: TFIBSQLEvent read FOnSQLEvent write FOnSQLEvent;
    property TraceFlags: TFIBTraceFlags read FTraceFlags write SetTraceFlags;
    property Active: Boolean read FActive write SetActive default true;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure Release;
    property Handle: HWND read FHWnd;
  end;

  TFIBSQLMonitor = class(TFIBCustomSQLMonitor)
  published
    property OnSQL;
    property TraceFlags;
    property Active;
  end;

  TFIBSavePointOperation = (soSet, soRollBack, soRelease);

  { TFIBSQLMonitorHook }
  TFIBSQLMonitorHook = class(TObject)
  private
    FActive: Boolean;
    FEventsCreated: Boolean;
    procedure CreateEvents;
  protected
    procedure WriteSQLData(const Text: String; DataType: TFIBTraceFlag);
  public
    constructor Create;
    destructor Destroy; override;
    procedure TerminateWriteThread;
    function SQLString(k: Integer): Byte;
    procedure RegisterMonitor(SQLMonitor: TFIBCustomSQLMonitor);
    procedure UnregisterMonitor(SQLMonitor: TFIBCustomSQLMonitor);
    procedure ReleaseMonitor(Arg: TFIBCustomSQLMonitor);
    procedure SQLPrepare(qry: TFIBQuery); virtual;
    procedure SQLExecute(qry: TFIBQuery; const AdditionalMessage: string); virtual;
    procedure SQLFetch(qry: TFIBQuery); virtual;
    procedure DBConnect(db: TFIBDatabase); virtual;
    procedure DBDisconnect(db: TFIBDatabase); virtual;
    procedure TRStart(tr: TFIBTransaction); virtual;
    procedure TRCommit(tr: TFIBTransaction); virtual;
    procedure TRSavepoint(tr: TFIBTransaction; const SavePointName: string; Operation: TFIBSavePointOperation); virtual;
    procedure TRCommitRetaining(tr: TFIBTransaction); virtual;
    procedure TRRollback(tr: TFIBTransaction); virtual;
    procedure TRRollbackRetaining(tr: TFIBTransaction); virtual;
{$IFDEF  INC_SERVICE_SUPPORT}
    procedure ServiceAttach(service: TFIBCustomService); virtual;
    procedure ServiceDetach(service: TFIBCustomService); virtual;
    procedure ServiceQuery(service: TFIBCustomService); virtual;
    procedure ServiceStart(service: TFIBCustomService); virtual;
{$ENDIF}
    procedure SendMisc(Msg: String);
    function GetEnabled: Boolean;
    function GetMonitorCount: Integer;
    procedure SetEnabled(const Value: Boolean);
    property Enabled: Boolean read GetEnabled write SetEnabled default true;
  end;

function MonitorHook: TFIBSQLMonitorHook;
procedure EnableMonitoring;
procedure DisableMonitoring;
function MonitoringEnabled: Boolean;
{$ENDIF}

type
  // Deprecated names of the types renamed in 8.0.0
{$IFNDEF NO_MONITOR}
  TSQLEvent = TFIBSQLEvent deprecated 'Use TFIBSQLEvent';
  TSavePointOperation = TFIBSavePointOperation deprecated 'Use TFIBSavePointOperation';
{$ENDIF}

implementation

{$IFNDEF NO_MONITOR}
uses

{$IFDEF C24}
  System.Types, // for inline funcs
{$ENDIF}
  FIB, FIBPlatforms, StdFuncs, StrUtil;

type

  TFIBTraceObject = class(TObject)
  private
    FDataType: TFIBTraceFlag;
    FMsg: String;
    FTimeStamp: TDateTime;
  public
    constructor Create(const Msg: string; DataType: TFIBTraceFlag);
  end;

  // in place of the traces dropped by a full monitor queue, delivered with any TraceFlags
  TDroppedTracesObject = class(TFIBTraceObject);

  TReleaseObject = class(TObject)
  private
    FHandle: THandle;
  public
    constructor Create(Handle: THandle);
  end;

  // wakes the reader threads waiting for a write, even without monitors or monitoring
  TWakeReadersObject = class(TObject);

  TMonitorWriterThread = class(TThread)
  private
    StopExec: Boolean;
    FStopping: Boolean;
    FMonitorMsgs: TList;
    FQueueLock: TRTLCriticalSection;
    FQueueEvent: THandle;
    function Dequeue: TObject;
  protected
    procedure Lock;
    Procedure Unlock;
    procedure BeginWrite;
    procedure EndWrite;
    procedure Execute; override;
    procedure WakeReaders;
    procedure WriteToBuffer(Trace: TFIBTraceObject);
  public
    constructor Create;
    destructor Destroy; override;
    procedure Enqueue(Item: TObject);
  end;

  TMonitorReaderThread = class(TThread)
  private
    st: TFIBTraceObject;
    FMonitors: TList;
  protected
    procedure BeginRead;
    procedure EndRead;
    procedure ReadSQLData;
    procedure QueueToMonitors;
    procedure Execute; override;
  public
    constructor Create;
    destructor Destroy; override;
    procedure AddMonitor(Arg: TFIBCustomSQLMonitor);
    procedure RemoveMonitor(Arg: TFIBCustomSQLMonitor);

  end;

const
  MonitorHookNames: array [0 .. 5] of String = (
    'FIB.SQL.MONITOR.Mutex',
    'FIB.SQL.MONITOR.SharedMem',
    'FIB.SQL.MONITOR.WriteEvent',
    'FIB.SQL.MONITOR.WriteFinishedEvent',
    'FIB.SQL.MONITOR.ReadEvent',
    'FIB.SQL.MONITOR.ReadFinishedEvent'
  );
  cMonitorHookSize = 2048;
  cMaxBufferSize = cMonitorHookSize - (9 * SizeOf(Integer)) - SizeOf(TDateTime)
    - 2 * SizeOf(Byte);
  cDefaultTimeout = 1000; // 1 seconds
  // per monitor, as the message queue of a thread
  cMaxQueuedTraces = 10000;

var
  FSharedBuffer, FWriteLock, FWriteEvent, FWriteFinishedEvent, FReadEvent,
    FReadFinishedEvent: THandle;
  FBuffer: PAnsiChar;
  FMonitorCount, FReaderCount, FTraceDataType, FQPrepareReaderCount,
    FQExecuteReaderCount, FQFetchReaderCount, FConnectReaderCount,
    FTransactReaderCount, FBufferSize: PInteger;
  FTimeStamp: PDateTime;
  FIsUnicodeVersion: PBoolean;
  FReserved: PByte;

  FFIBWriterThread: TMonitorWriterThread;
  FFIBReaderThread: TMonitorReaderThread;
  _MonitorHook: TFIBSQLMonitorHook;
  bDone: Boolean;
  CS: TRTLCriticalSection;
  bEnabledMonitoring: Boolean;

// FFIBWriterThread is created and freed under CS, any thread can trace
procedure QueueToWriter(Item: TObject);
begin
  EnterCriticalSection(CS);
  try
    if bDone then
    begin
      Item.Free;
      Exit;
    end;
    if not Assigned(FFIBWriterThread) then
      FFIBWriterThread := TMonitorWriterThread.Create;
    FFIBWriterThread.Enqueue(Item);
  finally
    LeaveCriticalSection(CS);
  end;
end;

procedure StopWriterThread(DropPending: Boolean);
var
  Writer: TMonitorWriterThread;
begin
  EnterCriticalSection(CS);
  try
    Writer := FFIBWriterThread;
    FFIBWriterThread := nil;
  finally
    LeaveCriticalSection(CS);
  end;
  if Assigned(Writer) then
  begin
    Writer.StopExec := DropPending;
    Writer.Free;
  end;
end;

  { TFIBCustomSQLMonitor }

constructor TFIBCustomSQLMonitor.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  InitializeCriticalSection(FTracesLock);
  FTraces := TList.Create;
  FActive := true;
  if not(csDesigning in ComponentState) then
  begin
    FHWnd := AllocateHWnd(MonitorWndProc);
    MonitorHook.RegisterMonitor(self);
  end;
  TraceFlags := [tfQPrepare .. tfTransact];
end;

destructor TFIBCustomSQLMonitor.Destroy;
begin
  // a delivery in progress stops at the next trace
  if FDestroyedFlag <> nil then
    FDestroyedFlag^ := True;
  if not(csDesigning in ComponentState) then
  begin
    // the counters are in the shared memory: none after the unit finalization
    // (a form freed by Vcl.Forms) or without shared memory
    if not bDone and (_MonitorHook <> nil) and _MonitorHook.FEventsCreated then
    begin
      if (tfQPrepare in TraceFlags) then
        InterlockedDecrement(FQPrepareReaderCount^);
      if (tfQExecute in TraceFlags) then
        InterlockedDecrement(FQExecuteReaderCount^);
      if (tfQFetch in TraceFlags) then
        InterlockedDecrement(FQFetchReaderCount^);

      if (tfConnect in TraceFlags) then
        InterlockedDecrement(FConnectReaderCount^);
      if (tfTransact in TraceFlags) then
        InterlockedDecrement(FTransactReaderCount^);

      if FActive then
        MonitorHook.UnregisterMonitor(self);
    end;
    // the reader queues no trace after UnregisterMonitor
    if FHWnd <> 0 then
      DeallocateHWnd(FHWnd);
    FHWnd := 0;
  end;
  // nil when the constructor failed
  if FTraces <> nil then
  begin
    ClearTraces;
    FTraces.Free;
    DeleteCriticalSection(FTracesLock);
  end;
  inherited Destroy;
end;

procedure TFIBCustomSQLMonitor.ClearTraces;
var
  i: Integer;
begin
  EnterCriticalSection(FTracesLock);
  try
    for i := FTraceHead to Integer(FTraces.Count) - 1 do
      TObject(FTraces[i]).Free;
    FTraces.Clear;
    FTraceHead := 0;
    FDroppedTraces := 0;
  finally
    LeaveCriticalSection(FTracesLock);
  end;
end;

// a head index instead of Delete(0): a backlog is delivered in linear time
function TFIBCustomSQLMonitor.DequeueTrace: TObject;
var
  i: Integer;
begin
  EnterCriticalSection(FTracesLock);
  try
    if FTraceHead >= FTraces.Count then
      Result := nil
    else
    begin
      Result := TObject(FTraces[FTraceHead]);
      Inc(FTraceHead);
      if FTraceHead = FTraces.Count then
      begin
        FTraces.Clear;
        FTraceHead := 0;
      end
      else if (FTraceHead >= 256) and (FTraceHead * 2 >= FTraces.Count) then
      begin
        for i := FTraceHead to Integer(FTraces.Count) - 1 do
          FTraces[i - FTraceHead] := FTraces[i];
        FTraces.Count := FTraces.Count - FTraceHead;
        FTraceHead := 0;
      end;
    end;
  finally
    LeaveCriticalSection(FTracesLock);
  end;
end;

// delivers the traces queued before the call, one at a time for an OnSQL that
// runs a message loop (a nested call delivers the next ones); no field is used
// once OnSQL has freed the monitor (Destroyed)
procedure TFIBCustomSQLMonitor.DeliverTraces(var Destroyed: Boolean);
var
  Count: Integer;
  Trace: TFIBTraceObject;
  Notify: Boolean;
begin
  EnterCriticalSection(FTracesLock);
  try
    // the traces queued from now on post a message of their own
    FNotifyPosted := False;
    Count := Integer(FTraces.Count) - FTraceHead;
  finally
    LeaveCriticalSection(FTracesLock);
  end;
  try
    while Count > 0 do
    begin
      Trace := TFIBTraceObject(DequeueTrace);
      // delivered by a nested call or cleared by Active := False
      if Trace = nil then
        Break;
      Dec(Count);
      try
        if Assigned(FOnSQLEvent) and
          ((Trace.FDataType in FTraceFlags) or (Trace is TDroppedTracesObject)) then
          try
            FOnSQLEvent(Trace.FMsg, Trace.FTimeStamp);
          except
            // as a VCL form or data module does: the next traces are delivered
            if not Assigned(ApplicationHandleException) then
              raise;
            if Destroyed then
              ApplicationHandleException(nil)
            else
              ApplicationHandleException(Self);
          end;
      finally
        Trace.Free;
      end;
      if Destroyed then
        Exit;
    end;
  finally
    // traces left by an exception
    if not Destroyed then
    begin
      EnterCriticalSection(FTracesLock);
      try
        Notify := (FTraceHead < FTraces.Count) and not FNotifyPosted;
        if Notify then
          FNotifyPosted := True;
      finally
        LeaveCriticalSection(FTracesLock);
      end;
      if Notify then
        PostNotify;
    end;
  end;
end;

procedure TFIBCustomSQLMonitor.PostNotify;
begin
  // a full message queue: the next trace posts again, the queued ones wait
  if not PostMessage(FHWnd, WM_FIBSQL_SQL_EVENT, 0, 0) then
  begin
    EnterCriticalSection(FTracesLock);
    FNotifyPosted := False;
    LeaveCriticalSection(FTracesLock);
  end;
end;

// called by the reader thread under CS, which keeps the monitor alive;
// one message for all the traces queued until it is handled
procedure TFIBCustomSQLMonitor.QueueTrace(Trace: TObject);
var
  Notify: Boolean;
begin
  EnterCriticalSection(FTracesLock);
  try
    // bounded while the application handles no messages
    if FTraces.Count - FTraceHead >= cMaxQueuedTraces then
    begin
      Trace.Free;
      Inc(FDroppedTraces);
    end
    else
    begin
      if FDroppedTraces > 0 then
      begin
        FTraces.Add(TDroppedTracesObject.Create(CRLF + '[SQL monitor: ' +
          IntToStr(FDroppedTraces) + ' traces dropped, the queue was full]', tfMisc));
        FDroppedTraces := 0;
      end;
      FTraces.Add(Trace);
    end;
    Notify := not FNotifyPosted;
    FNotifyPosted := True;
  finally
    LeaveCriticalSection(FTracesLock);
  end;
  if Notify then
    PostNotify;
end;

procedure TFIBCustomSQLMonitor.MonitorWndProc(var Message: TMessage);
var
  Destroyed: Boolean;
  OuterFlag: PBoolean;
begin
  case Message.Msg of
    // CM_RELEASE after the traces queued before Release
    WM_FIBSQL_SQL_EVENT, CM_RELEASE:
      begin
        // OnSQL can free the monitor, directly or by a CM_RELEASE handled in a
        // nested message loop; an outer delivery learns it from OuterFlag
        Destroyed := False;
        OuterFlag := FDestroyedFlag;
        FDestroyedFlag := @Destroyed;
        try
          DeliverTraces(Destroyed);
        finally
          if Destroyed then
          begin
            if OuterFlag <> nil then
              OuterFlag^ := True;
          end
          else
          begin
            FDestroyedFlag := OuterFlag;
            if Message.Msg = CM_RELEASE then
              Free;
          end;
        end;
      end;
  else
    Message.Result := DefWindowProc(FHWnd, Message.Msg, Message.WParam, Message.LParam);
  end;
end;

procedure TFIBCustomSQLMonitor.Release;
begin
  MonitorHook.ReleaseMonitor(self);
end;

procedure TFIBCustomSQLMonitor.SetActive(const Value: Boolean);
begin
  if Value <> FActive then
  begin
    FActive := Value;
    if not(csDesigning in ComponentState) then
      if FActive then
        MonitorHook.RegisterMonitor(self)
      else
      begin
        MonitorHook.UnregisterMonitor(self);
        // no OnSQL after the deactivation
        ClearTraces;
      end;
  end;
end;

procedure TFIBCustomSQLMonitor.SetTraceFlags(aTraceFlags: TFIBTraceFlags);
begin
  // the counters are in the shared memory
  if not(csDesigning in ComponentState) and not bDone and (_MonitorHook <> nil) and
    _MonitorHook.FEventsCreated then
  begin
    if (tfQPrepare in TraceFlags) and not(tfQPrepare in aTraceFlags) then
      InterlockedDecrement(FQPrepareReaderCount^)
    else if (not(tfQPrepare in TraceFlags)) and (tfQPrepare in aTraceFlags) then
      InterlockedIncrement(FQPrepareReaderCount^);

    if (tfQExecute in TraceFlags) and not(tfQExecute in aTraceFlags) then
      InterlockedDecrement(FQExecuteReaderCount^)
    else if (not(tfQExecute in TraceFlags)) and (tfQExecute in aTraceFlags) then
      InterlockedIncrement(FQExecuteReaderCount^);

    if (tfQFetch in TraceFlags) and not(tfQFetch in aTraceFlags) then
      InterlockedDecrement(FQFetchReaderCount^)
    else if (not(tfQFetch in TraceFlags)) and (tfQFetch in aTraceFlags) then
      InterlockedIncrement(FQFetchReaderCount^);

    if (tfConnect in TraceFlags) and not(tfConnect in aTraceFlags) then
      InterlockedDecrement(FConnectReaderCount^)
    else if (not(tfConnect in TraceFlags)) and (tfConnect in aTraceFlags) then
      InterlockedIncrement(FConnectReaderCount^);

    if (tfTransact in TraceFlags) and not(tfTransact in aTraceFlags) then
      InterlockedDecrement(FTransactReaderCount^)
    else if (not(tfTransact in TraceFlags)) and (tfTransact in aTraceFlags) then
      InterlockedIncrement(FTransactReaderCount^);
  end;
  FTraceFlags := aTraceFlags
end;

{ TFIBSQLMonitorHook }

constructor TFIBSQLMonitorHook.Create;
begin
  inherited Create;

  FActive := true;
  if not FEventsCreated then
    try
      CreateEvents;
    except
      Enabled := false;
      Exit;
    end;
end;

procedure TFIBSQLMonitorHook.CreateEvents;
var
  Sa: TSecurityAttributes;
  Sd: TSecurityDescriptor;
  MapError: DWORD;

  function OpenLocalEvent(Idx: Integer): THandle;
  begin
    Result := OpenEvent(EVENT_ALL_ACCESS, true, PChar(MonitorHookNames[Idx]));
    if Result = 0 then
      FIBError(feCannotCreateSharedResource, [GetLastError]);
  end;

  function CreateLocalEvent(Idx: Integer; InitialState: Boolean): THandle;
  begin
    Result := CreateEvent(@Sa, true, InitialState, PChar(MonitorHookNames[Idx]));
    if Result = 0 then
      FIBError(feCannotCreateSharedResource, [GetLastError]);
  end;

begin
  InitializeSecurityDescriptor(@Sd, SECURITY_DESCRIPTOR_REVISION);
  SetSecurityDescriptorDacl(@Sd, true, nil, false);
  Sa.nLength := SizeOf(Sa);
  Sa.lpSecurityDescriptor := @Sd;
  Sa.bInheritHandle := true;

  FSharedBuffer := CreateFileMapping(INVALID_HANDLE_VALUE, @Sa, PAGE_READWRITE,
    0, cMonitorHookSize, PChar(MonitorHookNames[1]));

  MapError := GetLastError;
  // the handle is valid for an existing mapping too
  if FSharedBuffer = 0 then
    FIBError(feCannotCreateSharedResource, [MapError]);
  if MapError <> ERROR_ALREADY_EXISTS then
  begin
    FWriteLock := CreateMutex(@Sa, false, PChar(MonitorHookNames[0]));
    FWriteEvent := CreateLocalEvent(2, false);
    FWriteFinishedEvent := CreateLocalEvent(3, true);
    FReadEvent := CreateLocalEvent(4, false);
    FReadFinishedEvent := CreateLocalEvent(5, false);
  end;
  FBuffer := MapViewOfFile(FSharedBuffer, FILE_MAP_ALL_ACCESS, 0, 0, 0);
  if FBuffer = nil then
    FIBError(feCannotCreateSharedResource, [GetLastError]);

  FMonitorCount := PInteger(FBuffer + cMonitorHookSize - SizeOf(Integer));
  FReaderCount := PInteger(PAnsiChar(FMonitorCount) - SizeOf(Integer));
  FTraceDataType := PInteger(PAnsiChar(FMonitorCount) - 2 * SizeOf(Integer));
  FBufferSize := PInteger(PAnsiChar(FMonitorCount) - 3 * SizeOf(Integer));
  FQPrepareReaderCount := PInteger(PAnsiChar(FMonitorCount) - 4 * SizeOf(Integer));
  FQExecuteReaderCount := PInteger(PAnsiChar(FMonitorCount) - 5 * SizeOf(Integer));
  FQFetchReaderCount := PInteger(PAnsiChar(FMonitorCount) - 6 * SizeOf(Integer));
  FConnectReaderCount := PInteger(PAnsiChar(FMonitorCount) - 7 * SizeOf(Integer));
  FTransactReaderCount := PInteger(PAnsiChar(FMonitorCount) - 8 * SizeOf(Integer));
  FTimeStamp := PDateTime(PAnsiChar(FTransactReaderCount) - SizeOf(TDateTime));
  FIsUnicodeVersion := PBoolean(PAnsiChar(FTimeStamp) - SizeOf(Byte));
  FReserved := PByte(PAnsiChar(FIsUnicodeVersion) - SizeOf(Byte));

  if MapError = ERROR_ALREADY_EXISTS then
  begin
    FWriteLock := OpenMutex(MUTEX_ALL_ACCESS, false, PChar(MonitorHookNames[0]));
    FWriteEvent := OpenLocalEvent(2);
    FWriteFinishedEvent := OpenLocalEvent(3);
    FReadEvent := OpenLocalEvent(4);
    FReadFinishedEvent := OpenLocalEvent(5);
  end
  else
  begin
    FMonitorCount^ := 0;
    FReaderCount^ := 0;
    FBufferSize^ := 0;
    FQPrepareReaderCount^ := 0;
    FQExecuteReaderCount^ := 0;
    FQFetchReaderCount^ := 0;
    FConnectReaderCount^ := 0;
    FTransactReaderCount^ := 0;
  end;

  if FMonitorCount^ < 0 then
    FMonitorCount^ := 0;
  if FReaderCount^ < 0 then
    FReaderCount^ := 0;
  FEventsCreated := true;
end;

function TFIBSQLMonitorHook.SQLString(k: Integer): Byte;
begin
  Result := 127
end;

procedure TFIBSQLMonitorHook.DBConnect(db: TFIBDatabase);
var
  st: String;
begin
  if FActive and bEnabledMonitoring and (GetMonitorCount > 0) and (FConnectReaderCount^ > 0) then
  begin
    st := db.Name + ': [Connect]'; { do not localize }
    WriteSQLData(st, tfConnect);
  end;
end;

procedure TFIBSQLMonitorHook.DBDisconnect(db: TFIBDatabase);
var
  st: String;
begin
  if FActive and bEnabledMonitoring and (GetMonitorCount > 0) and (FConnectReaderCount^ > 0) then
  begin
    st := db.Name + ': [Disconnect]'; { do not localize }
    WriteSQLData(st, tfConnect);
  end;
end;

destructor TFIBSQLMonitorHook.Destroy;
begin
  if FEventsCreated then
  begin
    UnmapViewOfFile(FBuffer);
    CloseHandle(FSharedBuffer);
    CloseHandle(FWriteEvent);
    CloseHandle(FWriteFinishedEvent);
    CloseHandle(FReadEvent);
    CloseHandle(FReadFinishedEvent);
    CloseHandle(FWriteLock);
  end;
  inherited Destroy;
end;

function TFIBSQLMonitorHook.GetEnabled: Boolean;
begin
  Result := FActive;
end;

function TFIBSQLMonitorHook.GetMonitorCount: Integer;
begin
  if FMonitorCount = nil then
    Result := 0
  else
    Result := FMonitorCount^;
end;

procedure TFIBSQLMonitorHook.RegisterMonitor(SQLMonitor: TFIBCustomSQLMonitor);
begin
  if not FEventsCreated then
    try
      CreateEvents;
    except
      // no shared memory: the reader would use the nil counters
      SQLMonitor.FActive := false;
      Exit;
    end;
  if not Assigned(FFIBReaderThread) then
    FFIBReaderThread := TMonitorReaderThread.Create;
  FFIBReaderThread.AddMonitor(SQLMonitor);
end;

procedure TFIBSQLMonitorHook.ReleaseMonitor(Arg: TFIBCustomSQLMonitor);
begin
  // queued behind the pending trace messages
  if Arg.FHWnd <> 0 then
    QueueToWriter(TReleaseObject.Create(Arg.FHWnd));
end;

procedure TFIBSQLMonitorHook.SendMisc(Msg: String);
begin
  if FActive then
    WriteSQLData(Msg, tfMisc);
end;

{$IFDEF  INC_SERVICE_SUPPORT}
procedure TFIBSQLMonitorHook.ServiceAttach(service: TFIBCustomService);
var
  st: String;
begin
  if FActive and bEnabledMonitoring and (GetMonitorCount > 0) then
  begin
    st := service.Name + ': [Attach]'; { do not localize }
    WriteSQLData(st, tfService);
  end;
end;

procedure TFIBSQLMonitorHook.ServiceDetach(service: TFIBCustomService);
var
  st: String;
begin
  if FActive and bEnabledMonitoring and (GetMonitorCount > 0) then
  begin
    st := service.Name + ': [Detach]'; { do not localize }
    WriteSQLData(st, tfService);
  end;
end;

procedure TFIBSQLMonitorHook.ServiceQuery(service: TFIBCustomService);
var
  st: String;
begin
  if FActive and bEnabledMonitoring and (GetMonitorCount > 0) then
  begin
    st := service.Name + ': [Query]'; { do not localize }
    WriteSQLData(st, tfService);
  end;
end;

procedure TFIBSQLMonitorHook.ServiceStart(service: TFIBCustomService);
var
  st: String;
begin
  if FActive and bEnabledMonitoring and (GetMonitorCount > 0) then
  begin
    st := service.Name + ': [Start]'; { do not localize }
    WriteSQLData(st, tfService);
  end;
end;

{$ENDIF}

procedure TFIBSQLMonitorHook.SetEnabled(const Value: Boolean);
begin
  if FActive <> Value then
    FActive := Value;
  if not FActive then
    StopWriterThread(false);
end;

procedure TFIBSQLMonitorHook.SQLExecute(qry: TFIBQuery; const AdditionalMessage: string);
var
  st: string;
  i: Integer;
  Q: TISC_QUAD;
begin
  if FActive and bEnabledMonitoring and (GetMonitorCount > 0) and (FQExecuteReaderCount^ > 0) then
  begin
    if qry.Owner is TFIBCustomDataSet then
      st := TFIBCustomDataSet(qry.Owner).Name + '.' + qry.Name
    else
      st := qry.Name;
    st := st + ': [Execute] ' + qry.ReadySQLText(false);
    { do not localize }

    if qry.Params.Count > 0 then
    begin
      for i := 0 to qry.Params.Count - 1 do
        with qry.Params[i] do
        begin
          st := st + CRLF + '  ' + Name + ' = ';
          try
            if IsNull then
              st := st + '<NULL>' { do not localize }
            else if (SQLType = (SQL_TEXT)) or (SQLType = (SQL_VARYING)) then
              st := st + '''' + AsString + ''''
            else if ((SQLType and (not 1)) = SQL_BLOB) then
            begin
              Q := AsQuad;
              st := st + '<BLOB> (BLOB_ID=' + IntToStr(Q.gds_quad_high) + ',' + IntToStr(Q.gds_quad_low) + ')'
            end
            else if ((SQLType and (not 1)) = (SQL_ARRAY)) then
              st := st + '<ARRAY>'
            else
              st := st + AsString;
          except
            st := st + '<Can''t print value>';
          end;
        end;
    end;
    if qry.SQLType in [SQLInsert, SQLUpdate, SQLDelete] then
      st := st + CRLF + 'Rows Affected:  ' + IntToStr(qry.RowsAffected);
    if Length(AdditionalMessage) > 0 then
      st := st + CRLF + AdditionalMessage;
    st := st + CRLF + 'Execute tick count ' + IntToStr(qry.CallTime);
    WriteSQLData(st, tfQExecute);
  end;
end;

procedure TFIBSQLMonitorHook.SQLFetch(qry: TFIBQuery);
var
  st: string;
  i: Integer;
begin
  if FActive and bEnabledMonitoring and (GetMonitorCount > 0) and (FQFetchReaderCount^ > 0) then
  begin
    if qry.Owner is TFIBCustomDataSet then
      st := TFIBCustomDataSet(qry.Owner).Name
    else
      st := qry.Name;
    st := st + ': [Fetch] ' + qry.ReadySQLText(false);
    { do not localize }
    for i := 0 to Pred(qry.Current.Count) do
    begin
      st := st + CRLF + '  ' + qry.Fields[i].Name + ' = ';
      if qry.Fields[i].IsNull then
        st := st + 'NULL'
      else
        st := st + qry.Fields[i].asWideString;
    end;
    st := CRLF + st;

    if (qry.Eof) then
      st := st + CRLF + '  End of file reached';
    WriteSQLData(st, tfQFetch);
  end;
end;

procedure TFIBSQLMonitorHook.SQLPrepare(qry: TFIBQuery);
var
  st: string;
begin
  if FActive and bEnabledMonitoring and (GetMonitorCount > 0) and (FQPrepareReaderCount^ > 0) then
  begin
    if qry.Owner is TFIBCustomDataSet then
      st := TFIBCustomDataSet(qry.Owner).Name
    else
      st := qry.Name;
    st := st + ': [Prepare] ' + qry.ReadySQLText(false) + CRLF;
    { do not localize }
    try
      st := st + '  Plan: ' + qry.Plan; { do not localize }
    except
      st := st + '  Plan: Can''t retrieve plan ';
    end;
    WriteSQLData(st, tfQPrepare);
  end;
end;

procedure TFIBSQLMonitorHook.TRCommit(tr: TFIBTransaction);
var
  st: String;
begin
  if FActive and bEnabledMonitoring and (GetMonitorCount > 0) and (FTransactReaderCount^ > 0) then
  begin
    if Assigned(tr.DefaultDatabase) then
    begin
      st := tr.Name + ': [Commit (Hard commit)](' + IntToStr(tr.TransactionID) + ')';
      WriteSQLData(st, tfTransact);
    end;
  end;
end;

procedure TFIBSQLMonitorHook.TRSavepoint(tr: TFIBTransaction; const SavePointName: string; Operation: TFIBSavePointOperation);
var
  st: String;
begin
  if FActive and bEnabledMonitoring and (GetMonitorCount > 0) and (FTransactReaderCount^ > 0) then
  begin
    if Assigned(tr.DefaultDatabase) then
    begin
      st := tr.Name + ': Transaction(' + IntToStr(tr.TransactionID) + ') -';
      case Operation of
        soSet: st := st + ' [SetSavePoint("' + SavePointName + '")]';
        soRollBack: st := st + ' [RollBackToSavePoint("' + SavePointName + '")]';
        soRelease: st := st + ' [ReleaseSavePoint("' + SavePointName + '")]';
      end;
      WriteSQLData(st, tfTransact);
    end;
  end;
end;

procedure TFIBSQLMonitorHook.TRCommitRetaining(tr: TFIBTransaction);
var
  st: String;
begin
  if FActive and bEnabledMonitoring and (GetMonitorCount > 0) and (FTransactReaderCount^ > 0) then
  begin
    if Assigned(tr.DefaultDatabase) then
    begin
      st := tr.Name + ': [Commit retaining (Soft commit)](' + IntToStr(tr.TransactionID) + ')';
      WriteSQLData(st, tfTransact);
    end;
  end;
end;

procedure TFIBSQLMonitorHook.TRRollback(tr: TFIBTransaction);
var
  st: String;
begin
  if FActive and bEnabledMonitoring and (GetMonitorCount > 0) and (FTransactReaderCount^ > 0) then
  begin
    if Assigned(tr.DefaultDatabase) then
    begin
      st := tr.Name + ': [Rollback](' + IntToStr(tr.TransactionID) + ')';
      WriteSQLData(st, tfTransact);
    end;
  end;
end;

procedure TFIBSQLMonitorHook.TRRollbackRetaining(tr: TFIBTransaction);
var
  st: String;
begin
  if FActive and bEnabledMonitoring and (GetMonitorCount > 0) and (FTransactReaderCount^ > 0) then
  begin
    if Assigned(tr.DefaultDatabase) then
    begin
      st := tr.Name + ': [Rollback retaining (Soft rollback)](' + IntToStr(tr.TransactionID) + ')';
      WriteSQLData(st, tfTransact);
    end;
  end;
end;

procedure TFIBSQLMonitorHook.TRStart(tr: TFIBTransaction);
var
  st: String;
begin
  if FActive and bEnabledMonitoring and bEnabledMonitoring and
    (GetMonitorCount > 0) and (FTransactReaderCount^ > 0) then
  begin
    if Assigned(tr.DefaultDatabase) then
    begin
      st := tr.Name + ': [Start transaction](' + IntToStr(tr.TransactionID) + ')';
      WriteSQLData(st, tfTransact);
    end;
  end;
end;

procedure TFIBSQLMonitorHook.UnregisterMonitor (SQLMonitor: TFIBCustomSQLMonitor);
begin
  // a monitor whose constructor failed before RegisterMonitor
  if not Assigned(FFIBReaderThread) then
    Exit;
  FFIBReaderThread.RemoveMonitor(SQLMonitor);
  if FFIBReaderThread.FMonitors.Count = 0 then
  begin
    FFIBReaderThread.Terminate;
    QueueToWriter(TWakeReadersObject.Create);
    FFIBReaderThread.WaitFor;
    FFIBReaderThread.Free;
    FFIBReaderThread := nil;
  end;
end;

procedure TFIBSQLMonitorHook.WriteSQLData(const Text: String; DataType: TFIBTraceFlag);
var
  TraceText: string;
begin
  if not FEventsCreated then
    try
      CreateEvents;
    except
      Enabled := false;
      Exit;
    end;
  if FMonitorCount^ = 0 then
    Exit;
  TraceText := CRLF + '[Application: ' + ExtractFileName(ParamStr(0)) + ']' + CRLF + Text; { do not localize }
  QueueToWriter(TFIBTraceObject.Create(TraceText, DataType));
end;

procedure TFIBSQLMonitorHook.TerminateWriteThread;
begin
  StopWriterThread(false);
end;

{ TMonitorWriterThread }

constructor TMonitorWriterThread.Create;
begin
  FMonitorMsgs := TList.Create;
  InitializeCriticalSection(FQueueLock);
  FQueueEvent := CreateEvent(nil, false, false, nil);
  inherited Create(false);
end;

destructor TMonitorWriterThread.Destroy;
var
  i: TFIBListIndex;
begin
  // the queue is written out first, unless StopExec is set; not Terminate,
  // which makes a thread that has not started yet skip Execute and the queue
  FStopping := True;
  SetEvent(FQueueEvent);
  WaitFor;
  inherited Destroy;
  for i := 0 to FMonitorMsgs.Count - 1 do
    TObject(FMonitorMsgs[i]).Free;
  FMonitorMsgs.Free;
  CloseHandle(FQueueEvent);
  DeleteCriticalSection(FQueueLock);
end;

procedure TMonitorWriterThread.Enqueue(Item: TObject);
begin
  EnterCriticalSection(FQueueLock);
  try
    FMonitorMsgs.Add(Item);
  finally
    LeaveCriticalSection(FQueueLock);
  end;
  SetEvent(FQueueEvent);
end;

function TMonitorWriterThread.Dequeue: TObject;
begin
  EnterCriticalSection(FQueueLock);
  try
    if FMonitorMsgs.Count = 0 then
      Result := nil
    else
    begin
      Result := TObject(FMonitorMsgs[0]);
      FMonitorMsgs.Delete(0);
    end;
  finally
    LeaveCriticalSection(FQueueLock);
  end;
end;

procedure TMonitorWriterThread.Execute;
var
  Item: TObject;
begin
  while not StopExec do
  begin
    Item := Dequeue;
    if Item = nil then
    begin
      if FStopping then
        Break;
      WaitForSingleObject(FQueueEvent, INFINITE);
      Continue;
    end;
    try
      if Item is TReleaseObject then
        PostMessage(TReleaseObject(Item).FHandle, CM_RELEASE, 0, 0)
      else if Item is TWakeReadersObject then
        WakeReaders
      else if bEnabledMonitoring and (FMonitorCount^ > 0) then
        WriteToBuffer(TFIBTraceObject(Item));
    finally
      Item.Free;
    end;
  end;
end;

procedure TMonitorWriterThread.Lock;
begin
  WaitForSingleObject(FWriteLock, INFINITE);
end;

procedure TMonitorWriterThread.Unlock;
begin
  ReleaseMutex(FWriteLock);
end;

procedure TMonitorWriterThread.BeginWrite;
begin
  Lock;
end;

procedure TMonitorWriterThread.EndWrite;
begin
  {
    * 1. Wait to end the write until all registered readers have
    *    started to wait for a write event
    * 2. Block all of those waiting for the write to finish.
    * 3. Block all of those waiting for all readers to finish.
    * 4. Unblock all readers waiting for a write event.
    * 5. Wait until all readers have finished reading.
    * 6. Now, block all those waiting for a write event.
    * 7. Unblock all readers waiting for a write to be finished.
    * 8. Unlock the mutex.
  }
  while WaitForSingleObject(FReadEvent, cDefaultTimeout) = WAIT_TIMEOUT do
  begin
    if FMonitorCount^ > 0 then
      InterlockedDecrement(FMonitorCount^);
    if (FReaderCount^ = FMonitorCount^ - 1) or (FMonitorCount^ = 0) then
      SetEvent(FReadEvent);
  end;
  ResetEvent(FWriteFinishedEvent);
  ResetEvent(FReadFinishedEvent);
  SetEvent(FWriteEvent); { Let all readers pass through. }
  while WaitForSingleObject(FReadFinishedEvent, cDefaultTimeout) = WAIT_TIMEOUT do
    if (FReaderCount^ = 0) or (InterlockedDecrement(FReaderCount^) = 0) then
      SetEvent(FReadFinishedEvent);
  ResetEvent(FWriteEvent);
  SetEvent(FWriteFinishedEvent);
  Unlock;
end;

// control characters other than tab, CR and LF are written as #$XX
function EscapeControlChars(const S: string): string;
var
  i, RunStart: Integer;
begin
  Result := '';
  RunStart := 1;
  for i := 1 to Length(S) do
    if (Ord(S[i]) < 32) and not (Ord(S[i]) in [9, 10, 13]) then
    begin
      Result := Result + Copy(S, RunStart, i - RunStart) + '#$' + IntToHex(Ord(S[i]), 2);
      RunStart := i + 1;
    end;
  if RunStart = 1 then
    Result := S
  else
    Result := Result + Copy(S, RunStart, MaxInt);
end;

procedure TMonitorWriterThread.WakeReaders;
begin
  BeginWrite;
  try
    FBufferSize^ := 0;
  finally
    EndWrite;
  end;
end;

procedure TMonitorWriterThread.WriteToBuffer(Trace: TFIBTraceObject);
var
  Text: UTF8String;
  Offset, Remaining, ChunkSize: Integer;
begin
  Text := UTF8Encode(EscapeControlChars(Trace.FMsg));
  Offset := 1;
  Remaining := Length(Text);
  // the outer lock keeps the chunks of one message together
  Lock;
  try
    while Remaining > 0 do
    begin
      ChunkSize := Min(Remaining, cMaxBufferSize);
      // a chunk must not end inside a UTF-8 sequence
      while (ChunkSize < Remaining) and ((Byte(Text[Offset + ChunkSize]) and $C0) = $80) do
        Dec(ChunkSize);
      BeginWrite;
      try
        FTraceDataType^ := Integer(Trace.FDataType);
        FTimeStamp^ := Trace.FTimeStamp;
        FIsUnicodeVersion^ := true;
        FBufferSize^ := ChunkSize;
        Move(Text[Offset], FBuffer[0], ChunkSize);
      finally
        EndWrite;
      end;
      // cleared after all readers, for writers that never set the flag
      FIsUnicodeVersion^ := false;
      Inc(Offset, ChunkSize);
      Dec(Remaining, ChunkSize);
    end;
  finally
    Unlock;
  end;
end;

{ TFIBTraceObject }

constructor TFIBTraceObject.Create(const Msg: string; DataType: TFIBTraceFlag);
begin
  FMsg := Msg;
  FDataType := DataType;
  FTimeStamp := Now;
end;

{ TReleaseObject }

constructor TReleaseObject.Create(Handle: THandle);
begin
  FHandle := Handle;
end;

{ ReaderThread }

procedure TMonitorReaderThread.AddMonitor(Arg: TFIBCustomSQLMonitor);
begin
  EnterCriticalSection(CS);
  if FMonitors.IndexOf(Arg) < 0 then
    FMonitors.Add(Arg);
  LeaveCriticalSection(CS);
end;

procedure TMonitorReaderThread.BeginRead;
begin
  {
    * 1. Wait for the "previous" write event to complete.
    * 2. Increment the number of readers.
    * 3. if the reader count is the number of interested readers, then
    *    inform the system that all readers are ready.
    * 4. Finally, wait for the FWriteEvent to signal.
  }
  WaitForSingleObject(FWriteFinishedEvent, INFINITE);
  InterlockedIncrement(FReaderCount^);
  if FReaderCount^ = FMonitorCount^ then
    SetEvent(FReadEvent);
  WaitForSingleObject(FWriteEvent, INFINITE);
end;

constructor TMonitorReaderThread.Create;
begin
  // starts after the constructor (AfterConstruction)
  inherited Create(False);
  st := TFIBTraceObject.Create('', tfMisc);
  FMonitors := TList.Create;
  InterlockedIncrement(FMonitorCount^);
end;

destructor TMonitorReaderThread.Destroy;
begin
  inherited Destroy;
  if FMonitorCount^ > 0 then
    InterlockedDecrement(FMonitorCount^);
  FMonitors.Free;
  st.Free;

end;

procedure TMonitorReaderThread.EndRead;
begin
  if InterlockedDecrement(FReaderCount^) = 0 then
  begin
    ResetEvent(FReadEvent);
    SetEvent(FReadFinishedEvent);
  end;
end;

procedure TMonitorReaderThread.Execute;
begin
  while (not Terminated) and (not bDone) do
    ReadSQLData;
end;

procedure TMonitorReaderThread.QueueToMonitors;
var
  i: TFIBListIndex;
  Trace: TFIBTraceObject;
begin
  if IsBlank(st.FMsg) then
    Exit;
  // RemoveMonitor changes the list in another thread
  EnterCriticalSection(CS);
  try
    for i := 0 to FMonitors.Count - 1 do
    begin
      Trace := TFIBTraceObject.Create(st.FMsg, st.FDataType);
      // the time of the traced operation, not of the reading
      Trace.FTimeStamp := st.FTimeStamp;
      TFIBCustomSQLMonitor(FMonitors[i]).QueueTrace(Trace);
    end;
  finally
    LeaveCriticalSection(CS);
  end;
end;

procedure TMonitorReaderThread.ReadSQLData;
var
  Text: RawByteString;
begin
  st.FMsg := '';
  BeginRead;
  if not bDone then
    try
      SetString(Text, PAnsiChar(FBuffer), FBufferSize^);
      if FIsUnicodeVersion^ then
        st.FMsg := UTF8ToString(Text)
      else
        st.FMsg := string(AnsiString(Text));
      st.FDataType := TFIBTraceFlag(FTraceDataType^);
      st.FTimeStamp := TDateTime(FTimeStamp^);
      // before EndRead lets the writer go on: a CM_RELEASE it posts next
      // finds the trace in the queue of the monitor
      QueueToMonitors;
    finally
      EndRead;
    end;
end;

procedure TMonitorReaderThread.RemoveMonitor(Arg: TFIBCustomSQLMonitor);
begin
  EnterCriticalSection(CS);
  FMonitors.Remove(Arg);
  LeaveCriticalSection(CS);
end;

function MonitorHook: TFIBSQLMonitorHook;
begin
  { if not bEnabledMonitoring then
    begin
    Result :=nil; Exit;
    end; }
  if (_MonitorHook = nil) and (not bDone) then
  begin
    EnterCriticalSection(CS);
    if (_MonitorHook = nil) and (not bDone) then
    begin
      _MonitorHook := TFIBSQLMonitorHook.Create;
    end;
    LeaveCriticalSection(CS);
  end;
  Result := _MonitorHook
end;

procedure EnableMonitoring;
begin
  bEnabledMonitoring := true;
end;

procedure DisableMonitoring;
begin
  bEnabledMonitoring := false;
end;

function MonitoringEnabled: Boolean;
begin
  Result := bEnabledMonitoring and ((FMonitorCount = nil) or (FMonitorCount^ > 0));
end;

initialization

{$IFNDEF NO_MONITOR}
  InitializeCriticalSection(CS);
_MonitorHook := nil;
FFIBWriterThread := nil;
FFIBReaderThread := nil;
bDone := false;
bEnabledMonitoring := true;
{$ENDIF}

finalization

{$IFNDEF NO_MONITOR}
try
  // a monitor still alive: the reader waits for a trace, the writer wakes it
  if Assigned(FFIBReaderThread) then
  begin
    FFIBReaderThread.Terminate;
    QueueToWriter(TWakeReadersObject.Create);
    FreeAndNil(FFIBReaderThread);
  end;
  bDone := true;
  StopWriterThread(true);
  if Assigned(_MonitorHook) then
    _MonitorHook.Free;
finally
  _MonitorHook := nil;
  DeleteCriticalSection(CS);
end;
{$ENDIF}
{$ENDIF}

end.
