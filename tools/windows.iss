; The Windows installer, for Inno Setup 6. Built by tools/release.sh.
[Setup]
AppId=com.egebulut.amoledlive
AppName=amoled-live
AppVersion={#Version}
AppPublisher=Ege BULUT
AppPublisherURL=https://github.com/Ege-BULUT/amoled-live
DefaultDirName={autopf}\amoled-live
DisableProgramGroupPage=yes
; Installs for one user, without asking for administrator rights
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
SetupIconFile=icon.ico
UninstallDisplayIcon={app}\icon.ico
LicenseFile=..\LICENSE
OutputDir=..\out
OutputBaseFilename=amoled-live-{#Version}-windows-setup
SolidCompression=yes
WizardStyle=modern
CloseApplications=force

[Languages]
Name: "en"; MessagesFile: "compiler:Default.isl"
Name: "tr"; MessagesFile: "compiler:Languages\Turkish.isl"

[Files]
Source: "..\stage\amoled-live\amoled.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\stage\amoled-live\amoled-live.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "icon.ico"; DestDir: "{app}"

[Icons]
Name: "{autoprograms}\amoled-live"; Filename: "{app}\amoled-live.exe"; IconFilename: "{app}\icon.ico"

[Registry]
; Written by the app when "Start at login" is on. Removed with it.
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueName: "amoled-live"; Flags: dontcreatekey uninsdeletevalue

[Run]
Filename: "{app}\amoled-live.exe"; Description: "{cm:LaunchProgram,amoled-live}"; Flags: nowait postinstall skipifsilent
