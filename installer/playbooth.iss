; Makes the Windows installer. Run after `flutter build windows --release`:
;   ISCC.exe /DCrtDir="<Visual Studio>\VC\Redist\MSVC\<version>\x64\Microsoft.VC14x.CRT" installer\playbooth.iss
#define Version "1.0.0"
#define Build "..\build\windows\x64\runner\Release"

[Setup]
AppId={{5B0C6E1D-7C0B-4B7E-9C2A-3E9B6F1D8A47}
AppName=PlayBooth
AppVersion={#Version}
AppPublisher=helloiamSathya
AppPublisherURL=https://github.com/helloiamSathya/playbooth
VersionInfoVersion={#Version}
DefaultDirName={autopf}\PlayBooth
DisableProgramGroupPage=yes
; Installs for the current user, so no administrator password is needed.
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
LicenseFile=..\LICENSE
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\playbooth.exe
OutputDir=..\build\release
OutputBaseFilename=PlayBooth-{#Version}-Windows-Setup
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes

[Tasks]
Name: desktopicon; Description: "{cm:CreateDesktopIcon}"

[InstallDelete]
; Old engine parts must not stay behind after an update.
Type: filesandordirs; Name: "{app}\plugins"

[Files]
Source: "{#Build}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs
Source: "{#CrtDir}\*.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\LICENSE"; DestDir: "{app}"; DestName: "LICENSE.txt"; Flags: ignoreversion
Source: "..\THIRD_PARTY.md"; DestDir: "{app}"; DestName: "THIRD_PARTY.txt"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\PlayBooth"; Filename: "{app}\playbooth.exe"
Name: "{autodesktop}\PlayBooth"; Filename: "{app}\playbooth.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\playbooth.exe"; Description: "{cm:LaunchProgram,PlayBooth}"; Flags: nowait postinstall skipifsilent
