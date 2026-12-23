# CS_000.01_Rollout

Baut die Rollout-Pakete aller MWG-C#-Projekte (`D:\MWG\CSharp\CS_00x…`) – das Gegenstück zu `PY_000.11_RollOut`.
Die Projekte liegen als Geschwisterordner neben diesem Repo. Das Skript braucht nur PowerShell und das .NET-9-SDK.

```powershell
.\build_rollout.ps1                          # alle Apps
.\build_rollout.ps1 WLANMonitor FanMonitor   # nur diese Apps, die anderen Pakete bleiben
.\build_rollout.ps1 -NoInstall               # nur Pakete bauen, nichts installieren
.\build_rollout.ps1 -DesktopShortcut         # zusätzlich Verknüpfungen auf dem Desktop
.\build_rollout.ps1 -SelfContained           # .NET-Runtime ins Paket einbauen (größer, läuft ohne .NET)
```

| App | Projekt | Hinweis |
| --- | --- | --- |
| DesktopTiles | CS_001.01 | |
| ClockNotes | CS_002.01 | |
| SystemMonitor | CS_003.01 | |
| FanMonitor | CS_003.02 | Verknüpfungen mit „Als Administrator ausführen“ |
| WLANMonitor | CS_003.03 | |
| BluetoothMonitor | CS_003.04 | |

## Was passiert

1. **Bauen:** `dotnet publish -c Release` je App (ohne `.pdb`-Dateien).
2. **Packen:** `D:\Appspace\<Projektordner>-<Version>-windows-x86_64.zip` (`MWG_APPSPACE`) mit dem Ordner `<App>` darin.
   Die Version steht in der `.csproj` des Projekts (`<Version>`). Pakete älterer Versionen desselben Projekts werden entfernt.
3. **Installieren:** Das Paket wird aus dem ZIP heraus (so, wie es ein anderer PC bekäme) nach
   `%LOCALAPPDATA%\Programs\<App>` entpackt – derselbe Ort wie bei `install.ps1` der Projekte, die Daten in `D:\Dataspace`
   bleiben unberührt. Läuft die App gerade, bleibt ihr Ordner stehen („NICHT ersetzt“); das Paket ist trotzdem neu.
   Dann die App beenden und nur sie neu bauen. Startmenü-Verknüpfungen werden erneuert.
4. **Prüfsummen:** `SHA256SUMS` über alle ZIP-Dateien im Ordner (Format wie `sha256sum`, also auch die der Python-Pakete –
   beide Rollouts teilen sich `D:\Appspace`).

## Autostart und Dateien

Der Rollout richtet keinen Autostart ein; das macht weiterhin `install.ps1 -Autostart` (bzw. `-AutostartOnly` beim FanMonitor)
im jeweiligen Projekt. Auf einem anderen PC genügt das ZIP entpacken und `<App>.exe` starten (.NET-9-Desktop-Runtime nötig,
außer bei `-SelfContained`).
