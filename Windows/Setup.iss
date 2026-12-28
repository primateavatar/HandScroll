[Setup]
AppId=RexMachina.HandRiot
AppName=Fingermouse
AppVersion=2.9.2
AppPublisher=Rex Machina Pte. Ltd.
AppPublisherURL=https://fingermouse.app/
AppSupportURL=https://fingermouse.app/support.html#feedback/win/2.9.2
AppUpdatesURL=https://fingermouse.app/support.html#updates/win/2.9.2
DefaultDirName={localappdata}\Programs\Fingermouse
DefaultGroupName=Fingermouse
UsePreviousGroup=no
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=lowest
MinVersion=10.0.22000
UninstallDisplayIcon={app}\HandRiot.exe
OutputDir=out
OutputBaseFilename=Fingermouse-2.9.2-Windows-x64
SetupIconFile=logo.ico
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
DisableProgramGroupPage=yes
DisableWelcomePage=no
RestartApplications=no
UsePreviousAppDir=yes
[Files]
Source: "stage\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
[Icons]
Name: "{group}\Fingermouse"; Filename: "{app}\HandRiot.exe"
[Run]
Filename: "{app}\HandRiot.exe"; Description: "Open Fingermouse"; Flags: nowait postinstall skipifsilent
