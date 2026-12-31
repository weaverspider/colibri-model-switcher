unit uHelp;

{ The instructions: one page of text with the topics on the left. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, LCLType, LCLIntf, Types, uControls;

type
  THelpTopic = (htStart, htModels, htParams, htLoops, htMemory, htFiles, htModule, htProblems);

procedure ShowInstructions(Owner: TForm; Topic: THelpTopic = htStart);

implementation

uses
  Windows, UxTheme, uLang;

type
  TItemKind = (ikTopic, ikName, ikText);

  { The page: titles, names and paragraphs, one under the other }
  THelpPage = class(TFlatControl)
  private
    FKinds: array of TItemKind;
    FTexts: array of string;
    FTops: array[THelpTopic] of Integer;
    procedure Add(Kind: TItemKind; const AText: string);
    procedure Fill;
    { Measures the page, and draws it when Draw is True. Returns the height }
    function Run(C: TCanvas; Draw: Boolean): Integer;
  protected
    procedure Paint; override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure Fit(W: Integer);
  end;

  THelpForm = class(TForm)
  private
    FBox: TScrollBox;
    FPage: THelpPage;
    FTopics: array[THelpTopic] of TFlatButton;
    procedure Go(Topic: THelpTopic);
    procedure TopicClick(Sender: TObject);
    procedure CloseClick(Sender: TObject);
    procedure Keys(Sender: TObject; var Key: Word; Shift: TShiftState);
  protected
    procedure DoShow; override;
  public
    First: THelpTopic;
    constructor CreateHelp(AOwner: TForm);
  end;

function DwmSetWindowAttribute(Wnd: HWND; Attr: DWORD; Value: Pointer; Size: DWORD): HRESULT;
  stdcall; external 'dwmapi.dll';

function TopicName(H: THelpTopic): string;
begin
  Result := '';
  case H of
    htStart: Result := T('Getting started', 'Per cominciare');
    htModels: Result := T('Choosing a model', 'Scegliere il modello');
    htParams: Result := T('Answers', 'Risposte');
    htLoops: Result := T('Repetitions', 'Ripetizioni');
    htMemory: Result := T('Chat memory', 'Memoria della chat');
    htFiles: Result := T('Saving to a file', 'Salvare su file');
    htModule: Result := T('The module', 'Il modulo');
    htProblems: Result := T('If something is wrong', 'Se qualcosa non va');
  end;
end;

{ ------------------------------------------------------------ THelpPage }

constructor THelpPage.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  TabStop := False;
  Cursor := crDefault;
  Fill;
end;

procedure THelpPage.Add(Kind: TItemKind; const AText: string);
begin
  SetLength(FKinds, Length(FKinds) + 1);
  SetLength(FTexts, Length(FKinds));
  FKinds[High(FKinds)] := Kind;
  FTexts[High(FTexts)] := AText;
end;

procedure THelpPage.Fill;

  procedure Topic(H: THelpTopic);
  begin
    Add(ikTopic, TopicName(H));
  end;

  procedure Item(const AName, AText: string);
  begin
    Add(ikName, AName);
    Add(ikText, AText);
  end;

begin
  { the topics follow the order of THelpTopic }
  Topic(htStart);
  Add(ikText, T('Colibrì runs artificial intelligence models on your PC. This program chooses which model it uses, turns it on and off, and sets how it answers.',
    'Colibrì fa funzionare i modelli di intelligenza artificiale sul tuo PC. Questo programma sceglie quale modello usa, lo accende e lo spegne, e regola come risponde.'));
  Item(T('1. Choose a model', '1. Scegli un modello'),
    T('Press Use beside a model. Colibrì is stopped, set up and started again with that one. If the new model does not start, the previous one comes back.',
    'Premi Usa accanto a un modello. Colibrì viene spento, configurato e riacceso con quello. Se il nuovo modello non parte, torna quello di prima.'));
  Item(T('2. Set the parameters', '2. Regola i parametri'),
    T('Press Parameters and choose Small model or Large model, then Save. You can change the single values later.',
    'Premi Parametri e scegli Modello piccolo o Modello grande, poi Salva. I singoli valori si possono ritoccare dopo.'));
  Item(T('3. Chat', '3. Chatta'),
    T('Press Open chat. Closing this program does not turn Colibrì off: use Stop for that.',
    'Premi Apri la chat. Chiudere questo programma non spegne Colibrì: per quello c''è Spegni.'));

  Topic(htModels);
  Add(ikText, T('The list shows the models already on the disk. This program does not download any: that is done from Colibrì. Incomplete downloads are listed but cannot be chosen.',
    'L''elenco mostra i modelli già presenti sul disco. Questo programma non ne scarica: si fa da Colibrì. I download incompleti compaiono, ma non si possono scegliere.'));
  Item(T('Speed', 'Velocità'),
    T('It is Colibrì''s estimate, in tokens per second. A token is a piece of a word: the text is written a token at a time.',
    'È una stima di Colibrì, in token al secondo. Un token è un pezzo di parola: il testo viene scritto un token alla volta.'));
  Item(T('Small or large?', 'Piccolo o grande?'),
    T('Small models are quick but make more mistakes and repeat themselves easily. The parameters make loops rarer; they do not make a model more capable. When the answers matter, choose the largest model whose speed you can accept.',
    'I modelli piccoli sono veloci, ma sbagliano di più e si ripetono facilmente. I parametri rendono i loop più rari; non rendono il modello più capace. Quando la risposta conta, scegli il modello più grande tra quelli con una velocità accettabile.'));

  Topic(htParams);
  Add(ikText, T('From the chat means that the value is the one set in the chat page. The changes work from the next message.',
    'Dalla chat significa che vale quello impostato nella pagina della chat. Le modifiche valgono dal messaggio successivo.'));
  Item(T('Temperature', 'Temperatura'),
    T('How freely the words are chosen. Low values give precise and similar answers, but a small model gets into loops more easily; high values give varied answers, and above 1 often confused ones. A good start is 0.7–0.8.',
    'Quanto liberamente vengono scelte le parole. Bassa: risposte precise e simili tra loro, ma un modello piccolo va in loop più facilmente. Alta: risposte varie, e sopra 1 spesso confuse. Un buon punto di partenza è 0,7–0,8.'));
  Item('Top-p',
    T('Leaves out the least likely words. Lower values are more cautious. Automatic is Colibrì''s own value, 0.9.',
    'Esclude le parole meno probabili. Più è basso, più il modello è prudente. Automatico è il valore di Colibrì, 0,9.'));
  Item(T('Longest answer', 'Lunghezza massima'),
    T('The answer stops when it reaches this number of tokens, even halfway through a sentence.',
    'Raggiunto questo numero di token la risposta si ferma, anche a metà di una frase.'));
  Item(T('Reasoning', 'Ragionamento'),
    T('Some models think before they answer. It helps the large ones; the small ones often get stuck there. Always off skips it.',
    'Alcuni modelli ragionano prima di rispondere. Ai grandi serve; i piccoli spesso si bloccano lì. Sempre spento lo salta.'));

  Topic(htLoops);
  Item(T('Stop loops', 'Blocco dei loop'),
    T('Notices when the answer keeps repeating itself, stops it and removes the repeated part from what the model reads again.',
    'Si accorge quando la risposta continua a ripetersi, la ferma e toglie la parte ripetuta da ciò che il modello rileggerà.'));
  Item(T('Sensitivity', 'Sensibilità'),
    T('High steps in sooner, but may stop text that is repetitive on purpose, such as tables or poems. Low waits longer.',
    'Alta interviene prima, ma può fermare testi ripetitivi di proposito, come tabelle o poesie. Bassa aspetta di più.'));
  Item(T('Tries to continue', 'Riprese dopo un loop'),
    T('After a loop the answer goes back to before the repetition and continues. This is how many times it may do so; with None it ends there.',
    'Dopo un loop la risposta torna a prima della ripetizione e continua. Questo è il numero di volte in cui può farlo; con Nessuna finisce lì.'));
  Item(T('Added temperature', 'Temperatura in più'),
    T('Added at each try, so that the model takes a different way.',
    'Si aggiunge a ogni ripresa, perché il modello prenda una strada diversa.'));

  Topic(htMemory);
  Item(T('Earlier messages', 'Messaggi precedenti'),
    T('How many messages of the chat the model reads again before it answers. In long chats a small model gets confused: 6 is a good value. What is left out is forgotten by the model, but stays in the chat.',
    'Quanti messaggi della chat il modello rilegge prima di rispondere. Nelle chat lunghe un modello piccolo si confonde: 6 è un buon valore. Quelli esclusi il modello li dimentica, ma restano nella chat.'));
  Item(T('Context', 'Contesto'),
    T('The most text, in tokens, that the model can hold: chat and answer together. More context takes more memory. It is the only value that needs a restart: use Save and restart Colibrì. It is kept when you change model.',
    'Quanto testo al massimo, in token, il modello può tenere: chat e risposta insieme. Più contesto occupa più memoria. È l''unico valore che richiede un riavvio: usa Salva e riavvia Colibrì. Resta quando cambi modello.'));

  Topic(htFiles);
  Add(ikText, T('In the Parameters window you can keep as many configurations as you want, for example one for each model, or take them to another PC.',
    'Dalla finestra Parametri puoi conservare quante configurazioni vuoi, per esempio una per modello, o portarle su un altro PC.'));
  Item(T('Export', 'Esporta'),
    T('Writes the values shown in the window to a file, context included. It does not apply them to Colibrì.',
    'Scrive in un file i valori mostrati nella finestra, contesto compreso. Non li applica a Colibrì.'));
  Item(T('Import', 'Importa'),
    T('Reads a file and shows its values in the window. Nothing changes until you press Save. A file with wrong values is refused.',
    'Legge un file e ne mostra i valori nella finestra. Non cambia nulla finché non premi Salva. Un file con valori sbagliati viene rifiutato.'));
  Add(ikText, T('The file holds only the parameters: not the model, and not the chats.',
    'Il file contiene solo i parametri: non il modello, e nemmeno le chat.'));

  Topic(htModule);
  Add(ikText, T('Colibrì alone does not know these parameters, except the context: its server needs a small module. If it is missing, Install module appears in the Parameters window.',
    'Da solo Colibrì non conosce questi parametri, tranne il contesto: al suo server serve un piccolo modulo. Se manca, nella finestra Parametri compare Installa modulo.'));
  Item(T('What it changes', 'Cosa cambia'),
    T('It adds loop_guard.py to the Colibrì folder and changes openai_server.py. The original is kept as openai_server.py.originale. If Colibrì was on, restart it.',
    'Aggiunge loop_guard.py alla cartella di Colibrì e modifica openai_server.py. L''originale resta come openai_server.py.originale. Se Colibrì era acceso, riavvialo.'));
  Item(T('Supported versions', 'Versioni compatibili'),
    T('Tested with Colibrì 2.4.0 and 2.5.0. With a version it does not recognise it changes nothing. After installing a new Colibrì the module has to be installed again.',
    'Provato con Colibrì 2.4.0 e 2.5.0. Con una versione che non riconosce non cambia nulla. Dopo aver installato un nuovo Colibrì, il modulo va installato di nuovo.'));
  Item(T('Going back', 'Tornare indietro'),
    T('Turn Colibrì off, delete openai_server.py and give its name to openai_server.py.originale.',
    'Spegni Colibrì, elimina openai_server.py e dai il suo nome a openai_server.py.originale.'));

  Topic(htProblems);
  Item(T('It still repeats itself', 'Si ripete ancora'),
    T('Choose Small model and Save, then start a new chat: the repetitions already in a chat invite others. If it goes on, use a larger model.',
    'Scegli Modello piccolo e Salva, poi apri una chat nuova: le ripetizioni già presenti ne richiamano altre. Se continua, usa un modello più grande.'));
  Item(T('The answer is cut off', 'La risposta è tagliata'),
    T('Raise Longest answer. If it ends with a notice about repetitions, raise Tries to continue.',
    'Aumenta Lunghezza massima. Se finisce con un avviso sulle ripetizioni, aumenta Riprese dopo un loop.'));
  Item(T('It forgets what was said', 'Dimentica ciò che è stato detto'),
    T('Raise Earlier messages, or choose All.', 'Aumenta Messaggi precedenti, o scegli Tutti.'));
  Item(T('The changes have no effect', 'Le modifiche non hanno effetto'),
    T('Check that you pressed Save. The context, and a module just installed, need a restart. Programs that make Colibrì use tools, such as coding assistants, keep their own values.',
    'Controlla di aver premuto Salva. Il contesto, e un modulo appena installato, richiedono il riavvio. I programmi che fanno usare strumenti a Colibrì, come gli assistenti per programmare, tengono i propri valori.'));
  Item(T('Colibrì does not start', 'Colibrì non si accende'),
    T('Press Details to read the messages. If you raised the context, set it back to Automatic.',
    'Premi Dettagli per leggere i messaggi. Se hai aumentato il contesto, rimettilo su Automatico.'));
  Item(T('Where the files are', 'Dove sono i file'),
    T('The parameters are in parametri.json, in the Colibrì folder. The settings of this program are in %LOCALAPPDATA%\ColibriModelli.',
    'I parametri sono in parametri.json, nella cartella di Colibrì. Le impostazioni di questo programma sono in %LOCALAPPDATA%\ColibriModelli.'));
end;

function THelpPage.Run(C: TCanvas; Draw: Boolean): Integer;
var
  I, Y, Px, After: Integer;
  R: TRect;
  H: THelpTopic;
begin
  Y := S(4);
  H := Low(THelpTopic);
  for I := 0 to High(FKinds) do
  begin
    C.Font.Name := 'Segoe UI Semibold';
    C.Font.Color := clInk;
    C.Font.Quality := fqCleartypeNatural;
    Px := 14;
    After := S(2);
    case FKinds[I] of
      ikTopic:
        begin
          if I > 0 then Inc(Y, S(20));
          FTops[H] := Y;
          if H < High(THelpTopic) then Inc(H);
          Px := 19;
          After := S(8);
          C.Font.Color := clAccent;
        end;
      ikText:
        begin
          C.Font.Name := 'Segoe UI';
          C.Font.Color := clMuted;
          After := S(12);
        end;
    end;
    C.Font.Height := -S(Px);
    C.Brush.Style := bsClear;
    R := Types.Rect(0, Y, Width - S(16), Y);
    LCLIntf.DrawText(C.Handle, PChar(FTexts[I]), Length(FTexts[I]), R, DT_WORDBREAK or DT_NOPREFIX or DT_CALCRECT);
    if Draw then
      LCLIntf.DrawText(C.Handle, PChar(FTexts[I]), Length(FTexts[I]), R, DT_WORDBREAK or DT_NOPREFIX);
    Y := R.Bottom + After;
  end;
  Result := Y;
end;

procedure THelpPage.Fit(W: Integer);
var
  B: Graphics.TBitmap;
begin
  Width := W;
  B := Graphics.TBitmap.Create;
  try
    B.SetSize(8, 8);
    Height := Run(B.Canvas, False);
  finally
    B.Free;
  end;
end;

procedure THelpPage.Paint;
begin
  Canvas.Brush.Style := Graphics.bsSolid;
  Canvas.Brush.Color := clBack;
  Canvas.FillRect(ClientRect);
  Run(Canvas, True);
end;

{ ------------------------------------------------------------ THelpForm }

constructor THelpForm.CreateHelp(AOwner: TForm);
var
  H: THelpTopic;
  Y: Integer;
  B: TFlatButton;
begin
  inherited CreateNew(AOwner);
  Scaled := False;   // sizes below already follow the screen scale
  Caption := T('Instructions', 'Istruzioni');
  BorderStyle := bsDialog;
  Position := poOwnerFormCenter;
  Color := clBack;
  KeyPreview := True;
  OnKeyDown := @Keys;
  ClientWidth := S(800);
  ClientHeight := S(600);
  if ClientHeight > Screen.WorkAreaHeight - S(50) then ClientHeight := Screen.WorkAreaHeight - S(50);

  Y := S(20);
  for H := Low(THelpTopic) to High(THelpTopic) do
  begin
    FTopics[H] := TFlatButton.Create(Self);
    FTopics[H].Parent := Self;
    FTopics[H].Style := bsQuiet;
    FTopics[H].Caption := TopicName(H);
    FTopics[H].OnClick := @TopicClick;
    FTopics[H].SetBounds(S(16), Y, S(180), S(36));
    Inc(Y, S(40));
  end;

  FBox := TScrollBox.Create(Self);
  FBox.Parent := Self;
  FBox.BorderStyle := bsNone;
  FBox.Color := clBack;
  FBox.HorzScrollBar.Visible := False;
  FBox.VertScrollBar.Tracking := True;
  FBox.VertScrollBar.Increment := S(24);
  FBox.SetBounds(S(220), S(20), ClientWidth - S(220) - S(8), ClientHeight - S(20) - S(68));
  FPage := THelpPage.Create(Self);
  FPage.Fit(FBox.Width - S(28));
  FPage.Parent := FBox;

  B := TFlatButton.Create(Self);
  B.Parent := Self;
  B.Style := bsPrimary;
  B.Caption := T('Close', 'Chiudi');
  B.OnClick := @CloseClick;
  B.SetBounds(ClientWidth - S(26) - S(104), ClientHeight - S(56), S(104), S(40));
  ActiveControl := B;
end;

procedure THelpForm.DoShow;
var
  On1: BOOL;
  Bar: DWORD;
begin
  inherited DoShow;
  On1 := True;
  DwmSetWindowAttribute(Handle, 20, @On1, SizeOf(On1));   // dark title bar
  Bar := clBack;
  DwmSetWindowAttribute(Handle, 35, @Bar, SizeOf(Bar));
  SetWindowTheme(FBox.Handle, 'DarkMode_Explorer', nil);
  Go(First);
end;

procedure THelpForm.Go(Topic: THelpTopic);
begin
  FBox.VertScrollBar.Position := FPage.FTops[Topic] - S(4);
end;

procedure THelpForm.TopicClick(Sender: TObject);
var
  H: THelpTopic;
begin
  for H := Low(THelpTopic) to High(THelpTopic) do
    if FTopics[H] = Sender then Go(H);
end;

procedure THelpForm.CloseClick(Sender: TObject);
begin
  ModalResult := mrOK;
end;

procedure THelpForm.Keys(Sender: TObject; var Key: Word; Shift: TShiftState);
var
  P: Integer;
begin
  P := FBox.VertScrollBar.Position;
  case Key of
    VK_ESCAPE: ModalResult := mrCancel;
    VK_UP: Dec(P, S(40));
    VK_DOWN: Inc(P, S(40));
    VK_PRIOR: Dec(P, FBox.ClientHeight - S(40));
    VK_NEXT: Inc(P, FBox.ClientHeight - S(40));
    VK_HOME: P := 0;
    VK_END: P := FPage.Height;
  else
    Exit;
  end;
  Key := 0;
  if P < 0 then P := 0;
  FBox.VertScrollBar.Position := P;
end;

procedure ShowInstructions(Owner: TForm; Topic: THelpTopic);
var
  F: THelpForm;
begin
  F := THelpForm.CreateHelp(Owner);
  try
    F.First := Topic;
    F.ShowModal;
  finally
    F.Free;
  end;
end;

end.
