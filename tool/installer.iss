; Installationsprogramm für Windows, aufgerufen von tool/build_installer.ps1.
; Eine neuere Fassung aktualisiert die vorhandene Installation.
[Setup]
; Nie ändern, daran erkennt Windows die vorhandene Installation.
AppId={{44CF8F91-2C28-4DD5-AC2B-A19E0ADA88F6}
AppName=Vibess
AppVersion={#Version}
AppVerName=Vibess {#Version}
VersionInfoVersion={#FileVersion}
; Pro Benutzer, dadurch ohne Administratorrechte.
PrivilegesRequired=lowest
DefaultDirName={autopf}\Vibess
DisableDirPage=yes
DisableProgramGroupPage=yes
DisableReadyPage=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\vibess.exe
WizardStyle=modern
Compression=lzma2/max
SolidCompression=yes
; Schließt eine laufende App vor dem Aktualisieren.
CloseApplications=force
RestartApplications=no
OutputDir={#OutputDir}
OutputBaseFilename=vibess-setup

[Languages]
Name: "de"; MessagesFile: "compiler:Languages\German.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"

[InstallDelete]
; Reste der alten Fassung. Elo und Einstellungen liegen in %APPDATA% und bleiben.
Type: filesandordirs; Name: "{app}\data"
Type: files; Name: "{app}\*.dll"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Icons]
Name: "{autoprograms}\Vibess"; Filename: "{app}\vibess.exe"
Name: "{autodesktop}\Vibess"; Filename: "{app}\vibess.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\vibess.exe"; Description: "{cm:LaunchProgram,Vibess}"; Flags: nowait postinstall skipifsilent
