unit uMain;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls, ExtCtrls,
  LCLIntf, LCLType, IniFiles, uControls, uColibri;

type

  { TMainForm }

  TMainForm = class(TForm)
    AnimTimer: TTimer;
    LogMemo: TMemo;
    ListBox: TScrollBox;
    procedure AnimTimerTimer(Sender: TObject);
    procedure FormClose(Sender: TObject; var CloseAction: TCloseAction);
    procedure FormCloseQuery(Sender: TObject; var CanClose: Boolean);
    procedure FormCreate(Sender: TObject);
    procedure FormResize(Sender: TObject);
    procedure FormShow(Sender: TObject);
  private
    FBrand: TBrand;
    FHero: THero;
    FOpenBtn, FPowerBtn, FLogBtn, FRefreshBtn, FLangBtn, FAboutBtn, FParamsBtn, FHelpBtn: TFlatButton;
    FAutoOpen: TToggle;
    FHeading, FHint, FEmpty: TLabel;
    FRows: array of TModelRow;
    FModels: TModelArray;
    FColi: TColibri;
    FStatus: TSrvStatus;
    FWatcher: TWatcher;
    FJob: TJob;
    FLoader: TCatalogLoader;
    FError: string;
    FBuilt, FShown: Boolean;
    function IniPath: string;
    procedure SaveSettings(SaveLang: Boolean = False);
    function MakeButton(const ACaption: string; AStyle: TBtnStyle; AParent: TWinControl;
      AClick: TNotifyEvent): TFlatButton;
    function MakeLabel(Px: Integer; AColor: TColor; Semibold: Boolean): TLabel;
    procedure BuildView;
    procedure ApplyLanguage;
    procedure DarkWindow;
    procedure LocateColibri;
    procedure LoadModels;
    procedure Relayout;
    procedure RefreshView;
    procedure StartJob(AKind: TJobKind; const AModel: TModelInfo);
    procedure JobStep(const ATitle, ADetail: string);
    procedure JobLog(const ATitle, AText: string);
    procedure JobDone(Sender: TObject);
    procedure CatalogDone(Sender: TObject);
    procedure StatusChanged(const St: TSrvStatus);
    procedure RowClick(Sender: TObject);
    procedure OpenClick(Sender: TObject);
    procedure PowerClick(Sender: TObject);
    procedure LogClick(Sender: TObject);
    procedure RefreshClick(Sender: TObject);
    procedure ToggleClick(Sender: TObject);
    procedure LangClick(Sender: TObject);
    procedure AboutClick(Sender: TObject);
    procedure ParamsClick(Sender: TObject);
    procedure HelpClick(Sender: TObject);
    procedure HelpKey(Sender: TObject; var Key: Word; Shift: TShiftState);
  end;

var
  MainForm: TMainForm;

implementation

uses
  Windows, UxTheme, LazFileUtils, LazUTF8, uLang, uAbout, uParams, uHelp;

{$R *.lfm}

function DwmSetWindowAttribute(Wnd: HWND; Attr: DWORD; Value: Pointer; Size: DWORD): HRESULT;
  stdcall; external 'dwmapi.dll';

{ ------------------------------------------------------------ window }

function TMainForm.IniPath: string;
begin
  Result := AppendPathDelim(GetEnvironmentVariableUTF8('LOCALAPPDATA')) + 'ColibriModelli\impostazioni.ini';
end;

procedure TMainForm.SaveSettings(SaveLang: Boolean);
var
  Ini: TIniFile;
begin
  try
    ForceDirectoriesUTF8(ExtractFilePath(IniPath));
    Ini := TIniFile.Create(IniPath);
    try
      Ini.WriteBool('Generale', 'ApriChat', FAutoOpen.Checked);
      Ini.WriteString('Generale', 'Cartella', FColi.Folder);
      if SaveLang then Ini.WriteString('Generale', 'Lingua', LangCode);
    finally
      Ini.Free;
    end;
  except
    { preferences are not essential }
  end;
end;

function TMainForm.MakeButton(const ACaption: string; AStyle: TBtnStyle; AParent: TWinControl;
  AClick: TNotifyEvent): TFlatButton;
begin
  Result := TFlatButton.Create(Self);
  Result.Parent := AParent;
  Result.Caption := ACaption;
  Result.Style := AStyle;
  Result.OnClick := AClick;
  if AParent = FHero then Result.Color := clPanel;
