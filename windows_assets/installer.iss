; Hanna Business — Windows installer (Inno Setup 6).
; CI chalata hai:  ISCC.exe /DAppVersion=1.0.0 /DSourceDir=<Release folder> /DOutDir=<output> windows_assets\installer.iss
;
; - Admin ki zaroorat nahi: user ke apne folder (%LOCALAPPDATA%\Programs\Hanna Business) mein install hota hai.
; - Visual C++ runtime DLLs Release folder mein pehle se hain (build.yml), is liye alag install nahi chahiye.
; - Data (DB, settings) %APPDATA%\Hanna Solutions\Hanna Business mein hai — uninstall / update par NAHI mitta.

#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif
#ifndef SourceDir
  #define SourceDir "..\build\windows\x64\runner\Release"
#endif
#ifndef OutDir
  #define OutDir "..\installer_out"
#endif

#define AppName "Hanna Business"
#define AppExe "ah_developer_kiryana_store.exe"

[Setup]
; Hanna Business ka apna AppId (Kiryana wali Hanna POS se alag) — ab kabhi na badlein, isi se update pehchana jata hai.
AppId={{332B8646-2AE7-40B2-AACF-D4E9197668E1}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher=Hanna Solutions
VersionInfoVersion={#AppVersion}
VersionInfoCompany=Hanna Solutions
VersionInfoProductName={#AppName}
UninstallDisplayName={#AppName}
DefaultDirName={localappdata}\Programs\{#AppName}
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
OutputDir={#OutDir}
; Naam fix — app ke andar update aur publish-update isi naam ko dhoondte hain.
OutputBaseFilename=HannaBusiness-Setup
SetupIconFile=app_icon.ico
UninstallDisplayIcon={app}\{#AppExe}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
; Chalti app band karwa kar update kare (DB file lock na rahe).
CloseApplications=force
RestartApplications=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Desktop par shortcut banayein"; GroupDescription: "Shortcuts:"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs; Excludes: "vc_redist.x64.exe,PEHLE_PARHEIN.txt"

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\{#AppExe}"
Name: "{group}\{#AppName} Uninstall"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExe}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExe}"; Description: "Hanna Business abhi kholein"; Flags: nowait postinstall
