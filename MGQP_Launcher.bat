@echo off
setlocal
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$c = (Get-Content -LiteralPath '%~f0' -Encoding UTF8 | Select-Object -Skip 5) -join [Environment]::NewLine; Invoke-Expression $c"
exit /b %ERRORLEVEL%
param (

    [switch]$Updated

)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$Host.UI.RawUI.WindowTitle = "MGQ Paradox — Лаунчер и Автообновление"

$scriptDir = (Get-Location).Path

# ==============================================================================

#                  НАСТРОЙКИ ВЕРСИИ И GOOGLE ДИСКА

# ==============================================================================

# Версия и билд лаунчера (для системы автообновления самого себя)

$LAUNCHER_BUILD = 6
$LAUNCHER_VERSION = "1.4.0"

# ID публичной папки Google Диска с патчами и лаунчером

$GDRIVE_FOLDER_ID = "1FjIrgPgJ73-NsTz2XP0x39ohUbJ_aa7j"

# Резервная ссылка на MGQP_Launcher.bat на GitHub (используется, если Google Диск недоступен или поменял разметку)
$GITHUB_LAUNCHER_URL = "https://raw.githubusercontent.com/Glaive-Free-Fire/MGQP-Map-Editor/main/MGQP_Launcher.bat"

# Имя исполняемого файла игры

$GAME_EXE = "Game.exe"

# Имя локального файла с версией игры

$VERSION_FILE = Join-Path $scriptDir "patch_version.txt"

# ==============================================================================

function Write-Header {

    Clear-Host

    Write-Host "==================================================================" -ForegroundColor Cyan

    Write-Host "      MONSTER GIRL QUEST PARADOX — ЛАУНЧЕР ИГРЫ (v$LAUNCHER_VERSION)      " -ForegroundColor Yellow

    Write-Host "==================================================================" -ForegroundColor Cyan

    if ($Updated) {

        Write-Host " [✓] Лаунчер успешно обновлен до версии $LAUNCHER_VERSION!" -ForegroundColor Green

    }

    Write-Host ""

}

function Get-LocalVersion {

    if (Test-Path $VERSION_FILE) {

        $content = (Get-Content $VERSION_FILE -Raw).Trim()

        if ($content) { return $content }

    }

    return "Не установлена"

}

