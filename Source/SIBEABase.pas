unit SIBEABase;

// SuperIB
// Copyright (c) 1999 David S. Becker
// dhbecker@jps.net
// www.jps.net/dhbecker/superib

// Revision History:
// 1.54     8/5/1999      Fixed a bug which would cause access violations or
// external exceptions on certain machines due to an
// internal race condition in which threads were getting
// freed before they were fully created.  Also finally
// got to the bottom of a problem which would cause
// the component to lock up for some people.  Basically
// calls to Synchronize() would sometimes fail to execute
// the intended code, effectively hanging the thread.  As
// it turns out, this is a problem in the classes unit of
// the VCL.  The RemoveThread function is calling
// PostMessage when it really should be calling SendMessage.
// Modifying the VCL is not a practical solution, so I've
// managed to work around the issue.
//
// 1.53     7/14/1999     Fixed access violation in SIBEventBlock by finding
// a new way to call the InterBase API function
// isc_event_block which did not involve assembly.  Also
// fixed a problem which would cause events not to be
// registered if you unregistered then re-registered events.
//
// 1.52     7/12/1999     Fixed a bug which would cause an access violation if
// the TSIBbdeEventAlerter gets destroyed before the
// TDatabase does.  Also made a change to try and fix a
// reported a random access violation which would occur
// in the SIBEventBlock procedure if compiled in the $O+
// state.  Thanks again to David Hildingsson!
//
// 1.51     7/10/1999     Fixed a bug in TSIBbdeEventAlerter which would
// cause an access violation when assigning the
// Database property at run time.  Thanks to David
// Hildingsson for finding this one.
//
// 1.50     7/8/1999      Major rearchitecture of the SuperIBEventAlerter
// class structure and naming conventions.  Created
// TSIBbdeEventAlerter, TSIBfibEventAlerter,
// TSIBiboEventAlerter. See the readme file for more info.
//
// 1.02     4/13/1999     If your TDatabase is not connected at design time,
// it is possible to assign a non-InterBase database.
// This would cause multiple cryptic exceptions to be
// raised when RegisterEvents was called.  Now checks
// for a valid InterBase connection earlier in the
// process and cleanly exits out of RegisterEvents
// with a single exception.
//
// 1.01     3/29/1999     Wait loop would eat up all available CPU cycles if
// nothing else was running.  Special thanks go to
// Chris Heberle for pointing this out and fixing it.
//
// 1.00     3/26/1999     Initial Release

{$I FIBPlus.inc}
{$T-}

interface

uses
  SysUtils, Classes, SyncObjs, SIBGlobals, SIBAPI, ibase, IB_Intf, IB_Externals;

