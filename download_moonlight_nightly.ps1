<#
.SYNOPSIS
    Script de téléchargement et d'extraction de la dernière version Nightly de Moonlight pour Windows x64.
.DESCRIPTION
    Récupère le lien de la version Windows x64 depuis nightly.link, télécharge l'archive zip et l'extrait dans le dossier spécifié (par défaut: Documents\Moonlight-Nightly).
.PARAMETER TargetFolder
    Dossier de destination pour l'extraction (par défaut: C:\Users\<Nom>\Documents\Moonlight-Nightly).
.PARAMETER CreateShortcut
    Si présent, crée un raccourci sur le Bureau vers Moonlight.exe.
#>

param (
    [string]$TargetFolder = [System.IO.Path]::Combine([Environment]::GetFolderPath('MyDocuments'), 'Moonlight-Nightly'),
    [switch]$CreateShortcut
)

# Configuration
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$NightlyPageUrl = "https://nightly.link/moonlight-stream/moonlight-qt/workflows/build/master"

# Force l'encodage UTF-8 pour la console, sinon les caractères accentués
# s'affichent mal selon le codepage par défaut du terminal (notamment sous Windows PowerShell 5.1).
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

Write-Host "==================================================" -ForegroundColor Cyan
Write-Host " Moonlight Nightly Downloader (Windows x64)" -ForegroundColor Cyan
Write-Host "==================================================" -ForegroundColor Cyan
Write-Host ""

# Step 1: Récupération de la page nightly.link
Write-Host "[1/5] Recherche de la dernière version nightly..." -ForegroundColor Yellow
try {
    $webContent = Invoke-RestMethod -Uri $NightlyPageUrl -Headers @{ "User-Agent" = "Mozilla/5.0" }
} catch {
    Write-Host "[ERREUR] Impossible de contacter $NightlyPageUrl : $_" -ForegroundColor Red
    exit 1
}

# Step 2: Extraction de l'URL du zip x64
if ($webContent -match 'href="([^"]*Moonlight-Windows-x64-[^"]*\.zip)"') {
    $zipUrl = $Matches[1]
    $currentVersion = [System.IO.Path]::GetFileName($zipUrl)
    Write-Host "[OK] URL trouvée : $zipUrl" -ForegroundColor Green
} else {
    Write-Host "[ERREUR] Lien de téléchargement Moonlight-Windows-x64 introuvable sur la page." -ForegroundColor Red
    exit 1
}

# Step 3: Vérification de la version déjà installée
# Le nom du zip (ex: Moonlight-Windows-x64-2e13ed.zip) change à chaque nouveau build,
# on s'en sert de marqueur de version pour éviter de retélécharger/réextraire inutilement.
$exePath = Join-Path $TargetFolder "Moonlight.exe"
$versionFile = Join-Path $TargetFolder ".nightly-version"
$alreadyUpToDate = $false
if ((Test-Path -Path $exePath) -and (Test-Path -Path $versionFile)) {
    $installedVersion = (Get-Content -Path $versionFile -Raw -ErrorAction SilentlyContinue)
    if ($installedVersion -and $installedVersion.Trim() -eq $currentVersion) {
        $alreadyUpToDate = $true
    }
}

if ($alreadyUpToDate) {
    Write-Host "[2/5] Version déjà à jour ($currentVersion) - téléchargement ignoré." -ForegroundColor Green
} else {
    # Step 4: Téléchargement du fichier ZIP
    $tempZip = Join-Path $env:TEMP "Moonlight-Windows-x64-$([Guid]::NewGuid().ToString().Substring(0,8)).zip"
    Write-Host "[2/5] Téléchargement de l'archive vers $tempZip..." -ForegroundColor Yellow

    try {
        if (Get-Command curl.exe -ErrorAction SilentlyContinue) {
            curl.exe -s -L -o $tempZip $zipUrl
        } else {
            Invoke-WebRequest -Uri $zipUrl -OutFile $tempZip
        }
        Write-Host "[OK] Téléchargement terminé." -ForegroundColor Green
    } catch {
        Write-Host "[ERREUR] Échec du téléchargement : $_" -ForegroundColor Red
        exit 1
    }

    # Step 5: Extraction vers le dossier cible
    # Note: on extrait directement via System.IO.Compression plutôt que Expand-Archive,
    # car Expand-Archive passe par une COM Shell.Application très lente sous Windows PowerShell 5.1.
    Write-Host "[3/5] Extraction dans : $TargetFolder..." -ForegroundColor Yellow
    try {
        if (-not (Test-Path -Path $TargetFolder)) {
            New-Item -ItemType Directory -Path $TargetFolder -Force | Out-Null
        }

        Add-Type -AssemblyName System.IO.Compression
        Add-Type -AssemblyName System.IO.Compression.FileSystem

        $archive = [System.IO.Compression.ZipFile]::OpenRead($tempZip)
        try {
            foreach ($entry in $archive.Entries) {
                $destPath = [System.IO.Path]::Combine($TargetFolder, $entry.FullName)

                if ([string]::IsNullOrEmpty($entry.Name)) {
                    # Entrée de type dossier
                    New-Item -ItemType Directory -Path $destPath -Force | Out-Null
                    continue
                }

                $destDir = Split-Path -Path $destPath -Parent
                if (-not (Test-Path -Path $destDir)) {
                    New-Item -ItemType Directory -Path $destDir -Force | Out-Null
                }

                [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $destPath, $true)
            }
        } finally {
            $archive.Dispose()
        }

        Set-Content -Path $versionFile -Value $currentVersion -NoNewline
        Write-Host "[OK] Extraction réussie !" -ForegroundColor Green
    } catch {
        Write-Host "[ERREUR] Échec de l'extraction : $_" -ForegroundColor Red
    } finally {
        if (Test-Path -Path $tempZip) {
            Remove-Item -Path $tempZip -Force -ErrorAction SilentlyContinue
        }
    }
}

# Step 6: Optionnel - Création d'un raccourci sur le Bureau
if (Test-Path $exePath) {
    if ($CreateShortcut) {
        Write-Host "[4/5] Création du raccourci sur le Bureau..." -ForegroundColor Yellow
        $desktopPath = [Environment]::GetFolderPath('Desktop')
        $shortcutPath = Join-Path $desktopPath "Moonlight Nightly.lnk"

        $wshShell = New-Object -ComObject WScript.Shell
        $shortcut = $wshShell.CreateShortcut($shortcutPath)
        $shortcut.TargetPath = $exePath
        $shortcut.WorkingDirectory = $TargetFolder
        $shortcut.Description = "Moonlight Game Streaming (Nightly Build)"
        $shortcut.Save()

        Write-Host "[OK] Raccourci créé sur le Bureau : $shortcutPath" -ForegroundColor Green
    } else {
        Write-Host "[4/5] Moonlight.exe est prêt dans : $exePath" -ForegroundColor Yellow
    }
} else {
    Write-Host "[ATTENTION] Moonlight.exe non trouvé après extraction." -ForegroundColor Yellow
}

Write-Host ""
Write-Host "==================================================" -ForegroundColor Cyan
Write-Host " Opération terminée avec succès !" -ForegroundColor Green
Write-Host " Dossier : $TargetFolder" -ForegroundColor White
Write-Host "==================================================" -ForegroundColor Cyan