end;

function TMainForm.MakeLabel(Px: Integer; AColor: TColor; Semibold: Boolean): TLabel;
begin
  Result := TLabel.Create(Self);
  Result.Parent := Self;
  Result.ParentFont := False;
  Result.Font.Name := 'Segoe UI';
  if Semibold then Result.Font.Name := 'Segoe UI Semibold';
  Result.Font.Height := -S(Px);
  Result.Font.Color := AColor;
  Result.ShowAccelChar := False;
end;

procedure TMainForm.FormCreate(Sender: TObject);
begin
  Color := clBack;
end;

{ Built on first show, once Lazarus has already fitted the window to the
  screen scale: any earlier and it would be enlarged twice }
procedure TMainForm.BuildView;
var
  Ini: TIniFile;
  Dir: string;
  Auto: Boolean;
begin
  Constraints.MinWidth := S(760);
  Constraints.MinHeight := S(520);

  Ini := TIniFile.Create(IniPath);
  try
    Auto := Ini.ReadBool('Generale', 'ApriChat', True);
    { --lang=en or --lang=it on the command line wins, for this run only }
    SetLang(Application.GetOptionValue('lang'));
    if Application.GetOptionValue('lang') = '' then
      SetLang(Ini.ReadString('Generale', 'Lingua', ''));
  finally
    Ini.Free;
  end;
  { The saved folder is used only when the automatic search finds nothing }
  FColi := TColibri.Create('');
  if not FColi.Ready then
  begin
    Ini := TIniFile.Create(IniPath);
    try
      Dir := Ini.ReadString('Generale', 'Cartella', '');
    finally
      Ini.Free;
    end;
    FColi.Free;
    FColi := TColibri.Create(Dir);
  end;

  FBrand := TBrand.Create(Self);
  FBrand.Parent := Self;
  FHelpBtn := MakeButton('', bsQuiet, Self, @HelpClick);
  FAboutBtn := MakeButton('Info', bsQuiet, Self, @AboutClick);
  KeyPreview := True;
  OnKeyDown := @HelpKey;
  FLangBtn := MakeButton('', bsQuiet, Self, @LangClick);
  FAutoOpen := TToggle.Create(Self);
  FAutoOpen.Parent := Self;
  FAutoOpen.Checked := Auto;
  FAutoOpen.OnClick := @ToggleClick;

  FHero := THero.Create(Self);
  FHero.Parent := Self;
  FHero.Eyebrow := T('Checking status…', 'Controllo lo stato…');
  FPowerBtn := MakeButton('', bsNormal, FHero, @PowerClick);
  FOpenBtn := MakeButton('', bsPrimary, FHero, @OpenClick);

  FHeading := MakeLabel(17, clInk, True);
  FHint := MakeLabel(12, clMuted, False);
  FParamsBtn := MakeButton('', bsNormal, Self, @ParamsClick);
  FRefreshBtn := MakeButton('', bsQuiet, Self, @RefreshClick);
  FLogBtn := MakeButton('', bsQuiet, Self, @LogClick);

  FEmpty := MakeLabel(14, clMuted, False);
  FEmpty.Parent := ListBox;
  FEmpty.Visible := False;

  ListBox.Color := clBack;
  LogMemo.Color := clPanel;
  LogMemo.Font.Color := clMuted;
  LogMemo.Font.Name := 'Consolas';
  LogMemo.Font.Height := -S(12);
  FBuilt := True;
  FStatus := ReadStatus(False);
  ApplyLanguage;
end;

procedure TMainForm.ApplyLanguage;
begin
  Caption := T('Colibrì Models', 'Colibrì Modelli');
  Application.Title := Caption;
  FAutoOpen.Caption := T('Open the chat after switching', 'Apri la chat dopo il cambio');
  FAutoOpen.Invalidate;
  FBrand.Invalidate;
  { the button names the language it switches to }
  FLangBtn.Caption := T('Italiano', 'English');
  FOpenBtn.Caption := T('Open chat', 'Apri la chat');
  FHeading.Caption := T('Installed models', 'Modelli installati');
  FHelpBtn.Caption := T('Instructions', 'Istruzioni');
  FParamsBtn.Caption := T('Parameters', 'Parametri');
  FRefreshBtn.Caption := T('Refresh', 'Aggiorna');
  if LogMemo.Visible then
    FLogBtn.Caption := T('Hide', 'Nascondi')
  else
    FLogBtn.Caption := T('Details', 'Dettagli');
  LoadModels;
