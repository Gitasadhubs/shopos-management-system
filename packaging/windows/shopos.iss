; ShopOS installer (Inno Setup 6). build.ps1 compiles it and passes AppVersion, PayloadDir, OutputDir.
; Silent install: ShopOS-Setup-x.y.z.exe /VERYSILENT /SUPPRESSMSGBOXES /LOG=setup.log

#ifndef AppVersion
  #error Compile with packaging\windows\build.ps1
#endif

[Setup]
; Never change AppId: it is how an upgrade finds the existing install.
AppId={{8B7C1E52-4D3A-4F0E-9C61-5A2F7D9E3B14}
AppName=ShopOS
AppVersion={#AppVersion}
AppPublisher=ShopOS
AppPublisherURL=https://getshopos.online
AppSupportURL=https://github.com/Gitasadhubs/shopos-management-system/issues
DefaultDirName={autopf}\ShopOS
DisableProgramGroupPage=yes
DefaultGroupName=ShopOS
PrivilegesRequired=admin
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.17763
LicenseFile=..\..\LICENSE
OutputDir={#OutputDir}
OutputBaseFilename=ShopOS-Setup-{#AppVersion}
SetupIconFile={#PayloadDir}\shopos.ico
UninstallDisplayIcon={app}\shopos.ico
UninstallDisplayName=ShopOS
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
CloseApplications=no

[Files]
Source: "{#PayloadDir}\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs ignoreversion

[InstallDelete]
; The previous build's files, so old and new do not mix. Data lives in {commonappdata}\ShopOS.
Type: filesandordirs; Name: "{app}\app"

[Icons]
Name: "{group}\Back up now"; Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\scripts\backup.ps1"" -Interactive"; IconFilename: "{app}\shopos.ico"
Name: "{group}\Restore a backup"; Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\scripts\restore.ps1"""; IconFilename: "{app}\shopos.ico"
Name: "{group}\Reset a password"; Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\scripts\reset-password.ps1"""; IconFilename: "{app}\shopos.ico"
Name: "{group}\Backup folder"; Filename: "{commonappdata}\ShopOS\backups"

[Run]
; configure.ps1 makes the ShopOS shortcut, which opens the app at the port chosen on this computer.
Filename: "{commonprograms}\ShopOS\ShopOS.lnk"; Description: "Open ShopOS now"; Flags: postinstall shellexec skipifsilent skipifdoesntexist nowait

[UninstallRun]
Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\scripts\remove.ps1"""; Flags: runhidden waituntilterminated; RunOnceId: "RemoveShopOS"

[Code]
var
  SetupFailed: Boolean;

function RunScript(const Name: String): Boolean;
var
  ResultCode: Integer;
begin
  Result := Exec(ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'),
    '-NoProfile -ExecutionPolicy Bypass -File "' + ExpandConstant('{app}\scripts\') + Name + '"',
    '', SW_HIDE, ewWaitUntilTerminated, ResultCode) and (ResultCode = 0);
end;

// Upgrades: back up and stop the running install before its files are replaced.
function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  Result := '';
  if FileExists(ExpandConstant('{app}\scripts\stop.ps1')) then
    if not RunScript('stop.ps1') then
      Result := 'ShopOS could not be backed up and stopped, so nothing was changed. See ' + ExpandConstant('{commonappdata}\ShopOS\logs\backup.log') + '.';
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssPostInstall then begin
    WizardForm.StatusLabel.Caption := 'Setting up the database and starting ShopOS (this can take a few minutes)...';
    if not RunScript('configure.ps1') then begin
      SetupFailed := True;
      SuppressibleMsgBox('ShopOS was copied but could not be started.' + #13#10 + 'Details: ' + ExpandConstant('{commonappdata}\ShopOS\logs\install.log') + #13#10 + 'Running this installer again is safe.', mbError, MB_OK, IDOK);
    end;
  end;
end;

// A silent install must not report success when ShopOS did not start.
function GetCustomSetupExitCode: Integer;
begin
  if SetupFailed then Result := 1 else Result := 0;
end;

// The shop's data stays unless the person asks to delete it; a silent uninstall always keeps it.
procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if (CurUninstallStep = usPostUninstall) and not UninstallSilent and DirExists(ExpandConstant('{commonappdata}\ShopOS')) then
    if MsgBox('Also delete all shop data on this computer (sales, stock, customers, photos and backups)?' + #13#10#13#10 + 'Choose No to keep it for a later install.', mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES then
      if MsgBox('This cannot be undone. Delete everything?', mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES then
        DelTree(ExpandConstant('{commonappdata}\ShopOS'), True, True, True);
end;
