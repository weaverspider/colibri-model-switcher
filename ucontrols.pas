unit uControls;

{ Hand-drawn controls: button, toggle, model row and status panel.
  They work with the mouse and the keyboard (Tab, Enter, Space). }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Controls, Graphics, Forms, LCLType, LCLIntf, LMessages, uGdi, uLang;

const
  { $00BBGGRR }
  clBack    = TColor($0017130E);
  clPanel   = TColor($00241E17);
  clPanelHi = TColor($002F271E);
  clLine    = TColor($00403729);
  clInk     = TColor($00F0F4EC);
  clMuted   = TColor($00AEB69F);
  clAccent  = TColor($0093C435);
  clAccentHi = TColor($00ACD955);
  clOnAccent = TColor($00171F06);
  clRuby    = TColor($00836BF0);
  clAmber   = TColor($005CBBF2);

type
  TBtnStyle = (bsPrimary, bsNormal, bsQuiet);

  { Common base: hover, focus, Enter and Space }
  TFlatControl = class(TCustomControl)
  private
    FHot, FDown: Boolean;
    { The focus ring shows only when moving with the keyboard }
    FRing: Boolean;
  protected
    procedure MouseEnter; override;
    procedure MouseLeave; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    procedure DoEnter; override;
    procedure DoExit; override;
    procedure WMEraseBkgnd(var Msg: TLMEraseBkgnd); message LM_ERASEBKGND;
    procedure Fire; virtual;
    procedure SetFont(Px: Integer; AColor: TColor; Semibold: Boolean = False);
    { One line of text, shortened with an ellipsis when it does not fit }
    procedure Write(const S: string; X, Y, W: Integer; AAlign: TAlignment = taLeftJustify);
  public
    constructor Create(AOwner: TComponent); override;
    { The mouse is over the control }
    property MouseInClient: Boolean read FHot;
    property OnClick;
  end;

  TFlatButton = class(TFlatControl)
  private
    FStyle: TBtnStyle;
    procedure SetStyle(V: TBtnStyle);
  protected
    procedure Paint; override;
    procedure TextChanged; override;
    procedure EnabledChanged; override;
  public
    property Style: TBtnStyle read FStyle write SetStyle;
    property Caption;
  end;

  TToggle = class(TFlatControl)
  private
    FChecked: Boolean;
    procedure SetChecked(V: Boolean);
  protected
    procedure Paint; override;
    procedure Fire; override;
  public
    property Checked: Boolean read FChecked write SetChecked;
    property Caption;
  end;

  TModelRow = class(TFlatControl)
  private
    FLocked: Boolean;
    function ActionRect: TRect;
    procedure SetLocked(V: Boolean);
  protected
    procedure Paint; override;
    procedure Fire; override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
  public
    Title, Detail, Meta, Note: string;
    Speed, MaxSpeed: Double;
    InUse, Usable: Boolean;
    { Whether the selected model is running, or Colibrì is stopped }
    Running: Boolean;
    ModelIndex: Integer;
    { Locked while an operation is in progress }
    property Locked: Boolean read FLocked write SetLocked;
  end;

  THeroTone = (toneOff, toneBusy, toneOn, toneError);

  THero = class(TFlatControl)
  protected
    procedure Paint; override;
  public
    Tone: THeroTone;
    Eyebrow, Title, Detail: string;
    { Animated progress: used only while Tone = toneBusy }
    Phase: Double;
    { Space on the right kept for the buttons }
    RightSpace: Integer;
    constructor Create(AOwner: TComponent); override;
  end;

  { Application title }
  TBrand = class(TFlatControl)
  protected
    procedure Paint; override;
  public
    constructor Create(AOwner: TComponent); override;
  end;

function S(V: Integer): Integer;

implementation

function S(V: Integer): Integer;
begin
  Result := MulDiv(V, Screen.PixelsPerInch, 96);
end;

{ TFlatControl }

constructor TFlatControl.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csOpaque] - [csDoubleClicks];
  DoubleBuffered := True;
  TabStop := True;
  Color := clBack;
  Cursor := crHandPoint;
end;

procedure TFlatControl.WMEraseBkgnd(var Msg: TLMEraseBkgnd);
begin
  Msg.Result := 1;
