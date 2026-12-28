; The Windows installer beside the release zip. Built by scripts/build_windows_installer.sh, which passes AppVersion (from
; project.godot) and ExportDir (the finished Windows export) to the pinned Inno Setup (scripts/setup_innosetup.sh).
; It installs for the current user only and never touches %APPDATA%\Godot\app_userdata\space-combat-sim, where the game's
; saves and settings live (user://): no [InstallDelete] or [UninstallDelete] entry may name a folder outside {app}.

#ifndef AppVersion
  #error AppVersion is not defined: build with scripts/build_windows_installer.sh
#endif
#ifndef ExportDir
  #error ExportDir is not defined: build with scripts/build_windows_installer.sh
#endif

#define AppTitle "B5 Space Combat Sim"
#define AppExe "B5-Space-Combat-Sim.exe"
#define FileList "installed-files.txt"
#define Repo "..\..\"

[Setup]
; Never change AppId: it is how a newer version finds the older one.
AppId={{0757C08E-79BB-4BAF-9E9B-871C2891A10D}
AppName={#AppTitle}
AppVersion={#AppVersion}
AppPublisher=the space-combat-sim contributors
AppPublisherURL=https://github.com/jrssae/space-combat-sim
AppCopyright=Copyright (C) 2026 the space-combat-sim contributors, GPL-3.0
VersionInfoVersion={#AppVersion}
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
DefaultDirName={autopf}\{#AppTitle}
DisableProgramGroupPage=yes
DisableWelcomePage=no
LicenseFile={#Repo}LICENSE
InfoBeforeFile={#Repo}DISCLAIMER.md
WizardStyle=modern
SetupIconFile={#Repo}assets\generated\app_icon\icon.ico
WizardImageFile={#Repo}assets\generated\app_icon\icon.png
WizardSmallImageFile={#Repo}assets\generated\app_icon\icon.png
UninstallDisplayName={#AppTitle}
UninstallDisplayIcon={app}\{#AppExe}
; A running game holds the .exe, the .dll and the .pck open.
CloseApplications=yes
CloseApplicationsFilter=*.exe,*.dll,*.pck
RestartApplications=no
Compression=lzma2/ultra64
SolidCompression=yes
; The 32-bit compiler cannot hold this dictionary in its own memory.
LZMAUseSeparateProcess=yes
LZMANumBlockThreads=2

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
; The list comes first so that the code below can read it without unpacking the rest of the solid stream.
Source: "{#FileList}"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#ExportDir}\{#AppExe}"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#ExportDir}\B5-Space-Combat-Sim.console.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#ExportDir}\B5-Space-Combat-Sim.pck"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#ExportDir}\scs_native.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#Repo}LICENSE"; DestDir: "{app}"; DestName: "LICENSE.txt"; Flags: ignoreversion
Source: "{#Repo}DISCLAIMER.md"; DestDir: "{app}"; DestName: "DISCLAIMER.txt"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\{#AppTitle}"; Filename: "{app}\{#AppExe}"
Name: "{autodesktop}\{#AppTitle}"; Filename: "{app}\{#AppExe}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExe}"; Description: "{cm:LaunchProgram,{#AppTitle}}"; Flags: nowait postinstall skipifsilent

[Code]
{ Over an older version: deletes the files its list names and the new list does not. Only listed files are touched, so
  whatever else sits in a folder the player chose stays. }
procedure RemoveDroppedFiles;
var
  OldList, NewList: TArrayOfString;
  I, J: Integer;
  Name: String;
  Kept: Boolean;
begin
  if not LoadStringsFromFile(ExpandConstant('{app}\{#FileList}'), OldList) then
    exit;
  ExtractTemporaryFile('{#FileList}');
  if not LoadStringsFromFile(ExpandConstant('{tmp}\{#FileList}'), NewList) then
    exit;
  for I := 0 to GetArrayLength(OldList) - 1 do
  begin
    Name := Trim(OldList[I]);
    { A name is a file under the program folder, never a way out of it. }
    if (Name = '') or (Pos('..', Name) > 0) or (Pos(':', Name) > 0) or (Copy(Name, 1, 1) = '\') then
      continue;
    Kept := False;
    for J := 0 to GetArrayLength(NewList) - 1 do
      if CompareText(Name, Trim(NewList[J])) = 0 then
        Kept := True;
    if not Kept then
      DeleteFile(ExpandConstant('{app}\') + Name);
  end;
end;

{ The icon is square and the welcome and last pages' picture is tall: makes the picture square, half way down, so the icon
  is neither cut off nor stretched. }
procedure SquarePicture(Picture: TBitmapImage);
begin
  Picture.Stretch := True;
  Picture.Top := Picture.Top + (Picture.Height - Picture.Width) div 2;
  Picture.Height := Picture.Width;
end;

procedure InitializeWizard;
begin
  SquarePicture(WizardForm.WizardBitmapImage);
  SquarePicture(WizardForm.WizardBitmapImage2);
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssInstall then
    RemoveDroppedFiles;
end;