type
  TSIBEventThread = class;
  TSIBAlertEvent = procedure(Sender: TObject; EventName: string; EventCount: Longint) of object;

  { TSIBEventAlerter }

  TSIBEventAlerter = class(TComponent)
  protected
    { Private declarations }
    FClientLibrary: IIBClientLibrary;
    FOnEventAlert: TSIBAlertEvent;
    FEvents: TStrings;
    FThreads: TList;
    FNativeHandle: SIB_DBHandle;
    ThreadException: Boolean;
    FVCLSynchro: Boolean;
    procedure SetEvents(Value: TStrings);
    function GetRegistered: Boolean;
    procedure SetRegistered(const Value: Boolean);
  private
    FEndedThreads: TList;
    // guards FThreads and FEndedThreads, changed by event threads
    FLock: TCriticalSection;
    procedure FreeEndedThreads;
    function TakeThread(out Thread: TSIBEventThread): Boolean;
    function RemoveThread(Thread: TSIBEventThread): Boolean;
    procedure AddEndedThread(Thread: TSIBEventThread);
    function TakeEndedThread(out Thread: TSIBEventThread): Boolean;
    procedure StopThreads;
    procedure StopThread(Thread: TSIBEventThread);
  protected
    { Protected declarations }
    procedure SetNativeHandle(const Value: SIB_DBHandle); virtual;
    function GetNativeHandle: SIB_DBHandle; virtual;
    procedure EventChange(Sender: TObject); virtual;
    procedure ThreadEnded(Sender: TObject); virtual;
  public
    { Public declarations }
    constructor Create(Owner: TComponent); override;
    destructor Destroy; override;
    procedure RegisterEvents; virtual;
    procedure UnRegisterEvents; virtual;
    property NativeHandle: SIB_DBHandle read GetNativeHandle write SetNativeHandle;
    property Registered: Boolean read GetRegistered write SetRegistered;
  published
    { Published declarations }
    property VCLSynchronize: Boolean read FVCLSynchro write FVCLSynchro default True;
    property Events: TStrings read FEvents write SetEvents;
    property OnEventAlert: TSIBAlertEvent read FOnEventAlert write FOnEventAlert;
  end;

  { TSIBEventThread }

  TSIBEventThread = class(TThread)
  private
    { Private declarations }
    // IB API call parameters
    FClientLibrary: IIBClientLibrary;
    WhichEvent: Integer;
    ErrorBuffer: PAnsiChar;
    ErrorBufferLength: ULong;
    ErrorVector: PISC_STATUS;
    // The client writes ISC_STATUS entries (64-bit on Win64) and 32-bit counts
    StatusVector: array [0 .. 19] of ISC_STATUS;
    EventCounts: array [0 .. SIB_MAX_EVENT_BLOCK - 1] of UISC_LONG;
    ResultStatus: SIB_Status;
    EventID: SIB_Long;
    DB: SIB_DBHandle;
    EventBuffer: PAnsiChar;
    EventBufferLen: SIB_Long;
    ResultBuffer: PAnsiChar;
    // Local use variables
    Signal: TSimpleEvent;
    EventsReceived, FirstTime: Boolean;
    EventGroup, EventCount: Integer;
    Parent: TSIBEventAlerter;
    FExceptObject: TObject;
    FExceptAddr: Pointer;
    FVCLSynchro: Boolean;
    // removed from the thread list by the alerter: it ends without calling ThreadEnded
    FDetached: Boolean;
    // the alerter was destroyed by a handler of this thread: the thread frees itself
    FOrphan: Boolean;
    // the thread that runs a handler of the alerter for this thread, 0 when none
    FHandlerThreadID: Cardinal;
{$IFDEF D2009+}
    // wakes the thread that waits for its call in the main thread
    FCallSignal: TEvent;
{$ENDIF}
    procedure CallInMainThread(Method: TThreadMethod);
    procedure CallThreadEnded;
    function BlockedByCaller: Boolean;
  protected
    procedure Execute; override;
    procedure DoTerminate; override;
    procedure StartThread;
    procedure SignalEvent; virtual;
    procedure SignalTerminate; virtual;
    procedure RegisterEvents; virtual;
    procedure UnRegisterEvents; virtual;
    procedure QueueEvents; virtual;
    procedure ProcessEvents; virtual;
    function GetIBErrorString: string; virtual;
    procedure SIBQueEvents; virtual;
    procedure SIBInterpretError; virtual;
    procedure SIBEventCounts; virtual;
    procedure SIBFree; virtual;
    procedure SIBCancelEvents; virtual;
    procedure SIBEventBlock; virtual;
    procedure DoEvent; virtual;
    procedure DoHandleException; virtual;
    function HandleException: Boolean; virtual;
    procedure UpdateResultBuffer(Length: SIB_UShort; Updated: PAnsiChar); virtual;
  public
    constructor Create(ClientLibrary: IIBClientLibrary; Owner: TSIBEventAlerter;
      DBHandle: SIB_DBHandle; EventGrp: Integer; TermEvent: TNotifyEvent;
      aVCLSynchro: Boolean); virtual;
    destructor Destroy; override;
  end;

  // You normally wouldn't register the TSIBEventAlerter base class directly,
  // but if you aren't using BDE, FIB, or IBO, then you can uncomment this
  // to use the component by accessing the raw InterBase handle.
  // procedure Register;