function Get-GDriveFiles {
    param ([string]$FolderId)
    $folderUrl = "https://drive.google.com/drive/folders/$FolderId"
    
    $raw = & curl.exe -s -L -k "$folderUrl"
    if ($LASTEXITCODE -ne 0 -or -not $raw) {
        try {
            $wc = New-Object System.Net.WebClient
            $wc.Headers.Add("User-Agent", "Mozilla/5.0")
            $wc.Encoding = [System.Text.Encoding]::UTF8
            $raw = $wc.DownloadString($folderUrl)
        } catch {
            return $null
        }
    }
    
    $html = $raw -join "`n"
    if (-not $html) { return $null }
    
    $res = [PSCustomObject]@{
        Patch = $null
        Launcher = $null
        GraphicsArchive = $null
        GraphicsManifest = $null
    }
    
    $seenIds = New-Object 'System.Collections.Generic.HashSet[string]'
    $patches = @()
    
    # Основной способ: актуальная HTML-разметка Google Диска (data-id + <strong class="DNoYtb">имя</strong>)
    $domRegex = 'data-id="([a-zA-Z0-9_-]{25,})"[^>]*>\s*<span[^>]*>\s*<strong[^>]*>([^<]+)</strong>'
    $domMatches = [regex]::Matches($html, $domRegex)
    foreach ($m in $domMatches) {
        $fileId = $m.Groups[1].Value
        $fileName = [System.Net.WebUtility]::HtmlDecode($m.Groups[2].Value).Trim()
        if (-not $seenIds.Add($fileId)) { continue }
        
        if ($fileName -eq 'graphics_manifest.txt') {
            if (-not $res.GraphicsManifest) {
                $res.GraphicsManifest = [PSCustomObject]@{ Id = $fileId; FileName = $fileName }
            }
            continue
        }
        
        if ($fileName -match '\.(?:zip|rar|7z)(?:\.zip)?$') {
            if ($fileName -match 'launcher' -or $fileName -eq 'MGQP_Launcher.zip') {
                if (-not $res.Launcher) {
                    $res.Launcher = [PSCustomObject]@{ Id = $fileId; FileName = $fileName }
                }
                continue
            }
            if ($fileName -match '^Graphics\.(?:zip|rar|7z)$') {
                if (-not $res.GraphicsArchive) {
                    $res.GraphicsArchive = [PSCustomObject]@{ Id = $fileId; FileName = $fileName }
                }
                continue
            }
            $verMatch = $fileName -match '\(([^)]+)\)'
            $version = if ($verMatch) { $Matches[1] } else { $fileName }
            $patches += [PSCustomObject]@{ Id = $fileId; FileName = $fileName; Version = $version }
        }
    }
    
    # Запасной способ 1: aria-label + ssk (без суффикса -0-16)
    if (-not $res.Patch -or -not $res.Launcher -or -not $res.GraphicsArchive -or -not $res.GraphicsManifest) {
        $ariaRegex = 'aria-label="([^"]+?\.(?:zip|rar|7z|txt)(?:\.zip)?)\s[^"]*"[^>]*?ssk=[''"][^''"]*?:([a-zA-Z0-9_-]{25,}?)(?:-\d+-\d+)?[''"]'
        $ariaMatches = [regex]::Matches($html, $ariaRegex)
        foreach ($m in $ariaMatches) {
            $fileName = [System.Net.WebUtility]::HtmlDecode($m.Groups[1].Value).Trim()
            $fileId = $m.Groups[2].Value
            if (-not $seenIds.Add($fileId)) { continue }
            
            if ($fileName -eq 'graphics_manifest.txt' -and -not $res.GraphicsManifest) {
                $res.GraphicsManifest = [PSCustomObject]@{ Id = $fileId; FileName = $fileName }
            } elseif ($fileName -match 'launcher' -or $fileName -eq 'MGQP_Launcher.zip') {
                if (-not $res.Launcher) { $res.Launcher = [PSCustomObject]@{ Id = $fileId; FileName = $fileName } }
            } elseif ($fileName -match '^Graphics\.(?:zip|rar|7z)$') {
                if (-not $res.GraphicsArchive) { $res.GraphicsArchive = [PSCustomObject]@{ Id = $fileId; FileName = $fileName } }
            } elseif ($fileName -match '\.(?:zip|rar|7z)(?:\.zip)?$') {
                $verMatch = $fileName -match '\(([^)]+)\)'
                $version = if ($verMatch) { $Matches[1] } else { $fileName }
                $patches += [PSCustomObject]@{ Id = $fileId; FileName = $fileName; Version = $version }
            }
        }
    }
    
    # Запасной способ 2: старый формат application/zip
    if ($patches.Count -eq 0 -or -not $res.Launcher -or -not $res.GraphicsArchive) {
        $regex = '\[\[null,"([a-zA-Z0-9_-]{25,})"],[^\]]*?application\/zip'
        $matches = [regex]::Matches($html, $regex)
        foreach ($m in $matches) {
            $fileId = $m.Groups[1].Value
            if (-not $seenIds.Add($fileId)) { continue }
            $idx = $m.Index
            $len = [Math]::Min(2500, $html.Length - $idx)
            $chunk = $html.Substring($idx, $len)
            if ($chunk -match '"([^"]+?\.(?:zip|rar|7z)(?:\.zip)?)"') {
                $fileName = $Matches[1]
                if ($fileName -match 'launcher' -or $fileName -eq 'MGQP_Launcher.zip') {
                    if (-not $res.Launcher) { $res.Launcher = [PSCustomObject]@{ Id = $fileId; FileName = $fileName } }
                } elseif ($fileName -match '^Graphics\.(?:zip|rar|7z)$') {
                    if (-not $res.GraphicsArchive) { $res.GraphicsArchive = [PSCustomObject]@{ Id = $fileId; FileName = $fileName } }
                } else {
                    $verMatch = $fileName -match '\(([^)]+)\)'
                    $version = if ($verMatch) { $Matches[1] } else { $fileName }
                    $patches += [PSCustomObject]@{ Id = $fileId; FileName = $fileName; Version = $version }
                }
            }
        }
    }
    
    if ($patches.Count -gt 0) {
        $res.Patch = $patches[0]
    }
    return $res
}

