unit uInstall;

{ Adds the parameters module to Colibrì's server: loop_guard.py, kept inside
  this program, and five small changes to openai_server.py.

  Nothing is guessed. Each change needs its exact place in the file, once: with
  a Colibrì that differs the file is left as it is. Python checks the changed
  file before it takes the place of the original, which is kept beside it. }

{$mode objfpc}{$H+}

interface

uses
  uColibri;

{ Is the module there, and does the server use it? }
function ModuleInstalled(const Folder: string): Boolean;
{ Raises an exception, with everything as before, when it cannot be done }
procedure InstallModule(Coli: TColibri);

implementation

uses
  Windows, Classes, SysUtils, Process, LazFileUtils, LazUTF8, uLang;

const
  SERVER = 'openai_server.py';
  MODULE = 'loop_guard.py';
  BACKUP = '.originale';
  FRESH = '.nuovo';
  LF = #10;

type
  TChange = record
    Find, Put: string;
  end;

const
  CHANGES: array[0..4] of TChange = (
    (Find: 'import image_engine   ';
     Put:  'import loop_guard                   # added by Colibri Modelli: parameters and loop detection' + LF +
           'import image_engine   '),
    (Find: '            kwargs["on_tool"] = measured(kwargs["on_tool"])' + LF +
           '        engine = self.engine' + LF;
     Put:  '            kwargs["on_tool"] = measured(kwargs["on_tool"])' + LF +
           '        guard = None' + LF +
           '        if loop_guard.enabled():' + LF +
           '            guard = loop_guard.LoopGuard(on_text, kwargs.get("stopped"), notice=not kwargs.get("grammar"))' + LF +
           '            on_text = guard.feed' + LF +
           '            kwargs["stopped"] = guard.stopped' + LF +
           '        engine = self.engine' + LF),
    (Find: '        self.note_prompt_size(prompt, stats, kwargs.get("image") is not None)' + LF +
           '        return stats' + LF;
     Put:  '        self.note_prompt_size(prompt, stats, kwargs.get("image") is not None)' + LF +
           '        if guard is not None:' + LF +
           '            again = {k: v for k, v in kwargs.items() if k != "on_accept"}' + LF +
           '            plain = isinstance(prompt, str) and not any(' + LF +
           '                kwargs.get(k) for k in ("grammar", "audio", "image", "logprobs", "think_budget"))' + LF +
           '            while plain and guard.tripped and max_tokens - stats["completion_tokens"] > 32:' + LF +
           '                resumed = guard.resume()' + LF +
           '                if resumed is None:' + LF +
           '                    break' + LF +
           '                warmer = min(1.5, temperature + guard.resumed * loop_guard.params()["aumento_temperatura"])' + LF +
           '                stats = loop_guard.joined_stats(stats, self.engine.generate(' + LF +
           '                    prompt + resumed, max_tokens - stats["completion_tokens"], warmer, top_p,' + LF +
           '                    measured(on_text), *args, **again))' + LF +
           '            guard.finish()' + LF +
           '        return stats' + LF),
    (Find: '    def chat_completion(self, body, request_id):' + LF +
           '        body = lift_chat_template_kwargs(body)' + LF;
     Put:  '    def chat_completion(self, body, request_id):' + LF +
           '        body = loop_guard.apply_request(lift_chat_template_kwargs(body))' + LF),
    (Find: '            raise APIError(400, "`messages` must be a non-empty array.", "messages")' + LF +
           '        compact = compaction_requested(body)' + LF;
     Put:  '            raise APIError(400, "`messages` must be a non-empty array.", "messages")' + LF +
           '        messages = loop_guard.clean_messages(messages)' + LF +
           '        compact = compaction_requested(body)' + LF));

function ModuleInstalled(const Folder: string): Boolean;
var
  Dir: string;
begin
  Dir := AppendPathDelim(Folder);
  try
    Result := (Pos('def apply_request', ReadText(Dir + MODULE)) > 0) and
      (Pos('loop_guard.apply_request', ReadText(Dir + SERVER)) > 0);
  except
    Result := False;
  end;
end;

function ModuleText: string;
var
  R: TResourceStream;
begin
  R := TResourceStream.Create(HInstance, 'LOOP_GUARD', RT_RCDATA);
  try
    SetLength(Result, R.Size);
    R.ReadBuffer(Result[1], R.Size);
  finally
    R.Free;
  end;
end;

{ The changed server, with the line endings it had }
function Changed(const Source: string): string;
var
  I, At: Integer;
  Windows1: Boolean;
begin
  Windows1 := Pos(#13#10, Source) > 0;
  Result := StringReplace(Source, #13#10, LF, [rfReplaceAll]);
  for I := Low(CHANGES) to High(CHANGES) do
  begin
    At := Pos(CHANGES[I].Find, Result);
    if (At = 0) or (Pos(CHANGES[I].Find, Result, At + 1) > 0) then
      raise Exception.Create(T('This version of Colibrì is not supported: nothing was changed.',
        'Questa versione di Colibrì non è supportata: non ho cambiato nulla.'));
    Result := Copy(Result, 1, At - 1) + CHANGES[I].Put + Copy(Result, At + Length(CHANGES[I].Find), MaxInt);
  end;
  if Windows1 then Result := StringReplace(Result, LF, #13#10, [rfReplaceAll]);
end;

{ Only reads the file: nothing in it is run }
function PythonAccepts(const Python, Path: string): Boolean;
var
  P: TProcess;
begin
  P := TProcess.Create(nil);
  try
    P.Executable := Python;
    P.Parameters.Add('-I');
    P.Parameters.Add('-c');
    P.Parameters.Add('import ast,sys; ast.parse(open(sys.argv[1], encoding=''utf-8'').read())');
    P.Parameters.Add(Path);
    P.Options := [poWaitOnExit, poNoConsole];
    P.Execute;
    Result := P.ExitCode = 0;
  finally
    P.Free;
  end;
end;

procedure InstallModule(Coli: TColibri);
var
  Path, Module1, Source, OldModule: string;
  HadModule: Boolean;
begin
  if ModuleInstalled(Coli.Folder) then Exit;
  Path := AppendPathDelim(Coli.Folder) + SERVER;
  Module1 := AppendPathDelim(Coli.Folder) + MODULE;
  Source := ReadText(Path);
  { an older module is already in it: start again from the original }
  if Pos('loop_guard', Source) > 0 then Source := ReadText(Path + BACKUP);
  if (Source = '') or (Pos('loop_guard', Source) > 0) then
    raise Exception.Create(T('Colibrì''s original server file was not found: nothing was changed.',
      'Non trovo il file originale del server di Colibrì: non ho cambiato nulla.'));

  HadModule := FileExistsUTF8(Module1);
  OldModule := ReadText(Module1);
  try
    ReplaceText(Path + FRESH, Changed(Source));
    if not PythonAccepts(Coli.Python, Path + FRESH) then
      raise Exception.Create(T('Python does not accept the changed file: nothing was changed.',
        'Python non accetta il file modificato: non ho cambiato nulla.'));
    ReplaceText(Path + BACKUP, Source);
    ReplaceText(Module1, ModuleText);
    try
      ReplaceText(Path, ReadText(Path + FRESH));
    except
      if HadModule then ReplaceText(Module1, OldModule) else DeleteFileUTF8(Module1);
      raise;
    end;
  finally
    DeleteFileUTF8(Path + FRESH);
  end;
end;

end.