end;

procedure TMainForm.DarkWindow;
var
  On1: BOOL;
  Bar: DWORD;
begin
  On1 := True;
  DwmSetWindowAttribute(Handle, 20, @On1, SizeOf(On1));   // dark title bar
  Bar := clBack;
  DwmSetWindowAttribute(Handle, 35, @Bar, SizeOf(Bar));   // same colour as the background (Windows 11)
  SetWindowTheme(ListBox.Handle, 'DarkMode_Explorer', nil);
  SetWindowTheme(LogMemo.Handle, 'DarkMode_Explorer', nil);
end;

procedure TMainForm.FormShow(Sender: TObject);
begin
  if FShown then Exit;
  FShown := True;
  BuildView;
  DarkWindow;
  Relayout;
  RefreshView;
  LocateColibri;
  FWatcher := TWatcher.Create(@StatusChanged);
end;

procedure TMainForm.LocateColibri;
var
  Dir: string;
begin
  if FColi.Folder = '' then
  begin
    Dir := '';
    if SelectDirectory(T('Choose the Colibrì folder (the one with the "coli" file)', 'Scegli la cartella di Colibrì (quella con il file "coli")'), '', Dir) then
    begin
      FColi.Free;
      FColi := TColibri.Create(Dir);
      SaveSettings;
    end;
  end;
  if FColi.Folder = '' then
    FError := T('Colibrì not found. Put this program in the folder that contains colibri-v…', 'Non trovo Colibrì. Metti questo programma nella cartella che contiene colibri-v…')
  else if FColi.Python = '' then
    FError := T('Python 3.10 or newer is missing: run START-HERE.bat to install it.', 'Manca Python 3.10 o più recente: avvia START-HERE.bat per installarlo.');
  RefreshView;
end;

procedure TMainForm.FormCloseQuery(Sender: TObject; var CanClose: Boolean);
begin
  CanClose := (FJob = nil) or FJob.CanAbandon;
  if not CanClose then
    MessageDlg(T('Colibrì Models', 'Colibrì Modelli'), T('Switching model. Wait a few seconds and try again.', 'Sto cambiando modello. Aspetta qualche secondo e riprova.'),
      mtInformation, [mbOK], 0);
end;

procedure TMainForm.FormClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  AnimTimer.Enabled := False;
  { The threads end on their own: the program closes without waiting for
    them. The server is a separate process and keeps running. }
  if FWatcher <> nil then FWatcher.Terminate;
  if FJob <> nil then
  begin
    FJob.OnTerminate := nil;
    FJob.OnStep := nil;
    FJob.OnLog := nil;
    FJob.Terminate;
  end;
  if FLoader <> nil then FLoader.OnTerminate := nil;
end;

{ ------------------------------------------------------------ layout }

procedure TMainForm.FormResize(Sender: TObject);
begin
  if FBuilt then Relayout;
end;

procedure TMainForm.Relayout;
var
  M, W, Y, I, LogH, RowH, RowW: Integer;
begin
  M := S(28);
  W := ClientWidth - 2 * M;
  FBrand.SetBounds(M, S(20), S(240), S(50));
  FAutoOpen.SetBounds(ClientWidth - M - S(230), S(28), S(230), S(32));

  FLangBtn.SetBounds(FAutoOpen.Left - S(80), S(28), S(76), S(32));
  FAboutBtn.SetBounds(FLangBtn.Left - S(56), S(28), S(56), S(32));
  FHelpBtn.SetBounds(FAboutBtn.Left - S(100), S(28), S(100), S(32));

  FHero.SetBounds(M, S(84), W, S(128));
  FHero.RightSpace := S(290);
  FOpenBtn.SetBounds(W - S(24) - S(132), S(44), S(132), S(42));
  FPowerBtn.SetBounds(FOpenBtn.Left - S(8) - S(104), S(44), S(104), S(42));

  Y := S(236);
  FHeading.SetBounds(M, Y, S(200), S(26));
  FLogBtn.SetBounds(ClientWidth - M - S(84), Y - S(4), S(84), S(32));
  FRefreshBtn.SetBounds(FLogBtn.Left - S(88), Y - S(4), S(88), S(32));
  FParamsBtn.SetBounds(FRefreshBtn.Left - S(120), Y - S(6), S(112), S(36));
  FHint.Left := FHeading.Left + FHeading.Canvas.TextWidth(FHeading.Caption) + S(24);
  FHint.Top := Y + S(5);
  Inc(Y, S(38));

  LogH := 0;
  if LogMemo.Visible then
  begin
    LogH := S(150);
    LogMemo.SetBounds(M, ClientHeight - LogH - S(20), W, LogH);
    Inc(LogH, S(14));
  end;
  ListBox.SetBounds(M, Y, W + S(20), ClientHeight - Y - LogH - S(20));

  RowH := S(92);
  RowW := W;
  { keep the rows clear of the scroll bar when it shows }
  if Length(FRows) * (RowH + S(10)) > ListBox.Height then RowW := W - S(4);
  for I := 0 to High(FRows) do
    FRows[I].SetBounds(0, I * (RowH + S(10)) - ListBox.VertScrollBar.Position, RowW, RowH);
  FEmpty.SetBounds(0, S(8), W, S(60));
