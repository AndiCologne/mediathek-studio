; Installer für Mediathek Studio (Windows)
; Wird von GitHub Actions gebaut:  ISCC /DAppVersion=0.3.0 /DQuelle=...\app /DAusgabe=... MediathekStudio.iss

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#ifndef Quelle
  #define Quelle "..\..\ausgabe\app"
#endif
#ifndef Ausgabe
  #define Ausgabe "..\..\ausgabe"
#endif

[Setup]
AppId={{6F3B2C1E-8A7D-4E5F-9B0C-1D2E3F4A5B6C}
AppName=Mediathek Studio
AppVersion={#AppVersion}
AppVerName=Mediathek Studio {#AppVersion}
AppPublisher=Mediathek Studio (Open Source)
AppPublisherURL=https://github.com/AndiCologne/mediathek-studio
AppSupportURL=https://github.com/AndiCologne/mediathek-studio/issues
; Ohne Administratorrechte in den Benutzerordner installieren
PrivilegesRequired=lowest
DefaultDirName={localappdata}\Programs\Mediathek Studio
DisableDirPage=yes
DisableProgramGroupPage=yes
DisableReadyPage=yes
DisableWelcomePage=no
OutputDir={#Ausgabe}
OutputBaseFilename=MediathekStudio-Setup-{#AppVersion}
SetupIconFile=..\MediathekStudio\Assets\icon.ico
UninstallDisplayIcon={app}\MediathekStudio.exe
UninstallDisplayName=Mediathek Studio
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=yes

[Languages]
Name: "german"; MessagesFile: "compiler:Languages\German.isl"

[Tasks]
Name: "desktopicon"; Description: "Symbol auf dem Desktop anlegen"; GroupDescription: "Zusätzliche Symbole:"

[Files]
Source: "{#Quelle}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Mediathek Studio"; Filename: "{app}\MediathekStudio.exe"
Name: "{autodesktop}\Mediathek Studio"; Filename: "{app}\MediathekStudio.exe"; Tasks: desktopicon
Name: "{autoprograms}\Mediathek Studio deinstallieren"; Filename: "{uninstallexe}"

[UninstallDelete]
; Was die App selbst im Programmordner anlegt
Type: filesandordirs; Name: "{app}"

[Run]
Filename: "{app}\MediathekStudio.exe"; Description: "Mediathek Studio jetzt starten"; Flags: nowait postinstall skipifsilent

[Code]
{ Beim Deinstallieren fragen, ob auch Einstellungen und zwischengespeicherte Daten weg sollen. }
procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if (CurUninstallStep = usPostUninstall) and (not UninstallSilent) then
  begin
    if MsgBox('Sollen auch deine Einstellungen, gespeicherten Filter und die zwischengespeicherten Daten (Filmliste, Bewertungen, etwa 500 MB) gelöscht werden?' + #13#10#13#10 +
              'Deine geladenen Filme bleiben in jedem Fall erhalten.', mbConfirmation, MB_YESNO) = IDYES then
    begin
      DelTree(ExpandConstant('{userappdata}\MediathekStudio'), True, True, True);
      DelTree(ExpandConstant('{localappdata}\MediathekStudio'), True, True, True);
    end;
  end;
end;
