unit uGdi;

{ Anti-aliased drawing through GDI+, which is part of Windows:
  no extra Lazarus package is needed. }

{$mode objfpc}{$H+}

interface

uses
  Windows, Graphics;

type
  { GDI+ canvas, valid for the duration of one Paint }
  TGdi = class
  private
    FG: Pointer;
    function MakeBrush(AColor: TColor; Alpha: Byte): Pointer;
    function RoundPath(X, Y, W, H, R: Single): Pointer;
  public
    constructor Create(ADC: HDC);
    destructor Destroy; override;
    procedure RoundRect(X, Y, W, H, R: Single; Fill: TColor; Alpha: Byte = 255);
    procedure RoundFrame(X, Y, W, H, R: Single; Line: TColor; Width: Single = 1);
    procedure Circle(CX, CY, R: Single; Fill: TColor; Alpha: Byte = 255);
    { The hummingbird, drawn in a square of side Size }
    procedure Bird(X, Y, Size: Single);
  end;

implementation

const
  GDIP = 'gdiplus.dll';
  UNIT_PIXEL = 2;
  SMOOTH_AA = 4;
  PIXEL_HALF = 4;

type
  TStartupInput = record
    Version: UINT32;
    DebugCallback: Pointer;
    SuppressThread, SuppressCodecs: BOOL;
  end;

function GdiplusStartup(out Token: ULONG_PTR; const Input: TStartupInput; Output: Pointer): Integer; stdcall; external GDIP;
procedure GdiplusShutdown(Token: ULONG_PTR); stdcall; external GDIP;
function GdipCreateFromHDC(DC: HDC; out G: Pointer): Integer; stdcall; external GDIP;
function GdipDeleteGraphics(G: Pointer): Integer; stdcall; external GDIP;
function GdipSetSmoothingMode(G: Pointer; Mode: Integer): Integer; stdcall; external GDIP;
function GdipSetPixelOffsetMode(G: Pointer; Mode: Integer): Integer; stdcall; external GDIP;
function GdipCreateSolidFill(Color: UINT32; out B: Pointer): Integer; stdcall; external GDIP;
function GdipDeleteBrush(B: Pointer): Integer; stdcall; external GDIP;
function GdipCreatePen1(Color: UINT32; Width: Single; AUnit: Integer; out P: Pointer): Integer; stdcall; external GDIP;
function GdipDeletePen(P: Pointer): Integer; stdcall; external GDIP;
function GdipCreatePath(Mode: Integer; out P: Pointer): Integer; stdcall; external GDIP;
function GdipDeletePath(P: Pointer): Integer; stdcall; external GDIP;
function GdipAddPathArc(P: Pointer; X, Y, W, H, Start, Sweep: Single): Integer; stdcall; external GDIP;
function GdipAddPathBezier(P: Pointer; X1, Y1, X2, Y2, X3, Y3, X4, Y4: Single): Integer; stdcall; external GDIP;
function GdipAddPathLine(P: Pointer; X1, Y1, X2, Y2: Single): Integer; stdcall; external GDIP;
function GdipClosePathFigure(P: Pointer): Integer; stdcall; external GDIP;
function GdipFillPath(G, B, P: Pointer): Integer; stdcall; external GDIP;
function GdipDrawPath(G, Pen, P: Pointer): Integer; stdcall; external GDIP;
function GdipFillEllipse(G, B: Pointer; X, Y, W, H: Single): Integer; stdcall; external GDIP;

var
  GToken: ULONG_PTR = 0;
  GInput: TStartupInput;

function ARGB(AColor: TColor; Alpha: Byte): UINT32;
var
  C: LongInt;
begin
  C := ColorToRGB(AColor);
  Result := (UINT32(Alpha) shl 24) or (UINT32(Red(C)) shl 16) or
    (UINT32(Green(C)) shl 8) or UINT32(Blue(C));
end;

constructor TGdi.Create(ADC: HDC);
begin
  inherited Create;
  GdipCreateFromHDC(ADC, FG);
  GdipSetSmoothingMode(FG, SMOOTH_AA);
  GdipSetPixelOffsetMode(FG, PIXEL_HALF);
end;

destructor TGdi.Destroy;
begin
  GdipDeleteGraphics(FG);
  inherited Destroy;
end;

function TGdi.MakeBrush(AColor: TColor; Alpha: Byte): Pointer;
begin
  GdipCreateSolidFill(ARGB(AColor, Alpha), Result);
end;

function TGdi.RoundPath(X, Y, W, H, R: Single): Pointer;
var
  D: Single;
