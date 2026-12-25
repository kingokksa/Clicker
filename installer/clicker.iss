#ifndef Version
#define Version "1.0.0"
#endif
#ifndef OutputName
#define OutputName "Clicker-setup"
#endif

[Setup]
AppName=Clicker
AppVersion={#Version}
DefaultDirName={autopf}\Clicker
DefaultGroupName=Clicker
OutputDir=..\
OutputBaseFilename={#OutputName}
Compression=lzma2
SolidCompression=yes
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=lowest
DisableProgramGroupPage=yes

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Tasks]
Name: "desktopicon"; Description: "创建桌面快捷方式"; GroupDescription: "附加任务："

[Icons]
Name: "{group}\Clicker"; Filename: "{app}\clicker.exe"
Name: "{autodesktop}\Clicker"; Filename: "{app}\clicker.exe"; Tasks: desktopicon

[Registry]
Root: HKCU; Subkey: "Software\Classes\clicker"; ValueType: string; ValueName: ""; ValueData: "URL:Clicker Protocol"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\clicker"; ValueType: string; ValueName: "URL Protocol"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\clicker\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\clicker.exe"" ""%1"""

[Run]
Filename: "{app}\clicker.exe"; Description: "启动 Clicker"; Flags: nowait postinstall skipifsilent