implementation

uses
{$IFNDEF D_XE2}
  Windows,
{$ENDIF}
  FIBPlatforms;

{$IFDEF D2009+}
type
  // A call of an event thread in the main thread. Unlike with Synchronize, a stopped thread does
  // not wait for it: CheckSynchronize runs the waiting calls as one batch, so a handler that
  // stops the thread of a later call in the batch would wait for ever
  IMainThreadCall = interface
    procedure Run;
    function Ended: Boolean;
    function Cancel: Boolean;
    procedure RaiseException;
  end;

  TMainThreadCallState = (csWaiting, csRunning, csEnded, csCancelled);

  TMainThreadCall = class(TInterfacedObject, IMainThreadCall)
  private
    FMethod: TThreadMethod;
    FSignal: TEvent;
    FLock: TCriticalSection;
    FState: TMainThreadCallState;
    FException: TObject;
    function ChangeState(OldState, NewState: TMainThreadCallState): Boolean;
  public
    constructor Create(Method: TThreadMethod; Signal: TEvent);
    destructor Destroy; override;
    procedure Run;
    function Ended: Boolean;
    function Cancel: Boolean;
    procedure RaiseException;
  end;

constructor TMainThreadCall.Create(Method: TThreadMethod; Signal: TEvent);
begin
  inherited Create;
  FMethod := Method;
  FSignal := Signal;
  FLock := TCriticalSection.Create;
end;

destructor TMainThreadCall.Destroy;
begin
  FException.Free;
  FLock.Free;
  inherited Destroy;
end;

function TMainThreadCall.ChangeState(OldState, NewState: TMainThreadCallState): Boolean;
begin
  FLock.Enter;
  try
    Result := FState = OldState;
    if Result then
      FState := NewState;
    // inside the lock: the thread can free the signal as soon as it sees csEnded
    if FState = csEnded then
      FSignal.SetEvent;
  finally
    FLock.Leave;
  end;
end;

procedure TMainThreadCall.Run;
begin
  if not ChangeState(csWaiting, csRunning) then
    Exit;
  try
    FMethod;
  except
    FException := TObject(AcquireExceptionObject);
  end;
  ChangeState(csRunning, csEnded);
end;

function TMainThreadCall.Ended: Boolean;
begin
  FLock.Enter;
  try
    Result := FState = csEnded;
  finally
    FLock.Leave;
  end;
end;

function TMainThreadCall.Cancel: Boolean;
begin
  Result := ChangeState(csWaiting, csCancelled);
end;

procedure TMainThreadCall.RaiseException;
var
  E: TObject;
begin
  E := FException;
  FException := nil;
  if Assigned(E) then
    raise E;
end;
{$ENDIF}

// You normally wouldn't register the TSIBEventAlerter base class directly,
// but if you aren't using BDE, FIB, or IBO, then you can uncomment this
// to use the component by accessing the raw InterBase handle.
// procedure Register;
// begin
// RegisterComponents('SuperIB', [TSIBEventAlerter]);
// end;

// This is the callback generated by IB when an event occurs.  It passes
// a pointer of our choosing (in this case, a pointer to the event thread
// which registered the callback) as well as an updated resultbuffer
// this callback occurs in a separate thread created by IB, and therefore
// we can't do anything that interacts with the VCL so we simply copy
// the resultbuffer and set a flag to notify the event thread that
// an event was received.  By doing this we effectively bring this separate
// thread back into our event thread, which then uses Synchronize() to
// call the event handler in the main thread -- making it totally VCL safe!
procedure EventCallback(P: Pointer; Length: SIB_UShort; Updated: PAnsiChar); cdecl;
begin
  if (Assigned(P) and Assigned(Updated)) then
  begin
    TSIBEventThread(P).UpdateResultBuffer(Length, Updated);
    TSIBEventThread(P).SignalEvent;
  end;
end;

{ TSIBEventThread }

