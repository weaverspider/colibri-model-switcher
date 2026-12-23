unit uAbout;

{ The information window: version, author, license and links. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, LCLType, LCLIntf, uControls;

{ ColibriFolder: the Colibrì installation in use, or '' }
procedure ShowAbout(Owner: TForm; const ColibriFolder: string);

implementation

uses
  Windows, FileInfo, uGdi, uLang;

const
  PROJECT_URL = 'https://github.com/weaverspider/colibri-model-switcher';
  COLIBRI_URL = 'https://github.com/JustVugg/colibri';
  AUTHOR = 'Giuseppe Buttafuoco';
  SITE_NAME = 'www.weaverspider.com';
  SITE_URL = 'https://www.weaverspider.com';

type
  { Everything in the window that is not a button }
  TAboutPanel = class(TFlatControl)
  protected
    procedure Paint; override;
  public
    Version, Folder: string;
    constructor Create(AOwner: TComponent); override;
  end;

  { A text link inside the panel }
  TLink = class(TFlatControl)
  protected
    procedure Paint; override;
  end;

  TAboutForm = class(TForm)
  private
    procedure KeyClose(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure CloseClick(Sender: TObject);
    procedure ProjectClick(Sender: TObject);
    procedure ColibriClick(Sender: TObject);
    procedure SiteClick(Sender: TObject);
    function AddButton(const ACaption: string; AStyle: TBtnStyle; X, W: Integer;
      AClick: TNotifyEvent): TFlatButton;
  protected
    procedure DoShow; override;
  public
    constructor CreateAbout(AOwner: TForm; const ColibriFolder: string);
  end;

function DwmSetWindowAttribute(Wnd: HWND; Attr: DWORD; Value: Pointer; Size: DWORD): HRESULT;
  stdcall; external 'dwmapi.dll';

{ The version written in the project options, without the build number }
function ProgramVersion: string;
var
  Info: TFileVersionInfo;
begin
  Result := '';
  Info := TFileVersionInfo.Create(nil);
  try
    try
      Info.ReadFileInfo;
      Result := Info.VersionStrings.Values['FileVersion'];
      Result := Copy(Result, 1, LastDelimiter('.', Result) - 1);
    except
      { shown without a version }
    end;
  finally
    Info.Free;
  end;
end;

{ TAboutPanel }

constructor TAboutPanel.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  TabStop := False;
  Cursor := crDefault;
end;

procedure TAboutPanel.Paint;
var
  G: TGdi;
  Pad, W, Y: Integer;

  procedure Line(const S: string);
  begin
    Self.Write(S, Pad, Y, W);
    Inc(Y, uControls.S(21));
  end;

  procedure Row(const Name, Value: string);
  begin
    SetFont(13, clMuted);
    Self.Write(Name, Pad + uControls.S(18), Y, uControls.S(90));
    SetFont(13, clInk);
    Self.Write(Value, Pad + uControls.S(112), Y, W - uControls.S(130));
    Inc(Y, uControls.S(28));
  end;

begin
  Canvas.Brush.Style := Graphics.bsSolid;
  Canvas.Brush.Color := clBack;
  Canvas.FillRect(ClientRect);
  Pad := S(28);
  W := Width - 2 * Pad;
  G := TGdi.Create(Canvas.Handle);
  try
    G.Bird(Pad, S(26), S(64));
    G.RoundRect(Pad, S(194), W, S(132), S(12), clPanel);
  finally
    G.Free;
  end;

  SetFont(22, clInk, True);
  Self.Write(T('Colibrì Models', 'Colibrì Modelli'), S(112), S(30), Width - S(140));
  SetFont(13, clMuted);
  if Version <> '' then
    Self.Write(T('Version ', 'Versione ') + Version, S(112), S(62), Width - S(140));

  Y := S(112);
  SetFont(14, clInk);
  Line(T('Switches the model Colibrì runs on Windows, with one click.',
    'Cambia con un clic il modello usato da Colibrì su Windows.'));
  Inc(Y, S(6));
  SetFont(13, clMuted);
  Line(T('Unofficial project, not affiliated with the authors of Colibrì.',
    'Progetto non ufficiale, non affiliato agli autori di Colibrì.'));

  Y := S(207);
  Row(T('Author', 'Autore'), AUTHOR);
  Row(T('Website', 'Sito'), '');   // the link itself is a TLink
  Row(T('License', 'Licenza'), 'Apache License 2.0');
  if Folder <> '' then
    Row('Colibrì', ExtractFileName(ExcludeTrailingPathDelimiter(Folder)))
  else
    Row('Colibrì', T('not found', 'non trovato'));
end;

{ TLink }

procedure TLink.Paint;
begin
  Canvas.Brush.Style := Graphics.bsSolid;
  Canvas.Brush.Color := clPanel;
  Canvas.FillRect(ClientRect);
  if MouseInClient or Focused then
    SetFont(13, clAccentHi)
  else
    SetFont(13, clAccent);
  if MouseInClient or Focused then
    Canvas.Font.Style := [fsUnderline]
  else
    Canvas.Font.Style := [];
  Self.Write(Caption, 0, 0, Width);
end;

{ TAboutForm }

constructor TAboutForm.CreateAbout(AOwner: TForm; const ColibriFolder: string);
var
  Panel: TAboutPanel;
  CloseBtn: TFlatButton;
  Site: TLink;
begin
  inherited CreateNew(AOwner);
  Scaled := False;   // sizes below already follow the screen scale
  Caption := T('About', 'Informazioni');
  BorderStyle := bsDialog;
  Position := poOwnerFormCenter;
  Color := clBack;
  KeyPreview := True;
  OnKeyDown := @KeyClose;
  ClientWidth := S(500);
  ClientHeight := S(402);

  Panel := TAboutPanel.Create(Self);
  Panel.Parent := Self;
  Panel.Version := ProgramVersion;
  Panel.Folder := ColibriFolder;
  Panel.SetBounds(0, 0, ClientWidth, S(340));
  Panel.Hint := ColibriFolder;
  Panel.ShowHint := ColibriFolder <> '';

  Site := TLink.Create(Self);
  Site.Parent := Self;
  Site.Caption := SITE_NAME;
  Site.OnClick := @SiteClick;
  Site.SetBounds(S(140), S(235), S(150), S(22));
  Site.BringToFront;

  AddButton(T('Project page', 'Pagina del progetto'), bsNormal, S(26), S(164), @ProjectClick);
  AddButton(T('Colibrì page', 'Pagina di Colibrì'), bsNormal, S(198), S(144), @ColibriClick);
  CloseBtn := AddButton(T('Close', 'Chiudi'), bsPrimary, ClientWidth - S(26) - S(104), S(104), @CloseClick);
  ActiveControl := CloseBtn;
end;

{ Here and not in the constructor: the LCL creates the window again before showing it }
procedure TAboutForm.DoShow;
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

function TAboutForm.AddButton(const ACaption: string; AStyle: TBtnStyle; X, W: Integer;
  AClick: TNotifyEvent): TFlatButton;
begin
  Result := TFlatButton.Create(Self);
  Result.Parent := Self;
  Result.Caption := ACaption;
  Result.Style := AStyle;
  Result.OnClick := AClick;
  Result.SetBounds(X, S(342), W, S(40));
end;

procedure TAboutForm.KeyClose(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if Key = VK_ESCAPE then ModalResult := mrCancel;
end;

procedure TAboutForm.CloseClick(Sender: TObject);
begin
  ModalResult := mrOK;
end;

procedure TAboutForm.ProjectClick(Sender: TObject);
begin
  OpenURL(PROJECT_URL);
end;

procedure TAboutForm.ColibriClick(Sender: TObject);
begin
  OpenURL(COLIBRI_URL);
end;

procedure TAboutForm.SiteClick(Sender: TObject);
begin
  OpenURL(SITE_URL);
end;

procedure ShowAbout(Owner: TForm; const ColibriFolder: string);
var
  F: TAboutForm;
begin
  F := TAboutForm.CreateAbout(Owner, ColibriFolder);
  try
    F.ShowModal;
  finally
    F.Free;
  end;
end;

end.