function Download-PatchFile {

    param (

        [string]$FileId,

        [string]$Destination,

        [switch]$Silent

    )

    $downloadUrl = "https://drive.usercontent.google.com/download?id=$FileId&export=download&authuser=0&confirm=t"

    $hasCurl = Get-Command "curl.exe" -ErrorAction SilentlyContinue

    if ($hasCurl) {

        if (-not $Silent) {

            Write-Host "Загрузка с Google Диска..." -ForegroundColor Gray

            & curl.exe -L -k -# -o $Destination $downloadUrl

        } else {

            & curl.exe -s -L -k -o $Destination $downloadUrl

        }

        if ($LASTEXITCODE -eq 0 -and (Test-Path $Destination) -and (Get-Item $Destination).Length -gt 1000) {

            return $true

        }

    }

    try {

        $webClient = New-Object System.Net.WebClient

        $webClient.Headers.Add("User-Agent", "Mozilla/5.0")

        $webClient.DownloadFile($downloadUrl, $Destination)

        return $true

    } catch {

        if (-not $Silent) {

            Write-Host "[!] Ошибка загрузки: $_" -ForegroundColor Red

        }

        return $false

    }

}

function Apply-LauncherUpdateIfNewer {
    param (
        [string]$NewBatPath,
        [string]$CurrentBatPath,
        [string]$SourceName = "Google Диск"
    )
    if (-not (Test-Path -LiteralPath $NewBatPath)) { return $false }

    $newContent = Get-Content -LiteralPath $NewBatPath -Raw -Encoding UTF8
    if (-not $newContent -or $newContent -notmatch '^\s*@echo off') {
        Remove-Item -LiteralPath $NewBatPath -Force -ErrorAction SilentlyContinue
        return $false
    }

    $remoteBuild = 0
    if ($newContent -match '\$LAUNCHER_BUILD\s*=\s*(\d+)') {
        $remoteBuild = [int]$Matches[1]
    }
    $remoteVerStr = "1.0.0"
    if ($newContent -match '\$LAUNCHER_VERSION\s*=\s*"([^"]+)"') {
        $remoteVerStr = $Matches[1]
    }

    if ($remoteBuild -gt $LAUNCHER_BUILD) {
        Write-Host ""
        Write-Host "Найдено обновление лаунчера (v$remoteVerStr, билд $remoteBuild) [источник: $SourceName]!" -ForegroundColor Cyan
        Write-Host "Автоматическое обновление лаунчера и перезапуск..." -ForegroundColor Green
        Start-Sleep -Seconds 1

        # Фоновый процесс замены файла после закрытия текущего батника
        $updaterCmd = "/c timeout /t 1 /nobreak >nul & move /y `"$NewBatPath`" `"$CurrentBatPath`" >nul & start `"`" `"$CurrentBatPath`" -Updated"
        Start-Process -FilePath "cmd.exe" -ArgumentList $updaterCmd
        exit 0
    } else {
        Remove-Item -LiteralPath $NewBatPath -Force -ErrorAction SilentlyContinue
        return $true
    }
}

function Update-LauncherFromGitHub {
    param (
        [string]$TempLauncherBat,
        [string]$CurrentBatPath
    )
    if (-not $GITHUB_LAUNCHER_URL) { return $false }

    $cacheBustUrl = "$GITHUB_LAUNCHER_URL`?t=$([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())"
    try {
        $hasCurl = Get-Command "curl.exe" -ErrorAction SilentlyContinue
        if ($hasCurl) {
            & curl.exe -s -L -k -f -o $TempLauncherBat $cacheBustUrl
            if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $TempLauncherBat)) {
                $wc = New-Object System.Net.WebClient
                $wc.Headers.Add("User-Agent", "Mozilla/5.0")
                $wc.DownloadFile($cacheBustUrl, $TempLauncherBat)
            }
        } else {
            $wc = New-Object System.Net.WebClient
            $wc.Headers.Add("User-Agent", "Mozilla/5.0")
            $wc.DownloadFile($cacheBustUrl, $TempLauncherBat)
        }

        return (Apply-LauncherUpdateIfNewer -NewBatPath $TempLauncherBat -CurrentBatPath $CurrentBatPath -SourceName "GitHub")
    } catch {
        if (Test-Path -LiteralPath $TempLauncherBat) { Remove-Item -LiteralPath $TempLauncherBat -Force -ErrorAction SilentlyContinue }
        return $false
    }
}