end;

procedure TFlatControl.MouseEnter;
begin
  inherited MouseEnter;
  FHot := True;
  Invalidate;
end;

procedure TFlatControl.MouseLeave;
begin
  inherited MouseLeave;
  FHot := False;
  FDown := False;
  Invalidate;
end;

procedure TFlatControl.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseDown(Button, Shift, X, Y);
  if Button = mbLeft then
  begin
    FDown := True;
    if TabStop and CanFocus then SetFocus;
    Invalidate;
  end;
end;

procedure TFlatControl.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  FDown := False;
  Invalidate;
  { the LCL turns this into OnClick }
  inherited MouseUp(Button, Shift, X, Y);
end;

procedure TFlatControl.KeyDown(var Key: Word; Shift: TShiftState);
begin
  if (Key = VK_RETURN) or (Key = VK_SPACE) then
  begin
    Key := 0;
    Fire;
  end
  else
    inherited KeyDown(Key, Shift);
end;

procedure TFlatControl.DoEnter;
begin
  inherited DoEnter;
  FRing := GetKeyState(VK_TAB) < 0;
  Invalidate;
end;

procedure TFlatControl.DoExit;
begin
  inherited DoExit;
  FRing := False;
  Invalidate;
end;

procedure TFlatControl.Fire;
begin
  if Enabled and Assigned(OnClick) then OnClick(Self);
end;

procedure TFlatControl.SetFont(Px: Integer; AColor: TColor; Semibold: Boolean);
begin
  if Semibold then
    Canvas.Font.Name := 'Segoe UI Semibold'
  else
    Canvas.Font.Name := 'Segoe UI';
  Canvas.Font.Height := -S(Px);
  Canvas.Font.Color := AColor;
  Canvas.Font.Quality := fqCleartypeNatural;
  Canvas.Brush.Style := bsClear;
end;

procedure TFlatControl.Write(const S: string; X, Y, W: Integer; AAlign: TAlignment);
var
  R: TRect;
  F: Cardinal;
begin
  if W <= 0 then Exit;
  R := Rect(X, Y, X + W, Y + Canvas.TextHeight('Àg') + 2);
  F := DT_SINGLELINE or DT_NOPREFIX or DT_END_ELLIPSIS;
  case AAlign of
    taRightJustify: F := F or DT_RIGHT;
    taCenter: F := F or DT_CENTER;
  end;
  LCLIntf.DrawText(Canvas.Handle, PChar(S), Length(S), R, F);
end;

{ TFlatButton }

procedure TFlatButton.SetStyle(V: TBtnStyle);
begin
  if FStyle = V then Exit;
  FStyle := V;
  Invalidate;
end;

procedure TFlatButton.TextChanged;
begin
  inherited TextChanged;
  Invalidate;
end;

procedure TFlatButton.EnabledChanged;
begin
  inherited EnabledChanged;
  Invalidate;
end;

procedure TFlatButton.Paint;
var
  G: TGdi;
  Fill, Ink: TColor;
begin
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := Color;
  Canvas.FillRect(ClientRect);
  Ink := clInk;
  Fill := clPanelHi;
  if FStyle = bsPrimary then
  begin
    Fill := clAccent;
    Ink := clOnAccent;
    if FHot then Fill := clAccentHi;
  end
  else if FHot then
    Fill := clLine;
  if (FStyle = bsQuiet) and not FHot then
  begin
    Fill := Color;
    Ink := clMuted;
  end;
  if not Enabled then
  begin
    Fill := clPanelHi;
    if FStyle = bsQuiet then Fill := Color;
    Ink := clMuted;
  end;
  G := TGdi.Create(Canvas.Handle);
  try
    G.RoundRect(S(2), S(2), Width - S(4), Height - S(4), S(8), Fill);
    if (FStyle = bsNormal) and Enabled then
      G.RoundFrame(S(2), S(2), Width - S(4), Height - S(4), S(8), clLine);
    if FRing then
      G.RoundFrame(0, 0, Width, Height, S(10), clInk, S(1) + 0.5);
  finally
    G.Free;
  end;
  SetFont(14, Ink, FStyle <> bsQuiet);
  Self.Write(Caption, S(8), (Height - Canvas.TextHeight('Àg')) div 2 + Ord(FDown), Width - S(16), taCenter);
