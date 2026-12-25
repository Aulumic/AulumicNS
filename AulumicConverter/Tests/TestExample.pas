unit TestExample;

{ ==============================================================================
  Aulumic Converter tests - TestExample
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The example of the Save to tab: the folders and the name of one new file, for
  each place, as the job engine plans them. A new part has "+ " in front of it
  here, a folder ends with its delimiter.
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, LazUTF8, fpcunit, testregistry, ACExample, ACConvert, ACJobs;

type

  { TTestExample }

  TTestExample = class(TTestCase)
  private
    FSet: TJobSettings;
    FAsked: Integer;
    function NameOf(const ASource: string): string;
    function CharWidth(const S: string): Single;
    { AItems: 'root|file' }
    function Shown(const AItems: array of string; AIndex: Integer = 0): string;
  protected
    procedure SetUp; override;
  published
    procedure NextToTheOriginals;
    procedure AFileThatStays;
    procedure InANewFolder;
    procedure InAnotherFolder;
    procedure ATrackOfACueSheetAsksForItsName;
    procedure AnEmptyListHasAMadeUpSong;
    procedure ALongNameKeepsItsEnding;
    procedure TheHeightFollowsTheRows;
  end;

implementation

uses
  AuAudioTypes;

const
  NL = LineEnding;
  DOTS = #$E2#$80#$A6;
  ALBUM = 'D:\Music\Artist\';

procedure TTestExample.SetUp;
begin
  FSet := DefaultJobSettings;
  FSet.Options.Target := ctFlac;
  FAsked := 0;
end;

function TTestExample.NameOf(const ASource: string): string;
begin
  Inc(FAsked);
  Result := 'Name of ' + IntToStr(CueTrackNumber(ASource));
end;

function TTestExample.CharWidth(const S: string): Single;
begin
  Result := UTF8Length(S);
end;

function TTestExample.Shown(const AItems: array of string; AIndex: Integer): string;
var
  Items: TJobItems;
  I, P: Integer;
begin
  Items := nil;
  SetLength(Items, Length(AItems));
  for I := 0 to High(AItems) do
  begin
    Items[I] := Default(TJobItem);
    P := Pos('>', AItems[I]);
    Items[I].Root := Copy(AItems[I], 1, P - 1);
    Items[I].Source := Copy(AItems[I], P + 1, MaxInt);
  end;
  Result := RowsAsText(ExampleRows(Items, AIndex, FSet, nil));
end;

procedure TTestExample.NextToTheOriginals;
begin
  FSet.Place := opBeside;
  AssertEquals('Album\' + NL + '  01.wav (original)' + NL + '  + 01.flac', Shown([ALBUM + '>D:\Music\Artist\Album\01.wav']));
  { the name of an original is taken }
  AssertEquals('Album\' + NL + '  01.flac (original)' + NL + '  + 01 (2).flac',
    Shown([ALBUM + '>D:\Music\Artist\Album\01.flac']));
  { also that of another file of the list }
  AssertEquals('Album\' + NL + '  01.wav (original)' + NL + '  + 01 (2).flac',
    Shown([ALBUM + '>D:\Music\Artist\Album\01.wav', ALBUM + '>D:\Music\Artist\Album\01.flac']));
  AssertEquals('the second of the list', 'Album\' + NL + '  02.wav (original)' + NL + '  + 02.flac',
    Shown([ALBUM + '>D:\Music\Artist\Album\01.wav', ALBUM + '>D:\Music\Artist\Album\02.wav'], 1));
  AssertEquals('at the top of a drive', 'D:\\' + NL + '  01.wav (original)' + NL + '  + 01.flac', Shown(['D:\>D:\01.wav']));
  AssertEquals('no such file', '', Shown([], 0));
  AssertEquals('no file', '', Shown([ALBUM + '>D:\Music\Artist\Album\01.wav'], -1));
end;

procedure TTestExample.AFileThatStays;
var
  Items: TJobItems;
begin
  FSet.Place := opBeside;
  FSet.KeepSame := True;
  Items := nil;
  SetLength(Items, 1);
  Items[0] := Default(TJobItem);
  Items[0].Source := 'D:\Music\Artist\Album\01.flac';
  Items[0].Root := ALBUM;
  Items[0].Same := True;
  AssertEquals('Album\' + NL + '  01.flac (stays)', RowsAsText(ExampleRows(Items, 0, FSet, nil)));
  { in another place it goes along }
  FSet.Place := opSubFolder;
  AssertEquals('Album\' + NL + '  01.flac (original)' + NL + '  + Converted\' + NL + '    + 01.flac',
    RowsAsText(ExampleRows(Items, 0, FSet, nil)));
end;

procedure TTestExample.InANewFolder;
begin
  FSet.Place := opSubFolder;
  FSet.SubFolder := 'For the car';
  AssertEquals('Album\' + NL + '  01.flac (original)' + NL + '  + For the car\' + NL + '    + 01.flac',
    Shown([ALBUM + '>D:\Music\Artist\Album\01.flac']));
  FSet.SubFolder := '';
  AssertEquals('Album\' + NL + '  01.flac (original)' + NL + '  + Converted\' + NL + '    + 01.flac',
    Shown([ALBUM + '>D:\Music\Artist\Album\01.flac']));
end;

procedure TTestExample.InAnotherFolder;
begin
  FSet.Place := opFolder;
  FSet.Folder := 'E:\New\';
  AssertEquals('E:\New\' + NL + '  + Album\' + NL + '    + 01.flac', Shown([ALBUM + '>D:\Music\Artist\Album\01.wav']));
  AssertEquals('E:\New\' + NL + '  + Artist\' + NL + '    + Album\' + NL + '      + 01.flac',
    Shown(['D:\Music\>D:\Music\Artist\Album\01.wav']));
  AssertEquals('three folders still fit', 'E:\New\' + NL + '  + A\' + NL + '    + B\' + NL + '      + CD1\' + NL + '        + 01.flac',
    Shown(['D:\>D:\A\B\CD1\01.wav']));
  AssertEquals('more are shortened: the last ones tell the album',
    'E:\New\' + NL + '  + ' + DOTS + '\' + NL + '    + D\' + NL + '      + E\' + NL + '        + 01.flac',
    Shown(['D:\>D:\A\B\C\D\E\01.wav']));
  { a second album of the same name from another place }
  AssertEquals('E:\New\' + NL + '  + Album (2)\' + NL + '    + 01.flac',
    Shown(['D:\X\>D:\X\Album\01.wav', 'D:\Y\>D:\Y\Album\01.wav'], 1));
  FSet.Folder := '';
  AssertEquals('The folder to be chosen\', Copy(Shown([ALBUM + '>D:\Music\Artist\Album\01.wav']), 1, 24));
end;

procedure TTestExample.ATrackOfACueSheetAsksForItsName;
var
  Items: TJobItems;
begin
  Items := nil;
  SetLength(Items, 1);
  Items[0].Source := CueTrackPath('D:\Music\Artist\Album\Album.wav', 3);
  Items[0].Root := ALBUM;
  AssertEquals('Album\' + NL + '  Album.wav (original)' + NL + '  + Name of 3.flac',
    RowsAsText(ExampleRows(Items, 0, FSet, @NameOf)));
  AssertEquals('asked once', 1, FAsked);
end;

procedure TTestExample.AnEmptyListHasAMadeUpSong;
var
  T: TConvertTarget;
  S: string;
begin
  for T := Low(TConvertTarget) to High(TConvertTarget) do
  begin
    FSet.Options.Target := T;
    FSet.Place := opBeside;
    S := RowsAsText(ExampleRowsOfNothing(FSet));
    AssertTrue(S, Pos('+ 01 Song' + TargetExtension(T), S) > 0);
    AssertTrue(S, Pos('01 Song', S) < Pos('(original)', S));
  end;
  FSet.Options.Target := ctFlac;
  FSet.Place := opFolder;
  FSet.Folder := 'E:\New';
  AssertEquals('E:\New\' + NL + '  + Album\' + NL + '    + 01 Song.flac', RowsAsText(ExampleRowsOfNothing(FSet)));
end;

procedure TTestExample.ALongNameKeepsItsEnding;
begin
  AssertEquals('01 Song.flac', FitFileName('01 Song.flac', 12, @CharWidth));
  AssertEquals('01 Son' + DOTS + 'flac', FitFileName('01 Song.flac', 11, @CharWidth));
  { no blank in front of the ellipsis, no half of a character }
  AssertEquals('01' + DOTS + 'flac', FitFileName('01 Song.flac', 8, @CharWidth));
  AssertEquals('Bj' + DOTS + 'ape', FitFileName('Bj'#$C3#$B6'rk.ape', 6, @CharWidth));
  AssertEquals('Bj'#$C3#$B6 + DOTS + 'ape', FitFileName('Bj'#$C3#$B6'rk.ape', 7, @CharWidth));
  { no room at all: what is left still ends }
  AssertEquals(DOTS + 'flac', FitFileName('01 Song.flac', 1, @CharWidth));
  AssertEquals('without an ending', 'Alb' + DOTS, FitFileName('Album one', 4, @CharWidth));
end;

procedure TTestExample.TheHeightFollowsTheRows;
var
  E: TPlaceExample;
  H: Integer;
begin
  E := TPlaceExample.Create(nil);
  try
    FSet.Place := opBeside;
    AssertTrue('three rows', E.SetRows(ExampleRowsOfNothing(FSet)));
    H := E.WantedHeight;
    AssertFalse('the same again', E.SetRows(ExampleRowsOfNothing(FSet)));
    FSet.Options.Target := ctApe;
    AssertFalse('another name needs no other height', E.SetRows(ExampleRowsOfNothing(FSet)));
    AssertTrue(E.AsText, Pos('01 Song.ape', E.AsText) > 0);
    FSet.Place := opSubFolder;
    AssertTrue('a row more', E.SetRows(ExampleRowsOfNothing(FSet)));
    AssertTrue(E.WantedHeight > H);
  finally
    E.Free;
  end;
end;

initialization
  RegisterTest(TTestExample);
end.