function Update-LauncherIfAvailable {
    param ($LauncherInfo)

    $tempLauncherZip = Join-Path $scriptDir "temp_launcher.zip"
    $tempLauncherBat = Join-Path $scriptDir "MGQP_Launcher.new"
    $currentBatPath = $MyInvocation.MyCommand.Path
    if (-not $currentBatPath) { $currentBatPath = Join-Path $scriptDir "MGQP_Launcher.bat" }

    $checkedGDrive = $false
    if ($LauncherInfo) {
        try {
            $dl = Download-PatchFile -FileId $LauncherInfo.Id -Destination $tempLauncherZip -Silent
            if ($dl -and (Test-Path -LiteralPath $tempLauncherZip)) {
                Add-Type -AssemblyName System.IO.Compression.FileSystem
                $zip = [System.IO.Compression.ZipFile]::OpenRead($tempLauncherZip)
                $entry = $zip.Entries | Where-Object { $_.Name -like "*Launcher*.bat" } | Select-Object -First 1
                if ($entry) {
                    [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $tempLauncherBat, $true)
                }
                $zip.Dispose()
                if (Test-Path -LiteralPath $tempLauncherZip) { Remove-Item -LiteralPath $tempLauncherZip -Force -ErrorAction SilentlyContinue }

                if (Test-Path -LiteralPath $tempLauncherBat) {
                    $checkedGDrive = Apply-LauncherUpdateIfNewer -NewBatPath $tempLauncherBat -CurrentBatPath $currentBatPath -SourceName "Google Диск"
                }
            }
        } catch {
            if (Test-Path -LiteralPath $tempLauncherZip) { Remove-Item -LiteralPath $tempLauncherZip -Force -ErrorAction SilentlyContinue }
            if (Test-Path -LiteralPath $tempLauncherBat) { Remove-Item -LiteralPath $tempLauncherBat -Force -ErrorAction SilentlyContinue }
        }
    }

    # Резервная проверка обновления лаунчера через GitHub, если Google Диск не отдал архив
    if (-not $checkedGDrive) {
        $null = Update-LauncherFromGitHub -TempLauncherBat $tempLauncherBat -CurrentBatPath $currentBatPath
    }
}

function Extract-PatchArchive {

    param (

        [string]$ZipPath,

        [string]$DestinationDir

    )

    Write-Host "Распаковка обновления в папку игры..." -ForegroundColor Cyan

    $hasTar = Get-Command "tar.exe" -ErrorAction SilentlyContinue

    if ($hasTar) {

        & tar.exe -xf $ZipPath -C $DestinationDir --exclude="*Launcher*.bat"

        if ($LASTEXITCODE -eq 0) { return $true }

    }

    try {

        Expand-Archive -Path $ZipPath -DestinationPath $DestinationDir -Force

        return $true

    } catch {

        Write-Host "[!] Ошибка распаковки: $_" -ForegroundColor Red

        return $false

    }

}