end;

{ TToggle }

procedure TToggle.SetChecked(V: Boolean);
begin
  FChecked := V;
  Invalidate;
end;

procedure TToggle.Fire;
begin
  { OnClick, set by the window, flips the state }
  inherited Fire;
end;

procedure TToggle.Paint;
var
  G: TGdi;
  X, Y, W, H: Integer;
begin
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := Color;
  Canvas.FillRect(ClientRect);
  W := S(36);
  H := S(20);
  X := Width - W - S(3);
  Y := (Height - H) div 2;
  G := TGdi.Create(Canvas.Handle);
  try
    if FChecked then
    begin
      G.RoundRect(X, Y, W, H, H / 2, clAccent);
      G.Circle(X + W - H / 2, Y + H / 2, H / 2 - S(3), clOnAccent);
    end
    else
    begin
      G.RoundRect(X, Y, W, H, H / 2, clLine);
      G.Circle(X + H / 2, Y + H / 2, H / 2 - S(3), clMuted);
    end;
    if FRing then
      G.RoundFrame(X - S(3), Y - S(3), W + S(6), H + S(6), H / 2 + S(3), clInk, S(1) + 0.5);
  finally
    G.Free;
  end;
  if FHot then SetFont(13, clInk) else SetFont(13, clMuted);
  Self.Write(Caption, 0, (Height - Canvas.TextHeight('Àg')) div 2, X - S(10), taRightJustify);
end;

{ TModelRow }

function TModelRow.ActionRect: TRect;
begin
  Result := Rect(Width - S(18) - S(96), (Height - S(36)) div 2, Width - S(18), (Height + S(36)) div 2);
end;

procedure TModelRow.SetLocked(V: Boolean);
begin
  if FLocked = V then Exit;
  FLocked := V;
  Invalidate;
end;

procedure TModelRow.Fire;
begin
  if Usable and not InUse and not FLocked then inherited Fire;
end;