procedure TSIBEventThread.CallInMainThread(Method: TThreadMethod);
{$IFDEF D2009+}
var
  Call: IMainThreadCall;
begin
  Call := TMainThreadCall.Create(Method, FCallSignal);
  TThread.Queue(nil,
    procedure
    begin
      Call.Run;
    end);
  while not Call.Ended do
  begin
    if Terminated and Call.Cancel then
      Exit;
    FCallSignal.WaitFor(INFINITE);
  end;
  Call.RaiseException;
end;
{$ELSE}
begin
  Synchronize(Method);
end;
{$ENDIF}

// stub for synchronizing with main thread
procedure TSIBEventThread.SIBQueEvents;
begin
  ResultStatus := SIB_QueEvents(FClientLibrary, SIB_PStatusVector(@StatusVector), @DB, @EventID,
    EventBufferLen, PAnsiChar(EventBuffer), EventCallback, Self);
end;

// stub for synchronizing with main thread
procedure TSIBEventThread.SIBInterpretError;
begin
  ResultStatus := FClientLibrary.fb_Interpret(ErrorBuffer, ErrorBufferLength, PPISC_STATUS(@ErrorVector));
  Set8087CW(Default8087CW);
end;

// stub for synchronizing with main thread
procedure TSIBEventThread.SIBEventCounts;
begin
  SIB_EventCounts(FClientLibrary, SIB_PStatusVector(@EventCounts), EventBufferLen, EventBuffer, ResultBuffer);
end;

// stub for synchronizing with main thread
procedure TSIBEventThread.SIBFree;
begin
  SIB_Free(FClientLibrary, EventBuffer);
  EventBuffer := nil;
  SIB_Free(FClientLibrary, ResultBuffer);
  ResultBuffer := nil;
end;

// stub for synchronizing with main thread
procedure TSIBEventThread.SIBCancelEvents;
begin
  ResultStatus := SIB_CancelEvents(FClientLibrary, SIB_PStatusVector(@StatusVector), @DB, @EventID);
  SIBFree
end;

// stub for synchronizing with main thread

procedure TSIBEventThread.SIBEventBlock;
var
  EBPArray: Array [1 .. SIB_MAX_EVENT_BLOCK] of PAnsiChar;
  EBPArrayStr: Array of AnsiString;
  i: Integer;

  function EBP(Index: Integer): PAnsiChar;
  begin
    Inc(Index, (EventGroup * SIB_MAX_EVENT_BLOCK));
    if (Index > Parent.FEvents.Count) then
      Result := nil
    else
    begin
      EBPArrayStr[Index - 1] := AnsiString(Parent.FEvents[Index - 1]);
      Result := PAnsiChar(EBPArrayStr[Index - 1]);
    end;
  end;

begin
  EventCount := (Parent.FEvents.Count - (EventGroup * SIB_MAX_EVENT_BLOCK));
  if (EventCount > SIB_MAX_EVENT_BLOCK) then
    EventCount := SIB_MAX_EVENT_BLOCK;
  SetLength(EBPArrayStr, Parent.FEvents.Count);

  for i := 1 to SIB_MAX_EVENT_BLOCK do
  begin
    EBPArray[i] := EBP(i);
  end;
  EventBufferLen := FClientLibrary.isc_event_block(@EventBuffer, @ResultBuffer, EventCount, EBPArray);
end;

// stub for synchronizing with main thread
procedure TSIBEventThread.DoEvent;

begin
  // unregistered while the call waited for the main thread
  if Terminated then
    Exit;
  FHandlerThreadID := CurrentThreadID;
  try
    Parent.FOnEventAlert(Parent, Parent.FEvents[((EventGroup * SIB_MAX_EVENT_BLOCK) + WhichEvent)],
      Longint(EventCounts[WhichEvent]));
  finally
    FHandlerThreadID := 0;
  end;
end;

// called by the IB event callback to copy an update resultbuffer
// into our own storage space
procedure TSIBEventThread.UpdateResultBuffer(Length: SIB_UShort; Updated: PAnsiChar);
begin
  Move(Updated[0], ResultBuffer[0], Length);