end;

{ ------------------------------------------------------------ data }

function Gigabytes(B: Int64): string;
begin
  Result := FormatFloat('0.0', B / 1e9) + ' GB';
end;

procedure TMainForm.LoadModels;
var
  I: Integer;
  Fastest: Double;
  Row: TModelRow;
  Est: Boolean;
begin
  FModels := ScanModels;
  for I := 0 to High(FRows) do FRows[I].Free;
  SetLength(FRows, Length(FModels));
  Fastest := 0;
  Est := False;
  for I := 0 to High(FModels) do
    if FModels[I].Complete and (FModels[I].Speed > Fastest) then Fastest := FModels[I].Speed;
  for I := 0 to High(FModels) do
  begin
    Row := TModelRow.Create(Self);
    Row.Parent := ListBox;
    Row.ModelIndex := I;
    Row.TabOrder := I;
    Row.Title := FModels[I].Name;
    Row.Detail := FModels[I].Detail;
    Row.Meta := Gigabytes(FModels[I].Bytes) + T(' on disk', ' su disco');
    if FModels[I].Backend = 'cpu' then
      Row.Meta := Row.Meta + T('  ·  runs on the CPU', '  ·  usa il processore')
    else if FModels[I].Backend <> '' then
      Row.Meta := Row.Meta + T('  ·  runs on the GPU', '  ·  usa la scheda grafica');
    Row.Usable := FModels[I].Complete;
    if Row.Usable then
    begin
      Row.Speed := FModels[I].Speed;
      Row.MaxSpeed := Fastest;
      Est := Est or (Row.Speed > 0);
    end
    else if FModels[I].Percent < 1 then
      Row.Note := T('Download barely started: not usable yet', 'Download appena iniziato: non si può ancora usare')
    else if FModels[I].Percent < 99.9 then
      Row.Note := Format(T('Download incomplete, %.0f%%: not usable yet', 'Download incompleto, %.0f%%: non si può ancora usare'), [FModels[I].Percent])
    else
      Row.Note := T('Files missing: not usable', 'File mancanti: non si può usare');
    Row.OnClick := @RowClick;
    FRows[I] := Row;
  end;
  if Est then
    FHint.Caption := T('Estimated speeds for this PC', 'Velocità stimate per questo PC')
  else
    FHint.Caption := T('Speeds will appear after the first switch', 'Le velocità appariranno dopo il primo cambio');
  FEmpty.Visible := Length(FModels) = 0;
  FEmpty.Caption := T('No models found in colibri-models.', 'Nessun modello trovato in colibri-models.') + LineEnding +
    T('Run START-HERE.bat to download one, then press Refresh.', 'Avvia START-HERE.bat per scaricarne uno, poi premi Aggiorna.');
  Relayout;
  RefreshView;
end;

procedure TMainForm.RefreshView;
var
  I: Integer;
  Info: string;
