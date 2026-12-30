; =====================================================================
;  UR02WIN — installer (Inno Setup 6.7+)
;  Build: open this file in Inno Setup and press Compile (or: ISCC.exe UR02.iss).
;  Output: output\UR02WIn-Setup-R1.0.exe
; =====================================================================

#define AppName     "UR02WIN"
#define AppVersion  ReadIni(AddBackslash(SourcePath) + "..\release.ini", "UR02", "Version")
#if AppVersion == ""
  #error Release version missing from release.ini
#endif
#define AhkVersion  "2.0.31"
#define AhkSetup    "AutoHotkey_2.0.31_setup.exe"

[Setup]
AppId={{8F4C2E6A-3B1D-4C7E-9A52-1D6E0B7F2C41}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher={#AppName}
VersionInfoVersion=1.0.0.0
VersionInfoTextVersion={#AppVersion}
VersionInfoProductTextVersion={#AppVersion}
; Fixed location next to AutoHotkey itself (C:\Program Files\AutoHotkey\UR02WIN)
DefaultDirName={commonpf}\AutoHotkey\UR02WIN
DisableDirPage=yes
DisableProgramGroupPage=yes
PrivilegesRequired=admin
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
WizardStyle=modern dynamic windows11
WizardImageFile=..\assets\wizard-100.bmp,..\assets\wizard-150.bmp,..\assets\wizard-200.bmp
WizardSmallImageFile=..\assets\wizard-small-100.bmp,..\assets\wizard-small-150.bmp,..\assets\wizard-small-200.bmp
WizardImageFileDynamicDark=..\assets\wizard-dark-100.bmp,..\assets\wizard-dark-150.bmp,..\assets\wizard-dark-200.bmp
WizardSmallImageFileDynamicDark=..\assets\wizard-small-dark-100.bmp,..\assets\wizard-small-dark-150.bmp,..\assets\wizard-small-dark-200.bmp
SetupIconFile=..\ur02.ico
UninstallDisplayIcon={app}\ur02.ico
UninstallDisplayName={#AppName} {#AppVersion}
ShowLanguageDialog=no
LanguageDetectionMethod=uilanguage
CloseApplications=no
UsedUserAreasWarning=no
Compression=lzma2/max
SolidCompression=yes
OutputDir=output
OutputBaseFilename=UR02WIn-Setup-R1.0

[Languages]
Name: "en"; MessagesFile: "compiler:Default.isl"
Name: "ru"; MessagesFile: "compiler:Languages\Russian.isl"

[Files]
Source: "..\release.ini";        DestDir: "{app}"; Flags: ignoreversion
Source: "..\UR02.ahk";           DestDir: "{app}"; Flags: ignoreversion
Source: "..\UR02-highlight.ahk"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\ur02.ico";           DestDir: "{app}"; Flags: ignoreversion
Source: "..\remote-map.png";     DestDir: "{app}"; Flags: ignoreversion
Source: "kodi-keymap-ur02.xml";  DestDir: "{userappdata}\Kodi\userdata\keymaps"; DestName: "ur02-home.xml"; Flags: ignoreversion; Check: KodiPresent
Source: "redist\{#AhkSetup}";    Flags: dontcopy

[InstallDelete]
; 5.0: these parts were merged into UR02.ahk / removed — do not leave stale copies to be started by hand
Type: files; Name: "{app}\UR02-tray-access.ahk"
Type: files; Name: "{app}\UR02-keyboard.ahk"

[Run]
Filename: "{code:AhkUiaExe}"; Parameters: """{app}\UR02.ahk"""; WorkingDir: "{app}"; Description: "{cm:RunUR02}"; Flags: postinstall nowait skipifsilent shellexec
; shellexec: a UI Access exe cannot be started with CreateProcess (error 740), only through the shell

[UninstallDelete]
Type: filesandordirs; Name: "{app}"
Type: filesandordirs; Name: "{userappdata}\UR02"
Type: files;          Name: "{userstartup}\UR02.lnk"
Type: files;          Name: "{userappdata}\Kodi\userdata\keymaps\ur02-home.xml"

[Messages]
; Inno uses FinishedLabelNoIcons when no shortcuts are created — set both
en.FinishedLabel=UR02WIN is installed. Button settings: tray icon (the remote) → “Button settings”.%n%nAutoHotkey can be updated by yourself within version 2.x — at your own risk.
ru.FinishedLabel=UR02WIN установлен. Настройка кнопок: значок пульта в трее → «Настройка клавиш».%n%nAutoHotkey можно обновлять самостоятельно в пределах версии 2.x — на свой страх и риск.
en.FinishedLabelNoIcons=UR02WIN is installed. Button settings: tray icon (the remote) → “Button settings”.%n%nAutoHotkey can be updated by yourself within version 2.x — at your own risk.
ru.FinishedLabelNoIcons=UR02WIN установлен. Настройка кнопок: значок пульта в трее → «Настройка клавиш».%n%nAutoHotkey можно обновлять самостоятельно в пределах версии 2.x — на свой страх и риск.

[CustomMessages]
en.RunUR02=Start UR02WIN
ru.RunUR02=Запустить UR02WIN

en.AhkCaption=AutoHotkey
ru.AhkCaption=AutoHotkey
en.AhkDesc=UR02WIN runs on AutoHotkey v2 — a free, open-source automation tool (autohotkey.com).
ru.AhkDesc=UR02WIN работает на AutoHotkey v2 — бесплатной программе с открытым кодом (autohotkey.com).
en.AhkNone=AutoHotkey v2 was not found.%n%nAutoHotkey {#AhkVersion} will be installed for all users to C:\Program Files\AutoHotkey — UR02WIN needs it to run.
ru.AhkNone=AutoHotkey v2 не найден.%n%nБудет установлен AutoHotkey {#AhkVersion} для всех пользователей в C:\Program Files\AutoHotkey — без него UR02WIN не работает.
en.AhkV1=%n%nAutoHotkey v1 is installed as well — it is left as is, v2 is installed next to it.
ru.AhkV1=%n%nТакже установлен AutoHotkey v1 — его не трогаем, v2 ставится рядом.
en.AhkOk=Found AutoHotkey %1 — nothing to install.
ru.AhkOk=Найден AutoHotkey %1 — ничего устанавливать не нужно.
en.AhkUser=AutoHotkey is installed for the current user only (%1).%n%nUI Access does not work in this mode, so UR02WIN could not control administrator windows. AutoHotkey {#AhkVersion} will be installed for all users to C:\Program Files\AutoHotkey. The per-user copy is left as is — you may remove it later.
ru.AhkUser=AutoHotkey установлен только для текущего пользователя (%1).%n%nВ этом режиме не работает UI Access, и UR02WIN не сможет управлять окнами администратора. Будет установлен AutoHotkey {#AhkVersion} для всех пользователей в C:\Program Files\AutoHotkey. Копию для пользователя не трогаем — её можно удалить позже.
en.AhkOlder=Found AutoHotkey %1. This setup includes version %2.
ru.AhkOlder=Обнаружена версия AutoHotkey %1. В установщик входит версия %2.
en.AhkUpdate=Update to %1 (recommended)
ru.AhkUpdate=Обновить до %1 (рекомендуется)
en.AhkKeep=Keep %1
ru.AhkKeep=Оставить %1
en.AhkInstalling=Installing AutoHotkey {#AhkVersion}…
ru.AhkInstalling=Установка AutoHotkey {#AhkVersion}…
en.AhkFailed=AutoHotkey could not be installed (code %1).%n%nInstall AutoHotkey v2 from autohotkey.com and run this setup again.
ru.AhkFailed=Не удалось установить AutoHotkey (код %1).%n%nУстановите AutoHotkey v2 с autohotkey.com и запустите этот установщик снова.

en.LauncherCaption=AutoHotkey settings
ru.LauncherCaption=Настройка AutoHotkey
en.LauncherDesc=Optional — the same options as in AutoHotkey Dash → Launch settings.
ru.LauncherDesc=Необязательно — те же параметры, что в AutoHotkey Dash → Launch settings.
en.LauncherSub=These settings belong to AutoHotkey itself and apply to all your v2 scripts. Nothing is changed unless checked. Uninstalling UR02WIN restores the previous values. UR02WIN also works without them: it switches to UI Access on its own.
ru.LauncherSub=Это настройки самого AutoHotkey, они действуют для всех ваших скриптов v2. Без галочки ничего не меняется. При удалении UR02WIN прежние значения вернутся. UR02WIN работает и без них: в режим UI Access он переключается сам.
en.OptUIA=Run v2 scripts with UI Access — they can control administrator windows and the Start menu
ru.OptUIA=Запускать скрипты v2 с UI Access — они смогут управлять окнами администратора и меню Пуск
en.OptFallback=If a script's version cannot be detected, run it with v2 instead of asking
ru.OptFallback=Если версию скрипта определить не удалось — запускать его как v2, не спрашивая

en.UninstAskAhk=AutoHotkey was installed together with UR02WIN. Remove AutoHotkey as well?%n%nChoose No if you use other AutoHotkey scripts.
ru.UninstAskAhk=AutoHotkey был установлен вместе с UR02WIN. Удалить и AutoHotkey?%n%nВыберите «Нет», если пользуетесь другими скриптами AutoHotkey.

[Code]
const
  STATE_KEY   = 'SOFTWARE\UR02';
  LAUNCH_KEY  = 'Software\AutoHotkey\Launcher';
  LAUNCH_V2   = 'Software\AutoHotkey\Launcher\v2';
  AHK_KEY     = 'SOFTWARE\AutoHotkey';
  ABSENT      = '<absent>';
  WM_CLOSE    = $0010;

var
  AhkState: String;        // none | v1 | user | older | ok
  AhkFoundVer: String;
  AhkInfoPage: TOutputMsgWizardPage;
  AhkChoicePage: TInputOptionWizardPage;
  LauncherPage: TInputOptionWizardPage;
  ReferenceImageLeft: Integer;
  ReferenceImageTop: Integer;
  ReferenceImageWidth: Integer;
  ReferenceImageHeight: Integer;
  WeInstalledAhk: Boolean;
  RemoveAhkOnUninstall: Boolean;

// ---------------------------------------------------------------- helpers

// Compare dotted versions: -1 if A < B, 0 if equal, 1 if A > B
function VerCompare(A, B: String): Integer;
var pa, pb, na, nb: Integer;
begin
  Result := 0;
  while (Result = 0) and ((A <> '') or (B <> '')) do begin
    pa := Pos('.', A); pb := Pos('.', B);
    if pa = 0 then begin na := StrToIntDef(A, 0); A := ''; end
    else begin na := StrToIntDef(Copy(A, 1, pa - 1), 0); A := Copy(A, pa + 1, MaxInt); end;
    if pb = 0 then begin nb := StrToIntDef(B, 0); B := ''; end
    else begin nb := StrToIntDef(Copy(B, 1, pb - 1), 0); B := Copy(B, pb + 1, MaxInt); end;
    if na < nb then Result := -1 else if na > nb then Result := 1;
  end;
end;

function Bits: String;
begin
  if IsWin64 then Result := '64' else Result := '32';
end;

// Install the Kodi keymap only when Kodi's userdata is really there
function KodiPresent: Boolean;
begin
  Result := DirExists(ExpandConstant('{userappdata}\Kodi'));
end;

function AhkInstallDir: String;
begin
  if not RegQueryStringValue(HKLM, AHK_KEY, 'InstallDir', Result) then
    if not RegQueryStringValue(HKLM32, AHK_KEY, 'InstallDir', Result) then
      Result := ExpandConstant('{commonpf}\AutoHotkey');
end;

function AhkV2Exe: String;
begin
  Result := AhkInstallDir + '\v2\AutoHotkey' + Bits + '.exe';
end;

// [Run]: interpreter with UI Access, falls back to the regular one
function AhkUiaExe(Param: String): String;
begin
  Result := AhkInstallDir + '\v2\AutoHotkey' + Bits + '_UIA.exe';
  if not FileExists(Result) then Result := AhkV2Exe;
end;

procedure DetectAhk;
var userDir, ver: String;
begin
  AhkFoundVer := '';
  if FileExists(AhkV2Exe) and GetVersionNumbersString(AhkV2Exe, ver) then begin
    if Copy(ver, Length(ver) - 1, 2) = '.0' then SetLength(ver, Length(ver) - 2);   // 2.0.31.0 → 2.0.31
    AhkFoundVer := ver;
    if VerCompare(ver, '{#AhkVersion}') < 0 then AhkState := 'older' else AhkState := 'ok';
  end
  else if RegQueryStringValue(HKCU, AHK_KEY, 'InstallDir', userDir) and FileExists(userDir + '\v2\AutoHotkey' + Bits + '.exe') then begin
    AhkFoundVer := userDir;
    AhkState := 'user';
  end
  // v1 only if its files are really there (a leftover registry key alone does not count)
  else if FileExists(AhkInstallDir + '\AutoHotkeyU64.exe') or FileExists(AhkInstallDir + '\AutoHotkeyU32.exe') then
    AhkState := 'v1'
  else
    AhkState := 'none';
end;

// Close a running UR02 (its hidden main window is titled "UR02-Main")
procedure CloseUR02;
var h: HWND; i: Integer;
begin
  h := FindWindowByWindowName('UR02-Main');
  if h <> 0 then begin
    PostMessage(h, WM_CLOSE, 0, 0);
    for i := 1 to 40 do begin
      Sleep(100);
      if FindWindowByWindowName('UR02-Main') = 0 then Break;
    end;
    Sleep(300);
  end;
end;

// Remember the user's previous value once (for restore on uninstall), then set ours
procedure SaveAndSet(SubKey, Name, SavedName, NewValue: String);
var prev: String;
begin
  if not RegValueExists(HKLM, STATE_KEY, SavedName) then begin
    if not RegQueryStringValue(HKCU, SubKey, Name, prev) then prev := ABSENT;
    RegWriteStringValue(HKLM, STATE_KEY, SavedName, prev);
  end;
  RegWriteStringValue(HKCU, SubKey, Name, NewValue);
end;

procedure RestoreValue(SubKey, Name, SavedName: String);
var prev: String;
begin
  if RegQueryStringValue(HKLM, STATE_KEY, SavedName, prev) then begin
    if prev = ABSENT then RegDeleteValue(HKCU, SubKey, Name)
    else RegWriteStringValue(HKCU, SubKey, Name, prev);
  end;
end;

// ---------------------------------------------------------------- wizard

procedure FixInputOptionLayout(Page: TWizardPage);
var OldBottom, NewTop: Integer;
begin
  OldBottom := TInputOptionWizardPage(Page).CheckListBox.Top + TInputOptionWizardPage(Page).CheckListBox.Height;
  NewTop := TInputOptionWizardPage(Page).SubCaptionLabel.Top + TInputOptionWizardPage(Page).SubCaptionLabel.Height + ScaleY(8);
  TInputOptionWizardPage(Page).CheckListBox.Top := NewTop;
  TInputOptionWizardPage(Page).CheckListBox.Height := OldBottom - NewTop;
end;

procedure AhkChoiceActivate(Sender: TWizardPage);
begin
  FixInputOptionLayout(AhkChoicePage);
end;

procedure LauncherActivate(Sender: TWizardPage);
begin
  FixInputOptionLayout(LauncherPage);
end;

procedure ApplyFinalPageLayout;
var TextLeft, TextWidth: Integer;
begin
  ReferenceImageLeft := WizardForm.WizardBitmapImage2.Left;
  ReferenceImageTop := WizardForm.WizardBitmapImage2.Top;
  ReferenceImageWidth := WizardForm.WizardBitmapImage2.Width;
  ReferenceImageHeight := WizardForm.WizardBitmapImage2.Height;

  TextLeft := WizardForm.FinishedHeadingLabel.Left;
  TextWidth := WizardForm.FinishedHeadingLabel.Width;
  WizardForm.InnerPage.Color := WizardForm.FinishedPage.Color;
  WizardForm.WizardSmallBitmapImage.Visible := False;
  WizardForm.Bevel1.Visible := False;
  WizardForm.MainPanel.SetBounds(TextLeft, 0, TextWidth, WizardForm.MainPanel.Height);
  WizardForm.PageNameLabel.Left := 0;
  WizardForm.PageNameLabel.Width := TextWidth;
  WizardForm.PageDescriptionLabel.Left := 0;
  WizardForm.PageDescriptionLabel.Width := TextWidth;
  WizardForm.InnerNotebook.SetBounds(TextLeft, WizardForm.InnerNotebook.Top, TextWidth, WizardForm.InnerNotebook.Height);

  AhkInfoPage.MsgLabel.Width := AhkInfoPage.SurfaceWidth;
  WizardForm.AdjustLabelHeight(AhkInfoPage.MsgLabel);
  AhkChoicePage.SubCaptionLabel.Width := AhkChoicePage.SurfaceWidth;
  AhkChoicePage.CheckListBox.Width := AhkChoicePage.SurfaceWidth;
  LauncherPage.SubCaptionLabel.Width := LauncherPage.SurfaceWidth;
  LauncherPage.CheckListBox.Width := LauncherPage.SurfaceWidth;
end;

procedure CurPageChanged(CurPageID: Integer);
begin
  if (CurPageID = wpWelcome) or (CurPageID = wpFinished) then
    WizardForm.WizardBitmapImage2.Parent := WizardForm.FinishedPage
  else
    WizardForm.WizardBitmapImage2.Parent := WizardForm.InnerPage;
  WizardForm.WizardBitmapImage2.SetBounds(ReferenceImageLeft, ReferenceImageTop, ReferenceImageWidth, ReferenceImageHeight);
  WizardForm.WizardBitmapImage2.BringToFront();
end;

procedure InitializeWizard;
var info: String;
begin
  WizardForm.WizardSmallBitmapImage.Visible := False;
  DetectAhk;
  case AhkState of
    'none': info := CustomMessage('AhkNone');
    'v1':   info := CustomMessage('AhkNone') + CustomMessage('AhkV1');
    'user': info := FmtMessage(CustomMessage('AhkUser'), [AhkFoundVer]);
  else
    info := FmtMessage(CustomMessage('AhkOk'), [AhkFoundVer]);
  end;
  AhkInfoPage := CreateOutputMsgPage(wpWelcome, CustomMessage('AhkCaption'), CustomMessage('AhkDesc'), info);

  AhkChoicePage := CreateInputOptionPage(AhkInfoPage.ID, CustomMessage('AhkCaption'), CustomMessage('AhkDesc'),
    FmtMessage(CustomMessage('AhkOlder'), [AhkFoundVer, '{#AhkVersion}']), True, False);
  AhkChoicePage.Add(FmtMessage(CustomMessage('AhkUpdate'), ['{#AhkVersion}']));
  AhkChoicePage.Add(FmtMessage(CustomMessage('AhkKeep'), [AhkFoundVer]));
  AhkChoicePage.SelectedValueIndex := 0;

  LauncherPage := CreateInputOptionPage(AhkChoicePage.ID, CustomMessage('LauncherCaption'), CustomMessage('LauncherDesc'),
    CustomMessage('LauncherSub'), False, False);
  LauncherPage.Add(CustomMessage('OptUIA'));
  LauncherPage.Add(CustomMessage('OptFallback'));
  LauncherPage.Values[0] := True;
  LauncherPage.Values[1] := True;

  ApplyFinalPageLayout;
  AhkChoicePage.OnActivate := @AhkChoiceActivate;
  LauncherPage.OnActivate := @LauncherActivate;
end;

function ShouldSkipPage(PageID: Integer): Boolean;
begin
  Result := False;
  if PageID = AhkInfoPage.ID then Result := (AhkState = 'older');
  if PageID = AhkChoicePage.ID then Result := (AhkState <> 'older');
end;

// Runs right before files are copied: close UR02, install AutoHotkey if needed
function PrepareToInstall(var NeedsRestart: Boolean): String;
var rc: Integer; needAhk: Boolean;
begin
  Result := '';
  CloseUR02;
  needAhk := (AhkState = 'none') or (AhkState = 'v1') or (AhkState = 'user')
             or ((AhkState = 'older') and (AhkChoicePage.SelectedValueIndex = 0));
  if not needAhk then Exit;
  WizardForm.PreparingLabel.Caption := CustomMessage('AhkInstalling');
  WizardForm.PreparingLabel.Visible := True;
  ExtractTemporaryFile('{#AhkSetup}');
  if not Exec(ExpandConstant('{tmp}\{#AhkSetup}'), '/silent', '', SW_SHOW, ewWaitUntilTerminated, rc) then
    rc := -1;
  if (rc <> 0) or not FileExists(AhkV2Exe) then begin
    Result := FmtMessage(CustomMessage('AhkFailed'), [IntToStr(rc)]);
    Exit;
  end;
  // Remember that AutoHotkey came with UR02 (offer to remove it on uninstall); an update of an existing one does not count
  WeInstalledAhk := (AhkState <> 'older');
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssPostInstall then begin
    if WeInstalledAhk then RegWriteDWordValue(HKLM, STATE_KEY, 'InstalledAutoHotkey', 1);
    if LauncherPage.Values[0] then SaveAndSet(LAUNCH_V2, 'UIA', 'PrevUIA', '1');
    if LauncherPage.Values[1] then SaveAndSet(LAUNCH_KEY, 'Fallback', 'PrevFallback', '2');
  end;
end;

// ---------------------------------------------------------------- uninstall

function InitializeUninstall: Boolean;
var v: Cardinal;
begin
  Result := True;
  RemoveAhkOnUninstall := False;
  if RegQueryDWordValue(HKLM, STATE_KEY, 'InstalledAutoHotkey', v) and (v = 1) and not UninstallSilent then
    RemoveAhkOnUninstall := (MsgBox(CustomMessage('UninstAskAhk'), mbConfirmation, MB_YESNO) = IDYES);
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var cmd: String; rc: Integer;
begin
  if CurUninstallStep = usUninstall then begin
    CloseUR02;
    RestoreValue(LAUNCH_V2, 'UIA', 'PrevUIA');
    RestoreValue(LAUNCH_KEY, 'Fallback', 'PrevFallback');
    RegDeleteKeyIfEmpty(HKCU, LAUNCH_V2);       // no empty keys left behind
    RegDeleteKeyIfEmpty(HKCU, LAUNCH_KEY);
    RegDeleteKeyIfEmpty(HKCU, 'Software\AutoHotkey');
  end;
  if CurUninstallStep = usPostUninstall then begin
    if RemoveAhkOnUninstall and
       RegQueryStringValue(HKLM, 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\AutoHotkey', 'QuietUninstallString', cmd) then
      Exec(ExpandConstant('{cmd}'), '/C "' + cmd + '"', '', SW_HIDE, ewWaitUntilTerminated, rc);
    RegDeleteKeyIncludingSubkeys(HKLM, STATE_KEY);
  end;
end;
