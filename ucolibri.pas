unit uColibri;

{ Everything about Colibrì, with no interface: where it is, which models are
  on disk, whether the server answers, and the commands that switch it.

  Switching uses Colibrì's own commands (coli stop / setup / start). The
  configuration is kept first, and put back if anything goes wrong. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpjson;

type
  TSrvState = (ssUnknown, ssStopped, ssLoading, ssReady);

  TSrvStatus = record
    State: TSrvState;
    Busy: Boolean;            // answering a request
    ModelDir, ModelName: string;
    Backend, Gpu: string;
    Context: Integer;
    Host: string;
    Port: Integer;
    ChatUrl: string;
  end;

  TModelInfo = record
    Id, Path, Name, Detail: string;
    Bytes: Int64;
    Complete: Boolean;
    Percent: Double;
    InCatalog: Boolean;
    Speed: Double;
    Backend: string;
  end;
  TModelArray = array of TModelInfo;

  { A Colibrì installation: the "coli" program and the Python that runs it }
  TColibri = class
  private
    FFolder, FPython: string;
    function FindFolder: string;
    function FindPython: string;
  public
    constructor Create(const AFolder: string);
    function Ready: Boolean;
    { Runs coli with these arguments. Returns the exit code. }
    function Run(const Args: array of string; out Output: string; MergeErr: Boolean = True): Integer;
    property Folder: string read FFolder;
    property Python: string read FPython;
  end;

  TJobKind = (jkSwitch, jkStart, jkStop, jkRestart);
  TJobEvent = procedure(const Title, Detail: string) of object;

  { One operation on the server, off the window's thread }
  TJob = class(TThread)
  private
    FColi: TColibri;
    FKind: TJobKind;
    FModel: TModelInfo;
    FStep, FNote, FLog: string;
    FOnStep, FOnLog: TJobEvent;
    procedure SyncStep;
    procedure SyncLog;
    procedure Step(const ATitle, ANote: string);
    procedure Command(const Args: array of string; const What: string);
    procedure WaitReady;
    procedure DoSwitch;
  protected
    procedure Execute; override;
  public
    Error: string;
    { The configuration is already consistent: the program may be closed }
    CanAbandon: Boolean;
    constructor Create(AColi: TColibri; AKind: TJobKind; const AModel: TModelInfo);
    property Kind: TJobKind read FKind;
    property Model: TModelInfo read FModel;
    property OnStep: TJobEvent read FOnStep write FOnStep;
    property OnLog: TJobEvent read FOnLog write FOnLog;
  end;

  TStatusEvent = procedure(const St: TSrvStatus) of object;

  { Checks the server every two seconds }
  TWatcher = class(TThread)
  private
    FStatus: TSrvStatus;
    FOnStatus: TStatusEvent;
    procedure SyncStatus;
  protected
    procedure Execute; override;
  public
    constructor Create(AOnStatus: TStatusEvent);
  end;

  { Asks Colibrì for names and estimated speeds on this PC }
  TCatalogLoader = class(TThread)
  private
    FColi: TColibri;
    FIdle: Boolean;
  protected
    procedure Execute; override;
  public
    Loaded: Boolean;
    constructor Create(AColi: TColibri; AIdle: Boolean; AOnDone: TNotifyEvent);
  end;

function ConfigPath: string;
function ReadStatus(Probe: Boolean): TSrvStatus;
function ScanModels: TModelArray;
{ True when estimates are missing, or were measured with a model running }
function CatalogStale(ServerIdle: Boolean): Boolean;
function SameDir(const A, B: string): Boolean;

function ReadText(const Path: string): string;
{ Written beside the old file and then swapped with it: never half a file }
procedure ReplaceText(const Path, Text: string);
{ An object to free, or nil }
function LoadObject(const Path: string): TJSONObject;
{ The context chosen for Colibrì, 0 when automatic }
function SavedContext: Integer;
{ True when it was a different one. Used by Colibrì from its next start }
function SaveContext(Tokens: Integer): Boolean;

implementation

uses
  Windows, Process, jsonparser, fphttpclient, LazFileUtils, LazUTF8, FileUtil, uLang;

const
  LOAD_LIMIT_SEC = 900;

function QueryFullProcessImageNameW(hProcess: THandle; dwFlags: DWORD; lpExeName: PWideChar;
  var lpdwSize: DWORD): BOOL; stdcall; external 'kernel32.dll';

{ ------------------------------------------------------------ helpers }

function ConfigPath: string;
begin
  Result := AppendPathDelim(GetEnvironmentVariableUTF8('LOCALAPPDATA')) + 'colibri\setup.json';
end;

function LogPath: string;
begin
  Result := AppendPathDelim(GetEnvironmentVariableUTF8('LOCALAPPDATA')) + 'colibri\logs\serve.log';
end;

function CachePath: string;
begin
  Result := AppendPathDelim(GetEnvironmentVariableUTF8('LOCALAPPDATA')) + 'ColibriModelli\catalogo.json';
end;

function SameDir(const A, B: string): Boolean;
begin
  Result := (A <> '') and (CompareFilenames(ChompPathDelim(A), ChompPathDelim(B)) = 0);
end;

function ReadText(const Path: string): string;
var
  F: TFileStream;
begin
  Result := '';
  if not FileExistsUTF8(Path) then Exit;
  F := TFileStream.Create(Path, fmOpenRead or fmShareDenyNone);
  try
    SetLength(Result, F.Size);
    if Result <> '' then F.ReadBuffer(Result[1], Length(Result));
  finally
    F.Free;
  end;
end;

procedure WriteText(const Path, Text: string);
var
  F: TFileStream;
begin
  F := TFileStream.Create(Path, fmCreate);
  try
    if Text <> '' then F.WriteBuffer(Text[1], Length(Text));
  finally
    F.Free;
  end;
end;

procedure ReplaceText(const Path, Text: string);
begin
  WriteText(Path + '.tmp', Text);
  if not MoveFileExW(PWideChar(UTF8ToUTF16(Path + '.tmp')), PWideChar(UTF8ToUTF16(Path)),
    MOVEFILE_REPLACE_EXISTING) then RaiseLastOSError;
end;

{ A JSON object to free, or nil when the text is not one }
function ParseObject(const Text: string): TJSONObject;
var
  D: TJSONData;
begin
  Result := nil;
  if Trim(Text) = '' then Exit;
  try
    D := GetJSON(Text);
  except
    Exit;
  end;
  if D is TJSONObject then
    Result := TJSONObject(D)
  else
    D.Free;
end;

function LoadObject(const Path: string): TJSONObject;
begin
  try
    Result := ParseObject(ReadText(Path));
  except
    Result := nil;
  end;
end;

function Str(O: TJSONObject; const Key: string; const Def: string = ''): string;
var
  D: TJSONData;
begin
  Result := Def;
  if O = nil then Exit;
  D := O.Find(Key);
  if (D <> nil) and (D.JSONType = jtString) then Result := D.AsString;
end;

function Num(O: TJSONObject; const Key: string; Def: Double = 0): Double;
var
  D: TJSONData;
begin
  Result := Def;
  if O = nil then Exit;
  D := O.Find(Key);
  if (D <> nil) and (D.JSONType = jtNumber) then Result := D.AsFloat;
end;

function Sub(O: TJSONObject; const Key: string): TJSONObject;
var
  D: TJSONData;
begin
  Result := nil;
  if O = nil then Exit;
  D := O.Find(Key);
  if D is TJSONObject then Result := TJSONObject(D);
end;

function SavedContext: Integer;
var
  Cfg: TJSONObject;
begin
  Cfg := LoadObject(ConfigPath);
  try
    Result := Round(Num(Cfg, 'ctx'));
  finally
    Cfg.Free;
  end;
end;

function SaveContext(Tokens: Integer): Boolean;
var
  Cfg: TJSONObject;
  Args: TJSONData;
  I: Integer;
begin
  Result := SavedContext <> Tokens;
  if not Result then Exit;
  Cfg := LoadObject(ConfigPath);
  if Cfg = nil then
    raise Exception.Create(T('Colibrì is not configured yet.', 'Colibrì non è ancora configurato.'));
  try
    Args := Cfg.Find('args');
    if not (Args is TJSONArray) then
      raise Exception.Create(T('Colibrì''s configuration is incomplete.', 'La configurazione di Colibrì è incompleta.'));
    for I := Args.Count - 2 downto 0 do
      if (Args.Items[I].JSONType = jtString) and (Args.Items[I].AsString = '--ctx') then
      begin
        TJSONArray(Args).Delete(I + 1);
        TJSONArray(Args).Delete(I);
        Break;
      end;
    if Tokens > 0 then
    begin
      TJSONArray(Args).Add('--ctx');
      TJSONArray(Args).Add(IntToStr(Tokens));
    end;
    Cfg.Integers['ctx'] := Tokens;
    ReplaceText(ConfigPath, Cfg.FormatJSON);
  finally
    Cfg.Free;
  end;
end;

function HttpGet(const Url: string; TimeoutMs: Integer): string;
var
  C: TFPHTTPClient;
begin
  Result := '';
  C := TFPHTTPClient.Create(nil);
  try
    C.ConnectTimeout := TimeoutMs;
    C.IOTimeout := TimeoutMs;
    try
      Result := C.Get(Url);
    except
      Result := '';
    end;
  finally
    C.Free;
  end;
end;

{ Is the process Colibrì wrote down alive, and really Python? }
function ServerProcessAlive(Port: Integer): Boolean;
var
  T: string;
  Pid: Integer;
  H: THandle;
  Code, Len: DWORD;
  Buf: array[0..1023] of WideChar;
begin
  Result := False;
  try
    T := Trim(ReadText(AppendPathDelim(GetTempDir(False)) + Format('coli-serve-%d.pid', [Port])));
  except
    Exit;
  end;
  if Pos(' ', T) > 0 then T := Copy(T, 1, Pos(' ', T) - 1);
  if Pos(#10, T) > 0 then T := Trim(Copy(T, 1, Pos(#10, T) - 1));
  if not TryStrToInt(T, Pid) or (Pid <= 0) then Exit;
  H := OpenProcess($1000, False, Pid);
  if H = 0 then Exit;
  try
    if GetExitCodeProcess(H, Code) and (Code = STILL_ACTIVE) then
    begin
      Len := Length(Buf);
      if QueryFullProcessImageNameW(H, 0, @Buf[0], Len) then
        Result := Pos('py', LowerCase(ExtractFileName(UTF16ToUTF8(WideString(PWideChar(@Buf[0])))))) = 1;
    end;
  finally
    CloseHandle(H);
  end;
end;

function ReadStatus(Probe: Boolean): TSrvStatus;
var
  Cfg, H, Sch: TJSONObject;
begin
  Result := Default(TSrvStatus);
  Result.Host := '127.0.0.1';
  Result.Port := 8000;
  Cfg := LoadObject(ConfigPath);
  try
    if Cfg <> nil then
    begin
      Result.ModelDir := Str(Cfg, 'model_dir');
      Result.ModelName := Str(Sub(Cfg, 'model'), 'name', ExtractFileName(Result.ModelDir));
      { for a model outside the catalog Colibrì writes the name of its family }
      if Str(Sub(Cfg, 'model'), 'id') = '' then Result.ModelName := ExtractFileName(Result.ModelDir);
      Result.Backend := Str(Cfg, 'backend');
      Result.Gpu := Str(Cfg, 'gpu');
      Result.Host := Str(Cfg, 'host', '127.0.0.1');
      Result.Port := Round(Num(Cfg, 'port', 8000));
      Result.ChatUrl := Str(Sub(Cfg, 'urls'), 'browser');
    end;
  finally
    Cfg.Free;
  end;
  if Result.ChatUrl = '' then Result.ChatUrl := Format('http://127.0.0.1:%d/', [Result.Port + 790]);
  if not Probe then Exit;

  Result.State := ssStopped;
  H := ParseObject(HttpGet(Format('http://127.0.0.1:%d/health', [Result.Port]), 2500));
  try
    Sch := Sub(H, 'scheduler');
    if (Str(H, 'status') = 'ok') and (Sch <> nil) then
    begin
      Result.State := ssReady;
      Result.Busy := Num(Sch, 'active') + Num(Sch, 'queued') > 0;
      Result.Context := Round(Num(H, 'context_tokens'));
    end;
  finally
    H.Free;
  end;
  if (Result.State = ssStopped) and ServerProcessAlive(Result.Port) then Result.State := ssLoading;
end;

{ ------------------------------------------------------------ models }

{ Italian descriptions. In English, and for any other model, Colibrì's own text }
function ModelDetail(const Id, Def: string): string;
const
  Table: array[0..13, 0..1] of string = (
    ('qwen3-coder', 'Per programmare: scrive codice e usa strumenti'),
    ('qwen3-coder-q3', 'Per programmare, in versione più leggera'),
    ('qwen3-coder-30b', 'Per programmare, nel formato nativo di Colibrì'),
    ('qwen36-35b', 'Uso generale: ragiona prima di rispondere e usa strumenti'),
    ('qwen38-27b', 'Uso generale con ragionamento, alta qualità'),
    ('qwen38-27b-iq2', 'Uso generale con ragionamento, molto compresso'),
    ('qwen4-35b', 'Uso generale con ragionamento, legge anche immagini'),
    ('qwen4-35b-iq3', 'Uso generale, legge anche immagini, più compresso'),
    ('inkling2-mini', 'Uso generale, legge anche immagini'),
    ('inkling2-mini-iq2', 'Uso generale, legge anche immagini, molto compresso'),
    ('bonsai-4b', 'Piccolo e veloce, per risposte semplici'),
    ('bonsai-9b', 'Leggero, per l''uso quotidiano'),
    ('bonsai-27b', 'Più capace dei Bonsai piccoli, ma più lento'),
    ('glm-5.3', 'Enorme: legge i dati dal disco ed è molto lento'));
var
  I: Integer;
begin
  Result := Def;
  if Result <> '' then Result[1] := UpCase(Result[1]);
  if Lang <> lgItalian then Exit;
  for I := Low(Table) to High(Table) do
    if Table[I, 0] = Id then Exit(Table[I, 1]);
end;

function FolderBytes(const Dir: string): Int64;
var
  L: TStringList;
  F: string;
begin
  Result := 0;
  L := FindAllFiles(Dir, '*', True);
  try
    for F in L do Inc(Result, FileSizeUtf8(F));
  finally
    L.Free;
  end;
end;

{ As Colibrì does: every listed file present and of the right size }
procedure CheckComplete(var M: TModelInfo);
var
  Man, F: TJSONObject;
  Files: TJSONData;
  I: Integer;
  P: string;
  Want, Have, Total, Present: Int64;
  Flag: TJSONData;
begin
  M.Complete := FileExistsUTF8(AppendPathDelim(M.Path) + 'config.json');
  M.Percent := 100;
  Man := LoadObject(AppendPathDelim(M.Path) + '.colibri-download.json');
  if Man = nil then Exit;
  try
    Flag := Man.Find('complete');
    if (Flag = nil) or (Flag.JSONType <> jtBoolean) or not Flag.AsBoolean then M.Complete := False;
    Files := Man.Find('files');
    Total := 0;
    Present := 0;
    if Files is TJSONArray then
      for I := 0 to Files.Count - 1 do
        if Files.Items[I] is TJSONObject then
        begin
          F := TJSONObject(Files.Items[I]);
          P := AppendPathDelim(M.Path) + StringReplace(Str(F, 'path'), '/', PathDelim, [rfReplaceAll]);
          Want := Round(Num(F, 'size'));
          Have := FileSizeUtf8(P);
          if Have <> Want then
          begin
            M.Complete := False;
            Have := FileSizeUtf8(P + '.part');
          end;
          if Have < 0 then Have := 0;
          Inc(Total, Want);
          Inc(Present, Have);
        end;
    if Total > 0 then M.Percent := 100.0 * Present / Total;
  finally
    Man.Free;
  end;
end;

procedure ApplyCatalog(var List: TModelArray);
var
  Root, E, Est: TJSONObject;
  Items: TJSONData;
  I, K: Integer;
  Clean: Boolean;
begin
  Clean := not CatalogStale(True);
  Root := LoadObject(CachePath);
  if Root = nil then Exit;
  try
    Items := Root.Find('models');
    if not (Items is TJSONArray) then Exit;
    for I := 0 to Items.Count - 1 do
    begin
      if not (Items.Items[I] is TJSONObject) then Continue;
      E := TJSONObject(Items.Items[I]);
      for K := 0 to High(List) do
        if List[K].Id = Str(E, 'id') then
        begin
          List[K].InCatalog := True;
          List[K].Name := Str(E, 'name', List[K].Name);
          List[K].Detail := ModelDetail(List[K].Id, Str(E, 'summary'));
          Est := Sub(E, 'estimate');
          { with a model running the measurement comes out far too low }
          if Clean then List[K].Speed := Num(Est, 'tok_s');
          List[K].Backend := Str(Est, 'backend');
        end;
    end;
  finally
    Root.Free;
  end;
end;

function ScanModels: TModelArray;
var
  Roots: TStringList;
  St: TSrvStatus;
  R, Base: string;
  Sr: TSearchRec;
  M, Tmp: TModelInfo;
  I, J: Integer;

  function Before(const A, B: TModelInfo): Boolean;
  begin
    if A.Complete <> B.Complete then Exit(A.Complete);
    if A.Speed <> B.Speed then Exit(A.Speed > B.Speed);
    Result := CompareText(A.Name, B.Name) < 0;
  end;

begin
  SetLength(Result, 0);
  Roots := TStringList.Create;
  try
    Roots.CaseSensitive := False;
    Roots.Add(AppendPathDelim(GetEnvironmentVariableUTF8('USERPROFILE')) + 'colibri-models');
    St := ReadStatus(False);
    if St.ModelDir <> '' then
    begin
      R := ChompPathDelim(ExtractFilePath(ChompPathDelim(St.ModelDir)));
      if Roots.IndexOf(R) < 0 then Roots.Add(R);
    end;
    for R in Roots do
    begin
      if FindFirstUTF8(AppendPathDelim(R) + '*', faDirectory, Sr) = 0 then
      repeat
        if (Sr.Attr and faDirectory = 0) or (Sr.Name = '.') or (Sr.Name = '..') then Continue;
        Base := AppendPathDelim(R) + Sr.Name;
        if not FileExistsUTF8(AppendPathDelim(Base) + 'config.json') and
          not FileExistsUTF8(AppendPathDelim(Base) + '.colibri-download.json') then Continue;
        M := Default(TModelInfo);
        M.Id := Sr.Name;
        M.Path := Base;
        M.Name := Sr.Name;
        M.Detail := ModelDetail(M.Id, T('Local model', 'Modello locale'));
        M.Bytes := FolderBytes(Base);
        CheckComplete(M);
        SetLength(Result, Length(Result) + 1);
        Result[High(Result)] := M;
      until FindNextUTF8(Sr) <> 0;
      FindCloseUTF8(Sr);
    end;
  finally
    Roots.Free;
  end;
  ApplyCatalog(Result);
  for I := 1 to High(Result) do
  begin
    Tmp := Result[I];
    J := I - 1;
    while (J >= 0) and Before(Tmp, Result[J]) do
    begin
      Result[J + 1] := Result[J];
      Dec(J);
    end;
    Result[J + 1] := Tmp;
  end;
end;

function CatalogStale(ServerIdle: Boolean): Boolean;
var
  Root: TJSONObject;
  D: TJSONData;
begin
  Root := LoadObject(CachePath);
  if Root = nil then Exit(True);
  try
    D := Root.Find('misurato_a_riposo');
    Result := ServerIdle and not ((D <> nil) and (D.JSONType = jtBoolean) and D.AsBoolean);
  finally
    Root.Free;
  end;
end;

{ ------------------------------------------------------------ TColibri }

constructor TColibri.Create(const AFolder: string);
begin
  inherited Create;
  FFolder := AFolder;
  if (FFolder = '') or not FileExistsUTF8(AppendPathDelim(FFolder) + 'coli') then FFolder := FindFolder;
  FPython := FindPython;
end;

function TColibri.Ready: Boolean;
begin
  Result := (FFolder <> '') and (FPython <> '');
end;

{ The newest version among the folders next to the program and the configured one }
function TColibri.FindFolder: string;
var
  Best: Int64;

  function VersionOf(const Name: string): Int64;
  var
    P, I: Integer;
    Part: Int64;
    N: string;
    A: TStringArray;
  begin
    Result := 0;
    N := LowerCase(Name);
    P := Pos('colibri-v', N);
    if P <> 1 then Exit;
    N := Copy(N, 10, MaxInt);
    if Pos('-', N) > 0 then N := Copy(N, 1, Pos('-', N) - 1);
    A := N.Split(['.']);
    for I := 0 to 2 do
    begin
      Part := 0;
      if I <= High(A) then Part := StrToInt64Def(A[I], 0);
      Result := Result * 1000 + Part;
    end;
  end;

  procedure Consider(const Dir: string);
  var
    V: Int64;
  begin
    if not FileExistsUTF8(AppendPathDelim(Dir) + 'coli') or
      not FileExistsUTF8(AppendPathDelim(Dir) + 'setup_flow.py') then Exit;
    V := VersionOf(ExtractFileName(ChompPathDelim(Dir)));
    if V > Best then
    begin
      Best := V;
      Self.FFolder := Dir;
    end;
  end;

var
  Cfg: TJSONObject;
  Sr: TSearchRec;
  Dir: string;
  I: Integer;
begin
  Best := -1;
  FFolder := '';
  Cfg := LoadObject(ConfigPath);
  try
    if Str(Cfg, 'launcher') <> '' then Consider(ChompPathDelim(ExtractFilePath(Str(Cfg, 'launcher'))));
  finally
    Cfg.Free;
  end;
  Dir := ChompPathDelim(ExtractFilePath(ParamStrUTF8(0)));
  for I := 0 to 1 do
  begin
    Consider(Dir);
    if FindFirstUTF8(AppendPathDelim(Dir) + 'colibri-v*', faDirectory, Sr) = 0 then
    repeat
      if Sr.Attr and faDirectory <> 0 then Consider(AppendPathDelim(Dir) + Sr.Name);
    until FindNextUTF8(Sr) <> 0;
    FindCloseUTF8(Sr);
    Dir := ChompPathDelim(ExtractFilePath(Dir));
  end;
  Result := FFolder;
end;

function TColibri.FindPython: string;
var
  V: Integer;
  Base, P: string;
  Dirs: TStringArray;
begin
  Base := AppendPathDelim(GetEnvironmentVariableUTF8('LOCALAPPDATA')) + 'Programs\Python\Python3';
  for V := 14 downto 10 do
  begin
    P := Base + IntToStr(V) + '\python.exe';
    if FileExistsUTF8(P) then Exit(P);
  end;
  { on the PATH, but not the Microsoft Store placeholder }
  Dirs := GetEnvironmentVariableUTF8('PATH').Split([';']);
  for Base in Dirs do
    if (Trim(Base) <> '') and (Pos('windowsapps', LowerCase(Base)) = 0) then
    begin
      P := AppendPathDelim(Trim(Base)) + 'python.exe';
      if FileExistsUTF8(P) then Exit(P);
    end;
  Result := '';
end;

function TColibri.Run(const Args: array of string; out Output: string; MergeErr: Boolean): Integer;
var
  P: TProcess;
  I: Integer;
  Trash: string;

  procedure Drain;
  var
    N: Integer;
    Buf: string;
  begin
    N := P.Output.NumBytesAvailable;
    while N > 0 do
    begin
      SetLength(Buf, N);
      SetLength(Buf, P.Output.Read(Buf[1], N));
      Output := Output + Buf;
      N := P.Output.NumBytesAvailable;
    end;
    if not MergeErr then
      while P.Stderr.NumBytesAvailable > 0 do
      begin
        SetLength(Buf, P.Stderr.NumBytesAvailable);
        SetLength(Buf, P.Stderr.Read(Buf[1], Length(Buf)));
        Trash := Trash + Buf;
      end;
  end;

begin
  Output := '';
  Trash := '';
  P := TProcess.Create(nil);
  try
    P.Executable := FPython;
    P.Parameters.Add(AppendPathDelim(FFolder) + 'coli');
    for I := 0 to High(Args) do P.Parameters.Add(Args[I]);
    P.CurrentDirectory := FFolder;
    for I := 1 to GetEnvironmentVariableCount do P.Environment.Add(GetEnvironmentString(I));
    P.Environment.Add('COLI_COLOR=0');
    P.Environment.Add('PYTHONIOENCODING=utf-8');
    P.Options := [poUsePipes, poNoConsole];
    if MergeErr then P.Options := P.Options + [poStderrToOutPut];
    P.Execute;
    P.CloseInput;
    { Wait for the process, not for the pipe to close: the server Colibrì
      leaves running could keep it open }
    while P.Running do
    begin
      Drain;
      Sleep(60);
    end;
    Drain;
    Result := P.ExitCode;
    if (Result <> 0) and not MergeErr then Output := Trash;
  finally
    P.Free;
  end;
end;

{ Asks Colibrì for its list with estimates and keeps it. Idle: no model is
  running, so the memory measurement can be trusted }
function MeasureCatalog(Coli: TColibri; Idle: Boolean): Boolean;
var
  Text: string;
  D: TJSONData;
  Root: TJSONObject;
begin
  Result := False;
  try
    if Coli.Run(['setup', '--list', '--json'], Text, False) <> 0 then Exit;
    D := GetJSON(Text);
    if not (D is TJSONArray) then
    begin
      D.Free;
      Exit;
    end;
    Root := TJSONObject.Create;
    try
      Root.Add('misurato_a_riposo', Idle);
      Root.Add('models', D);
      ForceDirectoriesUTF8(ExtractFilePath(CachePath));
      WriteText(CachePath, Root.AsJSON);
      Result := True;
    finally
      Root.Free;
    end;
  except
    { the program works without estimates too }
  end;
end;

{ ------------------------------------------------------------ TJob }

constructor TJob.Create(AColi: TColibri; AKind: TJobKind; const AModel: TModelInfo);
begin
  inherited Create(True);
  FColi := AColi;
  FKind := AKind;
  FModel := AModel;
end;

procedure TJob.SyncStep;
begin
  if Assigned(FOnStep) then FOnStep(FStep, FNote);
end;

procedure TJob.SyncLog;
begin
  if Assigned(FOnLog) then FOnLog(FStep, FLog);
end;

procedure TJob.Step(const ATitle, ANote: string);
begin
  FStep := ATitle;
  FNote := ANote;
  Synchronize(@SyncStep);
end;

function LastLines(const Text: string; Count: Integer): string;
var
  L: TStringList;
  I: Integer;
begin
  L := TStringList.Create;
  try
    L.Text := Text;
    for I := L.Count - 1 downto 0 do
      if Trim(L[I]) = '' then L.Delete(I);
    while L.Count > Count do L.Delete(0);
    Result := Trim(L.Text);
  finally
    L.Free;
  end;
end;

procedure TJob.Command(const Args: array of string; const What: string);
var
  Text: string;
  Code: Integer;
begin
  Code := FColi.Run(Args, Text);
  FLog := Text;
  Synchronize(@SyncLog);
  if Code <> 0 then raise Exception.Create(What + '. ' + LastLines(Text, 1));
end;

procedure TJob.WaitReady;
var
  T0: QWord;
  St: TSrvStatus;
  Down: Integer;
  Log: string;
begin
  T0 := GetTickCount64;
  Down := 0;
  while not Terminated do
  begin
    St := ReadStatus(True);
    if St.State = ssReady then Exit;
    { Just after starting it may not have written its process id yet }
    if St.State = ssStopped then Inc(Down) else Down := 0;
    if Down >= 5 then
    begin
      try
        Log := ReadText(LogPath);
      except
        Log := '';
      end;
      FLog := LastLines(Copy(Log, Length(Log) - 8000, 8001), 25);
      Synchronize(@SyncLog);
      raise Exception.Create(T('The engine closed while loading.', 'Il motore si è chiuso durante il caricamento.'));
    end;
    if GetTickCount64 - T0 > LOAD_LIMIT_SEC * 1000 then
      raise Exception.Create(T('Loading took more than 15 minutes.', 'Il caricamento ha superato i 15 minuti.'));
    Sleep(700);
  end;
end;

procedure TJob.DoSwitch;
var
  Old, Root, Why, Context: string;
  Before: TSrvStatus;
  Restored: Boolean;
begin
  Before := ReadStatus(True);
  Old := ReadText(ConfigPath);
  { Colibrì forgets the chosen context at each setup }
  Context := IntToStr(SavedContext);
  try
    if Before.State <> ssStopped then
    begin
      Step(T('Stopping the current model', 'Spengo il modello attuale'), Before.ModelName);
      Command(['stop', '--port', IntToStr(Before.Port)], T('Could not stop the current model', 'Non riesco a spegnere il modello attuale'));
    end;
    if CatalogStale(True) then
    begin
      Step(T('Measuring model speeds', 'Misuro la velocità dei modelli'), T('This happens only the first time', 'Succede solo la prima volta'));
      MeasureCatalog(FColi, True);
    end;
    Step(T('Setting up ', 'Imposto ') + FModel.Name, T('Choosing the right engine for this PC', 'Scelgo il motore adatto a questo PC'));
    if FModel.InCatalog then
    begin
      Root := ChompPathDelim(ExtractFilePath(ChompPathDelim(FModel.Path)));
      Command(['setup', '--model', FModel.Id, '--dir', Root, '--host', Before.Host,
        '--port', IntToStr(Before.Port), '--ctx', Context, '--yes', '--no-start'], T('Setup failed', 'Configurazione non riuscita'));
    end
    else
      Command(['setup', '--model-dir', FModel.Path, '--host', Before.Host,
        '--port', IntToStr(Before.Port), '--ctx', Context, '--yes', '--no-start'], T('Setup failed', 'Configurazione non riuscita'));
    Step(T('Loading ', 'Carico ') + FModel.Name, T('The first time can take a few minutes', 'La prima volta può richiedere qualche minuto'));
    CanAbandon := True;
    Command(['start', '--background', '--no-browser'], T('Start failed', 'Avvio non riuscito'));
    WaitReady;
  except
    on E: Exception do
    begin
      CanAbandon := False;
      Why := E.Message;
      if Old = '' then raise;
      { The new model does not start: put everything back }
      Step(T('Restoring the previous model', 'Ripristino il modello precedente'), Before.ModelName);
      FColi.Run(['stop', '--port', IntToStr(Before.Port)], Root);
      WriteText(ConfigPath, Old);
      Restored := True;
      if Before.State <> ssStopped then
      try
        CanAbandon := True;
        Command(['start', '--background', '--no-browser'], T('Start failed', 'Avvio non riuscito'));
        WaitReady;
      except
        Restored := False;
      end;
      if Restored then
        Why := Why + T(' The previous model is back.', ' Ho rimesso il modello precedente.')
      else
        Why := Why + T(' The previous model did not restart either: press Start.', ' Anche il modello precedente non è ripartito: premi Avvia.');
      raise Exception.Create(Why);
    end;
  end;
end;

procedure TJob.Execute;
var
  St: TSrvStatus;
begin
  try
    St := ReadStatus(False);
    case FKind of
      jkSwitch: DoSwitch;
      jkStart, jkRestart:
        begin
          if FKind = jkRestart then
          begin
            Step(T('Stopping Colibrì', 'Spengo Colibrì'), St.ModelName);
            Command(['stop', '--port', IntToStr(St.Port)], T('Could not stop Colibrì', 'Non riesco a spegnere Colibrì'));
          end;
          Step(T('Loading ', 'Carico ') + St.ModelName, T('The first time can take a few minutes', 'La prima volta può richiedere qualche minuto'));
          CanAbandon := True;
          Command(['start', '--background', '--no-browser'], T('Start failed', 'Avvio non riuscito'));
          WaitReady;
        end;
      jkStop:
        begin
          Step(T('Stopping Colibrì', 'Spengo Colibrì'), St.ModelName);
          Command(['stop', '--port', IntToStr(St.Port)], T('Could not stop Colibrì', 'Non riesco a spegnere Colibrì'));
        end;
    end;
  except
    on E: Exception do Error := E.Message;
  end;
end;

{ ------------------------------------------------------------ TWatcher }

constructor TWatcher.Create(AOnStatus: TStatusEvent);
begin
  FOnStatus := AOnStatus;
  inherited Create(False);
end;

procedure TWatcher.SyncStatus;
begin
  if not Terminated then FOnStatus(FStatus);
end;

procedure TWatcher.Execute;
var
  I: Integer;
begin
  while not Terminated do
  begin
    try
      FStatus := ReadStatus(True);
      if not Terminated then Synchronize(@SyncStatus);
    except
      { one missed check: the next round tries again }
    end;
    for I := 1 to 20 do
      if not Terminated then Sleep(100);
  end;
end;

{ ------------------------------------------------------------ TCatalogLoader }

constructor TCatalogLoader.Create(AColi: TColibri; AIdle: Boolean; AOnDone: TNotifyEvent);
begin
  FColi := AColi;
  FIdle := AIdle;
  OnTerminate := AOnDone;
  inherited Create(False);
end;

procedure TCatalogLoader.Execute;
begin
  Loaded := MeasureCatalog(FColi, FIdle);
end;

end.
