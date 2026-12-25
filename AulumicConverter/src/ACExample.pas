unit ACExample;

{ ==============================================================================
  Aulumic Converter - ACExample
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The example under "Save the new files": where one new file goes and what it
  is called, as a small tree of folders. ExampleRows makes the rows from the
  names the job engine plans (ACJobs.PlanItems), so the example shows what a
  job does; TPlaceExample draws them. Nothing is read from a drive.
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Math, AuGfx, AuIcons, AuTheme, AuControls, ACConvert, ACJobs, ACFileList;

type
  TExampleRow = record
    Level: Integer;          // how far it stands inside
    Folder: Boolean;
    IsPath: Boolean;         // a whole path: its end is what counts
    New: Boolean;            // made by the conversion
    Text: string;
    Note: string;            // said behind the name
  end;
  TExampleRows = array of TExampleRow;

const
  { more folders than this many rows hold are shortened in the middle }
  EXAMPLE_MAX_ROWS = 5;
  EXAMPLE_ORIGINAL = '(original)';
  EXAMPLE_STAYS = '(stays)';

{ The rows for file AIndex of AItems. ANameOf gives the name of a new file
  without its ending (nil: as the job engine does it, which reads the title of
  a track of a cue sheet from its files). }
function ExampleRows(const AItems: array of TJobItem; AIndex: Integer; const ASettings: TJobSettings;
  ANameOf: TNewNameFunc): TExampleRows;
{ The same for a list that is still empty: a made-up song in a made-up album }
function ExampleRowsOfNothing(const ASettings: TJobSettings): TExampleRows;

{ AName as it fits AMaxW: whole, or shortened in front of its ending - the
  ending tells the new file from the original }
function FitFileName(const AName: string; AMaxW: Single; AWidth: TTextWidthFunc): string;

type
  { TPlaceExample }

  TPlaceExample = class(TAuControl)
  private
    FRows: TExampleRows;
    FMeasure: TGfxFont;
    function WidthOf(const S: string): Single;
  protected
    procedure DoPaint(G: TGfx); override;
  public
    { True when the control needs another height for them }
    function SetRows(const ARows: TExampleRows): Boolean;
    { unscaled }
    function WantedHeight: Integer;
    { the rows as lines of text, a level as two blanks (tests) }
    function AsText: string;
    property Rows: TExampleRows read FRows;
  end;

function RowsAsText(const ARows: TExampleRows): string;

implementation

uses
  AuAudioTypes, ACTags;

const
  ROW_H = 22;
  PAD_Y = 8;
  PAD_X = 10;
  INDENT = 16;
  ICON_W = 20;
  DOTS = #$E2#$80#$A6;   // the ellipsis

procedure Add(var ARows: TExampleRows; ALevel: Integer; AFolder, ANew: Boolean; const AText: string;
  const ANote: string = ''; AIsPath: Boolean = False);
begin
  SetLength(ARows, Length(ARows) + 1);
  with ARows[High(ARows)] do
  begin
    Level := ALevel;
    Folder := AFolder;
    IsPath := AIsPath;
    New := ANew;
    Text := AText;
    Note := ANote;
  end;
end;

{ the name of a folder; of the top of a drive the whole path }
function NameOfFolder(const ADir: string): string;
begin
  Result := ExtractFileName(ExcludeTrailingPathDelimiter(ADir));
  if Result = '' then Result := ADir;
end;

function ExampleRows(const AItems: array of TJobItem; AIndex: Integer; const ASettings: TJobSettings;
  ANameOf: TNewNameFunc): TExampleRows;
var
  Targets: TStringArray;
  Source, Target, Below, Part: string;
  Parts: array of string;
  I, P, Lvl, Room, First: Integer;
begin
  Result := nil;
  if (AIndex < 0) or (AIndex > High(AItems)) then Exit;
  PlanItems(AItems, ASettings, Targets, ANameOf);
  Source := CueRealFile(AItems[AIndex].Source);
  Target := Targets[AIndex];
  if ASettings.Place <> opFolder then
  begin
    Add(Result, 0, True, False, NameOfFolder(ExtractFilePath(Source)));
    { a file that has the format already }
    if SameText(Source, Target) then
    begin
      Add(Result, 1, False, False, ExtractFileName(Source), EXAMPLE_STAYS);
      Exit;
    end;
    Add(Result, 1, False, False, ExtractFileName(Source), EXAMPLE_ORIGINAL);
    Lvl := 1;
    if ASettings.Place = opSubFolder then
    begin
      Add(Result, 1, True, True, NameOfFolder(ExtractFilePath(Target)));
      Lvl := 2;
    end;
    Add(Result, Lvl, False, True, ExtractFileName(Target));
    Exit;
  end;
  if ASettings.Folder = '' then Add(Result, 0, True, False, 'The folder to be chosen')
  else Add(Result, 0, True, False, ExcludeTrailingPathDelimiter(FullPath(ASettings.Folder)), '', True);
  { the folders between it and the new file }
  Below := Copy(ExtractFilePath(Target),
    Length(IncludeTrailingPathDelimiter(FullPath(ASettings.Folder))) + 1, MaxInt);
  Parts := nil;
  while Below <> '' do
  begin
    P := Pos(PathDelim, Below);
    if P = 0 then P := Length(Below) + 1;
    Part := Copy(Below, 1, P - 1);
    Delete(Below, 1, P);
    if Part = '' then Continue;
    SetLength(Parts, Length(Parts) + 1);
    Parts[High(Parts)] := Part;
  end;
  Room := EXAMPLE_MAX_ROWS - 2;
  First := 0;
  Lvl := 1;
  if Length(Parts) > Room then
  begin
    { the last ones tell the album }
    Add(Result, Lvl, True, True, DOTS);
    Inc(Lvl);
    First := Length(Parts) - Room + 1;
  end;
  for I := First to High(Parts) do
  begin
    Add(Result, Lvl, True, True, Parts[I]);
    Inc(Lvl);
  end;
  Add(Result, Lvl, False, True, ExtractFileName(Target));
end;

function ExampleRowsOfNothing(const ASettings: TJobSettings): TExampleRows;
var
  Items: array[0..0] of TJobItem;
begin
  Items[0] := Default(TJobItem);
  { a file of another format than the one chosen }
  if ASettings.Options.Target = ctFlac then Items[0].Source := 'C:\Music\Artist\Album\01 Song.wav'
  else Items[0].Source := 'C:\Music\Artist\Album\01 Song.flac';
  Items[0].Root := 'C:\Music\Artist\';
  Result := ExampleRows(Items, 0, ASettings, nil);
end;

function FitFileName(const AName: string; AMaxW: Single; AWidth: TTextWidthFunc): string;
var
  Base, Ext: string;
begin
  Result := AName;
  if (AMaxW <= 0) or (AWidth(AName) <= AMaxW) then Exit;
  Ext := ExtractFileExt(AName);
  Base := Copy(AName, 1, Length(AName) - Length(Ext));
  { the ellipsis stands for the ending's full stop too }
  Delete(Ext, 1, 1);
  while Base <> '' do
  begin
    { a character of more than one byte goes as a whole }
    repeat
      SetLength(Base, Length(Base) - 1);
    until (Base = '') or ((Ord(AName[Length(Base) + 1]) and $C0) <> $80);
    Result := TrimRight(Base) + DOTS + Ext;
    if AWidth(Result) <= AMaxW then Exit;
  end;
end;

function RowsAsText(const ARows: TExampleRows): string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to High(ARows) do
  begin
    if I > 0 then Result := Result + LineEnding;
    Result := Result + StringOfChar(' ', 2 * ARows[I].Level);
    if ARows[I].New then Result := Result + '+ ';
    Result := Result + ARows[I].Text;
    if ARows[I].Folder then Result := Result + PathDelim;
    if ARows[I].Note <> '' then Result := Result + ' ' + ARows[I].Note;
  end;
end;

{ TPlaceExample }

function TPlaceExample.AsText: string;
begin
  Result := RowsAsText(FRows);
end;

function TPlaceExample.SetRows(const ARows: TExampleRows): Boolean;
var
  I: Integer;
  Same: Boolean;
begin
  Result := Length(ARows) <> Length(FRows);
  Same := not Result;
  if Same then
    for I := 0 to High(ARows) do
      Same := Same and (ARows[I].Level = FRows[I].Level) and (ARows[I].New = FRows[I].New) and
        (ARows[I].Text = FRows[I].Text) and (ARows[I].Note = FRows[I].Note);
  if Same then Exit;
  FRows := Copy(ARows);
  Invalidate;
end;

function TPlaceExample.WantedHeight: Integer;
begin
  Result := 2 * PAD_Y + Math.Max(3, Length(FRows)) * ROW_H;
end;

function TPlaceExample.WidthOf(const S: string): Single;
begin
  Result := TextWidth(S, FMeasure);
end;

procedure TPlaceExample.DoPaint(G: TGfx);
var
  I: Integer;
  X, Y, W, NoteW: Single;
  C: TARGB;
  T: string;
begin
  G.FillRect(0, 0, Width, Height, EffBack);
  G.FillRound(0, 0, Width, Height, S(6), Blend(EffBack, clText, 0.035));
  G.StrokeRound(0.5, 0.5, Width - 1, Height - 1, S(6), 1, clBorder);
  Y := S(PAD_Y);
  for I := 0 to High(FRows) do
  begin
    X := S(PAD_X) + FRows[I].Level * S(INDENT);
    { what is new is bold and in the accent colour }
    if FRows[I].New then C := clAccentText else C := clTextDim;
    if FRows[I].Folder then DrawIcon(G, icFolder, X + S(7), Y + S(ROW_H) / 2, S(14), C)
    else DrawIcon(G, icNote, X + S(7), Y + S(ROW_H) / 2, S(14), C);
    X := X + S(ICON_W);
    W := Width - X - S(PAD_X);
    NoteW := 0;
    if FRows[I].Note <> '' then NoteW := TextWidth(FRows[I].Note, UIFont(12)) + S(6);
    FMeasure := UIFont(12, FRows[I].New);
    if FRows[I].IsPath then T := PathTail(FRows[I].Text, W - NoteW - 1, @WidthOf)
    else T := FitFileName(FRows[I].Text, W - NoteW - 1, @WidthOf);
    G.Text(T, X, Y, W - NoteW + S(4), S(ROW_H), FMeasure, IfC(FRows[I].New, clAccentText, clText), 0, 1);
    if NoteW > 0 then
      G.Text(FRows[I].Note, X + WidthOf(T) + S(6), Y, NoteW, S(ROW_H), UIFont(12), clTextDim, 0, 1, tfNoEllipsis);
    Y := Y + S(ROW_H);
  end;
end;

end.
