// SuperIB
// Copyright (c) 1999 David S. Becker
// dhbecker@jps.net
// www.jps.net/dhbecker/superib


unit FIBEventAlerter;


interface

{$I FIB.inc}

uses
  Classes, SIBEABase, SIBAPI, FIBDatabase;

type

  TFIBEventAlerter = class(TFIBCustomEventAlerter)
  private
    FDatabase: TFIBDatabase;
    FAutoRegister: Boolean;
    procedure SetDatabase(const Value: TFIBDatabase);
    procedure SetAutoRegister(const Value: Boolean);
    function  CanRegisterEvents:Boolean;
  protected
    function  GetNativeHandle: SIB_DBHandle; override;
    procedure SetNativeHandle(const Value: SIB_DBHandle); override;
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
    procedure Loaded; override;
    procedure ValidateDatabase(DB: TFIBDatabase); virtual;
    procedure AfterConnect(Sender:TObject);
    procedure BeforeDisconnect(Sender:TObject);
  public
    destructor Destroy; override;
  published
    property Database: TFIBDatabase read FDatabase write SetDatabase;
    property AutoRegister: Boolean read FAutoRegister write SetAutoRegister default False;

  end;

implementation

uses
 SysUtils, SIBGlobals;

resourcestring
  SFIBEventAlerterSetNativeHandle = 'TFIBEventAlerter does not allow you to set the NativeHandle property';
  SFIBEventAlerterNoDatabase      = 'Cannot register events, no database assigned or database not connected';

{ TFIBEventAlerter }

// we need to know when the component is deleted and clear out the property
procedure TFIBEventAlerter.Notification(AComponent: TComponent; Operation: TOperation);
begin
  if (Operation = opRemove) and (AComponent = FDatabase) then
  begin
    Database := nil;
  end;
  inherited;
end;

procedure TFIBEventAlerter.Loaded;
begin
 if FAutoRegister and CanRegisterEvents then
   RegisterEvents;
 inherited;
end;

// Retrieve the native InterBase handle from the FreeIBComponents
function TFIBEventAlerter.GetNativeHandle: SIB_DBHandle;
begin
  ValidateDatabase(FDatabase);
  Result := SIB_DBHandle(FDatabase.Handle);
  FClientLibrary:=FDatabase.ClientLibrary;  
end;

procedure TFIBEventAlerter.SetNativeHandle(const Value: SIB_DBHandle);
begin
  raise EFIBEventAlerterError.Create(SFIBEventAlerterSetNativeHandle);
end;

destructor TFIBEventAlerter.Destroy;
begin
  Database := nil; // For unregister connect(disconnect) events
  inherited;
end;

procedure TFIBEventAlerter.SetDatabase(const Value: TFIBDatabase);
var
  WasRegistered: Boolean;
begin
  if (Value <> FDatabase) then
  begin
    WasRegistered := Registered;
    if WasRegistered then  UnRegisterEvents;

    if Assigned(FDatabase) and not (csDesigning in ComponentState)
    and not (csDestroying in FDatabase.ComponentState)
     then
    begin
      FDatabase.RemoveEvent( AfterConnect, detOnConnect );
      FDatabase.RemoveEvent( BeforeDisconnect, detBeforeDisconnect );
      FClientLibrary:=nil;
    end;
    if Assigned(FDatabase) then
      FDatabase.RemoveFreeNotification(Self);

    FDatabase := Value;
    // Notification clears the property when the database is freed first
    if Assigned(FDatabase) then
      FDatabase.FreeNotification(Self);
    if Assigned(FDatabase) and not (csDesigning in ComponentState) then
      try
        FDatabase.AddEvent(AfterConnect,detOnConnect);
        FDatabase.AddEvent(BeforeDisconnect,detBeforeDisconnect);
      finally
        // a database connected already does not call AfterConnect
        if WasRegistered or (FAutoRegister and not (csLoading in ComponentState) and CanRegisterEvents) then
          RegisterEvents;
      end;
  end;
end;

// this routine is used to verify that the database is assigned and connected
procedure TFIBEventAlerter.ValidateDatabase(DB: TFIBDatabase);
begin
  if ((not Assigned(DB)) or (not DB.Connected)) then
    raise EFIBEventAlerterError.Create(SFIBEventAlerterNoDatabase);
end;

function  TFIBEventAlerter.CanRegisterEvents:Boolean;
begin
 Result:=(not (csDesigning in ComponentState)) and
        (not Registered) and Assigned(Database) and Database.Connected ;
end;

procedure TFIBEventAlerter.SetAutoRegister(const Value: Boolean);
begin
  FAutoRegister := Value;
  if FAutoRegister and CanRegisterEvents then
    RegisterEvents;
end;

procedure TFIBEventAlerter.AfterConnect(Sender: TObject);
begin
 // a lost connection closes without BeforeDisconnect
 Registered := False;
 // the new attachment can get the handle of the lost one
 FLostHandle := nil;
 if ((not (csDesigning in ComponentState)) and Assigned(FDatabase)) then
 if FAutoRegister then   RegisterEvents;
end;

procedure TFIBEventAlerter.BeforeDisconnect(Sender: TObject);
begin
 if ((not (csDesigning in ComponentState)) and Assigned(FDatabase)) then
  if Registered then UnRegisterEvents
end;

end.

