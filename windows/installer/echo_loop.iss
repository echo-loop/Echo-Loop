; Echo Loop Windows 安装包，由 scripts/release_windows.sh 调用。
; 相对路径均以本文件所在目录为基准。

#ifndef AppVersion
  #error AppVersion is required, run scripts/release_windows.sh
#endif

[Setup]
; AppId 用于识别已安装版本并覆盖升级，发布后不可更改
AppId={{6F02230A-D484-48C1-9450-4E58BDE04FE4}
AppName=Echo Loop
AppVersion={#AppVersion}
AppPublisher=Echo Loop
; 安装到当前用户目录，不需要管理员权限
PrivilegesRequired=lowest
DefaultDirName={autopf}\Echo Loop
DisableProgramGroupPage=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\echo_loop.exe
OutputDir=..\..\build\release
Compression=lzma2
SolidCompression=yes
WizardStyle=modern

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Registry]
; 注册 echo-loop:// 协议，供网页登录与支付完成后跳回应用；卸载时一并移除
Root: HKA; Subkey: "Software\Classes\echo-loop"; ValueType: string; ValueData: "URL:Echo Loop"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\echo-loop"; ValueType: string; ValueName: "URL Protocol"; ValueData: ""
Root: HKA; Subkey: "Software\Classes\echo-loop\DefaultIcon"; ValueType: string; ValueData: "{app}\echo_loop.exe,0"
Root: HKA; Subkey: "Software\Classes\echo-loop\shell\open\command"; ValueType: string; ValueData: """{app}\echo_loop.exe"" ""%1"""

[Icons]
Name: "{autoprograms}\Echo Loop"; Filename: "{app}\echo_loop.exe"
Name: "{autodesktop}\Echo Loop"; Filename: "{app}\echo_loop.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\echo_loop.exe"; Description: "{cm:LaunchProgram,Echo Loop}"; Flags: nowait postinstall skipifsilent
