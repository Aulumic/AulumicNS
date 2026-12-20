unit ACNoData;

{ ==============================================================================
  Aulumic Converter - ACNoData
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The shared units name the player's data folder ('Data' beside the program)
  when they start. The converter keeps nothing there, and beside the player
  that folder is the player's own: this unit, first in the program's uses
  clause, says so before any other unit asks for the folder - it is then
  neither made nor tested nor written.
  =============================================================================}

{$mode objfpc}{$H+}

interface

implementation

uses
  AuSettings;

initialization
  DataFolderWanted := False;
end.