end;

function TSIBEventThread.GetIBErrorString: string;
var
  Buffer: array [0 .. 1023] of AnsiChar;
  lastMsg: string;
  errCode: SIB_Status;
begin
  Result := '';
  if Terminated then
    Exit;
  ErrorBuffer := @Buffer;
  ErrorBufferLength := SizeOf(Buffer);
  Buffer[0] := #0;
  ErrorVector := @StatusVector;
  repeat
    if FVCLSynchro then
      CallInMainThread(SIBInterpretError)
    else
      SIBInterpretError;
    // stopped: the call may not have run
    if Terminated then
      Exit;
    errCode := ResultStatus;
    if (AnsiString(lastMsg) <> AnsiString(Buffer)) then
    begin
      lastMsg := string(Buffer);
      if (Length(Result) <> 0) then
        Result := Result + #13#10;
      Result := Result + lastMsg;
    end;
  until (errCode = 0);
end;

// tell IB to queue up the events and begin reporting them
// first time this is called generates a bogus notification
// to initialize the result buffer
procedure TSIBEventThread.QueueEvents;
begin
  EventsReceived := False;
  if not Terminated then
  begin
    Signal.ResetEvent;
    if FVCLSynchro then
      CallInMainThread(SIBQueEvents)
    else
      SIBQueEvents;
    if (ResultStatus <> 0) then
      raise ESIBError.Create(GetIBErrorString);
  end;
end;

// call the event handler for any events received
procedure TSIBEventThread.ProcessEvents;
var
  i: Integer;
begin
  // find out how many and which events occured
  if Terminated then
    Exit;

  if FVCLSynchro then
    CallInMainThread(SIBEventCounts)
  else
    SIBEventCounts;
  // the first time we come in here is a bogus initialization call, so don't
  // actually do anything
  if (Assigned(Parent.FOnEventAlert) and (not FirstTime)) then
  begin
    for i := 0 to (EventCount - 1) do
    begin
      // a handler unregistered the events or destroyed the alerter
      if Terminated then
        Exit;
      // if this particular event occured, call the event handler
      if (EventCounts[i] <> 0) then
      begin
        WhichEvent := i;
        if FVCLSynchro then
          CallInMainThread(DoEvent)
        else
          DoEvent
      end;
    end;
  end;
  FirstTime := False;
end;

// tell IB to cancel the event notification and
// release the various event buffers
procedure TSIBEventThread.UnRegisterEvents;
begin
  // Synchronize(SIBCancelEvents);
  SIBCancelEvents;

  { if (ResultStatus <> 0) then
    raise ESIBError.Create(GetIBErrorString); }
  // ^^^^May be shutdown error
end;

// setup the various event buffers with IB
procedure TSIBEventThread.RegisterEvents;
begin
  if Terminated then
    Exit;
  EventBuffer := nil;
  ResultBuffer := nil;
  EventBufferLen := 0;
  FirstTime := True;

  // figure out how many events are in the group we've been assigned
  EventCount := (Parent.FEvents.Count - (EventGroup * SIB_MAX_EVENT_BLOCK));
  if (EventCount > SIB_MAX_EVENT_BLOCK) then
    EventCount := SIB_MAX_EVENT_BLOCK;
  SIBEventBlock;
  // For AutoRegistry
end;

// indicate than an event was received, and stop waiting
procedure TSIBEventThread.SignalEvent;
begin
  EventsReceived := True;
  Signal.SetEvent;

end;

// indicate termination desired, and stop waiting
procedure TSIBEventThread.SignalTerminate;
begin
  if not Terminated then
  begin
    Terminate;
    Signal.SetEvent;
{$IFDEF D2009+}
    FCallSignal.SetEvent;
{$ENDIF}
  end;
end;

// True when the caller is this thread or runs a handler this thread waits for: the caller
// can not wait for the thread to end
function TSIBEventThread.BlockedByCaller: Boolean;
begin
  Result := (ThreadID = CurrentThreadID) or (FHandlerThreadID = CurrentThreadID);