begin
  if R > H / 2 then R := H / 2;
  if R > W / 2 then R := W / 2;
  D := R * 2;
  GdipCreatePath(0, Result);
  if D < 0.5 then
  begin
    GdipAddPathLine(Result, X, Y, X + W, Y);
    GdipAddPathLine(Result, X + W, Y + H, X, Y + H);
  end
  else
  begin
    GdipAddPathArc(Result, X, Y, D, D, 180, 90);
    GdipAddPathArc(Result, X + W - D, Y, D, D, 270, 90);
    GdipAddPathArc(Result, X + W - D, Y + H - D, D, D, 0, 90);
    GdipAddPathArc(Result, X, Y + H - D, D, D, 90, 90);
  end;
  GdipClosePathFigure(Result);
end;

procedure TGdi.RoundRect(X, Y, W, H, R: Single; Fill: TColor; Alpha: Byte);
var
  P, B: Pointer;
begin
  if (W <= 0) or (H <= 0) then Exit;
  P := RoundPath(X, Y, W, H, R);
  B := MakeBrush(Fill, Alpha);
  GdipFillPath(FG, B, P);
  GdipDeleteBrush(B);
  GdipDeletePath(P);
end;

procedure TGdi.RoundFrame(X, Y, W, H, R: Single; Line: TColor; Width: Single);
var
  P, Pen: Pointer;
begin
  P := RoundPath(X + Width / 2, Y + Width / 2, W - Width, H - Width, R);
  GdipCreatePen1(ARGB(Line, 255), Width, UNIT_PIXEL, Pen);
  GdipDrawPath(FG, Pen, P);
  GdipDeletePen(Pen);
  GdipDeletePath(P);
end;

procedure TGdi.Circle(CX, CY, R: Single; Fill: TColor; Alpha: Byte);
var
  B: Pointer;
begin
  B := MakeBrush(Fill, Alpha);
  GdipFillEllipse(FG, B, CX - R, CY - R, R * 2, R * 2);
  GdipDeleteBrush(B);
end;

procedure TGdi.Bird(X, Y, Size: Single);
var
  K: Single;

  procedure Shape(const P: array of Single; Fill: TColor);
  { A first point, then groups of three: each group is a Bézier curve }
  var
    Path, B: Pointer;
    I: Integer;
    PX, PY: Single;
  begin
    GdipCreatePath(0, Path);
    PX := P[0];
    PY := P[1];
    I := 2;
    while I + 5 <= High(P) do
    begin
      GdipAddPathBezier(Path, X + PX * K, Y + PY * K,
        X + P[I] * K, Y + P[I + 1] * K, X + P[I + 2] * K, Y + P[I + 3] * K,
        X + P[I + 4] * K, Y + P[I + 5] * K);
      PX := P[I + 4];
      PY := P[I + 5];
      Inc(I, 6);
    end;
    GdipClosePathFigure(Path);
    B := MakeBrush(Fill, 255);
    GdipFillPath(FG, B, Path);
    GdipDeleteBrush(B);
    GdipDeletePath(Path);
  end;

begin
  K := Size / 100;
  { far wing }
  Shape([57, 32, 56, 18, 48, 6, 34, 1, 34, 16, 40, 30, 50, 40, 53, 38, 56, 35, 57, 32], RGBToColor($1D, $7A, $62));
  { body, tail and beak }
  Shape([98, 27, 88, 27, 78, 28, 69, 29, 65, 21, 54, 21, 50, 30, 45, 41, 44, 53, 36, 65,
    31, 73, 24, 81, 13, 92, 28, 89, 41, 83, 51, 73, 63, 61, 70, 48, 70, 34,
    79, 32, 89, 29, 98, 27], RGBToColor($35, $C4, $93));
  { ruby throat }
  Shape([70, 33, 65, 39, 58, 43, 51, 43, 55, 52, 64, 53, 68, 46, 70, 42, 70, 38, 70, 33], RGBToColor($E5, $4B, $6B));
  { near wing }
  Shape([51, 41, 42, 24, 25, 14, 3, 13, 8, 32, 22, 49, 43, 58, 48, 54, 51, 48, 51, 41], RGBToColor($8F, $E8, $C8));
  Circle(X + 61 * K, Y + 30 * K, 2.4 * K, RGBToColor($0B, $16, $14));
end;

initialization
  FillChar(GInput, SizeOf(GInput), 0);
  GInput.Version := 1;
  GdiplusStartup(GToken, GInput, nil);

finalization
  GdiplusShutdown(GToken);

end.
