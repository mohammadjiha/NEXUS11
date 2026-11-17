; Installer for the NEXUS Club Admin desktop program (lib/main_admin.dart).
;
; Built by .github/workflows/build_admin_windows.yml, which passes:
;   /DAppVersion=<pubspec version>   /DSourceDir=<flutter Release folder>
;
; Installs per user (no administrator password needed on the club PC), adds a
; Start-menu entry and a desktop shortcut, and can be removed from
; Settings > Apps like any other program.

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#ifndef SourceDir
  #define SourceDir "..\..\build\windows\x64\runner\Release"
#endif

[Setup]
AppId={{6C1C4E2A-6F55-4C7B-9C55-8E2B3E1A7A11}
AppName=NEXUS Admin
AppVersion={#AppVersion}
AppPublisher=NEXUS
DefaultDirName={localappdata}\Programs\NEXUS Admin
DefaultGroupName=NEXUS Admin
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputBaseFilename=NEXUS-Admin-Setup-{#AppVersion}
OutputDir=..\..\build\installer
SetupIconFile=app_icon.ico
UninstallDisplayIcon={app}\NEXUS_Admin.exe
Compression=lzma2
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
WizardStyle=modern

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\NEXUS Admin"; Filename: "{app}\NEXUS_Admin.exe"
Name: "{group}\Uninstall NEXUS Admin"; Filename: "{uninstallexe}"
Name: "{userdesktop}\NEXUS Admin"; Filename: "{app}\NEXUS_Admin.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\NEXUS_Admin.exe"; Description: "{cm:LaunchProgram,NEXUS Admin}"; Flags: nowait postinstall skipifsilent
