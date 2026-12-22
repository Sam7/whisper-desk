; Per-user installer. GPU runtime and model downloads are locked at build time.
[Setup]
AppId={{EF14A980-E239-414E-A6F4-ABAB4AF008F2}
AppName=WhisperDesk
AppVersion={#ReleaseVersion}
UninstallDisplayName=WhisperDesk
AppPublisher=DotSam
AppPublisherURL={#ProjectUrl}
AppSupportURL={#SupportUrl}
AppUpdatesURL={#ProjectUrl}/releases
DefaultDirName={localappdata}\Programs\WhisperDesk
DefaultGroupName=Whisper Desk
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64os
ArchitecturesInstallIn64BitMode=x64os
MinVersion=10.0.22000
OutputDir={#OutputDir}
OutputBaseFilename={#InstallerBaseFilename}
SetupIconFile=..\..\src\whisper_desk\assets\app.ico
UninstallDisplayIcon={app}\WhisperDesk.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern dynamic windows11
WizardSizePercent=110
CloseApplications=yes
RestartApplications=no
SetupLogging=yes
ChangesEnvironment=yes

[Messages]
WindowsVersionNotSupported=WhisperDesk requires Windows 11 x64 (build 22000 or later). This version of Windows is unsupported.
WinVersionTooLowError=WhisperDesk requires Windows 11 x64 (build 22000 or later). This version of Windows is unsupported.

[Tasks]
Name: "clipath"; Description: "Add the whisperdesk command to my user PATH"; GroupDescription: "Command-line access:"

[Files]
Source: "{#AppSource}\*"; DestDir: "{tmp}\payload"; Flags: dontcopy recursesubdirs createallsubdirs
Source: "{#AppSource}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Whisper Desk"; Filename: "{app}\WhisperDesk.exe"; AppUserModelID: "WhisperDesk.Desktop"

[Run]
Filename: "{app}\WhisperDesk.exe"; Description: "Open Whisper Desk"; Flags: nowait postinstall skipifsilent; Check: SetupVerified

[Code]
const
  EnvironmentKey = 'Environment';
  SettingsKey = 'Software\WhisperDesk';
  CliPathValue = 'InstallerPathEntry';

var
  DownloadPage: TDownloadWizardPage;
  CheckPage: TOutputProgressWizardPage;
  GpuPage: TInputOptionWizardPage;
  CacheDir, DataDir, Helper: String;
  ProbeCode: Integer;
  Verified, DependenciesReady, Checking: Boolean;

function PathEntryIndex(Paths: TArrayOfString; Directory: String): Integer;
var
  I: Integer;
begin
  Result := -1;
  for I := 0 to GetArrayLength(Paths) - 1 do
    if CompareText(RemoveBackslashUnlessRoot(RemoveQuotes(Trim(Paths[I]))), Directory) = 0 then begin
      Result := I;
      exit;
    end;
end;

procedure RemoveCliPath;
var
  Owned, PathValue, Updated: String;
  Paths, Retained: TArrayOfString;
  I, Entry: Integer;
begin
  if not RegQueryStringValue(HKCU, SettingsKey, CliPathValue, Owned) then exit;
  if RegQueryStringValue(HKCU, EnvironmentKey, 'Path', PathValue) then begin
    Paths := StringSplit(PathValue, [';'], stAll);
    Entry := PathEntryIndex(Paths, Owned);
    if Entry >= 0 then begin
      SetArrayLength(Retained, GetArrayLength(Paths) - 1);
      for I := 0 to GetArrayLength(Paths) - 1 do
        if I < Entry then Retained[I] := Paths[I]
        else if I > Entry then Retained[I - 1] := Paths[I];
      Updated := StringJoin(';', Retained);
      if not RegWriteExpandStringValue(HKCU, EnvironmentKey, 'Path', Updated) then begin
        Log('Could not remove the WhisperDesk user PATH entry.');
        exit;
      end;
    end;
  end;
  RegDeleteValue(HKCU, SettingsKey, CliPathValue);
  RegDeleteKeyIfEmpty(HKCU, SettingsKey);
end;

procedure UpdateCliPath;
var
  Directory, Owned, PathValue: String;
begin
  Directory := ExpandConstant('{app}');
  if RegQueryStringValue(HKCU, SettingsKey, CliPathValue, Owned) and
     ((CompareText(Owned, Directory) <> 0) or not WizardIsTaskSelected('clipath')) then RemoveCliPath;
  if not WizardIsTaskSelected('clipath') then exit;
  if not RegQueryStringValue(HKCU, EnvironmentKey, 'Path', PathValue) then PathValue := '';
  if PathEntryIndex(StringSplit(PathValue, [';'], stAll), Directory) >= 0 then exit;
  if PathValue <> '' then PathValue := PathValue + ';';
  if not RegWriteStringValue(HKCU, SettingsKey, CliPathValue, Directory) then
    RaiseException('Could not record ownership of the WhisperDesk user PATH entry.');
  if not RegWriteExpandStringValue(HKCU, EnvironmentKey, 'Path', PathValue + Directory) then begin
    RegDeleteValue(HKCU, SettingsKey, CliPathValue);
    RaiseException('Could not add WhisperDesk to the user PATH.');
  end;
end;

function SetupVerified: Boolean;
begin
  Result := Verified;
end;

function HelperRun(Command, OutputName: String; Gpu: Boolean): Integer;
var
  Parameters: String;
begin
  Parameters := '--setup-' + Command + ' --setup-root "' + DataDir +
    '" --setup-cache "' + CacheDir + '" --setup-output "' + DataDir + '\' + OutputName + '"';
  if Gpu then Parameters := Parameters + ' --require-cuda';
  Checking := True;
  try
    if not Exec(Helper, Parameters, '', SW_HIDE, ewWaitUntilTerminated, Result) then
      RaiseException('Could not start the setup checker.');
    Log(Format('WhisperDesk %s returned %d. Report: %s\%s', [Command, Result, DataDir, OutputName]));
  finally
    Checking := False;
  end;
end;

procedure DownloadLocked(DisplayName, URL, Filename, Hash: String);
var
  Cached: String;
begin
  Cached := CacheDir + '\' + Filename;
  if FileExists(Cached) then begin
    if CompareText(GetSHA256OfFile(Cached), Hash) = 0 then exit;
    DeleteFile(Cached);
  end;
  Log('Downloading locked dependency: ' + DisplayName);
  DownloadPage.Clear;
  DownloadPage.SetText('Downloading ' + DisplayName, 'Your recordings stay private. These files enable offline transcription.');
  DownloadPage.Add(URL, DisplayName, Hash);
  DownloadPage.Show;
  try
    DownloadPage.Download;
    if not CopyFile(ExpandConstant('{tmp}\') + DisplayName, Cached, False) then
      RaiseException('Could not save the verified download. Check free disk space.');
    DeleteFile(ExpandConstant('{tmp}\') + DisplayName);
  finally
    DownloadPage.Hide;
  end;
end;

#include ManifestInclude

procedure InitializeWizard;
begin
  DataDir := ExpandConstant('{localappdata}\WhisperDesk');
  CacheDir := DataDir + '\setup-cache';
  ForceDirectories(CacheDir);
  Helper := ExpandConstant('{tmp}\payload\WhisperDesk.exe');
  CheckPage := CreateOutputProgressPage('Checking your computer', 'Preparing private, offline transcription.');
  CheckPage.Show;
  try
    ExtractTemporaryFiles('{tmp}\payload\*');
    ProbeCode := HelperRun('probe', 'setup-probe.json', False);
  finally
    CheckPage.Hide;
  end;
  GpuPage := CreateInputOptionPage(wpSelectDir, 'Transcription acceleration',
    'Whisper Turbo runs locally on your computer.',
    'Setup downloads the model (about 1.6 GB). GPU mode also downloads native NVIDIA libraries (about 1.8 GB). A compatible NVIDIA driver is required; Python and the CUDA Toolkit are not.', False, False);
  GpuPage.Add('Enable NVIDIA GPU acceleration (recommended for live transcription)');
  GpuPage.Values[0] := ProbeCode = 0;
  if ExpandConstant('{param:CPU|0}') = '1' then GpuPage.Values[0] := False;
  GpuPage.CheckListBox.ItemEnabled[0] := ProbeCode <> 10;
  if ProbeCode = 11 then
    GpuPage.SubCaptionLabel.Caption := 'NVIDIA driver unavailable. Update it at nvidia.com/drivers, or continue in slower CPU mode.';
  DownloadPage := CreateDownloadPage('Downloading transcription files', 'This is a one-time download.', nil);
  DownloadPage.ShowBaseNameInsteadOfUrl := True;
  Verified := False;
  DependenciesReady := False;
end;

function NextButtonClick(CurPageID: Integer): Boolean;
begin
  if CurPageID = GpuPage.ID then DependenciesReady := False;
  Result := True;
end;

function UpdateReadyMemo(Space, NewLine, MemoUserInfo, MemoDirInfo, MemoTypeInfo,
  MemoComponentsInfo, MemoGroupInfo, MemoTasksInfo: String): String;
begin
  Result := MemoDirInfo + NewLine + NewLine + 'Private offline transcription:' + NewLine + Space + 'Whisper Turbo model downloaded and verified during setup.';
  if GpuPage.Values[0] then
    Result := Result + NewLine + Space + 'NVIDIA GPU mode: about 3.44 GB of downloads in total.'
  else
    Result := Result + NewLine + Space + 'CPU mode: about 1.62 GB of downloads; transcription is slower.';
  Result := Result + NewLine + Space + 'No Python, CUDA Toolkit or cuDNN installation required.';
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  FreeMB, TotalMB: Cardinal;
  RequiredMB: Cardinal;
  Code: Integer;
  NeedModel, NeedGpu: Boolean;
begin
  Result := '';
  if DependenciesReady then exit;
  try
    DeleteFile(DataDir + '\setup.cancel');
    CheckPage.SetText('Checking transcription files', 'Looking for a verified model and GPU libraries from an earlier installation.');
    CheckPage.Show;
    try
      Code := HelperRun('existing', 'setup-existing.json', GpuPage.Values[0]);
    finally
      CheckPage.Hide;
    end;
    if (Code < 20) or (Code > 23) then RaiseException('Could not check existing transcription files. Details: ' + DataDir + '\setup-existing.json');
    NeedModel := (Code = 20) or (Code = 22);
    NeedGpu := GpuPage.Values[0] and (Code < 22);
    RequiredMB := 1200;
    if NeedModel then RequiredMB := ModelSpaceMB;
    if NeedGpu then RequiredMB := RequiredMB + GpuSpaceMB;
    if not GetSpaceOnDisk(DataDir, True, FreeMB, TotalMB) or (FreeMB < RequiredMB) then
      RaiseException(Format('Setup needs approximately %d MB of free space for downloads and staging.', [RequiredMB]));
    if NeedModel then DownloadModelDependencies;
    if NeedGpu then DownloadGpuDependencies;
    CheckPage.Show;
    try
      if NeedModel or NeedGpu then begin
        CheckPage.SetText('Installing transcription files', 'Checking downloaded files and preparing the model. This may take a few minutes.');
        Code := HelperRun('stage', 'setup-stage.json', GpuPage.Values[0]);
        if Code <> 0 then RaiseException('Could not prepare the transcription files. Details: ' + DataDir + '\setup-stage.json');
      end;
      CheckPage.SetText('Checking transcription', 'Loading Whisper Turbo and running actual inference.');
      Code := HelperRun('verify', 'setup-verification.json', GpuPage.Values[0]);
      if Code <> 0 then begin
        if GpuPage.Values[0] then
          RaiseException('GPU transcription check failed. Update your NVIDIA driver or select CPU mode. Details: ' + DataDir + '\setup-verification.json');
        RaiseException('CPU transcription check failed. Details: ' + DataDir + '\setup-verification.json');
      end;
    finally
      CheckPage.Hide;
    end;
    DependenciesReady := True;
  except
    Log('WhisperDesk dependency preparation failed: ' + GetExceptionMessage);
    Result := GetExceptionMessage + #13#10 + 'You can retry. Completed, verified downloads are retained.';
  end;
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  Code: Integer;
begin
  if CurStep = ssPostInstall then begin
    Helper := ExpandConstant('{app}\WhisperDesk.exe');
    CheckPage.SetText('Checking installed application', 'Confirming the installed app can transcribe offline.');
    CheckPage.Show;
    try
      Code := HelperRun('verify', 'setup-verification.json', GpuPage.Values[0]);
      if Code <> 0 then RaiseException('Installed application verification failed. Run Setup again to repair it. Details: ' + DataDir + '\setup-verification.json');
      if GpuPage.Values[0] then
        Verified := SaveStringToFile(DataDir + '\installed.json', '{"schema":1,"installer":"{#ReleaseVersion}","gpu_enabled":true}', False)
      else
        Verified := SaveStringToFile(DataDir + '\installed.json', '{"schema":1,"installer":"{#ReleaseVersion}","gpu_enabled":false}', False);
      if not Verified then
        RaiseException('Could not save the installation marker.');
      UpdateCliPath;
      Verified := True;
    finally
      CheckPage.Hide;
    end;
  end;
end;

procedure CancelButtonClick(CurPageID: Integer; var Cancel, Confirm: Boolean);
begin
  if Checking then begin
    SaveStringToFile(DataDir + '\setup.cancel', 'cancel', False);
    Cancel := False;
    Confirm := False;
    CheckPage.SetText('Cancelling setup', 'Waiting for the current verification step to finish safely.');
  end;
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usPostUninstall then begin
    RemoveCliPath;
    if (not UninstallSilent) and (MsgBox('Also remove downloaded models, GPU libraries, setup cache and logs? Keeping them makes reinstalling faster.', mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES) then
      DelTree(ExpandConstant('{localappdata}\WhisperDesk'), True, True, True);
  end;
end;