procedure TModelRow.MouseMove(Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseMove(Shift, X, Y);
  if Usable and not InUse and not FLocked then
    Cursor := crHandPoint
  else
    Cursor := crDefault;
end;

procedure TModelRow.Paint;
var
  G: TGdi;
  A: TRect;
  Active: Boolean;
  Pad, SpeedX, SpeedW, TextW, BarY: Integer;
  Ink, Fill: TColor;
  V: string;
begin
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := Color;
  Canvas.FillRect(ClientRect);
  Active := Usable and not InUse and not FLocked;
  Pad := S(20);
  A := ActionRect;
  SpeedW := S(120);
  SpeedX := A.Left - S(28) - SpeedW;
  if Speed <= 0 then
    TextW := A.Left - S(20) - Pad
  else
    TextW := SpeedX - S(24) - Pad;
  BarY := S(60);

  G := TGdi.Create(Canvas.Handle);
  try
    Fill := clPanel;
    if Active and FHot then Fill := clPanelHi;
    G.RoundRect(0, 0, Width, Height, S(12), Fill);
    if FRing then
      G.RoundFrame(0, 0, Width, Height, S(12), clInk, S(1) + 0.5)
    else if InUse then
      G.RoundFrame(0, 0, Width, Height, S(12), clAccent, S(1) + 0.5);
    if Speed > 0 then
    begin
      G.RoundRect(SpeedX, BarY, SpeedW, S(4), S(2), clLine);
      if MaxSpeed > 0 then
        G.RoundRect(SpeedX, BarY, SpeedW * Speed / MaxSpeed, S(4), S(2), clAccent);
    end;
    if InUse then
      G.Circle(A.Left + S(16), Height / 2, S(4), clAccent)
    else if Usable then
    begin
      if Active and FHot then
        G.RoundRect(A.Left, A.Top, A.Right - A.Left, A.Bottom - A.Top, S(8), clAccent)
      else
      begin
        G.RoundRect(A.Left, A.Top, A.Right - A.Left, A.Bottom - A.Top, S(8), clPanelHi);
        G.RoundFrame(A.Left, A.Top, A.Right - A.Left, A.Bottom - A.Top, S(8), clLine);
      end;
    end;
  finally
    G.Free;
  end;

  Ink := clInk;
  if not Usable then Ink := clMuted;
  SetFont(16, Ink, True);
  Self.Write(Title, Pad, S(14), TextW);
  SetFont(13, clMuted);
  Self.Write(Detail, Pad, S(39), TextW);
  if Note <> '' then
  begin
    SetFont(12, clAmber);
    Self.Write(Note, Pad, S(61), TextW);
  end
  else
  begin
    SetFont(12, clMuted);
    Self.Write(Meta, Pad, S(61), TextW);
  end;

  if Speed > 0 then
  begin
    if Speed >= 10 then
      V := FormatFloat('0', Speed)
    else
      V := FormatFloat('0.0', Speed);
    SetFont(22, clInk, True);
    Self.Write(V, SpeedX, S(24), SpeedW);
    TextW := Canvas.TextWidth(V);
    SetFont(12, clMuted);
    Self.Write(T('tokens/s', 'token/s'), SpeedX + TextW + S(6), S(36), SpeedW - TextW - S(6));
  end;

  if InUse then
  begin
    SetFont(14, clAccent, True);
    if Running then V := T('In use', 'In uso') else V := T('Selected', 'Scelto');
    Self.Write(V, A.Left + S(28), (Height - Canvas.TextHeight('Àg')) div 2, S(70));
  end
  else if Usable then
  begin
    Ink := clInk;
    if Active and FHot then Ink := clOnAccent;
    if FLocked then Ink := clMuted;
    SetFont(14, Ink, True);
    Self.Write(T('Use', 'Usa'), A.Left, (Height - Canvas.TextHeight('Àg')) div 2 + Ord(FDown and Active),
      A.Right - A.Left, taCenter);
  end;
end;

{ THero }

constructor THero.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  TabStop := False;
  Cursor := crDefault;
  ControlStyle := ControlStyle + [csAcceptsControls];
end;

procedure THero.Paint;
var
  G: TGdi;
  C: TColor;
  W, SegW, TrackX, TrackW, X0, X1: Single;
begin
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := clBack;
  Canvas.FillRect(ClientRect);
  case Tone of
    toneOn: C := clAccent;
    toneBusy: C := clAmber;
    toneError: C := clRuby;
  else
    C := clMuted;
  end;
  W := Width;
  G := TGdi.Create(Canvas.Handle);
  try
    G.RoundRect(0, 0, W, Height, S(16), clPanel);
    G.Circle(S(30), S(33), S(9), C, 50);
    G.Circle(S(30), S(33), S(4) + 0.5, C);
    if Tone = toneBusy then
    begin
      TrackX := S(24);
      TrackW := W - S(48);
      G.RoundRect(TrackX, Height - S(18), TrackW, S(4), S(2), clLine);
      SegW := TrackW * 0.28;
      X0 := TrackX + (TrackW + SegW) * Phase - SegW;
      X1 := X0 + SegW;
      if X0 < TrackX then X0 := TrackX;
      if X1 > TrackX + TrackW then X1 := TrackX + TrackW;
      G.RoundRect(X0, Height - S(18), X1 - X0, S(4), S(2), clAmber);
    end;
  finally
    G.Free;
  end;
  SetFont(13, C, True);
  Self.Write(Eyebrow, S(48), S(24), Width - S(48) - RightSpace);
  SetFont(25, clInk, True);
  Self.Write(Title, S(24), S(46), Width - S(24) - RightSpace);
  SetFont(13, clMuted);
  Self.Write(Detail, S(24), S(84), Width - S(24) - RightSpace);
end;

{ TBrand }

constructor TBrand.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  TabStop := False;
  Cursor := crDefault;
end;

procedure TBrand.Paint;
var
  G: TGdi;
begin
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := clBack;
  Canvas.FillRect(ClientRect);
  G := TGdi.Create(Canvas.Handle);
  try
    G.Bird(0, S(2), S(44));
  finally
    G.Free;
  end;
  SetFont(22, clInk, True);
  Self.Write(T('Colibrì Models', 'Colibrì Modelli'), S(56), S(8), Width - S(56));
end;

end.
