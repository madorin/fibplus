unit uFIBScriptForm;

interface

{$I ..\FIB.inc}

uses
  Windows, Messages, SysUtils, Classes,

{$IFDEF C23}
  Vcl.Graphics, Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vcl.ComCtrls,
  Vcl.ExtCtrls,
  Vcl.StdCtrls, Vcl.Buttons,
{$ELSE}
  Graphics, Controls, Forms, Dialogs, ComCtrls, ExtCtrls, StdCtrls, Buttons,
{$ENDIF}
  FIBInterfaces, RegFIBEditors, uFIBEditorForm;

type
  TFIBScriptForm = class(TFIBEditorCustomForm)
    Panel1: TPanel;
    btnSave: TSpeedButton;
    SaveDialog1: TSaveDialog;
    btnExec: TSpeedButton;
    btnOpen: TSpeedButton;
    OpenDialog1: TOpenDialog;
    StatusBar1: TStatusBar;
    procedure btnSaveClick(Sender: TObject);
    procedure btnOpenClick(Sender: TObject);
    procedure btnExecClick(Sender: TObject);
    procedure FormClose(Sender: TObject; var Action: TCloseAction);
    procedure FormDestroy(Sender: TObject);
  private
    FExecuting: Boolean;
    procedure SetDatabase(Value: TObject);
    procedure UpdateExecButton;
    procedure EditorStatusChange(Sender: TObject);
  protected
    iViewSQL: IFIBSQLTextEditor;
    viewSQL: TWinControl;
    DB: TObject;
    FScripter: TObject;
    iScripter: IFIBScripter;
    FReadOnly: Boolean;
    procedure ExecProgress(Line: Integer; StatementNo: Integer);
    procedure PrepareForm(ForReadOnly: Boolean = false);
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    destructor Destroy; override;
    function CloseQuery: Boolean; override;
    // Brings the window to an SQL editor opened after it
    procedure Reuse(Database: TObject);
    procedure ChangeScript(const ACaption, s: String);
  end;

  TFIBNestedScriptForm = class(TFIBScriptForm);

var
  frmScript: TFIBScriptForm;

  frmScript1: TFIBNestedScriptForm;

procedure ShowScript(const ACaption: string; Database: TObject;
  Script: TStrings; ForReadOnly: Boolean = false; asSubModal: Boolean = false);
procedure ShowScriptEx(const ACaption: string; Database: TObject;
  Script: TStrings; ForReadOnly: Boolean = false; asSubModal: Boolean = false;
  ClassCase: Integer = 0);

implementation

{$R *.DFM}

uses
  RTTIRoutines, TypInfo;

const
  PosPanel = 0;
  ProgressPanel = 1;

procedure ShowScriptEx(const ACaption: string; Database: TObject;
  Script: TStrings; ForReadOnly: Boolean = false; asSubModal: Boolean = false;
  ClassCase: Integer = 0);
var
  Caller: TForm;
  Form: TFIBScriptForm;
begin
  case ClassCase of
    1:
      begin
        Form := TFIBNestedScriptForm.Create(Application);
        frmScript1 := TFIBNestedScriptForm(Form);
      end
  else
    Form := TFIBScriptForm.Create(Application);
    frmScript := Form
  end;

  Form.Caption := ACaption;
  Form.SetDatabase(Database);
  Form.FReadOnly := ForReadOnly;
  Form.PrepareForm(ForReadOnly);
  if Script <> nil then
    Form.iViewSQL.Lines := Script;
  if not asSubModal then
  begin
    Form.ShowModal;
  end
  else
  begin
    Caller := Screen.ActiveForm;
    if fsModal in Caller.FormState then
    begin
      Caller.Enabled := false;
      try
        Form.Show;
        Form.SetFocus;
      finally
        Caller.Enabled := True
      end
    end;

  end;
end;

procedure ShowScript(const ACaption: string; Database: TObject;
  Script: TStrings; ForReadOnly: Boolean = false; asSubModal: Boolean = false);
begin
  ShowScriptEx(ACaption, Database, Script, ForReadOnly, asSubModal);
end;

type
  THackWinControl = class(TCustomControl);
  { TFIBScriptForm }