end;

procedure TSIBEventThread.StartThread;
begin
{$IFDEF D2010+}
  Start;
{$ELSE}
  Resume;
{$ENDIF}
end;

procedure TSIBEventThread.DoHandleException;
begin
  SysUtils.ShowException(FExceptObject, FExceptAddr);
end;

function TSIBEventThread.HandleException: Boolean;
begin
  // if a thread exception has already occurred, then
  // don't show another one; a thread the alerter stopped reports nothing
  if not FDetached and not Parent.ThreadException then
  begin
    Result := True;
    Parent.ThreadException := True;
    FExceptObject := ExceptObject;
    FExceptAddr := ExceptAddr;
    try
      if not(FExceptObject is EAbort) then
        if FVCLSynchro then
          CallInMainThread(DoHandleException)
        else
          DoHandleException;
    finally
      FExceptObject := nil;
      FExceptAddr := nil;
    end;
  end
  else
    Result := False;
end;

// set everything up with IB and sit in a loop
// waiting for events to be received
procedure TSIBEventThread.Execute;
begin
  try
    RegisterEvents;
    QueueEvents;
    repeat
      // wait for an event to be signaled
      Signal.WaitFor(INFINITE);
      if EventsReceived then
      begin
        // handle any events that were received
        ProcessEvents;
        // queue the events
        QueueEvents;
      end;
    until Terminated;
    // thread completed OK
    ReturnValue := 0;
  except
    // thread had a problem, if we're the first
    // thread to report handle the problem, return
    // with an error code, otherwise return OK
    if HandleException then
      ReturnValue := 1
    else
      ReturnValue := 0;
  end;
  // the alerter was destroyed by a handler and could not free this thread
  if FOrphan then
    FreeOnTerminate := True;
end;

procedure TSIBEventThread.DoTerminate;
begin
  if not FDetached and Assigned(OnTerminate) then
    CallInMainThread(CallThreadEnded);
end;

procedure TSIBEventThread.CallThreadEnded;
begin
  OnTerminate(Self);
end;

constructor TSIBEventThread.Create(ClientLibrary: IIBClientLibrary;
  Owner: TSIBEventAlerter; DBHandle: SIB_DBHandle; EventGrp: Integer;
  TermEvent: TNotifyEvent; aVCLSynchro: Boolean);
begin
  inherited Create(True);
  FClientLibrary := ClientLibrary;
  Signal := TSimpleEvent.Create;
{$IFDEF D2009+}
  FCallSignal := TEvent.Create(nil, False, False, '');
{$ENDIF}
  Parent := Owner;
  DB := DBHandle;
  EventGroup := EventGrp;
  OnTerminate := TermEvent;
  FVCLSynchro := aVCLSynchro;
end;

destructor TSIBEventThread.Destroy;
begin
  try
    UnRegisterEvents;
  except
    // the registration ends with the thread: an error of the cancel is not reported
  end;
{$IFDEF D2009+}
  FCallSignal.Free;
{$ENDIF}
  Signal.Free;
  FClientLibrary := nil;
  inherited Destroy;
end;

{ TSIBEventAlerter }

// are there any event threads running
function TSIBEventAlerter.GetRegistered: Boolean;
begin
  Result := (FThreads.Count > 0);
end;

// loop through all the running event threads and kill them
procedure TSIBEventAlerter.UnRegisterEvents;
begin
  FreeEndedThreads;
  if (FThreads.Count = 0) then
    raise ESIBError.Create(SIB_RS_NOT_REGISTERED);
  StopThreads;
end;

procedure TSIBEventAlerter.StopThreads;
var
  Threads: TList;
  Thread: TSIBEventThread;
  Index: Integer;
begin
  Threads := TList.Create;
  try
    // all at once: WaitFor runs the calls of the other threads, which must not report an error now
    while TakeThread(Thread) do
      Threads.Add(Thread);
    for Index := 0 to Threads.Count - 1 do
      StopThread(TSIBEventThread(Threads[Index]));
  finally
    Threads.Free;
  end;
