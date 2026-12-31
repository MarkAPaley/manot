{ manot - uWatch.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

{ ==============================================================================
   uWatch

   Contacts in and out, files dropped on the window, and the watched folder
   (phase 4). TContactsWatch adds its items to the File menu, imports vCard
   contacts (uVCard) with the review dialog, exports all households or one
   as contacts, and every 10 seconds looks in the watched folder for new
   order-form exports (.csv) and contacts (.vcf) to offer for import.
   Imported files move into the folder's "imported" folder.

   The main window owns it and keeps its say through events: it runs the
   order-form import itself, brings its tabs forward, refreshes after a
   change, and saves the watched folder with its other settings.
============================================================================== }

unit uWatch;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, Dialogs, Menus, ExtCtrls,
  uData, uSearch;

type
  TImportFileFunc = function(const AFileName: String): Boolean of object;
  TCurrentHouseholdFunc = function(out AName: String): Integer of object;

  { TContactsWatch }

  TContactsWatch = class(TComponent)
  private
    FData: TManotData;
    FForm: TForm;
    FIndex: TSearchIndex;
    FOnContactsChanged: TNotifyEvent;
    FOnCurrentHousehold: TCurrentHouseholdFunc;
    FOnImportOrders: TImportFileFunc;
    FOnShowHouseholds: TNotifyEvent;
    FOnWatchChanged: TNotifyEvent;
    FWatchBusy: Boolean;
    FWatchDir: String;
    FWatchSizes: TStringList;   // file name = size at the last look
    FWatchSkip: TStringList;    // files the volunteer said "not now" to
    tmrWatch: TTimer;
    procedure ExportAllClick(Sender: TObject);
    procedure ExportOneClick(Sender: TObject);
    procedure ImportClick(Sender: TObject);
    function ImportOrders(const AFileName: String): Boolean;
    procedure ShowHouseholds;
    procedure WatchChanged;
    procedure WatchClick(Sender: TObject);
    procedure WatchTimer(Sender: TObject);

  public
    // Adds the contacts and watched-folder items to AFileMenu before the
    // item at ABeforeIndex, and starts watching AWatchDir if it exists.
    constructor CreateWatch(AForm: TForm; AData: TManotData;
      AIndex: TSearchIndex; AFileMenu: TMenuItem; ABeforeIndex: Integer;
      const AWatchDir: String);
    // Suits the form's OnDropFiles.
    procedure DropFiles(Sender: TObject; const FileNames: array of String);
    // The contacts review and import; True when contacts were applied.
    function ImportVCardFile(const AFileName: String): Boolean;
    // A dropped .csv or .vcf file: offered for import.
    procedure OpenFile(const AFileName: String);
    destructor Destroy; override;
    // After contacts were imported (the search index is already rebuilt).
    property OnContactsChanged: TNotifyEvent
      read FOnContactsChanged write FOnContactsChanged;
    // The household chosen in the Households tab (0 for none) and its name.
    property OnCurrentHousehold: TCurrentHouseholdFunc
      read FOnCurrentHousehold write FOnCurrentHousehold;
    // Shows the Orders tab and runs the order-form import; True when applied.
    property OnImportOrders: TImportFileFunc
      read FOnImportOrders write FOnImportOrders;
    property OnShowHouseholds: TNotifyEvent
      read FOnShowHouseholds write FOnShowHouseholds;
    // The watched folder was chosen or dropped: save it, show it.
    property OnWatchChanged: TNotifyEvent
      read FOnWatchChanged write FOnWatchChanged;
    property WatchDir: String read FWatchDir;
  end;

implementation

uses
  uMUtils, uPrint, uDialogs, uVCard;

constructor TContactsWatch.CreateWatch(AForm: TForm; AData: TManotData;
  AIndex: TSearchIndex; AFileMenu: TMenuItem; ABeforeIndex: Integer;
  const AWatchDir: String);

  procedure AddItem(const ACaption: String; AOnClick: TNotifyEvent);
  var
    Item: TMenuItem;
  begin
    Item := TMenuItem.Create(AFileMenu.Owner);
    Item.Caption := ACaption;
    Item.OnClick := AOnClick;
    AFileMenu.Insert(ABeforeIndex, Item);
    Inc(ABeforeIndex);
  end;

begin
  inherited Create(AForm);
  FForm := AForm;
  FData := AData;
  FIndex := AIndex;
  AddItem('-', nil);
  AddItem('Import contacts (vCard)...', @ImportClick);
  AddItem('Export all households as contacts (vCard)...', @ExportAllClick);
  AddItem('Export this household as a contact...', @ExportOneClick);
  AddItem('Watch a folder for new files...', @WatchClick);
  FWatchSizes := TStringList.Create;
  FWatchSkip := TStringList.Create;
  tmrWatch := TTimer.Create(Self);
  tmrWatch.Interval := 10000;
  tmrWatch.OnTimer := @WatchTimer;
  FWatchDir := AWatchDir;
  if (FWatchDir <> '') and not DirectoryExists(FWatchDir) then FWatchDir := '';
  tmrWatch.Enabled := FWatchDir <> '';
end;

procedure TContactsWatch.DropFiles(Sender: TObject;
  const FileNames: array of String);
var
  k: Integer;
begin
  for k := 0 to High(FileNames) do if FileExists(FileNames[k]) then
      OpenFile(FileNames[k]);
end;

procedure TContactsWatch.ExportAllClick(Sender: TObject);
var
  SD: TSaveDialog;
  SDOwner: specialize TOwned<TSaveDialog>;
  n: Integer;
begin
  SD := SDOwner.Own(TSaveDialog.Create(Self));
  SD.Title := 'Save every active household as contacts';
  SD.Filter := 'Contacts (*.vcf)|*.vcf';
  SD.DefaultExt := 'vcf';
  SD.FileName := 'manot-households.vcf';
  SD.Options := SD.Options + [ofOverwritePrompt];
  if not SD.Execute then Exit;
  n := ExportVCards(FData, nil, SD.FileName);
  MessageDlg(Format('%d households saved as contacts in%s%s%sImport the file into Google ' + 'Contacts, Outlook or a phone.', [n, LineEnding, SD.FileName, LineEnding + LineEnding]),
    mtInformation, [mbOK], 0);
end;

procedure TContactsWatch.ExportOneClick(Sender: TObject);
var
  SD: TSaveDialog;
  SDOwner: specialize TOwned<TSaveDialog>;
  ID: Integer;
  HHName: String;
  IDs: TIntArray;
begin
  ID := 0;
  HHName := '';
  if Assigned(FOnCurrentHousehold) then ID := FOnCurrentHousehold(HHName);
  if ID = 0 then
  begin
    MessageDlg('Choose a household in the Households tab first.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  SD := SDOwner.Own(TSaveDialog.Create(Self));
  SD.Title := 'Save this household as a contact';
  SD.Filter := 'Contacts (*.vcf)|*.vcf';
  SD.DefaultExt := 'vcf';
  SD.FileName := SafeFileName(HHName) + '.vcf';
  SD.Options := SD.Options + [ofOverwritePrompt];
  if not SD.Execute then Exit;
  IDs := nil;
  IntArrayAdd(IDs, ID);
  ExportVCards(FData, IDs, SD.FileName);
end;

procedure TContactsWatch.ImportClick(Sender: TObject);
var
  OD: TOpenDialog;
  ODOwner: specialize TOwned<TOpenDialog>;
begin
  OD := ODOwner.Own(TOpenDialog.Create(Self));
  OD.Title := 'Contacts to import (from Google Contacts, Outlook, an iPhone...)';
  OD.Filter := 'Contacts (*.vcf)|*.vcf;*.VCF|All files|*';
  if OD.Execute then ImportVCardFile(OD.FileName);
end;

function TContactsWatch.ImportOrders(const AFileName: String): Boolean;
begin
  Result := Assigned(FOnImportOrders) and FOnImportOrders(AFileName);
end;

function TContactsWatch.ImportVCardFile(const AFileName: String): Boolean;
var
  Imp: TVCardImport;
  Dlg: TVCardDlg;
  Msg: String;
begin
  Result := False;
  Msg := '';
  Imp := TVCardImport.Create(FData, FIndex);
  try
    Screen.Cursor := crHourGlass;
    try
      try
        Imp.LoadFile(AFileName);
        Imp.Analyze;
      except
        on E: Exception do
        begin
          Screen.Cursor := crDefault;
          MessageDlg('That file could not be read as contacts (vCard):' +
            LineEnding + E.Message, mtError, [mbOK], 0);
          Exit;
        end;
      end;
    finally
      Screen.Cursor := crDefault;
    end;
    Dlg := TVCardDlg.CreateDlg(FForm, FIndex, Imp);
    try
      if Dlg.ShowModal <> mrOk then Exit;
      Screen.Cursor := crHourGlass;
      try
        Msg := Imp.Apply;
        Result := True;
      finally
        Screen.Cursor := crDefault;
      end;
    finally
      Dlg.Free;
    end;
  finally
    Imp.Free;
  end;
  FIndex.Build(FData);
  if Assigned(FOnContactsChanged) then FOnContactsChanged(Self);
  if Msg <> '' then MessageDlg(Msg, mtInformation, [mbOK], 0);
end;

procedure TContactsWatch.OpenFile(const AFileName: String);
var
  Ext: String;
begin
  if not FData.IsOpen then Exit;
  Ext := LowerCase(ExtractFileExt(AFileName));
  if Ext = '.vcf' then
  begin
    ShowHouseholds;
    ImportVCardFile(AFileName);
  end
  else if Ext = '.csv' then ImportOrders(AFileName)
  else
    MessageDlg('manot can take order-form exports (.csv) and contacts (.vcf). "'
      + ExtractFileName(AFileName) + '" is neither.',
      mtInformation, [mbOK], 0);
end;

procedure TContactsWatch.ShowHouseholds;
begin
  if Assigned(FOnShowHouseholds) then FOnShowHouseholds(Self);
end;

procedure TContactsWatch.WatchChanged;
begin
  if Assigned(FOnWatchChanged) then FOnWatchChanged(Self);
end;

procedure TContactsWatch.WatchClick(Sender: TObject);
var
  SD: TSelectDirectoryDialog;
begin
  if FWatchDir <> '' then
    case QuestionDlg('Watched folder', 'manot is watching:' +
        LineEnding + FWatchDir + LineEnding + LineEnding +
        'New order-form exports (.csv) and contacts (.vcf) saved there are offered '
        + 'for import; imported files move into its "imported" folder.',
        mtInformation, [mrYes, 'Choose another folder', mrNo,
        'Stop watching', mrCancel, 'Close'], 0) of
      mrNo:
      begin
        FWatchDir := '';
        tmrWatch.Enabled := False;
        WatchChanged;
        Exit;
      end;
      mrCancel: Exit;
    end;
  SD := TSelectDirectoryDialog.Create(Self);
  try
    SD.Title := 'Folder to watch for new order forms and contacts (e.g. your Downloads)';
    if not SD.Execute then Exit;
    FWatchDir := SD.FileName;
  finally
    SD.Free;
  end;
  FWatchSizes.Clear;
  FWatchSkip.Clear;
  // files already there are offered too; say so
  tmrWatch.Enabled := True;
  WatchChanged;
  MessageDlg('manot now watches' + LineEnding + FWatchDir +
    LineEnding + LineEnding +
    'Every 10 seconds it looks for new .csv (order forms) and .vcf (contacts) files and '
    + 'offers to import them. You can also drag such files onto the manot window.',
    mtInformation, [mbOK], 0);
end;

procedure TContactsWatch.WatchTimer(Sender: TObject);
var
  SR: TSearchRec;
  FName, Full, Done, Kind: String;
  Size: int64;
  i: Integer;
  Ready: String;
  Applied: Boolean;
begin
  if FWatchBusy or (FWatchDir = '') or not FData.IsOpen then Exit;
  // never interrupt a dialog or an edit in progress
  if Screen.ActiveForm <> FForm then Exit;
  if not DirectoryExists(FWatchDir) then Exit;
  Ready := '';
  if FindFirst(CombinePath(FWatchDir, '*'), faAnyFile, SR) = 0 then try
    repeat
      if (SR.Attr and faDirectory) <> 0 then Continue;
      FName := SR.Name;
      if not ((LowerCase(ExtractFileExt(FName)) = '.csv') or
        (LowerCase(ExtractFileExt(FName)) = '.vcf')) then Continue;
      if FWatchSkip.IndexOf(FName) >= 0 then Continue;
      Size := SR.Size;
      // a file still being written changes size between looks
      i := FWatchSizes.IndexOfName(FName);
      if (i >= 0) and (FWatchSizes.ValueFromIndex[i] = IntToStr(Size)) and
        (Size > 0) then
      begin
        if Ready = '' then Ready := FName;
      end
      else
        FWatchSizes.Values[FName] := IntToStr(Size);
    until FindNext(SR) <> 0;
  finally
    FindClose(SR);
  end;
  if Ready = '' then Exit;
  FWatchBusy := True;
  try
    Full := CombinePath(FWatchDir, Ready);
    if LowerCase(ExtractFileExt(Ready)) = '.vcf' then
      Kind := 'contacts' else Kind := 'order forms';
    if MessageDlg(Format(
      'A new file arrived in the watched folder:%s%s%s(%s)%sLook at it now?',
      [LineEnding + LineEnding, Ready, LineEnding, Kind, LineEnding +
      LineEnding]), mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
    begin
      FWatchSkip.Add(Ready); // asked again after manot is restarted
      Exit;
    end;
    if LowerCase(ExtractFileExt(Ready)) = '.vcf' then
    begin
      ShowHouseholds;
      Applied := ImportVCardFile(Full);
    end
    else
      Applied := ImportOrders(Full);
    if Applied then
    begin
      // out of the way, so it is not offered again
      Done := CombinePath(FWatchDir, 'imported');
      ForceDirectories(Done);
      if not RenameFile(Full, CombinePath(Done,
        FormatDateTime('yyyymmdd-hhnnss', Now) + '-' + Ready)) then
        FWatchSkip.Add(Ready);
    end
    else
      FWatchSkip.Add(Ready);
    i := FWatchSizes.IndexOfName(Ready);
    if i >= 0 then FWatchSizes.Delete(i);
  finally
    FWatchBusy := False;
  end;
end;

destructor TContactsWatch.Destroy;
begin
  FWatchSizes.Free;
  FWatchSkip.Free;
  inherited Destroy;
end;

end.