procedure TFIBScriptForm.PrepareForm(ForReadOnly: Boolean = false);
begin
  viewSQL := TWinControl(TComponentClass(GetSQLTextEditor).Create(Self));
  ObjSupports(viewSQL, IFIBSQLTextEditor, iViewSQL);

  FScripter := expScripter.Create(Self);
  ObjSupports(FScripter, IFIBScripter, iScripter);
  iViewSQL.ReadOnly := FReadOnly;
  UpdateExecButton;
  with THackWinControl(viewSQL) do
  begin
    Parent := Self;
    Font.Name := 'Courier New';
    Font.Size := 10;
    Align := alClient;
    SendToBack;
  end;
  if SetEditorStatusEvent(viewSQL, EditorStatusChange) then
    EditorStatusChange(viewSQL);
end;

procedure TFIBScriptForm.EditorStatusChange(Sender: TObject);
begin
  StatusBar1.Panels[PosPanel].Text := CaretPosText(iViewSQL);
end;

procedure TFIBScriptForm.UpdateExecButton;
begin
  btnExec.Enabled := Assigned(DB) and not FReadOnly and not FExecuting;
end;

procedure TFIBScriptForm.SetDatabase(Value: TObject);
begin
  if DB is TComponent then
    RemoveFreeNotification(TComponent(DB));
  DB := Value;
  if DB is TComponent then
    FreeNotification(TComponent(DB));
  UpdateExecButton;
end;

procedure TFIBScriptForm.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;
  if (Operation = opRemove) and (AComponent = DB) then
  begin
    DB := nil;
    if not (csDestroying in ComponentState) then
      UpdateExecButton;
  end;
end;

procedure TFIBScriptForm.Reuse(Database: TObject);
begin
  SetDatabase(Database);
  // A modal form disables the windows that were open before it
  EnableWindow(Handle, True);
  if WindowState = wsMinimized then
    WindowState := wsNormal;
  BringToFront;
  SetFocus;
end;

// ExecProgress processes messages: the form must not be freed while the script runs
function TFIBScriptForm.CloseQuery: Boolean;
begin
  Result := not FExecuting and inherited CloseQuery;
end;

procedure TFIBScriptForm.btnSaveClick(Sender: TObject);
begin
  if SaveDialog1.Execute then
    iViewSQL.Lines.SaveToFile(SaveDialog1.FileName)
end;

destructor TFIBScriptForm.Destroy;
begin
  SetEditorStatusEvent(viewSQL, nil);
  iViewSQL := nil;
  iScripter := nil;
  inherited;
end;

procedure TFIBScriptForm.btnOpenClick(Sender: TObject);
begin
  if OpenDialog1.Execute then
    iViewSQL.Lines.LoadFromFile(OpenDialog1.FileName)

end;

procedure TFIBScriptForm.btnExecClick(Sender: TObject);
begin
  FExecuting := True;
  UpdateExecButton;
  try
    SetObjectProp(FScripter, 'Database', DB);
    AssignStringsToProp(FScripter, 'Script', iViewSQL.Lines.Text);
    iScripter.SetOnStatExec(ExecProgress);
    iScripter.ExecuteScript();
  finally
    FExecuting := False;
    StatusBar1.Panels[ProgressPanel].Text := '';
    UpdateExecButton;
  end;
end;

procedure TFIBScriptForm.ExecProgress(Line, StatementNo: Integer);
begin
  StatusBar1.Panels[ProgressPanel].Text := 'Execute  ' + IntToStr(StatementNo) + ' statement ' +
    'from ' + IntToStr(iScripter.StatementsCount);
  Application.ProcessMessages
end;

procedure TFIBScriptForm.FormClose(Sender: TObject; var Action: TCloseAction);
begin

  Action := caFree;
  if Self = frmScript then
    frmScript := nil
end;

procedure TFIBScriptForm.ChangeScript(const ACaption, s: String);
begin
  Caption := ACaption;
  iViewSQL.Lines.Text := s
end;

procedure TFIBScriptForm.FormDestroy(Sender: TObject);
begin
  if Self = frmScript then
    frmScript := nil
  else if Self = frmScript1 then
    frmScript1 := nil
end;

initialization

end.