begin
  if not FBuilt then Exit;
  for I := 0 to High(FRows) do
  begin
    FRows[I].InUse := SameDir(FModels[FRows[I].ModelIndex].Path, FStatus.ModelDir) and (FJob = nil);
    FRows[I].Running := FStatus.State in [ssReady, ssLoading];
    FRows[I].Locked := (FJob <> nil) or not FColi.Ready;
    FRows[I].Invalidate;
  end;

  if FJob = nil then
  begin
    FHero.Title := FStatus.ModelName;
    if FHero.Title = '' then FHero.Title := T('No model selected', 'Nessun modello scelto');
    Info := '';
    if FStatus.Gpu <> '' then
      Info := FStatus.Gpu
    else if FStatus.Backend = 'cpu' then
      Info := T('CPU', 'Processore');
    if (FStatus.State = ssReady) and (FStatus.Context > 0) then
      Info := Info + Format(T('  ·  %.0n-token context', '  ·  contesto di %.0n token'), [FStatus.Context * 1.0]);
    FHero.Detail := Info;
    case FStatus.State of
      ssReady:
        begin
          FHero.Tone := toneOn;
          FHero.Eyebrow := T('Running and ready', 'Acceso e pronto');
          if FStatus.Busy then FHero.Eyebrow := T('Running, answering now', 'Acceso, sta rispondendo');
        end;
      ssLoading:
        begin
          FHero.Tone := toneBusy;
          FHero.Eyebrow := T('Loading', 'Caricamento in corso');
        end;
      ssStopped:
        begin
          FHero.Tone := toneOff;
          FHero.Eyebrow := T('Stopped', 'Spento');
        end;
    else
      FHero.Tone := toneOff;
      FHero.Eyebrow := T('Checking status…', 'Controllo lo stato…');
    end;
    if FError <> '' then
    begin
      FHero.Tone := toneError;
      FHero.Eyebrow := T('Something went wrong', 'Qualcosa non ha funzionato');
      FHero.Detail := FError;
    end;
  end;

  if FStatus.State in [ssReady, ssLoading] then
    FPowerBtn.Caption := T('Stop', 'Spegni')
  else
    FPowerBtn.Caption := T('Start', 'Avvia');
  FPowerBtn.Enabled := (FJob = nil) and FColi.Ready and (FStatus.State <> ssUnknown) and (FStatus.ModelDir <> '');
  FOpenBtn.Enabled := (FJob = nil) and (FStatus.State = ssReady);
  FRefreshBtn.Enabled := FJob = nil;
  FParamsBtn.Enabled := (FJob = nil) and FColi.Ready;
  FLangBtn.Enabled := FJob = nil;
  AnimTimer.Enabled := FHero.Tone = toneBusy;
  FHero.Hint := FHero.Detail;
  FHero.ShowHint := True;
  FHero.Invalidate;
end;

procedure TMainForm.StatusChanged(const St: TSrvStatus);
var
  Differs: Boolean;
begin
  Differs := (St.State <> FStatus.State) or (St.Busy <> FStatus.Busy) or
    (St.ModelDir <> FStatus.ModelDir) or (St.Context <> FStatus.Context);
  FStatus := St;
  if Differs and (FJob = nil) then RefreshView;
  { Estimates are measured properly only while the server is stopped }
  if (FJob = nil) and (FLoader = nil) and FColi.Ready and (St.State in [ssReady, ssStopped]) and
    not St.Busy and CatalogStale(St.State = ssStopped) then
    FLoader := TCatalogLoader.Create(FColi, St.State = ssStopped, @CatalogDone);
end;

procedure TMainForm.CatalogDone(Sender: TObject);
begin
  { On failure FLoader stays assigned, so it is not retried endlessly }
  if FLoader.Loaded then
  begin
    FLoader.FreeOnTerminate := True;
    FLoader := nil;
    if FJob = nil then LoadModels;
  end;
end;

{ ------------------------------------------------------------ operations }

procedure TMainForm.StartJob(AKind: TJobKind; const AModel: TModelInfo);
begin
  if (FJob <> nil) or not FColi.Ready then Exit;
  FError := '';
  FJob := TJob.Create(FColi, AKind, AModel);
  FJob.OnStep := @JobStep;
  FJob.OnLog := @JobLog;
  FJob.OnTerminate := @JobDone;
  FHero.Tone := toneBusy;
  FHero.Phase := 0;
  RefreshView;
  FJob.Start;
end;

procedure TMainForm.JobStep(const ATitle, ADetail: string);
begin
  FHero.Eyebrow := T('One moment', 'Un momento');
  FHero.Title := ATitle;
  FHero.Detail := ADetail;
  FHero.Invalidate;
end;

