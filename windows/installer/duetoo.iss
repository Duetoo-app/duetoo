; Spec 044 — Inno Setup installer definition for Duetoo for Windows (x64)
#ifndef MyAppVersion
  #define MyAppVersion "0.1.0"
#endif

[Setup]
AppId={{8D6B2A1E-9C4F-4E3A-B2D1-6E8F0C4A9B12}
AppName=Duetoo
AppVersion={#MyAppVersion}
AppPublisher=Duetoo
AppPublisherURL=https://github.com/Duetoo-app/duetoo
DefaultDirName={autopf}\Duetoo
DefaultGroupName=Duetoo
OutputDir=..\artifacts\installer
OutputBaseFilename=DuetooSetup-{#MyAppVersion}-x64
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
UninstallDisplayIcon={app}\Duetoo.exe
PrivilegesRequired=admin

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked
Name: "autostart"; Description: "Launch Duetoo when Windows starts"; GroupDescription: "Startup:"

[Files]
Source: "..\artifacts\publish\win-x64\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Duetoo"; Filename: "{app}\Duetoo.exe"; AppUserModelID: "Duetoo.Desktop.Host"
Name: "{autodesktop}\Duetoo"; Filename: "{app}\Duetoo.exe"; Tasks: desktopicon

[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "Duetoo"; ValueData: """{app}\Duetoo.exe"""; Flags: uninsdeletevalue; Tasks: autostart

[Run]
; Remove any existing rule first so upgrades never duplicate entries.
Filename: "netsh"; Parameters: "advfirewall firewall delete rule name=""Duetoo Host (TCP 7100)"""; Flags: runhidden waituntilterminated
Filename: "netsh"; Parameters: "advfirewall firewall add rule name=""Duetoo Host (TCP 7100)"" dir=in action=allow protocol=TCP localport=7100"; Flags: runhidden waituntilterminated
Filename: "{app}\Duetoo.exe"; Description: "{cm:LaunchProgram,Duetoo}"; Flags: nowait postinstall skipifsilent

[UninstallRun]
Filename: "netsh"; Parameters: "advfirewall firewall delete rule name=""Duetoo Host (TCP 7100)"""; Flags: runhidden waituntilterminated; RunOnceId: "RemoveDuetooFirewallRule"
