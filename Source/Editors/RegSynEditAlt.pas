unit RegSynEditAlt;

interface

uses
  Windows, Classes, FIBSyntaxMemo, RegFIBEditors;

type
  TFIBSQLSyntaxEditor = class(TMPSyntaxMemo, IFIBSQLTextEditor, IFIBSQLTextEditorStatus)
  private
    FOnStatusChange: TNotifyEvent;
    function GetReadOnly: Boolean;
    procedure SetReadOnly(Value: Boolean);
    function GetLines: TStrings;
    procedure SetLines(Value: TStrings);
    function GetSelStart: Integer;
    procedure SetSelStart(Value: Integer);
    function GetSelLength: Integer;
    procedure SetSelLength(Value: Integer);
    procedure SelectAll;
    function GetModified: Boolean;
    procedure SetModified(Value: Boolean);
    function GetCaretX: Integer;
    function GetCaretY: Integer;
    procedure iSetCaretPos(X, Y: Integer);
    procedure ISetProposalItems(ts1, ts2: TStrings);
    function GetBeforePropCall: TFIBBeforeProposalEvent;
    procedure SetBeforePropCall(Event: TFIBBeforeProposalEvent);
    function GetOnStatusChange: TNotifyEvent;
    procedure SetOnStatusChange(Value: TNotifyEvent);
  protected
    procedure DoChange(const ChangedItems: TChangedItems); override;
  public
    constructor Create(AOwner: TComponent); override;
  end;

implementation

uses
  IBSQLSyn;

{ TFIBSQLSyntaxEditor }

constructor TFIBSQLSyntaxEditor.Create(AOwner: TComponent);
begin
  inherited;
  // The forms show the position in their status bars
  Options := Options - [smoShowCursorPos];
end;

procedure TFIBSQLSyntaxEditor.DoChange(const ChangedItems: TChangedItems);
begin
  inherited;
  if Assigned(FOnStatusChange) and (ChangedItems * [ciText, ciSelection] <> []) then
    FOnStatusChange(Self);
end;

function TFIBSQLSyntaxEditor.GetOnStatusChange: TNotifyEvent;
begin
  Result := FOnStatusChange
end;

procedure TFIBSQLSyntaxEditor.SetOnStatusChange(Value: TNotifyEvent);
begin
  FOnStatusChange := Value
end;

function TFIBSQLSyntaxEditor.GetCaretX: Integer;
begin
  Result := Range.PosX
end;

function TFIBSQLSyntaxEditor.GetCaretY: Integer;
begin
  Result := Range.PosY
end;

function TFIBSQLSyntaxEditor.GetLines: TStrings;
begin
  Result := Lines
end;

function TFIBSQLSyntaxEditor.GetModified: Boolean;
begin
  Result := Lines.Modified
end;

function TFIBSQLSyntaxEditor.GetReadOnly: Boolean;
begin
  Result := smoReadOnly in Options
end;

function TFIBSQLSyntaxEditor.GetSelLength: Integer;
begin
  Result := Range.SelLength
end;

function TFIBSQLSyntaxEditor.GetSelStart: Integer;
begin
  Result := Range.Position
end;

procedure TFIBSQLSyntaxEditor.SelectAll;
begin
  Range.SelectAll
end;

procedure TFIBSQLSyntaxEditor.iSetCaretPos(X, Y: Integer);
begin
  Range.Pos := Point(X, Y)
end;

procedure TFIBSQLSyntaxEditor.SetLines(Value: TStrings);
begin
  Lines.Text := Value.Text
end;

procedure TFIBSQLSyntaxEditor.SetModified(Value: Boolean);
begin
  Lines.Modified := Value
end;

procedure TFIBSQLSyntaxEditor.SetReadOnly(Value: Boolean);
begin
  if Value then
    Options := Options + [smoReadOnly]
  else
    Options := Options - [smoReadOnly]
end;

procedure TFIBSQLSyntaxEditor.SetSelLength(Value: Integer);
begin
  Range.SelLength := Value
end;

procedure TFIBSQLSyntaxEditor.SetSelStart(Value: Integer);
begin
  Range.Position := Value
end;

procedure TFIBSQLSyntaxEditor.ISetProposalItems(ts1, ts2: TStrings);
var
  PI: TMPProposalItems;
begin
  PI[0] := ts1;
  PI[1] := ts2;
  SetProposalItems(PI)
end;

function TFIBSQLSyntaxEditor.GetBeforePropCall: TFIBBeforeProposalEvent;
begin
  Result := BeforeProposalCall
end;

procedure TFIBSQLSyntaxEditor.SetBeforePropCall(Event: TFIBBeforeProposalEvent);
begin
  BeforeProposalCall := Event
end;

initialization

RegisterFIBSQLTextEditor(TFIBSQLSyntaxEditor);
RegisterSyntax

end.
