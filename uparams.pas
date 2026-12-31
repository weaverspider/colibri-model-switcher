unit uParams;

{ The parameters window: how the answers are written, what happens when the
  model repeats itself, how much of the chat is read again.

  The values go to parametri.json in the Colibrì folder. The loop_guard module
  added to Colibrì's server reads that file at every message. The context is
  Colibrì's own setting: it is in setup.json and needs a restart. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, LCLType, LCLIntf, Types, uControls, uColibri;

{ Result: True when Colibrì has to be restarted }
function ShowParams(Owner: TForm; Coli: TColibri; CanRestart: Boolean): Boolean;

implementation

uses
  Windows, fpjson, jsonparser, Dialogs, LazFileUtils, LazUTF8, uGdi, uLang, uInstall, uHelp;

const
  FILE_NAME = 'parametri.json';

type
  TParam = (paTemperature, paTopP, paMaxTokens, paReasoning,
    paGuard, paSensitivity, paRetries, paWarmer, paHistory, paContext);

  TPreset = (prSmall, prLarge, prDefault);

  { One choice: what the window shows and what the file holds ('' is null) }
  TOption = record
    Text, Value: string;
  end;

  { A name, a short explanation and a value with - and + }
  TParamRow = class(TFlatControl)
  private
    FHotSide: Integer;
    function SideAt(X, Y: Integer): Integer;
    procedure Step(D: Integer);
  protected
    procedure Paint; override;
    procedure Fire; override;
    procedure EnabledChanged; override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseLeave; override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
  public
    Title, Note: string;
    Options: array of TOption;
    Index: Integer;
    OnChange: TNotifyEvent;
    procedure Add(const AText, AValue: string);
    function Value: string;
    { A value written by hand in the file is kept, even when it is not a listed one }
    procedure Select(const AValue: string);
  end;

  { A line of plain text }
  TTextLine = class(TFlatControl)
  protected
    procedure Paint; override;
  public
    Ink: TColor;
    Px: Integer;
    Bold: Boolean;
    constructor Create(AOwner: TComponent); override;
    procedure Show(const S: string; AInk: TColor);
  end;

  TParamsForm = class(TForm)
  private
    FColi: TColibri;
    FFolder: string;
    FSupported, FCanRestart: Boolean;
    FPresets: array[TPreset] of TFlatButton;
    FInstall, FHelp: TFlatButton;
    FRows: array[TParam] of TParamRow;
    FMessage: TTextLine;
    procedure AddRow(P: TParam; const ATitle, ANote: string; Y: Integer);
    procedure AddHeading(const S: string; var Y: Integer);
    function AddButton(const ACaption: string; AStyle: TBtnStyle; X, Y, W: Integer;
      AClick: TNotifyEvent): TFlatButton;
    procedure FillOptions;
    procedure LoadValues;
    procedure RowChanged(Sender: TObject);
    procedure PresetClick(Sender: TObject);
    function AsJson(WithContext: Boolean): string;
    procedure ImportFile(const Path: string);
    procedure PrepareDialog(D: TOpenDialog);
    procedure ExportClick(Sender: TObject);
    procedure ImportClick(Sender: TObject);
    procedure HelpClick(Sender: TObject);
    procedure InstallClick(Sender: TObject);
    procedure SaveClick(Sender: TObject);
    procedure RestartClick(Sender: TObject);
    procedure KeyClose(Sender: TObject; var Key: Word; Shift: TShiftState);
    function Save: Boolean;
  protected
    procedure DoShow; override;
  public
    constructor CreateParams2(AOwner: TForm; AColi: TColibri; CanRestart: Boolean);
  end;

const
  KEYS: array[TParam] of string = ('temperatura', 'top_p', 'max_token', 'ragionamento',
    'blocco_loop', 'sensibilita', 'riprese', 'aumento_temperatura', 'messaggi_cronologia', 'contesto');
  { the values of the file with no choice made: as in loop_guard.py }
  PRESETS: array[TPreset, TParam] of string = (
    ('0.8', '0.9', '2048', 'spento', 'true', 'media', '2', '0.3', '6', ''),
    ('', '', '', 'chat', 'true', 'bassa', '1', '0.3', '0', ''),
    ('', '', '', 'chat', 'true', 'media', '1', '0.3', '0', ''));

function DwmSetWindowAttribute(Wnd: HWND; Attr: DWORD; Value: Pointer; Size: DWORD): HRESULT;
  stdcall; external 'dwmapi.dll';

var
  { where the last configuration was exported or imported }
  LastDir: string;

{ Numbers in the file always have a point }
function Plain(V: Double): string;
var
  F: TFormatSettings;
begin
  F := DefaultFormatSettings;
  F.DecimalSeparator := '.';
  Result := FormatFloat('0.###', V, F);
end;

{ and on screen the separator of the language }
function Shown(const Value: string): string;
begin
  Result := StringReplace(Value, '.', DefaultFormatSettings.DecimalSeparator, []);
end;

{ A value of the file as an option, with the limits of loop_guard.py. False when wrong }
function ReadValue(P: TParam; D: TJSONData; out V: string): Boolean;

  function Number(Low1, High1: Double; Whole: Boolean): Boolean;
  begin
    Result := (D.JSONType = jtNumber) and (D.AsFloat >= Low1) and (D.AsFloat <= High1);
    if not Result then Exit;
    if Whole then V := IntToStr(Trunc(D.AsFloat)) else V := Plain(D.AsFloat);
  end;

begin
  V := '';
  Result := False;
  if (D.JSONType = jtNull) and (P in [paTemperature, paTopP, paMaxTokens]) then Exit(True);
  case P of
    paTemperature: Result := Number(0, 2, False);
    paTopP: Result := Number(0.05, 1, False);
    paMaxTokens: Result := Number(16, 131072, True);
    paRetries: Result := Number(0, 5, True);
    paWarmer: Result := Number(0, 1, False);
    paHistory: Result := Number(0, 1000, True);
    paContext: Result := Number(0, 0, True) or Number(512, 1048576, True);
    paGuard:
      begin
        Result := D.JSONType = jtBoolean;
        if Result then V := LowerCase(BoolToStr(D.AsBoolean, 'true', 'false'));
      end;
    paReasoning, paSensitivity:
      if D.JSONType = jtString then
      begin
        V := D.AsString;
        if P = paReasoning then
          Result := (V = 'chat') or (V = 'spento')
        else
          Result := (V = 'bassa') or (V = 'media') or (V = 'alta');
      end;
  end;
end;

{ ------------------------------------------------------------ TParamRow }

procedure TParamRow.Add(const AText, AValue: string);
begin
  SetLength(Options, Length(Options) + 1);
  Options[High(Options)].Text := AText;
  Options[High(Options)].Value := AValue;
end;

function TParamRow.Value: string;
begin
  Result := Options[Index].Value;
end;

procedure TParamRow.Select(const AValue: string);
var
  I, At: Integer;
  V, X: Double;
  F: TFormatSettings;
begin
  for I := 0 to High(Options) do
    if Options[I].Value = AValue then
    begin
      Index := I;
      Invalidate;
      Exit;
    end;
  F := DefaultFormatSettings;
  F.DecimalSeparator := '.';
  if not TryStrToFloat(AValue, V, F) then Exit;
  At := 0;
  while (At <= High(Options)) and (not TryStrToFloat(Options[At].Value, X, F) or (X < V)) do Inc(At);
  Add('', '');
  for I := High(Options) downto At + 1 do Options[I] := Options[I - 1];
  Options[At].Text := Shown(AValue);
  Options[At].Value := AValue;
  Index := At;
  Invalidate;
end;

{ -1 on the minus, 1 on the plus, 0 elsewhere }
function TParamRow.SideAt(X, Y: Integer): Integer;
begin
  Result := 0;
  if (Y < 0) or (Y >= Height) then Exit;
  if (X >= Width - S(196)) and (X < Width - S(160)) then Result := -1;
  if (X >= Width - S(36)) and (X < Width) then Result := 1;
end;

procedure TParamRow.Step(D: Integer);
var
  N: Integer;
begin
  N := Index + D;
  if (D = 0) or not Enabled or (N < 0) or (N > High(Options)) then Exit;
  Index := N;
  Invalidate;
  if Assigned(OnChange) then OnChange(Self);
end;

procedure TParamRow.Fire;
begin
  { Enter and Space go around the choices }
  if Index = High(Options) then Step(-Index) else Step(1);
end;

procedure TParamRow.EnabledChanged;
begin
  inherited EnabledChanged;
  Invalidate;
end;

procedure TParamRow.KeyDown(var Key: Word; Shift: TShiftState);
begin
  case Key of
    VK_LEFT, VK_SUBTRACT, VK_OEM_MINUS: begin Key := 0; Step(-1); end;
    VK_RIGHT, VK_ADD, VK_OEM_PLUS: begin Key := 0; Step(1); end;
    VK_HOME: begin Key := 0; Step(-Index); end;
    VK_END: begin Key := 0; Step(High(Options) - Index); end;
  else
    inherited KeyDown(Key, Shift);
  end;
end;

procedure TParamRow.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  N: Integer;
begin
  inherited MouseMove(Shift, X, Y);
  N := SideAt(X, Y);
  if N <> 0 then Cursor := crHandPoint else Cursor := crDefault;
  if N = FHotSide then Exit;
  FHotSide := N;
  Invalidate;
end;

procedure TParamRow.MouseLeave;
begin
  FHotSide := 0;
  inherited MouseLeave;
end;

procedure TParamRow.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseUp(Button, Shift, X, Y);
  if Button = mbLeft then Step(SideAt(X, Y));
end;

procedure TParamRow.Paint;
var
  G: TGdi;
  X, Y, H: Integer;
  Ink: TColor;

  procedure Side(D, AX: Integer; const Sign: string);
  var
    C: TColor;
    Can: Boolean;
  begin
    Can := Enabled and (Index + D >= 0) and (Index + D <= High(Options));
    C := clMuted;
    if Can then C := clInk;
    if not Can then C := clLine;
    if Can and (FHotSide = D) then C := clAccentHi;
    SetFont(18, C, True);
    Self.Write(Sign, AX, (Height - Canvas.TextHeight('Àg')) div 2 - S(1), S(36), taCenter);
  end;

begin
  Canvas.Brush.Style := Graphics.bsSolid;
  Canvas.Brush.Color := clBack;
  Canvas.FillRect(ClientRect);
  H := S(32);
  X := Width - S(196);
  Y := (Height - H) div 2;
  G := TGdi.Create(Canvas.Handle);
  try
    G.RoundRect(X, Y, S(196), H, S(8), clPanel);
    if Focused and Enabled then
      G.RoundFrame(X, Y, S(196), H, S(8), clAccent, S(1) + 0.5);
  finally
    G.Free;
  end;
  Ink := clInk;
  if not Enabled then Ink := clMuted;
  SetFont(14, Ink);
  Self.Write(Title, 0, S(3), X - S(12));
  SetFont(12, clMuted);
  Self.Write(Note, 0, S(22), X - S(12));
  Side(-1, X, '−');
  Side(1, Width - S(36), '+');
  SetFont(14, Ink, True);
  Self.Write(Options[Index].Text, X + S(36), (Height - Canvas.TextHeight('Àg')) div 2, S(124), taCenter);
end;

{ ------------------------------------------------------------ TTextLine }

constructor TTextLine.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  TabStop := False;
  Cursor := crDefault;
  Px := 13;
  Ink := clMuted;
end;

procedure TTextLine.Show(const S: string; AInk: TColor);
begin
  Caption := S;
  Hint := S;
  ShowHint := True;
  Ink := AInk;
  Invalidate;
end;

procedure TTextLine.Paint;
begin
  Canvas.Brush.Style := Graphics.bsSolid;
  Canvas.Brush.Color := clBack;
  Canvas.FillRect(ClientRect);
  SetFont(Px, Ink, Bold);
  Self.Write(Caption, 0, 0, Width);
end;

{ ------------------------------------------------------------ TParamsForm }

constructor TParamsForm.CreateParams2(AOwner: TForm; AColi: TColibri; CanRestart: Boolean);
var
  Y: Integer;
  P: TParam;
  B: TFlatButton;
begin
  inherited CreateNew(AOwner);
  Scaled := False;   // sizes below already follow the screen scale
  FColi := AColi;
  FFolder := AColi.Folder;
  FCanRestart := CanRestart;
  Caption := T('Parameters', 'Parametri');
  BorderStyle := bsDialog;
  Position := poOwnerFormCenter;
  Color := clBack;
  KeyPreview := True;
  OnKeyDown := @KeyClose;
  ClientWidth := S(640);

  { Colibrì alone does not read the file: its server needs the added module }
  FSupported := ModuleInstalled(FFolder);

  Y := S(20);
  B := AddButton(T('Small model', 'Modello piccolo'), bsNormal, S(26), Y, S(132), @PresetClick);
  FPresets[prSmall] := B;
  B := AddButton(T('Large model', 'Modello grande'), bsNormal, S(162), Y, S(132), @PresetClick);
  FPresets[prLarge] := B;
  B := AddButton(T('Defaults', 'Predefiniti'), bsNormal, S(298), Y, S(108), @PresetClick);
  AddButton(T('Import', 'Importa'), bsNormal, S(430), Y, S(90), @ImportClick);
  AddButton(T('Export', 'Esporta'), bsNormal, S(524), Y, S(90), @ExportClick);
  FPresets[prDefault] := B;
  Inc(Y, S(50));

  AddHeading(T('Answers', 'Risposte'), Y);
  AddRow(paTemperature, T('Temperature', 'Temperatura'), T('Low: predictable. High: varied', 'Bassa: prevedibile. Alta: varia'), Y); Inc(Y, S(44));
  AddRow(paTopP, 'Top-p', T('Lower: safer words', 'Più basso: parole più sicure'), Y); Inc(Y, S(44));
  AddRow(paMaxTokens, T('Longest answer', 'Lunghezza massima'), T('In tokens, for each answer', 'In token, per ogni risposta'), Y); Inc(Y, S(44));
  AddRow(paReasoning, T('Reasoning', 'Ragionamento'), T('Small models get stuck in it easily', 'I modelli piccoli ci si bloccano facilmente'), Y); Inc(Y, S(44));

  AddHeading(T('Repetitions', 'Ripetizioni'), Y);
  AddRow(paGuard, T('Stop loops', 'Blocco dei loop'), T('Notices when the answer repeats itself', 'Si accorge quando la risposta si ripete'), Y); Inc(Y, S(44));
  AddRow(paSensitivity, T('Sensitivity', 'Sensibilità'), T('High: steps in sooner', 'Alta: interviene prima'), Y); Inc(Y, S(44));
  AddRow(paRetries, T('Tries to continue', 'Riprese dopo un loop'), T('How many times it goes on after a loop', 'Quante volte prova a continuare'), Y); Inc(Y, S(44));
  AddRow(paWarmer, T('Added temperature', 'Temperatura in più'), T('At each try, to leave the loop', 'A ogni ripresa, per uscire dal loop'), Y); Inc(Y, S(44));

  AddHeading(T('Chat memory', 'Memoria della chat'), Y);
  AddRow(paHistory, T('Earlier messages', 'Messaggi precedenti'), T('How many the model reads again', 'Quanti ne rilegge il modello'), Y); Inc(Y, S(44));
  AddRow(paContext, T('Context', 'Contesto'), T('In tokens. Needs a restart', 'In token. Vale dopo il riavvio'), Y); Inc(Y, S(52));

  FMessage := TTextLine.Create(Self);
  FMessage.Parent := Self;
  FMessage.SetBounds(S(28), Y, ClientWidth - S(56), S(22));
  Inc(Y, S(30));
  B := AddButton(T('Save', 'Salva'), bsPrimary, ClientWidth - S(26) - S(110), Y, S(110), @SaveClick);
  ActiveControl := B;
  B := AddButton(T('Save and restart Colibrì', 'Salva e riavvia Colibrì'), bsNormal,
    ClientWidth - S(26) - S(110) - S(8) - S(200), Y, S(200), @RestartClick);
  B.Enabled := CanRestart;
  FInstall := AddButton(T('Install module', 'Installa modulo'), bsNormal, S(26), Y, S(156), @InstallClick);
  FInstall.Visible := not FSupported;
  FHelp := AddButton(T('Instructions', 'Istruzioni'), bsQuiet, S(184), Y, S(104), @HelpClick);
  if FSupported then FHelp.Left := S(18);
  ClientHeight := Y + S(56);

  FillOptions;
  LoadValues;
  for P := Low(TParam) to High(TParam) do FRows[P].OnChange := @RowChanged;
  RowChanged(nil);
  if not FSupported then
    FMessage.Show(T('This Colibrì lacks the parameters module: only the context can be changed.',
      'A questo Colibrì manca il modulo dei parametri: si può cambiare solo il contesto.'), clAmber);
end;

procedure TParamsForm.DoShow;
var
  On1: BOOL;
  Bar: DWORD;
begin
  inherited DoShow;
  On1 := True;
  DwmSetWindowAttribute(Handle, 20, @On1, SizeOf(On1));   // dark title bar
  Bar := clBack;
  DwmSetWindowAttribute(Handle, 35, @Bar, SizeOf(Bar));
end;

procedure TParamsForm.AddRow(P: TParam; const ATitle, ANote: string; Y: Integer);
begin
  FRows[P] := TParamRow.Create(Self);
  FRows[P].Parent := Self;
  FRows[P].Title := ATitle;
  FRows[P].Note := ANote;
  FRows[P].SetBounds(S(28), Y, ClientWidth - S(56), S(42));
end;

procedure TParamsForm.AddHeading(const S: string; var Y: Integer);
var
  H: TTextLine;
begin
  H := TTextLine.Create(Self);
  H.Parent := Self;
  H.Px := 15;
  H.Bold := True;
  H.Ink := clAccent;
  H.Caption := S;
  H.SetBounds(uControls.S(28), Y + uControls.S(6), ClientWidth - uControls.S(56), uControls.S(24));
  Inc(Y, uControls.S(34));
end;

function TParamsForm.AddButton(const ACaption: string; AStyle: TBtnStyle; X, Y, W: Integer;
  AClick: TNotifyEvent): TFlatButton;
begin
  Result := TFlatButton.Create(Self);
  Result.Parent := Self;
  Result.Caption := ACaption;
  Result.Style := AStyle;
  Result.OnClick := AClick;
  Result.SetBounds(X, Y, W, S(38));
end;

procedure TParamsForm.FillOptions;
var
  I: Integer;
  Chat: string;

  procedure Number(P: TParam; V: Double);
  begin
    FRows[P].Add(Shown(Plain(V)), Plain(V));
  end;

  procedure Tokens(P: TParam; V: Integer);
  begin
    FRows[P].Add(Format('%.0n', [V * 1.0]), IntToStr(V));
  end;

begin
  Chat := T('From the chat', 'Dalla chat');
  FRows[paTemperature].Add(Chat, '');
  for I := 0 to 20 do Number(paTemperature, I / 10);
  FRows[paTopP].Add(T('Automatic', 'Automatico'), '');
  for I := 10 to 20 do Number(paTopP, I / 20);
  FRows[paMaxTokens].Add(Chat, '');
  for I := 8 to 15 do Tokens(paMaxTokens, 1 shl I);
  FRows[paReasoning].Add(Chat, 'chat');
  FRows[paReasoning].Add(T('Always off', 'Sempre spento'), 'spento');
  FRows[paGuard].Add(T('Off', 'Spento'), 'false');
  FRows[paGuard].Add(T('On', 'Acceso'), 'true');
  FRows[paSensitivity].Add(T('Low', 'Bassa'), 'bassa');
  FRows[paSensitivity].Add(T('Medium', 'Media'), 'media');
  FRows[paSensitivity].Add(T('High', 'Alta'), 'alta');
  FRows[paRetries].Add(T('None', 'Nessuna'), '0');
  for I := 1 to 5 do Number(paRetries, I);
  for I := 0 to 10 do Number(paWarmer, I / 10);
  FRows[paHistory].Add(T('All', 'Tutti'), '0');
  for I := 1 to 10 do Number(paHistory, I * 2);
  Number(paHistory, 40);
  FRows[paContext].Add(T('Automatic', 'Automatico'), '0');
  for I := 12 to 16 do Tokens(paContext, 1 shl I);
end;

procedure TParamsForm.LoadValues;
var
  P: TParam;
  O: TJSONObject;
  D: TJSONData;
  V: string;
begin
  for P := Low(TParam) to paHistory do FRows[P].Select(PRESETS[prDefault, P]);
  FRows[paContext].Select(IntToStr(SavedContext));
  O := LoadObject(AppendPathDelim(FFolder) + FILE_NAME);
  if O = nil then Exit;
  try
    for P := Low(TParam) to paHistory do
    begin
      D := O.Find(KEYS[P]);
      { as in loop_guard.py: a wrong value counts as the default }
      if (D <> nil) and ReadValue(P, D, V) then FRows[P].Select(V);
    end;
  finally
    O.Free;
  end;
end;

procedure TParamsForm.RowChanged(Sender: TObject);
var
  P: TParam;
  R: TPreset;
  Guard: Boolean;
begin
  Guard := FRows[paGuard].Value = 'true';
  for P := Low(TParam) to paHistory do FRows[P].Enabled := FSupported;
  for R := Low(TPreset) to High(TPreset) do FPresets[R].Enabled := FSupported;
  FRows[paSensitivity].Enabled := FSupported and Guard;
  FRows[paRetries].Enabled := FSupported and Guard;
  FRows[paWarmer].Enabled := FSupported and Guard and (FRows[paRetries].Value <> '0');
  if Sender <> nil then FMessage.Show('', clMuted);
end;

procedure TParamsForm.PresetClick(Sender: TObject);
var
  P: TParam;
  R: TPreset;
begin
  for R := Low(TPreset) to High(TPreset) do
    if FPresets[R] = Sender then
      for P := Low(TParam) to paHistory do FRows[P].Select(PRESETS[R, P]);
  RowChanged(Sender);
end;

{ The values as JSON. A configuration to keep also has the context }
function TParamsForm.AsJson(WithContext: Boolean): string;
var
  P: TParam;
  V: string;
begin
  Result := '';
  for P := Low(TParam) to High(TParam) do
  begin
    if (P = paContext) and not WithContext then Continue;
    V := FRows[P].Value;
    if V = '' then
      V := 'null'
    else if P in [paReasoning, paSensitivity] then
      V := '"' + V + '"';
    if Result <> '' then Result := Result + ',' + #10;
    Result := Result + '  "' + KEYS[P] + '": ' + V;
  end;
  Result := '{' + #10 + Result + #10 + '}' + #10;
end;

function TParamsForm.Save: Boolean;
begin
  Result := False;
  try
    if FSupported then ReplaceText(AppendPathDelim(FFolder) + FILE_NAME, AsJson(False));
    if SaveContext(StrToInt(FRows[paContext].Value)) then
      FMessage.Show(T('Saved. The new context needs a restart of Colibrì.',
        'Salvato. Il nuovo contesto vale dopo il riavvio di Colibrì.'), clAmber)
    else
      FMessage.Show(T('Saved: used from the next message.', 'Salvato: vale dal prossimo messaggio.'), clAccent);
    Result := True;
  except
    on E: Exception do
      FMessage.Show(T('Not saved: ', 'Non salvato: ') + E.Message, clRuby);
  end;
end;

procedure TParamsForm.PrepareDialog(D: TOpenDialog);
begin
  D.Filter := T('Colibrì configuration', 'Configurazione di Colibrì') + ' (*.json)|*.json';
  D.DefaultExt := 'json';
  if LastDir = '' then LastDir := SysUtils.GetUserDir + 'Documents';
  if DirectoryExistsUTF8(LastDir) then D.InitialDir := LastDir;
end;

procedure TParamsForm.ExportClick(Sender: TObject);
var
  D: TSaveDialog;
begin
  D := TSaveDialog.Create(Self);
  try
    PrepareDialog(D);
    D.Title := T('Export the configuration', 'Esporta la configurazione');
    D.FileName := T('Colibrì parameters.json', 'Parametri Colibrì.json');
    D.Options := D.Options + [ofOverwritePrompt, ofPathMustExist];
    if not D.Execute then Exit;
    LastDir := ExtractFileDir(D.FileName);
    try
      ReplaceText(D.FileName, AsJson(True));
      FMessage.Show(T('Exported: ', 'Esportato: ') + ExtractFileName(D.FileName), clAccent);
    except
      on E: Exception do FMessage.Show(T('Not exported: ', 'Non esportato: ') + E.Message, clRuby);
    end;
  finally
    D.Free;
  end;
end;

procedure TParamsForm.ImportClick(Sender: TObject);
var
  D: TOpenDialog;
begin
  D := TOpenDialog.Create(Self);
  try
    PrepareDialog(D);
    D.Title := T('Import a configuration', 'Importa una configurazione');
    D.Options := D.Options + [ofFileMustExist];
    if not D.Execute then Exit;
    LastDir := ExtractFileDir(D.FileName);
    try
      ImportFile(D.FileName);
      if FSupported then
        FMessage.Show(Format(T('Imported: %s. Press Save to use it.', 'Importato: %s. Premi Salva per usarlo.'),
          [ExtractFileName(D.FileName)]), clAmber)
      else
        FMessage.Show(T('Imported only the context: the rest needs the module.',
          'Importato solo il contesto: per il resto serve il modulo.'), clAmber);
    except
      on E: Exception do FMessage.Show(T('Not imported: ', 'Non importato: ') + E.Message, clRuby);
    end;
  finally
    D.Free;
  end;
end;

{ All or nothing: the window changes only when every value is right.
  What the file does not name goes to the default, the context stays as it is }
procedure TParamsForm.ImportFile(const Path: string);
var
  P: TParam;
  O: TJSONObject;
  D: TJSONData;
  V: array[TParam] of string;
  Known: Integer;
begin
  O := nil;
  if FileSizeUtf8(Path) < 1024 * 1024 then O := LoadObject(Path);
  try
    Known := 0;
    if O <> nil then
      for P := Low(TParam) to High(TParam) do
      begin
        V[P] := PRESETS[prDefault, P];
        if P = paContext then V[P] := FRows[P].Value;
        D := O.Find(KEYS[P]);
        if D = nil then Continue;
        Inc(Known);
        if not ReadValue(P, D, V[P]) then
          raise Exception.Create(Format(T('wrong value for "%s".', 'valore sbagliato per "%s".'), [FRows[P].Title]));
      end;
    if Known = 0 then
      raise Exception.Create(T('it is not a configuration.', 'non è una configurazione.'));
    for P := Low(TParam) to High(TParam) do
      if FSupported or (P = paContext) then FRows[P].Select(V[P]);
    RowChanged(nil);
  finally
    O.Free;
  end;
end;

procedure TParamsForm.HelpClick(Sender: TObject);
begin
  ShowInstructions(Self, htParams);
end;

procedure TParamsForm.InstallClick(Sender: TObject);
begin
  if MessageDlg(T('Install module', 'Installa modulo'),
    T('The parameters need a small addition to Colibrì''s server:', 'I parametri richiedono una piccola aggiunta al server di Colibrì:') + LineEnding + LineEnding +
    T('- the file loop_guard.py is added', '- viene aggiunto il file loop_guard.py') + LineEnding +
    T('- openai_server.py is changed, and the original kept as openai_server.py.originale', '- openai_server.py viene modificato, e l''originale conservato come openai_server.py.originale') + LineEnding + LineEnding +
    FFolder + LineEnding + LineEnding + T('Continue?', 'Continuare?'), mtConfirmation, [mbYes, mbNo], 0) <> mrYes then Exit;
  Screen.Cursor := crHourGlass;
  try
    try
      InstallModule(FColi);
      FSupported := True;
      FInstall.Visible := False;
      FHelp.Left := S(18);
      LoadValues;
      RowChanged(nil);
      if FCanRestart then
        FMessage.Show(T('Module installed. It works after restarting Colibrì.', 'Modulo installato. Funziona dopo il riavvio di Colibrì.'), clAmber)
      else
        FMessage.Show(T('Module installed.', 'Modulo installato.'), clAccent);
    except
      on E: Exception do FMessage.Show(E.Message, clRuby);
    end;
  finally
    Screen.Cursor := crDefault;
  end;
end;

procedure TParamsForm.SaveClick(Sender: TObject);
begin
  Save;
end;

procedure TParamsForm.RestartClick(Sender: TObject);
begin
  if Save then ModalResult := mrYes;
end;

procedure TParamsForm.KeyClose(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if Key = VK_ESCAPE then ModalResult := mrCancel;
  if Key = VK_F1 then HelpClick(nil);
end;

function ShowParams(Owner: TForm; Coli: TColibri; CanRestart: Boolean): Boolean;
var
  F: TParamsForm;
begin
  F := TParamsForm.CreateParams2(Owner, Coli, CanRestart);
  try
    Result := F.ShowModal = mrYes;
  finally
    F.Free;
  end;
end;

end.