end;

// a thread that waits for the caller (a handler that unregisters) is freed later
procedure TSIBEventAlerter.StopThread(Thread: TSIBEventThread);
begin
  Thread.SignalTerminate;
  if Thread.BlockedByCaller then
    AddEndedThread(Thread)
  else
  begin
    Thread.WaitFor;
    Thread.Free;
  end;
end;

function TSIBEventAlerter.TakeThread(out Thread: TSIBEventThread): Boolean;
begin
  Thread := nil;
  FLock.Enter;
  try
    Result := FThreads.Count > 0;
    if Result then
    begin
      Thread := TSIBEventThread(FThreads[FThreads.Count - 1]);
      FThreads.Delete(FThreads.Count - 1);
      Thread.FDetached := True;
    end;
  finally
    FLock.Leave;
  end;
end;

function TSIBEventAlerter.RemoveThread(Thread: TSIBEventThread): Boolean;
var
  Index: Integer;
begin
  FLock.Enter;
  try
    Index := FThreads.IndexOf(Thread);
    Result := Index >= 0;
    if Result then
      FThreads.Delete(Index);
  finally
    FLock.Leave;
  end;
end;

procedure TSIBEventAlerter.AddEndedThread(Thread: TSIBEventThread);
begin
  FLock.Enter;
  try
    FEndedThreads.Add(Thread);
  finally
    FLock.Leave;
  end;
end;

// takes an ended thread that can be freed: not one that waits for the caller
function TSIBEventAlerter.TakeEndedThread(out Thread: TSIBEventThread): Boolean;
var
  Index: Integer;
begin
  Thread := nil;
  Result := False;
  FLock.Enter;
  try
    for Index := FEndedThreads.Count - 1 downto 0 do
      if not TSIBEventThread(FEndedThreads[Index]).BlockedByCaller then
      begin
        Thread := TSIBEventThread(FEndedThreads[Index]);
        FEndedThreads.Delete(Index);
        Result := True;
        Break;
      end;
  finally
    FLock.Leave;
  end;
end;

// calculate how many event threads we need to hold the events
// and create them
procedure TSIBEventAlerter.RegisterEvents;
var
  i: Integer;
  DBH: SIB_DBHandle;
  Thread: TSIBEventThread;
begin
  FreeEndedThreads;
  if (FThreads.Count = 0) then
  begin
    // a thread stopped after its error did not call ThreadEnded
    ThreadException := False;
    DBH := NativeHandle;
    if (FEvents.Count > 0) then
    begin
      for i := 0 to ((FEvents.Count - 1) div SIB_MAX_EVENT_BLOCK) do
      begin
        Thread := TSIBEventThread.Create(FClientLibrary, Self, DBH, i, ThreadEnded, FVCLSynchro);
        FLock.Enter;
        try
          FThreads.Add(Thread);
        finally
          FLock.Leave;
        end;
      end;
      // a thread that fails at once waits for the lock to remove itself
      FLock.Enter;
      try
        for i := 0 to (FThreads.Count - 1) do
          TSIBEventThread(FThreads[i]).StartThread;
      finally
        FLock.Leave;
      end;
    end;
  end
  else
    raise ESIBError.Create(SIB_RS_ALREADY_REGISTERED);
end;

// validates the event names being assigned
procedure TSIBEventAlerter.EventChange(Sender: TObject);
var
  i: Integer;
  TooLong, AnyEmpty, WasRegistered: Boolean;
  ErrorStr: string;
