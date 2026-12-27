[Setup]
AppId=hun8902.CoolTarae
AppName=CoolTarae
AppVersion=1.3.0
AppPublisher=hun8902
AppPublisherURL=https://hun8902.github.io/CoolTarae/
AppSupportURL=https://github.com/hun8902/CoolTarae/issues
DefaultDirName={localappdata}\Programs\CoolTarae
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.22000
SetupIconFile=CoolTarae.ico
OutputDir=..\out
OutputBaseFilename=CoolTarae-1.3.0-windows-x64-setup
UninstallDisplayIcon={app}\CoolTarae.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
[Files]
Source: "..\build\Release\CoolTarae.exe"; DestDir: "{app}"; Flags: ignoreversion
[Icons]
Name: "{autoprograms}\CoolTarae"; Filename: "{app}\CoolTarae.exe"
[Run]
Filename: "{app}\CoolTarae.exe"; Description: "{cm:LaunchProgram,CoolTarae}"; Flags: nowait postinstall skipifsilent