function Restore-GraphicsViaRange {
    param (
        $ArchiveInfo,
        $MissingSet,
        [string]$GraphicsDir
    )

    $url = "https://drive.usercontent.google.com/download?id=$($ArchiveInfo.Id)&export=download&authuser=0&confirm=t"
    Write-Host "Получение оглавления архива $($ArchiveInfo.FileName)..." -ForegroundColor Cyan

    # 1. Получаем общий размер архива через Range 0-0
    $hdr = & curl.exe -s -L -k -D - -r 0-0 -o NUL $url
    $hdrText = $hdr -join "`n"
    $rangeMatches = [regex]::Matches($hdrText, 'Content-Range:\s*bytes\s+\d+-\d+/(\d+)')
    if ($rangeMatches.Count -eq 0) {
        Write-Host " [!] Сервер не вернул Content-Range. Используйте скачивание полного архива." -ForegroundColor Yellow
        return $false
    }
    $totalSize = [int64]$rangeMatches[$rangeMatches.Count - 1].Groups[1].Value

    # 2. Скачиваем хвост 64 КБ (EOCD / ZIP64 EOCD)
    $tailStart = [Math]::Max([int64]0, $totalSize - 65536)
    $tailFile = Join-Path $scriptDir "temp_zip_tail.bin"
    $cdFile = Join-Path $scriptDir "temp_zip_cd.bin"
    $entryFile = Join-Path $scriptDir "temp_zip_entry.bin"

    try {
        & curl.exe -s -L -k -r "$tailStart-$($totalSize - 1)" -o $tailFile $url
        if (-not (Test-Path -LiteralPath $tailFile)) { return $false }
        $tail = [System.IO.File]::ReadAllBytes($tailFile)

        $eocdPos = -1
        for ($i = $tail.Length - 22; $i -ge 0; $i--) {
            if ($tail[$i] -eq 0x50 -and $tail[$i+1] -eq 0x4B -and $tail[$i+2] -eq 0x05 -and $tail[$i+3] -eq 0x06) {
                $eocdPos = $i
                break
            }
        }
        if ($eocdPos -lt 0) { return $false }

        $cdSize = [int64][BitConverter]::ToUInt32($tail, $eocdPos + 12)
        $cdOffset = [int64][BitConverter]::ToUInt32($tail, $eocdPos + 16)

        $locPos = $eocdPos - 20
        if ($locPos -ge 0 -and $tail[$locPos] -eq 0x50 -and $tail[$locPos+1] -eq 0x4B -and $tail[$locPos+2] -eq 0x06 -and $tail[$locPos+3] -eq 0x07) {
            $zip64EocdOffset = [BitConverter]::ToInt64($tail, $locPos + 8)
            $rel64 = [int]($zip64EocdOffset - $tailStart)
            if ($rel64 -ge 0 -and ($rel64 + 56) -le $tail.Length) {
                $cdSize = [BitConverter]::ToInt64($tail, $rel64 + 40)
                $cdOffset = [BitConverter]::ToInt64($tail, $rel64 + 48)
            }
        }

        # 3. Скачиваем Central Directory
        $cdMb = [Math]::Round($cdSize / 1048576.0, 2)
        Write-Host "Загрузка оглавления архива ($cdMb МБ)..." -ForegroundColor Gray
        $cdEnd = $cdOffset + $cdSize - 1
        & curl.exe -s -L -k -r "$cdOffset-$cdEnd" -o $cdFile $url
        if (-not (Test-Path -LiteralPath $cdFile)) { return $false }
        $cd = [System.IO.File]::ReadAllBytes($cdFile)
        if ($cd.Length -lt $cdSize) { return $false }

        # 4. Ищем нужные файлы в Central Directory
        $targets = @()
        $pos = 0
        while ($pos + 46 -le $cd.Length) {
            if ($cd[$pos] -ne 0x50 -or $cd[$pos+1] -ne 0x4B -or $cd[$pos+2] -ne 0x01 -or $cd[$pos+3] -ne 0x02) { break }
            $flags = [BitConverter]::ToUInt16($cd, $pos + 8)
            $method = [BitConverter]::ToUInt16($cd, $pos + 10)
            $compSize = [int64][BitConverter]::ToUInt32($cd, $pos + 20)
            $uncompSize = [int64][BitConverter]::ToUInt32($cd, $pos + 24)
            $nameLen = [BitConverter]::ToUInt16($cd, $pos + 28)
            $extraLen = [BitConverter]::ToUInt16($cd, $pos + 30)
            $commentLen = [BitConverter]::ToUInt16($cd, $pos + 32)
            $localOff = [int64][BitConverter]::ToUInt32($cd, $pos + 42)

            $enc = if (($flags -band 0x800) -ne 0) { [System.Text.Encoding]::UTF8 } else { [System.Text.Encoding]::GetEncoding(437) }
            $rawName = $enc.GetString($cd, $pos + 46, $nameLen)

            if ($extraLen -gt 0 -and ($compSize -eq 0xFFFFFFFF -or $uncompSize -eq 0xFFFFFFFF -or $localOff -eq 0xFFFFFFFF)) {
                $ep = $pos + 46 + $nameLen
                $eEnd = $ep + $extraLen
                while ($ep + 4 -le $eEnd) {
                    $tag = [BitConverter]::ToUInt16($cd, $ep)
                    $sz = [BitConverter]::ToUInt16($cd, $ep + 2)
                    if ($tag -eq 0x0001) {
                        $vp = $ep + 4
                        if ($uncompSize -eq 0xFFFFFFFF) { $uncompSize = [BitConverter]::ToInt64($cd, $vp); $vp += 8 }
                        if ($compSize -eq 0xFFFFFFFF) { $compSize = [BitConverter]::ToInt64($cd, $vp); $vp += 8 }
                        if ($localOff -eq 0xFFFFFFFF) { $localOff = [BitConverter]::ToInt64($cd, $vp); $vp += 8 }
                        break
                    }
                    $ep += 4 + $sz
                }
            }

            if (-not $rawName.EndsWith('/')) {
                $norm = $rawName.Replace('\', '/')
                if ($norm.StartsWith("Graphics/", [System.StringComparison]::OrdinalIgnoreCase)) {
                    $norm = $norm.Substring(9)
                }
                if ($MissingSet.Contains($norm)) {
                    $targets += [PSCustomObject]@{
                        NormPath   = $norm
                        Method     = $method
                        CompSize   = $compSize
                        UncompSize = $uncompSize
                        LocalOff   = $localOff
                    }
                }
            }
            $pos += 46 + $nameLen + $extraLen + $commentLen
        }

        if ($targets.Count -eq 0) {
            Write-Host " [!] Отсутствующие файлы не найдены внутри оглавления архива." -ForegroundColor Yellow
            return $false
        }

        Write-Host "Найдено в архиве для точечной докачки: $($targets.Count) из $($MissingSet.Count)" -ForegroundColor Cyan
        $restored = 0
        $idx = 0
        foreach ($t in $targets) {
            $idx++
            Write-Host " [$idx/$($targets.Count)] $($t.NormPath) ($([Math]::Ceiling($t.CompSize / 1024.0)) КБ)..." -ForegroundColor Gray
            $fetchLen = 1024 + $t.CompSize
            $rangeEnd = [Math]::Min($totalSize - 1, $t.LocalOff + $fetchLen - 1)
            & curl.exe -s -L -k -r "$($t.LocalOff)-$rangeEnd" -o $entryFile $url
            if (-not (Test-Path -LiteralPath $entryFile)) { continue }

            $eb = [System.IO.File]::ReadAllBytes($entryFile)
            if ($eb.Length -lt 30 -or $eb[0] -ne 0x50 -or $eb[1] -ne 0x4B -or $eb[2] -ne 0x03 -or $eb[3] -ne 0x04) { continue }
            $lhNameLen = [BitConverter]::ToUInt16($eb, 26)
            $lhExtraLen = [BitConverter]::ToUInt16($eb, 28)
            $dataStart = 30 + $lhNameLen + $lhExtraLen

            if ($eb.Length -lt ($dataStart + $t.CompSize)) {
                $exactEnd = $t.LocalOff + $dataStart + $t.CompSize - 1
                & curl.exe -s -L -k -r "$($t.LocalOff)-$exactEnd" -o $entryFile $url
                $eb = [System.IO.File]::ReadAllBytes($entryFile)
                if ($eb.Length -lt ($dataStart + $t.CompSize)) { continue }
            }

            $targetPath = Join-Path $GraphicsDir ($t.NormPath.Replace('/', '\'))
            $targetDir = Split-Path $targetPath -Parent
            if (-not (Test-Path -LiteralPath $targetDir)) {
                $null = New-Item -ItemType Directory -Path $targetDir -Force
            }

            if ($t.Method -eq 0) {
                $fs = [System.IO.File]::Create($targetPath)
                $fs.Write($eb, $dataStart, [int]$t.UncompSize)
                $fs.Close()
                $restored++
            } elseif ($t.Method -eq 8) {
                $ms = New-Object System.IO.MemoryStream($eb, $dataStart, [int]$t.CompSize)
                $ds = New-Object System.IO.Compression.DeflateStream($ms, [System.IO.Compression.CompressionMode]::Decompress)
                $fs = [System.IO.File]::Create($targetPath)
                $ds.CopyTo($fs)
                $fs.Close(); $ds.Dispose(); $ms.Dispose()
                if ((Get-Item -LiteralPath $targetPath).Length -eq $t.UncompSize) {
                    $restored++
                }
            }
        }

        Write-Host " [✓] Точечно восстановлено файлов графики: $restored из $($MissingSet.Count)" -ForegroundColor Green
        return ($restored -gt 0)
    } catch {
        Write-Host " [!] Ошибка при точечной загрузке: $_" -ForegroundColor Red
        return $false
    } finally {
        if (Test-Path -LiteralPath $tailFile) { Remove-Item -LiteralPath $tailFile -Force -ErrorAction SilentlyContinue }
        if (Test-Path -LiteralPath $cdFile) { Remove-Item -LiteralPath $cdFile -Force -ErrorAction SilentlyContinue }
        if (Test-Path -LiteralPath $entryFile) { Remove-Item -LiteralPath $entryFile -Force -ErrorAction SilentlyContinue }
    }
}

function Check-And-Restore-Graphics {
    param (
        $ManifestInfo,
        $ArchiveInfo
    )
    if (-not $ManifestInfo) { return }

    Write-Host "Проверка целостности графики (по манифесту)..." -ForegroundColor Gray
    $tempManifest = Join-Path $scriptDir "temp_graphics_manifest.txt"
    $dlManifest = Download-PatchFile -FileId $ManifestInfo.Id -Destination $tempManifest -Silent
    if (-not $dlManifest -or -not (Test-Path $tempManifest)) {
        Write-Host " [!] Не удалось загрузить graphics_manifest.txt." -ForegroundColor DarkGray
        return
    }

    $graphicsDir = Join-Path $scriptDir "Graphics"
    $missingSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)

    $firstLine = [System.IO.File]::ReadLines($tempManifest, [System.Text.Encoding]::UTF8) | Select-Object -First 1
    if ($firstLine -match '^\s*<(!DOCTYPE|html)') {
        Write-Host " [!] Ошибка загрузки graphics_manifest.txt (получена HTML-страница)." -ForegroundColor Red
        Remove-Item $tempManifest -Force -ErrorAction SilentlyContinue
        return
    }

    foreach ($line in [System.IO.File]::ReadLines($tempManifest, [System.Text.Encoding]::UTF8)) {
        $rel = $line.Trim()
        if (-not $rel) { continue }
        $winRel = $rel.Replace('/', '\')
        $localPath = Join-Path $graphicsDir $winRel
        if (-not [System.IO.File]::Exists($localPath)) {
            $null = $missingSet.Add($rel.Replace('\', '/'))
        }
    }

    Remove-Item $tempManifest -Force -ErrorAction SilentlyContinue

    if ($missingSet.Count -eq 0) {
        Write-Host " [✓] Вся графика на месте." -ForegroundColor Green
        return
    }

    Write-Host ""
    Write-Host " [!] Обнаружено отсутствующих файлов графики: $($missingSet.Count)" -ForegroundColor Yellow
    if (-not $ArchiveInfo) {
        Write-Host " [!] Архив Graphics.zip не найден на Google Диске." -ForegroundColor Red
        return
    }

    Write-Host "Выберите действие:"
    Write-Host "  [1] Докачать только отсутствующие файлы (быстро, без скачивания всего архива) (Enter)" -ForegroundColor Green
    Write-Host "  [2] Скачать весь $($ArchiveInfo.FileName) и извлечь отсутствующие файлы" -ForegroundColor Yellow
    Write-Host "  [3] Пропустить и запустить игру" -ForegroundColor Gray
    Write-Host ""

    $gChoice = Read-Host "Ваш выбор"
    if ($gChoice -eq "3") { return }

    if ($gChoice -eq "" -or $gChoice -eq "1") {
        $rangeOk = Restore-GraphicsViaRange -ArchiveInfo $ArchiveInfo -MissingSet $missingSet -GraphicsDir $graphicsDir
        if ($rangeOk) { return }
        Write-Host "Переход к скачиванию полного архива? (y/n)" -ForegroundColor Yellow
        $fallbackChoice = Read-Host
        if ($fallbackChoice -ne "y" -and $fallbackChoice -ne "Y") { return }
    } elseif ($gChoice -ne "2") {
        return
    }

    $tempGraphicsZip = Join-Path $scriptDir "temp_graphics.zip"
    Write-Host ""
    $dlZip = Download-PatchFile -FileId $ArchiveInfo.Id -Destination $tempGraphicsZip
    if (-not $dlZip -or -not (Test-Path $tempGraphicsZip)) {
        Write-Host " [!] Не удалось скачать $($ArchiveInfo.FileName)." -ForegroundColor Red
        return
    }

    Write-Host "Извлечение отсутствующих файлов графики..." -ForegroundColor Cyan
    $restored = 0
    try {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $zip = [System.IO.Compression.ZipFile]::OpenRead($tempGraphicsZip)
        foreach ($entry in $zip.Entries) {
            if ([string]::IsNullOrEmpty($entry.Name)) { continue }
            $norm = $entry.FullName.Replace('\', '/')
            if ($norm.StartsWith("Graphics/", [System.StringComparison]::OrdinalIgnoreCase)) {
                $norm = $norm.Substring(9)
            }
            if ($missingSet.Contains($norm)) {
                $targetPath = Join-Path $graphicsDir ($norm.Replace('/', '\'))
                $targetDir = Split-Path $targetPath -Parent
                if (-not (Test-Path -LiteralPath $targetDir)) {
                    $null = New-Item -ItemType Directory -Path $targetDir -Force
                }
                [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $targetPath, $true)
                $restored++
            }
        }
        $zip.Dispose()
        Write-Host " [✓] Восстановлено файлов графики: $restored из $($missingSet.Count)" -ForegroundColor Green
    } catch {
        Write-Host " [!] Ошибка при извлечении графики: $_" -ForegroundColor Red
    } finally {
        if (Test-Path $tempGraphicsZip) { Remove-Item $tempGraphicsZip -Force -ErrorAction SilentlyContinue }
    }
}

function Start-Game {

    $gamePath = Join-Path $scriptDir $GAME_EXE

    if (Test-Path $gamePath) {

        Write-Host ""

        Write-Host "Запуск $GAME_EXE..." -ForegroundColor Green

        Start-Process -FilePath $gamePath -WorkingDirectory $scriptDir

        Start-Sleep -Seconds 1

        exit 0

    } else {

        Write-Host ""

        Write-Host "[!] Ошибка: Файл $GAME_EXE не найден!" -ForegroundColor Red

        Write-Host "Убедитесь, что лаунчер находится в корневой папке игры рядом с $GAME_EXE." -ForegroundColor Yellow

        Write-Host "Текущий путь: $scriptDir" -ForegroundColor Gray

        Write-Host ""

        Write-Host "Нажмите любую клавишу для выхода..."

        $null = $Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")

        exit 1

    }

}

# --- ОСНОВНАЯ ЛОГИКА ---

Write-Header

$localVer = Get-LocalVersion

Write-Host "Установленная версия патча: " -NoNewline

Write-Host "$localVer" -ForegroundColor Yellow

Write-Host "Проверка обновлений на Google Диске..." -ForegroundColor Gray

$gdriveFiles = Get-GDriveFiles -FolderId $GDRIVE_FOLDER_ID

if ($gdriveFiles) {

    # 1. Проверяем наличие обновления самого лаунчера (Google Диск -> резерв GitHub)
    Update-LauncherIfAvailable -LauncherInfo $gdriveFiles.Launcher

    # 2. Проверяем наличие обновления патча игры

    $latestPatch = $gdriveFiles.Patch

    if ($latestPatch) {

        $remoteVer = $latestPatch.Version

        $fileId = $latestPatch.Id

        $fileName = $latestPatch.FileName

        if ($remoteVer -ne $localVer) {

            Write-Host ""

            Write-Host "Найдено обновление игры: $remoteVer" -ForegroundColor Green

            Write-Host "Файл: $fileName" -ForegroundColor Gray

            Write-Host ""

            Write-Host "Выберите действие:"

            Write-Host "  [1] Скачать и установить обновление, затем запустить игру (Enter)" -ForegroundColor Green

            Write-Host "  [2] Запустить игру без обновления" -ForegroundColor Yellow

            Write-Host "  [0] Выход" -ForegroundColor Gray

            Write-Host ""

            $choice = Read-Host "Ваш выбор"

            if ($choice -eq "" -or $choice -eq "1") {

                Write-Host ""

                $tempZip = Join-Path $scriptDir "temp_patch.zip"

                $dlSuccess = Download-PatchFile -FileId $fileId -Destination $tempZip

                if ($dlSuccess) {

                    $extractSuccess = Extract-PatchArchive -ZipPath $tempZip -DestinationDir $scriptDir

                    if ($extractSuccess) {

                        # Очистка устаревшего кэша базы данных

                        $exUpdate = Join-Path $scriptDir "Data\ExDataUpdate.rvdata2"

                        $exData = Join-Path $scriptDir "Data\DataEx.rvdata2"

                        if (Test-Path $exUpdate) { Remove-Item $exUpdate -Force -ErrorAction SilentlyContinue }

                        if (Test-Path $exData) { Remove-Item $exData -Force -ErrorAction SilentlyContinue }

                        Set-Content -Path $VERSION_FILE -Value $remoteVer -Encoding UTF8

                        Write-Host "Патч $remoteVer успешно установлен!" -ForegroundColor Green

                    }

                    if (Test-Path $tempZip) { Remove-Item $tempZip -Force }

                }

            } elseif ($choice -eq "0") {

                exit 0

            }

        } else {

            Write-Host "У вас установлена последняя версия игры ($localVer)." -ForegroundColor Green

            Write-Host "Запуск игры через 2 секунды..." -ForegroundColor Gray

            Start-Sleep -Seconds 2

        }

    } else {
        Write-Host "Файлы патчей на Google Диске не найдены." -ForegroundColor DarkGray
    }

    # 3. Проверяем целостность графики по манифесту
    if ($gdriveFiles.GraphicsManifest) {
        Check-And-Restore-Graphics -ManifestInfo $gdriveFiles.GraphicsManifest -ArchiveInfo $gdriveFiles.GraphicsArchive
    }

    Write-Host "Запуск игры через 2 секунды..." -ForegroundColor Gray
    Start-Sleep -Seconds 2
} else {

    # Резервная проверка обновления самого лаунчера через GitHub
    Update-LauncherIfAvailable -LauncherInfo $null
    Write-Host "Не удалось проверить обновления на Google Диске (нет сети или доступ ограничен)." -ForegroundColor DarkGray

    Write-Host "Запуск игры через 2 секунды..." -ForegroundColor Gray

    Start-Sleep -Seconds 2

}

Start-Game