begin
  ErrorStr := EmptyStr;
  WasRegistered := Registered;
  try
    if WasRegistered then
      UnRegisterEvents;

    TStringList(FEvents).OnChange := nil;
    try
      TooLong := False;
      AnyEmpty := False;
      // loop through all the Ansistring being assigned looking for errors
      for i := (FEvents.Count - 1) downto 0 do
      begin
        if (FEvents[i] = EmptyStr) then
        begin
          // can't have empty strings as events
          AnyEmpty := True;
          FEvents.Delete(i);
        end
        else if (Length(FEvents[i]) > (SIB_MAX_EVENT_LENGTH - 1)) then
        begin
          // can't have strings longer than EVENT_LENGTH
          TooLong := True;
        end;
      end;
      // build the error message
      if AnyEmpty then
        ErrorStr := ErrorStr + SIB_RS_EMPTY_STRINGS;
      if TooLong then
        ErrorStr := ErrorStr + Format(SIB_RS_TOO_LONG, [(SIB_MAX_EVENT_LENGTH - 1)]);

      // and return it
      if (ErrorStr <> EmptyStr) then
        raise ESIBError.Create(ErrorStr);
    finally
      TStringList(FEvents).OnChange := EventChange;
    end;
  finally
    if WasRegistered then
      RegisterEvents;
  end;
end;

procedure TSIBEventAlerter.SetEvents(Value: TStrings);
begin
  FEvents.Assign(Value);
end;

constructor TSIBEventAlerter.Create(Owner: TComponent);
begin
  inherited Create(Owner);

  FEvents := TStringList.Create;
  with TStringList(FEvents) do
  begin
    OnChange := EventChange;
    // assign the routine which validates the event lenghts
    Duplicates := dupIgnore; // don't allow duplicate events
    Sorted := True;
  end;
  FVCLSynchro := True;
  FThreads := TList.Create;
  FEndedThreads := TList.Create;
  FLock := TCriticalSection.Create;
end;

destructor TSIBEventAlerter.Destroy;
var
  Index: Integer;
begin
  try
    if Registered then
      UnRegisterEvents;
  except
  end;
  FreeEndedThreads;
  // a handler of these threads destroys the alerter: they free themselves when they end
  for Index := 0 to FEndedThreads.Count - 1 do
  begin
    TSIBEventThread(FEndedThreads[Index]).FOrphan := True;
    TSIBEventThread(FEndedThreads[Index]).OnTerminate := nil;
  end;
  FEndedThreads.Free;
  FThreads.Free;
  FLock.Free;
  FEvents.Free;
  FClientLibrary := nil;
  inherited Destroy;
end;

procedure TSIBEventAlerter.SetNativeHandle(const Value: SIB_DBHandle);
var
  WasRegistered: Boolean;
begin
  if (FNativeHandle <> Value) then
  begin
    WasRegistered := Registered;
    if WasRegistered then
      UnRegisterEvents;
    try
      FNativeHandle := Value;
    finally
      if WasRegistered then
        RegisterEvents;
    end;
  end;
end;

procedure TSIBEventAlerter.SetRegistered(const Value: Boolean);
begin
  if Value then
    RegisterEvents
  else
    try
      UnRegisterEvents;
    except
    end
end;

procedure TSIBEventAlerter.ThreadEnded(Sender: TObject);
var
  EndedOnItsOwn: Boolean;
begin
  if (Sender is TSIBEventThread) then
  begin
    // Remove terminating thread from thread list
    EndedOnItsOwn := RemoveThread(TSIBEventThread(Sender));

    // if any thread had an exception, then unregister everything
    if (TSIBEventThread(Sender).ReturnValue = 1) then
    begin
      StopThreads;

      // Clear the thread exception
      ThreadException := False;
    end;
    // The thread waits for this call to return: it is freed later, by FreeEndedThreads
    if EndedOnItsOwn then
      AddEndedThread(TSIBEventThread(Sender));
  end;
end;

// Frees the threads that ended with an error or were stopped by their handler
procedure TSIBEventAlerter.FreeEndedThreads;
var
  Thread: TSIBEventThread;
begin
  while TakeEndedThread(Thread) do
  begin
    // Destroy frees the events the thread may still use
    Thread.WaitFor;
    Thread.Free;
  end;
end;

function TSIBEventAlerter.GetNativeHandle: SIB_DBHandle;
begin
  Result := FNativeHandle;
end;

end.
