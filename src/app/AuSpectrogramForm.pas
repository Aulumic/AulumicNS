unit AuSpectrogramForm;

{ ==============================================================================
  AulumicNS - AuSpectrogramForm
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The Spectrogram window (the Tools menus of the library tree and the
  playlist, for one track): one picture of the whole track, time from left to
  right, frequency from the bottom up to half the sample rate, the louder the
  lighter. Beside it the two axes and the scale of the colours, below it the
  time, frequency and level under the pointer. A larger window shows more
  detail. Nothing is judged or changed, and nothing is kept unless the picture
  is copied or saved (a right-click on it, or the keys).

  A dashed line marks the highest frequency a CD can hold, in the picture of a
  file that can hold more: a fact to compare with. No number says where the
  sound of a file stops: most music fades, and has no such place.

  Below the times is a row about clipping (AuSpectrogram says what that is): a
  strip with a mark at each place, close to the times so that a mark can be
  read against them, and below it a sentence with the number of places.
  A track without any has an empty strip, so the row has the same height for
  every track and shows that it was looked for. The line below the picture says
  more about a mark under the pointer. DSD files have no such row.

  The picture is made by AuSpectrogram.TSpectrogramThread, which keeps out of
  the way of playback; the window looks at it on a timer, so it fills from
  left to right. The thread is there only for the window: it is let go when
  the window closes or shows another track. One window: opened for another
  track it shows that one.
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Math, Controls, Forms, LCLType, Dialogs, LazUTF8,
  AuGfx, AuTheme, AuControls, AuForms, AuMenus, AuSpectrogram;

{ The spectrogram of a track (the path of a music file or a cue track) under
  the name ATitle, in a window that is not modal }
procedure ShowSpectrogram(AOwner: TComponent; const APath, ATitle: string);
{ at exit: the read stops, the window goes }
procedure CloseSpectrogramWindow;
{ the window that is open (nil: none) }
function SpectrogramWindow: TAuForm;
{ the window with a made-up track, not shown (screenshot mode); AWorking:
  the picture is half made }
function CreateSpectrogramDemo(AOwner: TComponent; AWorking: Boolean): TAuForm;
{ the name shown for a track: the file's name without its extension, a cue
  track's number and title }
function SpectrogramTitle(const APath, ATrackTitle: string): string;

{ The colour of a level: from nearly black over violet and orange to a light
  yellow, every step lighter than the one before - it reads without telling
  colours apart }
function SpectrogramColour(ALevel: Byte): TARGB;
{ The distance of the marks of an axis: seconds for ASeconds over APixels,
  kHz for AHz over APixels, with at least AMinPixels between two marks }
function SpectrogramTimeStep(ASeconds: Double; APixels, AMinPixels: Integer): Integer;
function SpectrogramKHzStep(AHz: Double; APixels, AMinPixels: Integer): Integer;
{ The place of the CD line, 0 .. 1 from the bottom of the picture, for a file
  shown up to half of ASampleRate; 0: no line, the file holds no more than a CD }
function SpectrogramCdLine(ASampleRate: Integer): Double;

{ for tests: what the window says (the picture's note, the line at the right
  of the name, the line below the picture) and the pointer at a place of the
  picture (0 .. 1 from the left and from the bottom) }
function SpectrogramNote(AForm: TAuForm): string;
function SpectrogramInfo(AForm: TAuForm): string;
function SpectrogramPointAt(AForm: TAuForm; AX, AY: Double): string;
{ for tests: the text about clipping ('' = it is not shown), the strip of the
  marks in the window's picture (empty: there is none) and the pointer at a
  place of that strip (0 .. 1 from the left) }
function SpectrogramClipText(AForm: TAuForm): string;
function SpectrogramClipStrip(AForm: TAuForm): TRect;
function SpectrogramPointAtClip(AForm: TAuForm; AX: Double): string;
{ the name proposed for a saved picture }
function SpectrogramFileName(const ATitle: string): string;
{ the picture that is copied and saved: the track's name, what the file is and
  the spectrogram with its axes, as large as in the window; nil while it is not
  complete. The caller frees it }
function SpectrogramPicture(AForm: TAuForm): TGfxBitmap;
{ how much of the picture is on the window, 0 .. 1 }
function SpectrogramShown(AForm: TAuForm): Double;
{ the menu of the picture, once it was asked for }
function SpectrogramMenu(AForm: TAuForm): TAuMenu;

implementation

uses
  AuIcons, AuAudioTypes, ALReaders, AuFileCheck, uAudioUtils, uOSUtils, uAppStrings, uSettingsManager;

const
  WIN_W = 900;
  WIN_H = 580;
  POLL_MS = 100;
  EXIT_WAIT_MS = 3000;
  SEP = '  ·  ';
  CD_RATE = 44100;
  CD_LABEL = 'CD';
  CD_LINE_INK = TARGB($96EBEEF5);       // on the picture, which is dark in both themes
  CD_LABEL_INK = TARGB($DCEBEEF5);
  POINT_HINT = 'Point at the picture to read a time, a frequency and its level.';
  NOTE_OPENING = 'Opening the file...';
  NOTE_BUSY = 'Waiting until the tags are saved...';
  NOTE_FAILED = 'This file could not be read.';
  CLIP_LOOKING = 'Looking for clipping...';
  CLIP_NONE = 'No clipping found';
  CLIP_ONE = 'Clipping in 1 place';
  CLIP_MANY = 'Clipping in %s places';
  CLIP_AT = 'Clipping at %s';
  CLIP_AT_PLACES = '%s places';
  MN_COPY = 'Copy picture';
  MN_SAVE = 'Save picture...';
  SAVE_TITLE = 'Save the spectrogram';
  SAVE_FILTER = 'PNG picture (*.png)|*.png';
  ERR_SAVE = 'The picture could not be saved as %s.';
  ERR_COPY = 'The picture could not be copied. Another program may be using the clipboard.';

type
  { TSpectrogramView: the picture with its axes and its scale }

  { a mark of the clipping strip, in pixels from its left end }
  TClipMark = record
    X1, X2: Integer;
  end;
  TClipMarks = array of TClipMark;

  TSpectrogramView = class(TAuControl)
  private
    FPic: TSpectrogram;       // not owned
    FBmp, FScale: TGfxBitmap; // FBmp: the picture at the size it is shown (never more than it has)
    FBmpDone: Integer;        // the columns of FBmp that are painted
    FNote: string;
    FAt: TPoint;
    FInside: Boolean;
    FClipText: string;        // the sentence of the clipping row
    FHot: TClipMark;          // the part of a mark under the pointer; X2 = 0: none
    FOnPoint: TNotifyEvent;
    function Plot: TRect;
    procedure MakeBitmap(AW, AH: Integer);
    procedure DrawCdLine(G: TGfx; const R: TRect);
    function HasClipRow: Boolean;
    function ClipStrip: TRect;
    function ClipMarks(const R: TRect): TClipMarks;
    function MarkUnderPointer: TClipMark;
    procedure DrawClips(G: TGfx; const R: TRect);
    procedure SetClipText(const V: string);
    procedure SetPic(V: TSpectrogram);
    procedure SetNote(const V: string);
    procedure PointTo(X, Y: Integer; AInside: Boolean);
  protected
    procedure DoPaint(G: TGfx); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseLeave; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    { columns came in: they are drawn }
    procedure Advance;
    { the place under the pointer, 0 .. 1 from the left and from the bottom;
      False: it is not on the picture }
    function PointerAt(out AX, AY: Double): Boolean;
    { the clipping under the pointer: its time in seconds and how many places
      its mark stands for; False: the pointer is at no mark }
    function ClipAt(out ASeconds: Double; out APlaces: Integer): Boolean;
    { the picture for elsewhere, without what the pointer lights up }
    procedure RenderPlain(G: TGfx);
    property ClipText: string read FClipText write SetClipText;
    property Pic: TSpectrogram read FPic write SetPic;
    { a text in place of the picture ('' = none) }
    property Note: string read FNote write SetNote;
    property OnPoint: TNotifyEvent read FOnPoint write FOnPoint;
  end;

  { TSpectrogramForm }

  TSpectrogramForm = class(TAuForm)
  private
    FName, FInfo, FPoint: TAuLabel;
    FView: TSpectrogramView;
    FTimer: TAuTimer;
    FThread: TSpectrogramThread;
    FDemo: TSpectrogram;
    FPath: string;
    FMenu: TAuMenu;
    procedure Layout;
    procedure StartRead;
    procedure Tick(Sender: TObject);
    procedure UpdateInfo;
    procedure ViewPoint(Sender: TObject);
    function Complete: Boolean;
    function Picture: TGfxBitmap;
    procedure ShowMenu(APos: TPoint);
    procedure ViewContext(Sender: TObject; MousePos: TPoint; var Handled: Boolean);
    procedure MnCopy(Sender: TObject);
    procedure MnSave(Sender: TObject);
    function PointText(AX, AY: Double): string;
  protected
    procedure Resize; override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    procedure DoClose(var CloseAction: TCloseAction); override;
  public
    constructor CreateWindow(AOwner: TComponent);
    destructor Destroy; override;
    procedure Load(const APath, ATitle: string);
  end;

var
  GForm: TSpectrogramForm = nil;
  GColours: array[Byte] of TARGB;
  GPowers: array[Byte] of Double;       // of a level, 1 = full scale
  GTablesMade: Boolean = False;

{ ---- the colours ---- }

procedure MakeTables;
const
  { from silence to full scale, the same distance apart }
  STOPS: array[0..5, 0..2] of Integer =
    ((8, 8, 28), (62, 18, 98), (150, 40, 110), (226, 88, 62), (250, 170, 60), (253, 238, 160));
var
  I, K, C: Integer;
  V, F: Double;
  P: array[0..2] of Integer;
begin
  if GTablesMade then Exit;
  for I := 0 to 255 do
  begin
    V := I / 255 * High(STOPS);
    K := Math.Min(Trunc(V), High(STOPS) - 1);
    F := V - K;
    for C := 0 to 2 do P[C] := Round(STOPS[K, C] + (STOPS[K + 1, C] - STOPS[K, C]) * F);
    GColours[I] := TARGB($FF000000) or TARGB(P[0]) shl 16 or TARGB(P[1]) shl 8 or TARGB(P[2]);
    if I = 0 then GPowers[I] := 0 else GPowers[I] := Power(10, SpectrogramLevelDb(I) / 10);
  end;
  GTablesMade := True;
end;

function SpectrogramColour(ALevel: Byte): TARGB;
begin
  MakeTables;
  Result := GColours[ALevel];
end;

{ ---- the axes ---- }

function StepOf(const ASteps: array of Integer; ALength: Double; APixels, AMinPixels: Integer): Integer;
var
  I: Integer;
begin
  Result := ASteps[High(ASteps)];
  if (ALength <= 0) or (APixels <= 0) then Exit;
  for I := 0 to High(ASteps) do
    if ASteps[I] / ALength * APixels >= AMinPixels then Exit(ASteps[I]);
  { longer than the list goes: whole multiples of its last step }
  Result := Result * Ceil(AMinPixels / (Result / ALength * APixels));
end;

function SpectrogramTimeStep(ASeconds: Double; APixels, AMinPixels: Integer): Integer;
begin
  Result := StepOf([1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 900, 1800, 3600], ASeconds, APixels, AMinPixels);
end;

function SpectrogramKHzStep(AHz: Double; APixels, AMinPixels: Integer): Integer;
begin
  Result := StepOf([1, 2, 5, 10, 20, 50, 100], AHz / 1000, APixels, AMinPixels);
end;

function SpectrogramCdLine(ASampleRate: Integer): Double;
begin
  if ASampleRate > CD_RATE then Result := CD_RATE / ASampleRate else Result := 0;
end;

{ ---- TSpectrogramView ---- }

constructor TSpectrogramView.Create(AOwner: TComponent);
var
  X, Y: Integer;
begin
  inherited Create(AOwner);
  MakeTables;
  FocusOnClick := False;
  { the scale of the colours, full scale at the top }
  FScale := TGfxBitmap.Create(4, 256);
  for Y := 0 to 255 do
    for X := 0 to 3 do FScale.Row(Y)[X] := GColours[255 - Y];
end;

destructor TSpectrogramView.Destroy;
begin
  FBmp.Free;
  FScale.Free;
  inherited Destroy;
end;

procedure TSpectrogramView.SetPic(V: TSpectrogram);
begin
  if V = FPic then Exit;
  FPic := V;
  FHot.X2 := 0;
  FBmpDone := 0;
  FreeAndNil(FBmp);
  Invalidate;
end;

procedure TSpectrogramView.SetNote(const V: string);
begin
  if V = FNote then Exit;
  FNote := V;
  Invalidate;
end;

function TSpectrogramView.Plot: TRect;
var
  Room: Integer;
begin
  Room := S(34);
  if HasClipRow then Room := S(30) + S(10) + S(4) + S(Round(18 * TextGrowth)) + S(15);
  Result := Rect(S(66), S(16), Math.Max(S(67), Width - S(82)), Math.Max(S(17), Height - Room));
end;

{ The picture at AW x AH pixels: a pixel that covers several columns or rows
  shows the mean of their powers. Only the columns that came in since the
  last call are painted; another size begins anew }
procedure TSpectrogramView.MakeBitmap(AW, AH: Integer);
var
  X, Y, C, C1, C2, R, L: Integer;
  R1, R2: array of Integer;
  Col: PByte;
  P: Double;
  D: PByte;
begin
  AW := Math.Min(AW, FPic.Cols);
  AH := Math.Min(AH, SPECTROGRAM_ROWS);
  if (FBmp <> nil) and ((FBmp.Width <> AW) or (FBmp.Height <> AH)) then FreeAndNil(FBmp);
  if FBmp = nil then
  begin
    FBmp := TGfxBitmap.Create(AW, AH);
    FBmpDone := 0;
  end;
  if FBmpDone >= AW then Exit;
  R1 := nil;
  R2 := nil;
  SetLength(R1, AH);
  SetLength(R2, AH);
  for Y := 0 to AH - 1 do
  begin
    R1[Y] := (AH - 1 - Y) * SPECTROGRAM_ROWS div AH;
    R2[Y] := Math.Max(R1[Y], (AH - Y) * SPECTROGRAM_ROWS div AH - 1);
  end;
  X := FBmpDone;
  while X < AW do
  begin
    C1 := X * FPic.Cols div AW;
    C2 := Math.Max(C1, (X + 1) * FPic.Cols div AW - 1);
    if C2 >= FPic.Filled then Break;
    D := FBmp.Bits + X * 4;
    for Y := 0 to AH - 1 do
    begin
      if (C1 = C2) and (R1[Y] = R2[Y]) then
        L := FPic.Column(C1)[R1[Y]]
      else
      begin
        P := 0;
        for C := C1 to C2 do
        begin
          Col := FPic.Column(C);
          for R := R1[Y] to R2[Y] do P := P + GPowers[Col[R]];
        end;
        P := P / ((C2 - C1 + 1) * (R2[Y] - R1[Y] + 1));
        if P > 1e-12 then L := SpectrogramDbLevel(10 * Log10(P)) else L := 0;
      end;
      PARGB(D)^ := GColours[L];
      Inc(D, FBmp.Stride);
    end;
    Inc(X);
  end;
  if X > FBmpDone then
  begin
    FBmpDone := X;
    FBmp.Changed;
  end;
end;

procedure TSpectrogramView.Advance;
begin
  if (FPic <> nil) and ((FBmp = nil) or (FBmpDone < FBmp.Width)) then Invalidate;
end;

{ as far as the picture is painted; its name comes with the last column }
procedure TSpectrogramView.DrawCdLine(G: TGfx; const R: TRect);
var
  Place: Double;
  X, Right_: Integer;
  Y, LY: Single;
begin
  Place := SpectrogramCdLine(FPic.SampleRate);
  if Place <= 0 then Exit;
  Y := Round(R.Bottom - Place * (R.Bottom - R.Top));
  Right_ := R.Left + Integer(Int64(R.Right - R.Left) * FBmpDone div FBmp.Width);
  X := R.Left;
  while X < Right_ do
  begin
    G.FillRect(X, Y, Math.Min(S(4), Right_ - X), SF(1), CD_LINE_INK);
    Inc(X, S(8));
  end;
  if FBmpDone < FBmp.Width then Exit;
  { above the line, or below it where the picture ends too soon }
  LY := Y - S(17);
  if LY < R.Top then LY := Y + S(2);
  G.Text(CD_LABEL, R.Right - S(60), LY, S(55), S(16), UIFont(11), CD_LABEL_INK, 2, 1);
end;

{ also for a track without clipping, so the picture keeps its height }
function TSpectrogramView.HasClipRow: Boolean;
begin
  Result := (FPic <> nil) and FPic.FormatKnown and (FPic.DsdRate = 0) and (FNote = '');
end;

{ right below the times }
function TSpectrogramView.ClipStrip: TRect;
begin
  Result := Rect(0, 0, 0, 0);
  if not HasClipRow then Exit;
  Result := Plot;
  Result.Top := Result.Bottom + S(30);
  Result.Bottom := Result.Top + S(10);
end;

{ as far as the picture is painted; two marks that touch are one }
function TSpectrogramView.ClipMarks(const R: TRect): TClipMarks;
var
  X, X1, W, C1, C2, Shown, Least, N: Integer;
begin
  Result := nil;
  if (FPic = nil) or (FPic.ClipPlaces = 0) or (FBmp = nil) then Exit;
  W := R.Right - R.Left;
  Shown := Integer(Int64(W) * FBmpDone div FBmp.Width);
  Least := Math.Max(2, S(1));
  N := 0;
  X1 := -1;
  for X := 0 to Shown do
  begin
    C1 := Integer(Int64(X) * FPic.Cols div W);
    C2 := Math.Max(C1, Integer(Int64(X + 1) * FPic.Cols div W) - 1);
    if (X < Shown) and FPic.ClipsIn(C1, C2) then
    begin
      if X1 < 0 then X1 := X;
    end
    else if X1 >= 0 then
    begin
      if N = Length(Result) then SetLength(Result, N * 2 + 16);
      X1 := Math.Min(X1, W - Least);
      Result[N].X1 := X1;
      Result[N].X2 := Math.Max(X1 + Least, X);
      Inc(N);
      X1 := -1;
    end;
  end;
  SetLength(Result, N);
end;

{ the nearest mark within reach; of a wide one the part around the pointer }
function TSpectrogramView.MarkUnderPointer: TClipMark;
var
  R: TRect;
  M: TClipMarks;
  I, X, Near_, D, Best: Integer;
begin
  Result.X1 := 0;
  Result.X2 := 0;
  R := ClipStrip;
  if not FInside or (R.Right <= R.Left) or (FAt.Y < R.Top - S(6)) or (FAt.Y >= R.Bottom + S(6)) then Exit;
  X := FAt.X - R.Left;
  Best := S(5) + 1;
  M := ClipMarks(R);
  for I := 0 to High(M) do
  begin
    Near_ := EnsureRange(X, M[I].X1, M[I].X2 - 1);
    D := Abs(X - Near_);
    if D >= Best then Continue;
    Best := D;
    Result.X1 := Math.Max(M[I].X1, Near_ - S(3));
    Result.X2 := Math.Min(M[I].X2, Near_ + S(3) + 1);
  end;
end;

function TSpectrogramView.ClipAt(out ASeconds: Double; out APlaces: Integer): Boolean;
var
  R: TRect;
  W, C, C2: Integer;
begin
  ASeconds := 0;
  APlaces := 0;
  R := ClipStrip;
  W := R.Right - R.Left;
  Result := (FHot.X2 > 0) and (W > 0);
  if not Result then Exit;
  C := Integer(Int64(FHot.X1) * FPic.Cols div W);
  C2 := Math.Max(C, Integer(Int64(FHot.X2) * FPic.Cols div W) - 1);
  APlaces := FPic.PlacesIn(C, C2);
  Result := APlaces > 0;
  if not Result then Exit;
  while not FPic.ClipsIn(C, C) do Inc(C);
  ASeconds := (C + 0.5) / FPic.Cols * FPic.Seconds;
end;

procedure TSpectrogramView.SetClipText(const V: string);
begin
  if V = FClipText then Exit;
  FClipText := V;
  Invalidate;
end;

procedure TSpectrogramView.DrawClips(G: TGfx; const R: TRect);
var
  M: TClipMarks;
  I: Integer;
begin
  G.Text(FClipText, R.Left, R.Bottom + S(4), R.Right - R.Left, S(Round(18 * TextGrowth)), UIFont(12.5, True),
    clText, 0, 1);
  G.FillRect(R.Left, R.Top, R.Right - R.Left, R.Bottom - R.Top, Blend(EffBack, clText, 0.18));
  M := ClipMarks(R);
  for I := 0 to High(M) do
    G.FillRect(R.Left + M[I].X1, R.Top, M[I].X2 - M[I].X1, R.Bottom - R.Top, clText);
  if FHot.X2 > 0 then
    G.FillRect(R.Left + FHot.X1, R.Top - S(3), FHot.X2 - FHot.X1, R.Bottom - R.Top + S(6), clText);
end;

procedure TSpectrogramView.RenderPlain(G: TGfx);
var
  Hot: TClipMark;
begin
  Hot := FHot;
  FHot.X2 := 0;
  try
    RenderTo(G);
  finally
    FHot := Hot;
  end;
end;

procedure TSpectrogramView.DoPaint(G: TGfx);
const
  DB_STEPS: array[0..1] of Integer = (20, 40);
var
  R: TRect;
  PW, PH, I, Step, Last: Integer;
  X, Y: Single;
  F: TGfxFont;
  Ink, Tick: TARGB;
  Half: Double;
begin
  G.FillRect(0, 0, Width, Height, EffBack);
  G.FillRound(0, 0, Width, Height, S(8), Blend(EffBack, clText, 0.045));
  if FNote <> '' then
  begin
    G.Text(FNote, S(20), 0, Width - S(40), Height, UIFont(13), clTextDim, 1, 1);
    Exit;
  end;
  if (FPic = nil) or not FPic.FormatKnown then Exit;
  R := Plot;
  PW := R.Right - R.Left;
  PH := R.Bottom - R.Top;
  F := UIFont(11);
  Ink := clTextDim;
  Tick := Blend(EffBack, clText, 0.30);

  { what is not read yet is the window's own background }
  G.FillRect(R.Left, R.Top, PW, PH, EffBack);
  MakeBitmap(PW, PH);
  G.DrawBitmap(FBmp, R.Left, R.Top, PW, PH);
  DrawCdLine(G, R);
  if HasClipRow then DrawClips(G, ClipStrip);

  { frequency: half the sample rate at the top, below it whole steps that
    keep clear of it }
  Half := FPic.SampleRate / 2;
  G.Text(FormatRateKHz(Round(Half)), 0, R.Top - S(8), R.Left - S(9), S(16), F, Ink, 2, 1);
  G.FillRect(R.Left - S(5), R.Top, S(4), SF(1), Tick);
  Step := SpectrogramKHzStep(Half, PH, S(30));
  I := 0;
  while I * 1000 < Half do
  begin
    Y := R.Bottom - I * 1000 / Half * PH;
    if Y - R.Top >= S(18) then
    begin
      G.Text(IntToStr(I), 0, Y - S(8), R.Left - S(9), S(16), F, Ink, 2, 1);
      G.FillRect(R.Left - S(5), Math.Min(Y, R.Bottom - SF(1)), S(4), SF(1), Tick);
    end;
    Inc(I, Step);
  end;

  { time }
  if FPic.Seconds > 0 then
  begin
    Step := SpectrogramTimeStep(FPic.Seconds, PW, S(70));
    I := 0;
    while I <= FPic.Seconds do
    begin
      X := R.Left + I / FPic.Seconds * PW;
      if X > R.Right - SF(1) then X := R.Right - SF(1);
      G.FillRect(X, R.Bottom + S(1), SF(1), S(4), Tick);
      { the times stand between the picture and the clipping strip, and count for both }
      if HasClipRow then G.FillRect(X, R.Bottom + S(25), SF(1), S(4), Tick);
      G.Text(FileCheckTime(I), X - S(32), R.Bottom + S(7), S(64), S(16), F, Ink, 1, 1);
      Inc(I, Step);
    end;
  end;

  { the scale of the colours }
  X := R.Right + S(16);
  G.DrawBitmap(FScale, X, R.Top, S(10), PH);
  Step := DB_STEPS[Ord(PH < S(200))];
  Last := -SPECTROGRAM_FLOOR_DB;
  I := 0;
  while I <= Last do
  begin
    Y := R.Top + I / Last * PH;
    if I = 0 then G.Text('0 dB', X + S(16), Y - S(8), S(48), S(16), F, Ink, 0, 1)
    else G.Text(IntToStr(-I), X + S(16), Y - S(8), S(48), S(16), F, Ink, 0, 1);
    Inc(I, Step);
  end;
end;

function TSpectrogramView.PointerAt(out AX, AY: Double): Boolean;
var
  R: TRect;
begin
  AX := 0;
  AY := 0;
  R := Plot;
  Result := FInside and (FPic <> nil) and FPic.FormatKnown and (FNote = '') and
    (FAt.X >= R.Left) and (FAt.X < R.Right) and (FAt.Y >= R.Top) and (FAt.Y < R.Bottom);
  if not Result then Exit;
  { the middle of the pixel }
  AX := (FAt.X - R.Left + 0.5) / (R.Right - R.Left);
  AY := (R.Bottom - FAt.Y - 0.5) / (R.Bottom - R.Top);
end;

procedure TSpectrogramView.PointTo(X, Y: Integer; AInside: Boolean);
var
  PX, PY: Double;
  M: TClipMark;
begin
  FAt := Point(X, Y);
  FInside := AInside;
  if PointerAt(PX, PY) then Cursor := crCross else Cursor := crDefault;
  M := MarkUnderPointer;
  if (M.X1 <> FHot.X1) or (M.X2 <> FHot.X2) then
  begin
    FHot := M;
    Invalidate;
  end;
  if Assigned(FOnPoint) then FOnPoint(Self);
end;

procedure TSpectrogramView.MouseMove(Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseMove(Shift, X, Y);
  PointTo(X, Y, True);
end;

{ a finger that taps }
procedure TSpectrogramView.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseDown(Button, Shift, X, Y);
  PointTo(X, Y, True);
end;

procedure TSpectrogramView.MouseLeave;
begin
  inherited MouseLeave;
  PointTo(-1, -1, False);
end;

{ ---- the routines of the unit ---- }

procedure ShowSpectrogram(AOwner: TComponent; const APath, ATitle: string);
begin
  if APath = '' then Exit;
  if GForm = nil then GForm := TSpectrogramForm.CreateWindow(AOwner);
  GForm.Load(APath, ATitle);
  GForm.Show;
  if GForm.WindowState = wsMinimized then GForm.WindowState := wsNormal;
  GForm.BringToFront;
end;

procedure CloseSpectrogramWindow;
begin
  FreeAndNil(GForm);
  WaitForSpectrograms(EXIT_WAIT_MS);
end;

function SpectrogramWindow: TAuForm;
begin
  Result := GForm;
end;

function SpectrogramTitle(const APath, ATrackTitle: string): string;
begin
  if not IsCuePath(APath) then
    Result := ChangeFileExt(ExtractFileName(APath), '')
  else if ATrackTitle <> '' then
    Result := Format('%.2d - %s', [CueTrackNumber(APath), ATrackTitle])
  else
    Result := Format('%s (track %d)', [ChangeFileExt(ExtractFileName(CueRealFile(APath)), ''), CueTrackNumber(APath)]);
end;

{ a made-up track of four minutes at 24 / 96: a quiet beginning, a quieter
  part in the middle, an end that fades; the same picture at every run }
function CreateSpectrogramDemo(AOwner: TComponent; AWorking: Boolean): TAuForm;
const
  CLIPS: array[0..18] of Integer = (411, 418, 587, 604, 622, 798, 806, 841, 1266, 1402, 1409, 1451, 1530,
    1688, 1697, 1742, 1810, 1822, 1874);
var
  F: TSpectrogramForm;
  P: TSpectrogram;
  L: array of Byte;
  C, R, Last: Integer;
  Seed: Int64;
  T, Hz, E, V: Double;

  function Noise: Double;
  begin
    Seed := Seed * 16807 mod 2147483647;
    Result := Seed / 2147483647 - 0.5;
  end;

begin
  F := TSpectrogramForm.CreateWindow(AOwner);
  P := TSpectrogram.Create('C:\Music\04 - Low Tide.flac');
  F.FDemo := P;
  F.FPath := P.FileName;
  F.FName.Caption := SpectrogramTitle(P.FileName, '');
  P.SetFormat(96000, 24, 2, 242);
  L := nil;
  SetLength(L, SPECTROGRAM_ROWS);
  Seed := 11;
  Last := P.Cols - 1;
  if AWorking then Last := P.Cols * 45 div 100;
  for C := 0 to Last do
  begin
    T := C / P.Cols;
    if T < 0.06 then E := 0.55
    else if (T > 0.42) and (T < 0.55) then E := 0.70
    else if T > 0.94 then E := 0.70 * (1 - T) / 0.06
    else E := 1;
    E := E * (0.84 + 0.16 * Exp(-(C mod 23) / 9));
    for R := 0 to SPECTROGRAM_ROWS - 1 do
    begin
      Hz := (R + 1) / SPECTROGRAM_ROWS * 48;
      V := (0.95 - Power(Hz / 52, 0.55) * 0.98) * E + Noise * 0.10 * E;
      { a few notes in the lower part }
      if (Hz < 9) and (R mod (11 + (C div 128) mod 7) = 0) then V := V + 0.12 * E;
      L[R] := Round(255 * Math.Max(0.0, Math.Min(1.0, V)));
    end;
    P.PutColumn(C, L);
  end;
  { loud passages that clip }
  for C := 0 to High(CLIPS) do
    if CLIPS[C] <= Last then P.PutClip(CLIPS[C], 1);
  if not AWorking then P.Finish;
  F.FView.Pic := P;
  F.UpdateInfo;
  if not AWorking then F.FPoint.Caption := F.PointText(84.5 / 242, 12.4 / 48);
  Result := F;
end;

function SpectrogramNote(AForm: TAuForm): string;
begin
  if AForm is TSpectrogramForm then Result := TSpectrogramForm(AForm).FView.Note else Result := '';
end;

function SpectrogramInfo(AForm: TAuForm): string;
begin
  if AForm is TSpectrogramForm then Result := TSpectrogramForm(AForm).FInfo.Caption else Result := '';
end;

function SpectrogramPointAt(AForm: TAuForm; AX, AY: Double): string;
var
  V: TSpectrogramView;
  R: TRect;
begin
  Result := '';
  if not (AForm is TSpectrogramForm) then Exit;
  V := TSpectrogramForm(AForm).FView;
  R := V.Plot;
  V.PointTo(R.Left + Floor(AX * (R.Right - R.Left)), R.Bottom - 1 - Floor(AY * (R.Bottom - R.Top)), True);
  Result := TSpectrogramForm(AForm).FPoint.Caption;
end;

function SpectrogramClipText(AForm: TAuForm): string;
begin
  if AForm is TSpectrogramForm then Result := TSpectrogramForm(AForm).FView.ClipText else Result := '';
end;

function SpectrogramClipStrip(AForm: TAuForm): TRect;
begin
  Result := Rect(0, 0, 0, 0);
  if not (AForm is TSpectrogramForm) then Exit;
  Result := TSpectrogramForm(AForm).FView.ClipStrip;
  if Result.Right > Result.Left then
    Result.Offset(TSpectrogramForm(AForm).FView.Left, TSpectrogramForm(AForm).FView.Top);
end;

function SpectrogramPointAtClip(AForm: TAuForm; AX: Double): string;
var
  V: TSpectrogramView;
  R: TRect;
begin
  Result := '';
  if not (AForm is TSpectrogramForm) then Exit;
  V := TSpectrogramForm(AForm).FView;
  R := V.ClipStrip;
  V.PointTo(R.Left + Floor(AX * (R.Right - R.Left)), (R.Top + R.Bottom) div 2, True);
  Result := TSpectrogramForm(AForm).FPoint.Caption;
end;

function SpectrogramFileName(const ATitle: string): string;
var
  I: Integer;
begin
  Result := UTF8Copy(Trim(ATitle), 1, 120);
  for I := 1 to Length(Result) do
    if (Result[I] < ' ') or (Result[I] in ['\', '/', ':', '*', '?', '"', '<', '>', '|']) then Result[I] := '_';
  Result := TrimRight(Result) + ' (spectrogram).png';
end;

function SpectrogramPicture(AForm: TAuForm): TGfxBitmap;
begin
  if AForm is TSpectrogramForm then Result := TSpectrogramForm(AForm).Picture else Result := nil;
end;

function SpectrogramShown(AForm: TAuForm): Double;
var
  V: TSpectrogramView;
begin
  Result := 0;
  if not (AForm is TSpectrogramForm) then Exit;
  V := TSpectrogramForm(AForm).FView;
  if V.FBmp <> nil then Result := V.FBmpDone / V.FBmp.Width;
end;

function SpectrogramMenu(AForm: TAuForm): TAuMenu;
begin
  if AForm is TSpectrogramForm then Result := TSpectrogramForm(AForm).FMenu else Result := nil;
end;

{ ---- TSpectrogramForm ---- }

constructor TSpectrogramForm.CreateWindow(AOwner: TComponent);
var
  W, H: Integer;
begin
  ToolWindowSize(WIN_W, WIN_H, W, H);
  CreateAu(AOwner, 'Spectrogram', W, H);
  HelpKeyword := 'Spectrogram';
  BorderStyle := bsSizeable;
  BorderIcons := [biSystemMenu, biMinimize, biMaximize];
  Constraints.MinWidth := S(520);
  Constraints.MinHeight := S(380);
  RememberToolWindow(Self, twSpectrogram);
  FName := AddLabel(Self, '', 24, 12, 400, False);
  FName.FontSize := 14;
  FName.Bold := True;
  FInfo := AddLabel(Self, '', 24, 12, 300);
  FInfo.HAlign := 2;
  FView := TSpectrogramView.Create(Self);
  FView.Parent := Body;
  FView.OnPoint := @ViewPoint;
  FView.OnContextPopup := @ViewContext;
  FPoint := AddLabel(Self, POINT_HINT, 24, 0, 600);
  FTimer := TAuTimer.Create(Self);
  FTimer.Enabled := False;
  FTimer.Interval := POLL_MS;
  FTimer.OnTimer := @Tick;
  Layout;
end;

destructor TSpectrogramForm.Destroy;
begin
  if FTimer <> nil then FTimer.Enabled := False;
  if FView <> nil then FView.Pic := nil;
  { the read ends within one block of the file; nobody waits for it }
  RetireSpectrogram(FThread);
  FDemo.Free;
  FMenu.Free;
  if GForm = Self then GForm := nil;
  inherited Destroy;
end;

procedure TSpectrogramForm.DoClose(var CloseAction: TCloseAction);
begin
  inherited DoClose(CloseAction);
  if GForm = Self then GForm := nil;
  CloseAction := caFree;
end;

procedure TSpectrogramForm.Layout;
var
  W, H, IW: Integer;
begin
  if FPoint = nil then Exit;
  UseDpiOf(Self);
  W := ClientWidth;
  H := BodyHeight;
  IW := S(260);
  FName.SetBounds(S(24), S(10), W - S(48) - IW - S(12), S(26));
  FInfo.SetBounds(W - S(24) - IW, S(10), IW, S(26));
  FView.FHot.X2 := 0;
  FView.SetBounds(S(24), S(44), W - S(48), H - S(44) - S(44));
  FPoint.SetBounds(S(24), H - S(35), W - S(48), S(24));
end;

procedure TSpectrogramForm.Resize;
begin
  inherited Resize;
  Layout;
end;

procedure TSpectrogramForm.Load(const APath, ATitle: string);
begin
  { the track that is shown already }
  if (FThread <> nil) and SameText(APath, FPath) and (FThread.Picture.State in [sgWorking, sgDone]) then Exit;
  FPath := APath;
  FName.Caption := ATitle;
  FView.Pic := nil;
  RetireSpectrogram(FThread);
  StartRead;
end;

{ the thread for this track, or a wait until the tag writer is done with the file }
procedure TSpectrogramForm.StartRead;
begin
  if Assigned(SpectrogramFileBusy) and SpectrogramFileBusy(CueRealFile(FPath)) then
    FView.Note := NOTE_BUSY
  else
  begin
    FView.Note := NOTE_OPENING;
    FThread := TSpectrogramThread.Create(FPath);
    FView.Pic := FThread.Picture;
  end;
  UpdateInfo;
  ViewPoint(nil);
  FTimer.Enabled := True;
end;

procedure TSpectrogramForm.Tick(Sender: TObject);
var
  Ended: Boolean;
begin
  if FThread = nil then
  begin
    if FPath = '' then FTimer.Enabled := False
    else if not (Assigned(SpectrogramFileBusy) and SpectrogramFileBusy(CueRealFile(FPath))) then StartRead;
    Exit;
  end;
  { asked first: what the thread did before it ended is then all there }
  Ended := FThread.Finished;
  if FThread.Picture.FormatKnown then FView.Note := '';
  FView.Advance;
  UpdateInfo;
  ViewPoint(nil);
  if not Ended then Exit;
  case FThread.Picture.State of
    sgStopped:
      begin
        { it stepped aside for a tag save: done again once the file is free }
        FView.Pic := nil;
        FView.Note := NOTE_BUSY;
        RetireSpectrogram(FThread);
        UpdateInfo;
      end;
    sgFailed:
      begin
        FView.Note := NOTE_FAILED;
        FTimer.Enabled := False;
      end;
  else
    FTimer.Enabled := False;
  end;
end;

{ at the right of the name: how far it is, then what the file is }
procedure TSpectrogramForm.UpdateInfo;
var
  P: TSpectrogram;
  T: string;
begin
  P := FView.Pic;
  T := '';
  if (P <> nil) and P.FormatKnown and (P.State <> sgFailed) then
  begin
    if P.State = sgWorking then
      T := Format('%d %%', [P.Filled * 100 div P.Cols])
    else
    begin
      T := FormatNameOf(CueRealFile(P.FileName)) + SEP;
      if P.DsdRate > 0 then T := T + DsdRateName(P.DsdRate)
      else
      begin
        if P.Bits > 0 then T := T + Format('%d bit / ', [P.Bits])
        else if P.Kbps > 0 then T := T + Format('%d kbps / ', [P.Kbps]);
        T := T + FormatRateKHz(P.SampleRate);
      end;
      T := T + SEP;
      case P.Channels of
        1: T := T + 'mono';
        2: T := T + 'stereo';
      else
        T := T + ChannelLayoutName(P.Channels);
      end;
    end;
  end;
  FInfo.Caption := T;
  { counted to the end of the track; in DSD nothing is looked for }
  T := '';
  if (P <> nil) and P.FormatKnown and (P.DsdRate = 0) then
    if P.State = sgWorking then T := CLIP_LOOKING
    else if P.State = sgDone then
      case P.ClipPlaces of
        0: T := CLIP_NONE;
        1: T := CLIP_ONE;
      else
        T := Format(CLIP_MANY, [FormatFloat('#,##0', P.ClipPlaces)]);
      end;
  FView.ClipText := T;
end;

{ the point AX, AY of the picture (0 .. 1 from the left and from the bottom)
  as its time, frequency and level }
function TSpectrogramForm.PointText(AX, AY: Double): string;
var
  P: TSpectrogram;
  C, R: Integer;
  L: Byte;
begin
  P := FView.Pic;
  C := Math.Min(P.Cols - 1, Floor(AX * P.Cols));
  R := Math.Min(SPECTROGRAM_ROWS - 1, Floor(AY * SPECTROGRAM_ROWS));
  if C >= P.Filled then Exit(POINT_HINT);
  L := P.Level(C, R);
  Result := FileCheckTime(AX * P.Seconds) + SEP +
    { with a point, as the sample rates in this window }
    FormatFloat('0.0', AY * P.SampleRate / 2000, PointSettings) + ' kHz' + SEP;
  if L = 0 then Result := Result + Format('below %d dB', [SPECTROGRAM_FLOOR_DB])
  else Result := Result + Format('%d dB', [Round(SpectrogramLevelDb(L))]);
end;

procedure TSpectrogramForm.ViewPoint(Sender: TObject);
var
  X, Y: Double;
  T: string;
  N: Integer;
begin
  { a screenshot keeps the point it was made with, wherever the mouse is }
  if (FDemo <> nil) and Showing then Exit;
  if FView.PointerAt(X, Y) then FPoint.Caption := PointText(X, Y)
  else if FView.ClipAt(X, N) then
  begin
    T := Format(CLIP_AT, [FileCheckTime(X)]);
    if N > 1 then T := T + SEP + Format(CLIP_AT_PLACES, [FormatFloat('#,##0', N)]);
    FPoint.Caption := T;
  end
  else FPoint.Caption := POINT_HINT;
end;

{ ---- the picture for elsewhere ---- }

function TSpectrogramForm.Complete: Boolean;
begin
  Result := (FView.Pic <> nil) and (FView.Pic.State = sgDone) and (FView.Note = '');
end;

function TSpectrogramForm.Picture: TGfxBitmap;
var
  G: TGfx;
  C: TAuControl;
  Part, H: Integer;
  St: Cardinal;
begin
  Result := nil;
  if not Complete then Exit;
  UseDpiOf(Self);
  H := FView.Top + FView.Height + S(24);
  G := TGfx.CreateBitmap(ClientWidth, H);
  try
    G.FillRect(0, 0, ClientWidth, H, FormBack);
    for Part := 0 to 2 do
    begin
      case Part of
        0: C := FName;
        1: C := FInfo;
      else C := FView;
      end;
      St := G.Save;
      G.Translate(C.Left, C.Top);
      G.IntersectClipRect(0, 0, C.Width, C.Height);
      if C = FView then FView.RenderPlain(G) else C.RenderTo(G);
      G.Restore(St);
    end;
    Result := G.ToBitmap;
  finally
    G.Free;
  end;
end;

procedure TSpectrogramForm.ShowMenu(APos: TPoint);
begin
  FreeAndNil(FMenu);
  FMenu := TAuMenu.Create;
  FMenu.Add(MN_COPY, @MnCopy, icCopy, 'Ctrl+C').Enabled := Complete;
  FMenu.Add(MN_SAVE, @MnSave, icExport, 'Ctrl+S').Enabled := Complete;
  FMenu.Popup(APos.X, APos.Y);
end;

procedure TSpectrogramForm.ViewContext(Sender: TObject; MousePos: TPoint; var Handled: Boolean);
begin
  Handled := True;
  ShowMenu(Mouse.CursorPos);
end;

{ nothing in this window takes the keyboard: the keys come here }
procedure TSpectrogramForm.KeyDown(var Key: Word; Shift: TShiftState);
var
  K: Word;
begin
  K := Key;
  if (Shift = [ssCtrl]) and ((K = Ord('C')) or (K = Ord('S'))) then
  begin
    Key := 0;
    if K = Ord('C') then MnCopy(nil) else MnSave(nil);
    Exit;
  end;
  if ((K = VK_APPS) and (Shift = [])) or ((K = VK_F10) and (Shift = [ssShift])) then
  begin
    Key := 0;
    ShowMenu(FView.ClientToScreen(FView.Plot.TopLeft));
    Exit;
  end;
  inherited KeyDown(Key, Shift);
end;

procedure TSpectrogramForm.MnCopy(Sender: TObject);
var
  B: TGfxBitmap;
begin
  B := Picture;
  if B = nil then Exit;
  try
    if not CopyBitmapToClipboard(B, Handle) then AuMessage(ERR_COPY, amError, abOK, TITLE_ERROR);
  finally
    B.Free;
  end;
end;

procedure TSpectrogramForm.MnSave(Sender: TObject);
var
  B: TGfxBitmap;
  D: TSaveDialog;
begin
  { taken first: the picture asked for, whatever the window shows later }
  B := Picture;
  if B = nil then Exit;
  D := TSaveDialog.Create(Self);
  try
    D.Title := SAVE_TITLE;
    D.Filter := SAVE_FILTER;
    D.DefaultExt := 'png';
    D.FileName := SpectrogramFileName(FName.Caption);
    D.Options := D.Options + [ofOverwritePrompt, ofPathMustExist, ofEnableSizing];
    if D.Execute and not SaveBitmapPng(B, D.FileName) then
      AuMessage(Format(ERR_SAVE, [D.FileName]), amError, abOK, TITLE_ERROR);
  finally
    D.Free;
    B.Free;
  end;
end;

end.
