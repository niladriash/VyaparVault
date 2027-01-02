; Inno Setup 6 Script — VyaparVault (Windows x64)
; Build first:
;   flutter build windows --release --obfuscate --split-debug-info=build/symbols/windows
; Compile:
;   "C:\Program Files (x86)\Inno Setup 6\ISCC.exe" packaging\windows\installer.iss

#define MyAppName "VyaparVault"
#ifndef MyAppVersion
#define MyAppVersion "1.7.2"
#endif
#define MyAppPublisher "Niladri Ash (@niladriash)"
#define MyAppExeName "gst_billing_suite.exe"
#define BuildDir "..\..\build\windows\x64\runner\Release"

[Setup]
; Generate a fresh GUID in Inno Setup IDE (Tools -> Generate GUID) before first public release
AppId={{8F3B9A12-4C6D-4E7B-9A21-5D8E2F4A7C10}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
DefaultDirName={autopf}\{#MyAppName}
UsePreviousAppDir=yes
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\..\dist\windows
OutputBaseFilename=VyaparVaultSetup_v{#MyAppVersion}_x64
SetupIconFile=..\..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#MyAppExeName}
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
CloseApplicationsFilter=*.exe,*.dll
AppMutex=VyaparVaultSingleInstanceMutex

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
; Bundle entire Flutter Release directory unchanged (keeps data\app.so & plugin DLLs intact)
Source: "{#BuildDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
; Optional: place vc_redist.x64.exe next to this .iss file for fully offline PCs
Source: "vc_redist.x64.exe"; DestDir: "{tmp}"; Flags: deleteafterinstall skipifsourcedoesntexist; Check: NeedsVCRedist

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "{tmp}\vc_redist.x64.exe"; Parameters: "/install /quiet /norestart"; StatusMsg: "Installing Visual C++ Runtime..."; Flags: waituntilterminated skipifdoesntexist; Check: NeedsVCRedist
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent

[Code]
function NeedsVCRedist: Boolean;
var
  Installed: Cardinal;
begin
  Result := True;
  if RegQueryDWordValue(HKLM64, 'SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\x64', 'Installed', Installed) then
  begin
    if Installed = 1 then Result := False;
  end;
end;

// Note: Encrypted DB & signed PDFs live in %LOCALAPPDATA%\VyaparVault
// (or Flutter application support directory) and are intentionally NOT deleted
// on uninstall so financial records are never lost.
