unit uMediaControls;

{ ==============================================================================
  AulumicNS - uMediaControls
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The media controls of Windows (SystemMediaTransportControls, a part of
  Windows 10 and 11): the media keys of a keyboard and the buttons of a headset
  reach the program whichever window is in front, and Windows shows the playing
  track with its cover and buttons.

  Windows takes part from the first track that plays (Show with APlaying): a
  program that is only open leaves the keys to other players. Which of several
  players gets a key is the choice of Windows.

  Windows calls the handler on a thread of its own. It only posts a message to a
  hidden window of this unit, so OnButton comes on the main thread. A key
  pressed while a window of the program is in front arrives there as a normal
  key too: while Active is True, the windows leave the media keys alone.
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Windows, Messages, Classes, SysUtils;

type
  TMediaButton = (mbPlay, mbPause, mbStop, mbNext, mbPrevious);
  TMediaButtonEvent = procedure(AButton: TMediaButton) of object;
  TMediaState = (msStopped, msPaused, msPlaying);

  { TMediaControls }

  TMediaControls = class
  private
    FWnd: HWND;
    FControls, FUpdater, FMusic, FMusic2, FHandler: IUnknown;
    FToken: Int64;
    FActive, FFailed: Boolean;
    FError: string;
    FState: TMediaState;
    FTitle, FArtist, FAlbum: string;
    FCover: TBytes;
    FOnButton: TMediaButtonEvent;
    procedure WindowMessage(var Msg: TMessage);
    procedure Open;
    procedure Close;
    procedure SetCover(const ACover: TBytes);
  public
    destructor Destroy; override;
    { What plays, for Windows to show. AHasTrack False (stopped): the last track
      stays. Nothing happens before the first call with msPlaying. }
    procedure Show(AState: TMediaState; AHasTrack: Boolean; const ATitle, AArtist, AAlbum: string;
      const ACover: TBytes);
    { what Windows holds, read back from it (tests) }
    function ShownState: Integer;
    function ShownTitle: string;
    function ShownArtist: string;
    function ShownAlbum: string;
    function ShowsCover: Boolean;
    { as if Windows had called with a button, on the calling thread (tests) }
    procedure Press(AWindowsButton: Integer);
    { Windows hands the media keys to this program }
    property Active: Boolean read FActive;
    { why Windows did not take part ('' = no fault) }
    property Error: string read FError;
    property OnButton: TMediaButtonEvent read FOnButton write FOnButton;
  end;

const
  { how long Windows may take to notice a change of the state }
  MEDIA_STATE_LAG_MS = 500;

{ True when AButton asks to switch between playing and paused, and AWillPlay
  (it plays, or is about to) says that this is a change: Play goes on, Pause
  pauses, neither does the opposite - but for the second of two quick presses.
  A keyboard has one key for both, and Windows makes Play or Pause of it by the
  state it knows: shortly after a switch (ASinceSwitchMs) that is the old one,
  and the same button comes again. }
function MediaButtonSwitches(AButton: TMediaButton; AWillPlay: Boolean; ASinceSwitchMs: QWord): Boolean;

implementation

uses
  ActiveX, LCLIntf;

const
  WM_MEDIA_BUTTON = WM_APP + 71;
  { MediaPlaybackStatus }
  WIN_STATUS: array[TMediaState] of Integer = (2, 4, 3);
  WIN_TYPE_MUSIC = 1;

type
  HSTRING = Pointer;

  IInspectable = interface(IUnknown)
    ['{AF86E2E0-B12D-4C6A-9C5A-D7AA65101E90}']
    function GetIids(out Count: Cardinal; out Iids: PGUID): HRESULT; stdcall;
    function GetRuntimeClassName(out Name: HSTRING): HRESULT; stdcall;
    function GetTrustLevel(out Level: Integer): HRESULT; stdcall;
  end;

  IButtonPressedArgs = interface(IInspectable)
    ['{B7F47116-A56F-4DC8-9E11-92031F4A87C2}']
    function get_Button(out B: Integer): HRESULT; stdcall;
  end;

  { says that the handler may be called on any thread }
  IAgileObject = interface(IUnknown)
    ['{94EA2B94-E9CC-49E0-C0FF-EE64CA8F5B90}']
  end;

  { TypedEventHandler<SystemMediaTransportControls, ...ButtonPressedEventArgs> }
  IButtonHandler = interface(IUnknown)
    ['{0557E996-7B23-5BAE-AA81-EA0D671143A4}']
    function Invoke(Sender, Args: Pointer): HRESULT; stdcall;
  end;

  IMusicProperties = interface(IInspectable)
    ['{6BBF0C59-D0A0-4D26-92A0-F978E1D18E7B}']
    function get_Title(out S: HSTRING): HRESULT; stdcall;
    function put_Title(S: HSTRING): HRESULT; stdcall;
    function get_AlbumArtist(out S: HSTRING): HRESULT; stdcall;
    function put_AlbumArtist(S: HSTRING): HRESULT; stdcall;
    function get_Artist(out S: HSTRING): HRESULT; stdcall;
    function put_Artist(S: HSTRING): HRESULT; stdcall;
  end;

  IMusicProperties2 = interface(IInspectable)
    ['{00368462-97D3-44B9-B00F-008AFCEFAF18}']
    function get_AlbumTitle(out S: HSTRING): HRESULT; stdcall;
    function put_AlbumTitle(S: HSTRING): HRESULT; stdcall;
  end;

  IDisplayUpdater = interface(IInspectable)
    ['{8ABBC53E-FA55-4ECF-AD8E-C984E5DD1550}']
    function get_Type(out V: Integer): HRESULT; stdcall;
    function put_Type(V: Integer): HRESULT; stdcall;
    function get_AppMediaId(out S: HSTRING): HRESULT; stdcall;
    function put_AppMediaId(S: HSTRING): HRESULT; stdcall;
    function get_Thumbnail(out P: IUnknown): HRESULT; stdcall;
    function put_Thumbnail(P: Pointer): HRESULT; stdcall;
    function get_MusicProperties(out P: IMusicProperties): HRESULT; stdcall;
    function get_VideoProperties(out P: IUnknown): HRESULT; stdcall;
    function get_ImageProperties(out P: IUnknown): HRESULT; stdcall;
    function CopyFromFileAsync(T: Integer; F: Pointer; out Op: IUnknown): HRESULT; stdcall;
    function ClearAll: HRESULT; stdcall;
    function Update: HRESULT; stdcall;
  end;

  { the order of the methods is the contract with Windows }
  ITransportControls = interface(IInspectable)
    ['{99FA3FF4-1742-42A6-902E-087D41F965EC}']
    function get_PlaybackStatus(out V: Integer): HRESULT; stdcall;
    function put_PlaybackStatus(V: Integer): HRESULT; stdcall;
    function get_DisplayUpdater(out U: IDisplayUpdater): HRESULT; stdcall;
    function get_SoundLevel(out V: Integer): HRESULT; stdcall;
    function get_IsEnabled(out V: Byte): HRESULT; stdcall;
    function put_IsEnabled(V: Byte): HRESULT; stdcall;
    function get_IsPlayEnabled(out V: Byte): HRESULT; stdcall;
    function put_IsPlayEnabled(V: Byte): HRESULT; stdcall;
    function get_IsStopEnabled(out V: Byte): HRESULT; stdcall;
    function put_IsStopEnabled(V: Byte): HRESULT; stdcall;
    function get_IsPauseEnabled(out V: Byte): HRESULT; stdcall;
    function put_IsPauseEnabled(V: Byte): HRESULT; stdcall;
    function get_IsRecordEnabled(out V: Byte): HRESULT; stdcall;
    function put_IsRecordEnabled(V: Byte): HRESULT; stdcall;
    function get_IsFastForwardEnabled(out V: Byte): HRESULT; stdcall;
    function put_IsFastForwardEnabled(V: Byte): HRESULT; stdcall;
    function get_IsRewindEnabled(out V: Byte): HRESULT; stdcall;
    function put_IsRewindEnabled(V: Byte): HRESULT; stdcall;
    function get_IsPreviousEnabled(out V: Byte): HRESULT; stdcall;
    function put_IsPreviousEnabled(V: Byte): HRESULT; stdcall;
    function get_IsNextEnabled(out V: Byte): HRESULT; stdcall;
    function put_IsNextEnabled(V: Byte): HRESULT; stdcall;
    function get_IsChannelUpEnabled(out V: Byte): HRESULT; stdcall;
    function put_IsChannelUpEnabled(V: Byte): HRESULT; stdcall;
    function get_IsChannelDownEnabled(out V: Byte): HRESULT; stdcall;
    function put_IsChannelDownEnabled(V: Byte): HRESULT; stdcall;
    function add_ButtonPressed(H: IButtonHandler; out Token: Int64): HRESULT; stdcall;
    function remove_ButtonPressed(Token: Int64): HRESULT; stdcall;
  end;

  { the way of a desktop program to the controls: by its window }
  ITransportControlsInterop = interface(IInspectable)
    ['{DDB0472D-C911-4A1F-86D9-DC3D71A95F5A}']
    function GetForWindow(AWindow: HWND; constref IID: TGUID; out P): HRESULT; stdcall;
  end;

  IStreamReferenceStatics = interface(IInspectable)
    ['{857309DC-3FBF-4E7D-986F-EF3B1A07A964}']
    function CreateFromFile(F: Pointer; out R: IUnknown): HRESULT; stdcall;
    function CreateFromUri(U: Pointer; out R: IUnknown): HRESULT; stdcall;
    function CreateFromStream(S: Pointer; out R: IUnknown): HRESULT; stdcall;
  end;

  { TButtonHandler - called by Windows on a thread the program did not start:
    it touches no string and no object of the program }

  TButtonHandler = class(TInterfacedObject, IButtonHandler, IAgileObject)
  private
    FWnd: HWND;
  public
    constructor Create(AWnd: HWND);
    function Invoke(Sender, Args: Pointer): HRESULT; stdcall;
  end;

const
  IID_IRandomAccessStream: TGUID = '{905A0FE1-BC53-11DF-8C49-001E4FC686DA}';

function RoGetActivationFactory(ClassId: HSTRING; constref IID: TGUID; out Factory): HRESULT; stdcall;
  external 'combase.dll';
function WindowsCreateString(Src: PWideChar; Len: Cardinal; out S: HSTRING): HRESULT; stdcall;
  external 'combase.dll';
function WindowsDeleteString(S: HSTRING): HRESULT; stdcall; external 'combase.dll';
function WindowsGetStringRawBuffer(S: HSTRING; out Len: Cardinal): PWideChar; stdcall; external 'combase.dll';
function CreateRandomAccessStreamOverStream(Stream: IStream; Options: Integer; constref IID: TGUID;
  out P): HRESULT; stdcall; external 'shcore.dll';
function SHCreateMemStream(Init: Pointer; Len: Cardinal): Pointer; stdcall; external 'shlwapi.dll';

procedure Check(R: HRESULT; const AWhat: string);
begin
  if R < 0 then raise Exception.CreateFmt('%s: 0x%.8x', [AWhat, Cardinal(R)]);
end;

function MakeString(const S: string): HSTRING;
var
  W: UnicodeString;
begin
  W := UTF8Decode(S);
  Result := nil;
  Check(WindowsCreateString(PWideChar(W), Length(W), Result), 'String');
end;

{ the text of S, which is given back to Windows }
function TakeString(S: HSTRING): string;
var
  W: UnicodeString;
  P: PWideChar;
  L: Cardinal;
begin
  L := 0;
  P := WindowsGetStringRawBuffer(S, L);
  SetString(W, P, L);
  WindowsDeleteString(S);
  Result := UTF8Encode(W);
end;

procedure GetFactory(const AClass: string; constref IID: TGUID; out Factory);
var
  S: HSTRING;
begin
  S := MakeString(AClass);
  try
    Check(RoGetActivationFactory(S, IID, Factory), AClass);
  finally
    WindowsDeleteString(S);
  end;
end;

function MediaButtonSwitches(AButton: TMediaButton; AWillPlay: Boolean; ASinceSwitchMs: QWord): Boolean;
begin
  Result := (AButton in [mbPlay, mbPause]) and
    (((AButton = mbPlay) <> AWillPlay) or (ASinceSwitchMs < MEDIA_STATE_LAG_MS));
end;

{ TButtonHandler }

constructor TButtonHandler.Create(AWnd: HWND);
begin
  inherited Create;
  FWnd := AWnd;
end;

function TButtonHandler.Invoke(Sender, Args: Pointer): HRESULT; stdcall;
var
  A: IButtonPressedArgs;
  B: Integer;
begin
  Result := S_OK;
  A := nil;
  if (Args <> nil) and (IUnknown(Args).QueryInterface(IButtonPressedArgs, A) = S_OK) and
     (A.get_Button(B) = S_OK) then
    PostMessageW(FWnd, WM_MEDIA_BUTTON, WPARAM(B), 0);
end;

{ TMediaControls }

destructor TMediaControls.Destroy;
begin
  FOnButton := nil;
  Close;
  inherited Destroy;
end;

procedure TMediaControls.WindowMessage(var Msg: TMessage);
var
  B: TMediaButton;
begin
  if Msg.Msg <> WM_MEDIA_BUTTON then
  begin
    Msg.Result := DefWindowProcW(FWnd, Msg.Msg, Msg.WParam, Msg.LParam);
    Exit;
  end;
  Msg.Result := 0;
  { SystemMediaTransportControlsButton }
  case Msg.WParam of
    0: B := mbPlay;
    1: B := mbPause;
    2: B := mbStop;
    6: B := mbNext;
    7: B := mbPrevious;
  else
    Exit;
  end;
  if FActive and Assigned(FOnButton) then FOnButton(B);
end;

procedure TMediaControls.Press(AWindowsButton: Integer);
begin
  PostMessageW(FWnd, WM_MEDIA_BUTTON, WPARAM(AWindowsButton), 0);
end;

procedure TMediaControls.Open;
var
  Interop: ITransportControlsInterop;
  C: ITransportControls;
  U: IDisplayUpdater;
  M: IMusicProperties;
  M2: IMusicProperties2;
  H: IButtonHandler;
begin
  FWnd := LCLIntf.AllocateHWnd(@WindowMessage);
  GetFactory('Windows.Media.SystemMediaTransportControls', ITransportControlsInterop, Interop);
  Check(Interop.GetForWindow(FWnd, ITransportControls, C), 'GetForWindow');
  FControls := C;
  Check(C.get_DisplayUpdater(U), 'DisplayUpdater');
  FUpdater := U;
  Check(U.put_Type(WIN_TYPE_MUSIC), 'Type');
  Check(U.get_MusicProperties(M), 'MusicProperties');
  FMusic := M;
  Check(M.QueryInterface(IMusicProperties2, M2), 'MusicProperties2');
  FMusic2 := M2;
  H := TButtonHandler.Create(FWnd);
  FHandler := H;
  Check(C.add_ButtonPressed(H, FToken), 'ButtonPressed');
  Check(C.put_IsPlayEnabled(1), 'Play');
  Check(C.put_IsPauseEnabled(1), 'Pause');
  Check(C.put_IsStopEnabled(1), 'Stop');
  Check(C.put_IsNextEnabled(1), 'Next');
  Check(C.put_IsPreviousEnabled(1), 'Previous');
  Check(C.put_IsEnabled(1), 'Enable');
  FActive := True;
end;

procedure TMediaControls.Close;
var
  C: ITransportControls;
begin
  FActive := False;
  if FControls <> nil then
  begin
    C := FControls as ITransportControls;
    if FToken <> 0 then C.remove_ButtonPressed(FToken);
    FToken := 0;
    C.put_IsEnabled(0);
    C := nil;
  end;
  FMusic2 := nil;
  FMusic := nil;
  FUpdater := nil;
  FControls := nil;
  FHandler := nil;
  if FWnd <> 0 then LCLIntf.DeallocateHWnd(FWnd);
  FWnd := 0;
end;

{ a picture Windows cannot read shows none; the file is copied }
procedure TMediaControls.SetCover(const ACover: TBytes);
var
  U: IDisplayUpdater;
  Factory: IStreamReferenceStatics;
  Mem: IStream;
  Ra, R: IUnknown;
begin
  U := FUpdater as IDisplayUpdater;
  if Length(ACover) = 0 then
  begin
    Check(U.put_Thumbnail(nil), 'Cover');
    Exit;
  end;
  Pointer(Mem) := SHCreateMemStream(@ACover[0], Length(ACover));
  if Mem = nil then Exit;
  Check(CreateRandomAccessStreamOverStream(Mem, 0, IID_IRandomAccessStream, Ra), 'Cover stream');
  GetFactory('Windows.Storage.Streams.RandomAccessStreamReference', IStreamReferenceStatics, Factory);
  Check(Factory.CreateFromStream(Pointer(Ra), R), 'Cover reference');
  Check(U.put_Thumbnail(Pointer(R)), 'Cover');
end;

procedure TMediaControls.Show(AState: TMediaState; AHasTrack: Boolean; const ATitle, AArtist, AAlbum: string;
  const ACover: TBytes);
var
  First, NewText, NewCover: Boolean;

  procedure PutText(const S: string; APut: Integer);
  var
    H: HSTRING;
    R: HRESULT;
  begin
    H := MakeString(S);
    case APut of
      0: R := (FMusic as IMusicProperties).put_Title(H);
      1: R := (FMusic as IMusicProperties).put_Artist(H);
    else
      R := (FMusic2 as IMusicProperties2).put_AlbumTitle(H);
    end;
    WindowsDeleteString(H);
    Check(R, 'Text');
  end;

begin
  if FFailed or (not FActive and (AState <> msPlaying)) then Exit;
  try
    First := not FActive;
    if First then Open;
    if AHasTrack then
    begin
      NewText := First or (ATitle <> FTitle) or (AArtist <> FArtist) or (AAlbum <> FAlbum);
      NewCover := (Pointer(ACover) <> Pointer(FCover)) and
        ((Length(ACover) <> Length(FCover)) or (CompareByte(ACover[0], FCover[0], Length(ACover)) <> 0));
      if NewText then
      begin
        PutText(ATitle, 0);
        PutText(AArtist, 1);
        PutText(AAlbum, 2);
        FTitle := ATitle;
        FArtist := AArtist;
        FAlbum := AAlbum;
      end;
      if NewCover then SetCover(ACover);
      FCover := ACover;
      if NewText or NewCover then Check((FUpdater as IDisplayUpdater).Update, 'Update');
    end;
    if First or (AState <> FState) then
      Check((FControls as ITransportControls).put_PlaybackStatus(WIN_STATUS[AState]), 'Status');
    FState := AState;
  except
    on E: Exception do
    begin
      { without them the keys work as normal keys of the window in front }
      FError := E.Message;
      FFailed := True;
      Close;
    end;
  end;
end;

function TMediaControls.ShownState: Integer;
begin
  Result := -1;
  if FActive then (FControls as ITransportControls).get_PlaybackStatus(Result);
end;

function TMediaControls.ShownTitle: string;
var
  S: HSTRING;
begin
  Result := '';
  if FActive and ((FMusic as IMusicProperties).get_Title(S) = S_OK) then Result := TakeString(S);
end;

function TMediaControls.ShownArtist: string;
var
  S: HSTRING;
begin
  Result := '';
  if FActive and ((FMusic as IMusicProperties).get_Artist(S) = S_OK) then Result := TakeString(S);
end;

function TMediaControls.ShownAlbum: string;
var
  S: HSTRING;
begin
  Result := '';
  if FActive and ((FMusic2 as IMusicProperties2).get_AlbumTitle(S) = S_OK) then Result := TakeString(S);
end;

function TMediaControls.ShowsCover: Boolean;
var
  P: IUnknown;
begin
  P := nil;
  Result := FActive and ((FUpdater as IDisplayUpdater).get_Thumbnail(P) = S_OK) and (P <> nil);
end;

end.
