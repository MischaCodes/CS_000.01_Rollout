<#
.SYNOPSIS
    Baut die Rollout-Pakete aller MWG-C#-Projekte neu (Gegenstueck zu PY_000.11_RollOut) - unter Windows 11.

.DESCRIPTION
    Je App: dotnet publish (Release), danach ein Paket "<Projektordner>-<Version>-windows-x86_64.zip" in D:\Appspace
    (MWG_APPSPACE) mit einem Ordner "<App>" darin, dazu die Pruefsummen in SHA256SUMS. Ein Neubau entfernt die Pakete
    aelterer Versionen desselben Projekts. Die Version steht in der .csproj des Projekts (<Version>).

    Danach wird jedes Paket aus dem ZIP heraus (also so, wie es ein anderer PC bekaeme) nach
    %LOCALAPPDATA%\Programs\<App> entpackt - derselbe Ort wie bei install.ps1 der Projekte; die Daten liegen getrennt
    in D:\Dataspace und bleiben unberuehrt. Laeuft die App gerade, bleibt ihr Ordner stehen ("NICHT ersetzt");
    das Paket in D:\Appspace ist trotzdem neu. Mit -NoInstall entfaellt das Entpacken.

    Startmenue-Verknuepfungen werden angelegt bzw. erneuert; Desktop-Verknuepfungen nur mit -DesktopShortcut.
    FanMonitor bekommt dabei das Flag "Als Administrator ausfuehren".

    Ohne Angabe werden alle Apps gebaut, sonst nur die genannten (Namen ohne Nummer, z. B. FanMonitor).
    Zum Bauen wird das .NET-9-SDK gebraucht; mit -SelfContained enthaelt das Paket die Runtime (groesser,
    laeuft auch ohne installiertes .NET).

.EXAMPLE
    .\build_rollout.ps1
    Baut alle fuenf Apps, packt sie und ersetzt die installierten Programme.

.EXAMPLE
    .\build_rollout.ps1 WLANMonitor FanMonitor -NoInstall
    Baut nur diese beiden Pakete, ohne sie zu installieren.
#>
[CmdletBinding()]
param(
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$Apps,
    [switch]$NoInstall,        # nur Pakete bauen, nichts entpacken
    [switch]$DesktopShortcut,  # zusaetzlich Verknuepfungen auf dem Desktop (MWG_DESKTOP)
    [switch]$SelfContained     # .NET-Runtime in die Pakete einbauen
)

$ErrorActionPreference = 'Stop'
$Platform = 'windows-x86_64'
$Root = Split-Path -Parent $PSScriptRoot      # ...\CSharp mit den Projektordnern

