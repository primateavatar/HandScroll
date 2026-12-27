[Setup]
AppId=RexMachina.HandRiot
AppName=HandRiot
AppVersion=2.6.1
AppPublisher=Rex Machina Pte. Ltd.
AppPublisherURL=https://handriot.vercel.app/
AppSupportURL=https://handriot.vercel.app/support.html#feedback/win/2.6.1
AppUpdatesURL=https://handriot.vercel.app/support.html#updates/win/2.6.1
DefaultDirName={localappdata}\Programs\HandRiot
DefaultGroupName=HandRiot
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=lowest
MinVersion=10.0.22000
UninstallDisplayIcon={app}\HandRiot.exe
OutputDir=out
OutputBaseFilename=HandRiot-2.6.1-Windows-x64
SetupIconFile=logo.ico
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
DisableProgramGroupPage=yes
DisableWelcomePage=no
RestartApplications=no
[Files]
Source: "stage\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
[Icons]
Name: "{group}\HandRiot"; Filename: "{app}\HandRiot.exe"
[Run]
Filename: "{app}\HandRiot.exe"; Description: "Open HandRiot"; Flags: nowait postinstall skipifsilent
