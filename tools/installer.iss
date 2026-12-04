; tools/installer.iss : Napoleon War Windows 安装包（Inno Setup 6）
; 构建：ISCC.exe tools\installer.iss
; 产物：dist/NapoleonWar_Setup_1.9.0.exe

#define MyAppName "Napoleon War"
#define MyAppVersion "1.9.0"
#define MyAppPublisher "sx1922"
#define MyAppURL "https://github.com/sx1922/NapoleonWar"
#define MyAppExeName "NapoleonWar.exe"

[Setup]
AppId={{B7D4C2A0-6F1E-4A53-9B8C-2D5F6A7B8C91}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}
AppUpdatesURL={#MyAppURL}/releases
DefaultDirName={localappdata}\Programs\NapoleonWar
DefaultGroupName=Napoleon War
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=..\dist
OutputBaseFilename=NapoleonWar_Setup_{#MyAppVersion}
SetupIconFile=..\assets\icon.ico
UninstallDisplayIcon={app}\{#MyAppExeName}
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
VersionInfoVersion=1.9.0.0
VersionInfoCompany={#MyAppPublisher}
VersionInfoDescription=Napoleon War 拿破仑战争 安装程序
VersionInfoProductName={#MyAppName}
VersionInfoProductVersion={#MyAppVersion}
CloseApplications=yes
RestartApplications=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "创建桌面快捷方式 / Create a desktop shortcut"; GroupDescription: "附加任务 / Additional tasks"; Flags: unchecked

[Files]
Source: "..\dist\NapoleonWar\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Napoleon War"; Filename: "{app}\{#MyAppExeName}"; WorkingDir: "{app}"
Name: "{group}\卸载 Napoleon War"; Filename: "{uninstallexe}"
Name: "{autodesktop}\Napoleon War"; Filename: "{app}\{#MyAppExeName}"; WorkingDir: "{app}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "启动 Napoleon War / Launch Napoleon War"; Flags: nowait postinstall skipifsilent