procedure TMainForm.JobLog(const ATitle, AText: string);
begin
  LogMemo.Lines.Add('— ' + ATitle + ' —');
  LogMemo.Lines.Add(TrimRight(AText));
  LogMemo.SelStart := Length(LogMemo.Text);
end;

procedure TMainForm.JobDone(Sender: TObject);
var
  J: TJob;
begin
  J := FJob;
  FJob := nil;
  J.FreeOnTerminate := True;
  FError := J.Error;
  if J.Kind = jkSwitch then LoadModels;
  FStatus := ReadStatus(False);
  if FError = '' then
  begin
    { the next check, in two seconds, confirms it }
    if J.Kind = jkStop then FStatus.State := ssStopped else FStatus.State := ssReady;
    if (J.Kind = jkSwitch) and FAutoOpen.Checked then OpenURL(FStatus.ChatUrl);
  end;
  RefreshView;
end;

procedure TMainForm.RowClick(Sender: TObject);
var
  Row: TModelRow;
begin
  Row := TModelRow(Sender);
  if (FJob <> nil) or Row.InUse or not Row.Usable then Exit;
  if FStatus.Busy and (MessageDlg(T('Colibrì Models', 'Colibrì Modelli'),
    T('Colibrì is answering a question. Switching model now will cut the answer off.', 'Colibrì sta rispondendo a una domanda. Se cambi modello adesso, la risposta si interrompe.') +
    LineEnding + LineEnding + T('Switch anyway?', 'Cambiare comunque?'), mtConfirmation, [mbYes, mbNo], 0) <> mrYes) then Exit;
  StartJob(jkSwitch, FModels[Row.ModelIndex]);
end;

procedure TMainForm.OpenClick(Sender: TObject);
begin
  OpenURL(FStatus.ChatUrl);
end;

procedure TMainForm.PowerClick(Sender: TObject);
begin
  if FStatus.State in [ssReady, ssLoading] then
    StartJob(jkStop, Default(TModelInfo))
  else
    StartJob(jkStart, Default(TModelInfo));
end;

procedure TMainForm.LogClick(Sender: TObject);
begin
  LogMemo.Visible := not LogMemo.Visible;
  if LogMemo.Visible then
  begin
    FLogBtn.Caption := T('Hide', 'Nascondi');
    if LogMemo.Lines.Count = 0 then
      LogMemo.Lines.Add('Colibrì: ' + FColi.Folder + LineEnding + 'Python: ' + FColi.Python);
  end
  else
    FLogBtn.Caption := T('Details', 'Dettagli');
  Relayout;
end;

procedure TMainForm.RefreshClick(Sender: TObject);
begin
  if FJob <> nil then Exit;
  FError := '';
  LoadModels;
end;

procedure TMainForm.ToggleClick(Sender: TObject);
begin
  FAutoOpen.Checked := not FAutoOpen.Checked;
  SaveSettings;
end;

procedure TMainForm.LangClick(Sender: TObject);
begin
  if Lang = lgItalian then SetLang('en') else SetLang('it');
  SaveSettings(True);
  ApplyLanguage;
end;

procedure TMainForm.AboutClick(Sender: TObject);
begin
  ShowAbout(Self, FColi.Folder);
end;

procedure TMainForm.HelpClick(Sender: TObject);
begin
  ShowInstructions(Self);
end;

procedure TMainForm.HelpKey(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if Key = VK_F1 then ShowInstructions(Self);
end;

procedure TMainForm.ParamsClick(Sender: TObject);
begin
  if (FJob <> nil) or not FColi.Ready then Exit;
  if not ShowParams(Self, FColi, FStatus.State in [ssReady, ssLoading]) then Exit;
  if FStatus.Busy and (MessageDlg(T('Colibrì Models', 'Colibrì Modelli'),
    T('Colibrì is answering a question. Restarting now will cut the answer off.', 'Colibrì sta rispondendo a una domanda. Se lo riavvii adesso, la risposta si interrompe.') +
    LineEnding + LineEnding + T('Restart anyway?', 'Riavviare comunque?'), mtConfirmation, [mbYes, mbNo], 0) <> mrYes) then Exit;
  StartJob(jkRestart, Default(TModelInfo));
end;

procedure TMainForm.AnimTimerTimer(Sender: TObject);
begin
  FHero.Phase := FHero.Phase + 0.012;
  if FHero.Phase > 1 then FHero.Phase := 0;
  FHero.Invalidate;
end;

end.