# Pakete (ZIP + SHA256SUMS): Appspace auf Laufwerk D:, sonst im Benutzerordner
$Out = $env:MWG_APPSPACE
if ([string]::IsNullOrWhiteSpace($Out)) {
    $Out = if (Test-Path 'D:\') { 'D:\Appspace' } else { Join-Path $env:USERPROFILE 'Appspace' }
}
$ProgramsDir = Join-Path $env:LOCALAPPDATA 'Programs'
$DesktopDir = $env:MWG_DESKTOP
if ([string]::IsNullOrWhiteSpace($DesktopDir)) { $DesktopDir = [Environment]::GetFolderPath('Desktop') }
$StartMenuDir = [Environment]::GetFolderPath('Programs')

# Die Apps: Name (= Programmdatei und Ordner im Paket), Projektordner, braucht das Programm Administratorrechte?
$AllApps = @(
    @{ Name = 'DesktopTiles';   Project = 'CS_001.01_DesktopTiles';   Admin = $false },
    @{ Name = 'ClockNotes';     Project = 'CS_002.01_ClockNotes';     Admin = $false },
    @{ Name = 'SystemMonitor';  Project = 'CS_003.01_SystemMonitor';  Admin = $false },
    @{ Name = 'FanMonitor';     Project = 'CS_003.02_FanMonitor';     Admin = $true  },
    @{ Name = 'WLANMonitor';    Project = 'CS_003.03_WLANMonitor';    Admin = $false },
    @{ Name = 'BluetoothMonitor'; Project = 'CS_003.04_BluetoothMonitor'; Admin = $false }
)

function Get-Selection {
    if (-not $Apps -or $Apps.Count -eq 0) { return $AllApps }
    $chosen = @()
    foreach ($wanted in $Apps) {
        $hit = $AllApps | Where-Object { $_.Name -ieq $wanted -or $_.Project -ieq $wanted }
        if (-not $hit) { throw "Unbekannte App '$wanted'. Bekannt: $(($AllApps | ForEach-Object { $_.Name }) -join ', ')" }
        $chosen += $hit
    }
    return $chosen
}

function Get-ProjectVersion([string]$csproj) {
    $m = [regex]::Match((Get-Content $csproj -Raw), '<Version>\s*([^<\s]+)\s*</Version>')
    if (-not $m.Success) { throw "Keine <Version> in $csproj gefunden." }
    return $m.Groups[1].Value
}

function Find-DotnetSdk {
    $cmd = Get-Command dotnet -ErrorAction SilentlyContinue
    if (-not $cmd) { throw '.NET-SDK nicht gefunden. Bitte installieren: winget install Microsoft.DotNet.SDK.9' }
    return $cmd.Source
}

function New-Shortcut([string]$Path, [string]$ExePath, [string]$Description, [bool]$Admin) {
    $shell = New-Object -ComObject WScript.Shell
    $lnk = $shell.CreateShortcut($Path)
    $lnk.TargetPath = $ExePath
    $lnk.WorkingDirectory = Split-Path -Parent $ExePath
    $lnk.Description = $Description
    $lnk.IconLocation = "$ExePath,0"
    $lnk.Save()
    if ($Admin) {
        # "Als Administrator ausfuehren" (Bit 0x20 im Flag-Byte 0x15 der .lnk-Datei)
        $bytes = [IO.File]::ReadAllBytes($Path)
        $bytes[0x15] = $bytes[0x15] -bor 0x20
        [IO.File]::WriteAllBytes($Path, $bytes)
    }
}

Add-Type -AssemblyName System.IO.Compression.FileSystem
$dotnet = Find-DotnetSdk
New-Item -ItemType Directory -Path $Out -Force | Out-Null
$work = Join-Path ([IO.Path]::GetTempPath()) ('MWG-Rollout-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $work | Out-Null
$report = @()

try {
    foreach ($app in Get-Selection) {
        $name = $app.Name
        $projectDir = Join-Path $Root $app.Project
        $csproj = Join-Path $projectDir "src\$name\$name.csproj"
        Write-Host "== $name" -ForegroundColor Cyan
        if (-not (Test-Path $csproj)) { throw "Projektdatei fehlt: $csproj" }
        $version = Get-ProjectVersion $csproj
        $entry = [ordered]@{ App = $name; Version = $version; Paket = ''; Installiert = '-' }

        # 1. Bauen
        $publish = Join-Path $work "publish\$name"
        $args = @('publish', $csproj, '-c', 'Release', '-o', $publish, '--nologo', '-v', 'quiet')
        if ($SelfContained) { $args += @('--self-contained', 'true', '-r', 'win-x64') }
        & $dotnet @args
        if ($LASTEXITCODE -ne 0) { throw "dotnet publish fuer $name ist fehlgeschlagen (Exit $LASTEXITCODE)." }
        if (-not (Test-Path (Join-Path $publish "$name.exe"))) { throw "$name.exe wurde nicht gebaut." }
        # Kein Debug-Ballast im Paket
        Get-ChildItem $publish -Filter *.pdb -Recurse | Remove-Item -Force

        # 2. Packen: <Out>\<Projektordner>-<Version>-windows-x86_64.zip mit dem Ordner <App> darin
        $stage = Join-Path $work "stage\$name"
        New-Item -ItemType Directory -Path $stage -Force | Out-Null
        Copy-Item $publish (Join-Path $stage $name) -Recurse
        $zipName = "$($app.Project)-$version-$Platform.zip"
        $zipPath = Join-Path $Out $zipName
        Get-ChildItem $Out -Filter "$($app.Project)-*-$Platform.zip" -ErrorAction SilentlyContinue | Remove-Item -Force
        [IO.Compression.ZipFile]::CreateFromDirectory($stage, $zipPath, [IO.Compression.CompressionLevel]::Optimal, $false)
        $entry.Paket = $zipName
        Write-Host ("   Paket: {0} ({1:N1} MB)" -f $zipName, ((Get-Item $zipPath).Length / 1MB))

        # 3. Installieren: aus dem ZIP heraus nach %LOCALAPPDATA%\Programs\<App>
        if ($NoInstall) { $report += [pscustomobject]$entry; continue }
        $target = Join-Path $ProgramsDir $name
        if (Get-Process -Name $name -ErrorAction SilentlyContinue) {
            $entry.Installiert = 'NICHT ersetzt (laeuft)'
            Write-Warning "$name laeuft: Ordner $target bleibt stehen. Beenden und nur diese App neu bauen."
        } else {
            $unpack = Join-Path $work "unpack\$name"
            [IO.Compression.ZipFile]::ExtractToDirectory($zipPath, $unpack)
            if (Test-Path $target) {
                # Sicherheitsnetz: nur einen Ordner loeschen, der nach dieser App aussieht.
                if ((Get-ChildItem $target -Force | Select-Object -First 1) -and -not (Test-Path (Join-Path $target "$name.exe"))) {
                    throw "Der Ordner '$target' enthaelt Dateien, aber kein $name.exe. Er wird nicht angefasst."
                }
                Remove-Item $target -Recurse -Force
            }
            New-Item -ItemType Directory -Path (Split-Path -Parent $target) -Force | Out-Null
            Copy-Item (Join-Path $unpack $name) $target -Recurse
            $exePath = Join-Path $target "$name.exe"
            New-Shortcut (Join-Path $StartMenuDir "$name.lnk") $exePath $name $app.Admin
            if ($DesktopShortcut) { New-Shortcut (Join-Path $DesktopDir "$name.lnk") $exePath $name $app.Admin }
            $entry.Installiert = $target
        }
        $report += [pscustomobject]$entry
    }

    # 4. Pruefsummen aller Pakete im Ausgabeordner (auch der Python-Pakete, die dort liegen; Format wie "sha256sum")
    $sums = Get-ChildItem $Out -Filter '*.zip' | Sort-Object Name | ForEach-Object {
        '{0}  ./{1}' -f (Get-FileHash $_.FullName -Algorithm SHA256).Hash.ToLower(), $_.Name
    }
    Set-Content -Path (Join-Path $Out 'SHA256SUMS') -Value $sums -Encoding ASCII
}
finally {
    Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host ''
$report | Format-Table -AutoSize
Write-Host "Pakete und SHA256SUMS: $Out"
