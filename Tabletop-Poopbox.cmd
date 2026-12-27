@echo off
setlocal
title Tabletop Poopbox
set "POOPBOX_LAUNCHER=%~f0"
powershell.exe -NoLogo -NoProfile -Command "$ErrorActionPreference='Stop'; $s=[IO.File]::ReadAllText($env:POOPBOX_LAUNCHER); $m='###'+' POWERSHELL ###'; try { & ([ScriptBlock]::Create($s.Substring($s.IndexOf($m)+$m.Length))); exit 0 } catch { Write-Host ('Error: '+$_.Exception.Message) -ForegroundColor Red; exit 1 }"
if errorlevel 1 (
  if not "%POOPBOX_SELF_TEST%"=="1" pause
  exit /b 1
)
exit /b 0
### POWERSHELL ###
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$repo = '24tonsofcement/pooptop'
$assetName = 'Tabletop-Poopbox-project.zip'
$headers = @{ 'User-Agent' = 'Tabletop-Poopbox-Launcher'; 'Accept' = 'application/vnd.github+json' }
$root = Join-Path $env:LOCALAPPDATA 'Tabletop Poopbox'
$versions = Join-Path $root 'versions'
$runtime = Join-Path $root 'Godot-4.3'
$engineName = 'Godot_v4.3-stable_win64.exe'
$consoleName = 'Godot_v4.3-stable_win64_console.exe'
$engineZipHash = '8F2C75B734BD956027AE3CA92C41F78B5D5A255DACC0F20E4E3C523C545AD410'
function Check-Version([string]$version) {
    if ($version -notmatch '^(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})$') { throw "Invalid game version." }
    return [version]$version
}
function Validate-Metadata($version, $hash, $bytes, $url) {
    $v = Check-Version $version
    if ([string]$hash -notmatch '^[0-9a-fA-F]{64}$' -or [long]$bytes -lt 1 -or [long]$bytes -gt 67108864) { throw 'Invalid game package metadata.' }
    $releaseUrl = "https://github.com/$repo/releases/download/v$version/$assetName"
    $fallbackUrl = "https://raw.githubusercontent.com/$repo/main/dist/$assetName"
    if ($url -cne $releaseUrl -and $url -cne $fallbackUrl) { throw 'Unexpected download address.' }
    return [pscustomobject]@{Version=$v; Sha256=([string]$hash).ToUpperInvariant(); Bytes=[long]$bytes; Url=$url}
}
function Get-Update {
    try {
        $release = Invoke-RestMethod -Uri "https://api.github.com/repos/$repo/releases/latest" -Headers $headers -TimeoutSec 15
    } catch {
        if (-not $_.Exception.Response -or [int]$_.Exception.Response.StatusCode -ne 404) { throw }
        $manifest = Invoke-RestMethod -Uri "https://raw.githubusercontent.com/$repo/main/dist/release.json" -Headers @{'User-Agent'='Tabletop-Poopbox-Launcher'} -TimeoutSec 15
        if ($manifest.asset -cne $assetName) { throw 'Unexpected fallback package.' }
        return Validate-Metadata $manifest.version $manifest.sha256 $manifest.bytes "https://raw.githubusercontent.com/$repo/main/dist/$assetName"
    }
    if ($release.draft -or $release.prerelease -or $release.tag_name -notmatch '^v(\d+\.\d+\.\d+)$') { throw 'Invalid release.' }
    $version = $Matches[1]
    $assets = @($release.assets | Where-Object { $_.name -ceq $assetName -and $_.state -eq 'uploaded' })
    if ($assets.Count -ne 1 -or $assets[0].digest -notmatch '^sha256:([a-fA-F0-9]{64})$') { throw 'Missing verified game package in release.' }
    $digest = $Matches[1]
    return Validate-Metadata $version $digest $assets[0].size $assets[0].browser_download_url
}
function Download-File($url, $dest, $hash, [long]$bytes=0) {
    Invoke-WebRequest -UseBasicParsing -Uri $url -UserAgent 'Tabletop-Poopbox-Launcher' -OutFile $dest -TimeoutSec 180
    if ($bytes -gt 0 -and (Get-Item -LiteralPath $dest).Length -ne $bytes) { throw 'Incomplete download.' }
    if ((Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash -cne $hash.ToUpperInvariant()) { throw 'Download checksum does not match; package rejected.' }
}
function Expand-VerifiedZip([string]$archivePath,[string]$destination,[long]$limit) {
    [IO.Directory]::CreateDirectory($destination) | Out-Null
    $base = [IO.Path]::GetFullPath($destination).TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
    $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $archive = [IO.Compression.ZipFile]::OpenRead($archivePath)
    try {
        if ($archive.Entries.Count -gt 5000) { throw 'Too many ZIP entries.' }
        [long]$total = 0
        foreach ($entry in $archive.Entries) {
            $name = $entry.FullName
            if ($name.StartsWith('/') -or $name.Contains('\') -or $name.Contains(':')) { throw 'Unsafe ZIP path.' }
            $parts = $name.TrimEnd('/').Split('/')
            foreach ($part in $parts) {
                if ([string]::IsNullOrWhiteSpace($part) -or $part -in @('.','..','.godot','.git') -or $part -match '[<>:"|?*\x00-\x1f]' -or $part -match '[. ]$' -or $part -match '^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\.|$)') { throw 'Unsafe ZIP path.' }
            }
            $target = [IO.Path]::GetFullPath((Join-Path $destination ($parts -join [IO.Path]::DirectorySeparatorChar)))
            if (-not $target.StartsWith($base,[StringComparison]::OrdinalIgnoreCase) -or -not $seen.Add($target)) { throw 'Duplicate or unsafe ZIP path.' }
            $total += $entry.Length
            if ($total -gt $limit) { throw 'ZIP exceeds extraction limit.' }
            if ($name.EndsWith('/')) { [IO.Directory]::CreateDirectory($target) | Out-Null; continue }
            [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target)) | Out-Null
            $inputStream = $entry.Open()
            try {
                $outputStream = [IO.File]::Open($target,[IO.FileMode]::CreateNew)
                try { $inputStream.CopyTo($outputStream) } finally { $outputStream.Dispose() }
            } finally { $inputStream.Dispose() }
            if ((Get-Item -LiteralPath $target -Force).Length -ne $entry.Length) { throw 'Incorrect extracted file size.' }
        }
    } finally { $archive.Dispose() }
}
function Get-Installed {
    $candidates = @()
    foreach ($item in (Get-ChildItem -LiteralPath $versions -Directory -ErrorAction SilentlyContinue)) {
        try {
            $v = Check-Version $item.Name
            $project = Join-Path $item.FullName 'Tabletop Poopbox'
            if ((Test-Path -LiteralPath (Join-Path $item.FullName '.ready')) -and (Test-Path -LiteralPath (Join-Path $project 'project.godot'))) {
                $candidates += [pscustomobject]@{Version=$v; Project=$project}
            }
        } catch { continue }
    }
    return ($candidates | Sort-Object Version -Descending | Select-Object -First 1)
}
function Ensure-Engine {
    $exe = Join-Path $runtime $engineName
    $console = Join-Path $runtime $consoleName
    if ((Test-Path -LiteralPath $exe) -and (Test-Path -LiteralPath $console)) { return }
    Write-Host 'Downloading Godot 4.3 (one-time setup)...'
    $temp = Join-Path $root ('runtime-' + [guid]::NewGuid().ToString('N'))
    [IO.Directory]::CreateDirectory($temp) | Out-Null
    try {
        $zip = Join-Path $temp 'godot.zip'
        $expanded = Join-Path $temp 'engine'
        Download-File 'https://github.com/godotengine/godot/releases/download/4.3-stable/Godot_v4.3-stable_win64.exe.zip' $zip $engineZipHash
        Expand-VerifiedZip $zip $expanded 419430400
        $found = @(Get-ChildItem -LiteralPath $expanded -Recurse -File -Filter $engineName)
        if ($found.Count -ne 1 -or -not (Test-Path -LiteralPath (Join-Path $found[0].Directory.FullName $consoleName))) { throw 'Godot executables not found.' }
        [IO.Directory]::CreateDirectory($runtime) | Out-Null
        Copy-Item -LiteralPath $found[0].FullName -Destination $exe -Force
        Copy-Item -LiteralPath (Join-Path $found[0].Directory.FullName $consoleName) -Destination $console -Force
    } finally { Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue }
}
function Install-Game($update) {
    $version = $update.Version.ToString()
    $final = Join-Path $versions $version
    if (Test-Path -LiteralPath $final) { throw "Version $version already exists but is incomplete. Remove only that incomplete version folder and retry." }
    $temp = Join-Path $root ('stage-' + [guid]::NewGuid().ToString('N'))
    [IO.Directory]::CreateDirectory($temp) | Out-Null
    try {
        $zip = Join-Path $temp 'game.zip'
        $expanded = Join-Path $temp 'expanded'
        Write-Host "Downloading Tabletop Poopbox $version..."
        Download-File $update.Url $zip $update.Sha256 $update.Bytes
        Expand-VerifiedZip $zip $expanded 268435456
        $project = Join-Path $expanded 'Tabletop Poopbox'
        $config = Join-Path $project 'project.godot'
        if (-not (Test-Path -LiteralPath $config) -or -not (Test-Path -LiteralPath (Join-Path $project 'main.tscn'))) { throw 'Invalid game package.' }
        $contents = Get-Content -LiteralPath $config -Raw
        if ($contents -notmatch '(?m)^config/name="Tabletop Poopbox"\r?$' -or $contents -notmatch ('(?m)^config/version="' + [regex]::Escape($version) + '"\r?$')) { throw 'Game version does not match the download.' }
        Write-Host 'Preparing game assets...'
        $log = Join-Path $temp 'import.txt'
        $err = Join-Path $temp 'errors.txt'
        $proc = Start-Process -FilePath (Join-Path $runtime $consoleName) -ArgumentList ('--headless --path "{0}" --editor --import --quit' -f $project) -Wait -PassThru -NoNewWindow -RedirectStandardOutput $log -RedirectStandardError $err
        if ($proc.ExitCode -ne 0 -or ((Get-Content -LiteralPath $log,$err -Raw) -join "`n") -match '(SCRIPT ERROR|Parse Error|Failed to load script)') { throw 'Godot could not prepare the update.' }
        New-Item -Path (Join-Path $expanded '.ready') -ItemType File | Out-Null
        Move-Item -LiteralPath $expanded -Destination $final
    } finally { Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue }
}
function Test-Launcher {
    $v = Check-Version '0.10.0'
    if ($v -le (Check-Version '0.9.9')) { throw 'Version comparison failed.' }
    $good = Validate-Metadata '0.3.0' ('a'*64) 42 "https://raw.githubusercontent.com/$repo/main/dist/$assetName"
    if ($good.Bytes -ne 42) { throw 'Metadata validation failed.' }
    $rejected=$false
    try { Validate-Metadata '0.3.0' ('a'*64) 42 'https://example.com/a.zip' | Out-Null } catch { $rejected=$true }
    if (-not $rejected) { throw 'Foreign URL accepted.' }
    $testRoot=Join-Path ([IO.Path]::GetTempPath()) ('poopbox-test-'+[guid]::NewGuid().ToString('N'))
    [IO.Directory]::CreateDirectory($testRoot) | Out-Null
    try {
        $zip=Join-Path $testRoot 'fixture.zip'
        $z=[IO.Compression.ZipFile]::Open($zip,[IO.Compression.ZipArchiveMode]::Create)
        $entry=$z.CreateEntry('Tabletop Poopbox/project.godot')
        $writer=[IO.StreamWriter]::new($entry.Open()); $writer.Write('fixture'); $writer.Dispose(); $z.Dispose()
        $expanded=Join-Path $testRoot 'good'
        Expand-VerifiedZip $zip $expanded 1024
        if ((Get-Content -LiteralPath (Join-Path $expanded 'Tabletop Poopbox/project.godot') -Raw) -ne 'fixture') { throw 'Valid extraction failed.' }
        $bad=Join-Path $testRoot 'bad.zip'
        $z=[IO.Compression.ZipFile]::Open($bad,[IO.Compression.ZipArchiveMode]::Create)
        [void]$z.CreateEntry('../escape.txt'); $z.Dispose()
        $rejected=$false
        try { Expand-VerifiedZip $bad (Join-Path $testRoot 'bad') 1024 } catch { $rejected=$true }
        if (-not $rejected -or (Test-Path -LiteralPath (Join-Path $testRoot 'escape.txt'))) { throw 'ZIP traversal accepted.' }
        $distribution=Join-Path (Split-Path -Parent $env:POOPBOX_LAUNCHER) 'dist'
        $localPackage=Join-Path $distribution $assetName
        if (Test-Path -LiteralPath $localPackage) {
            $metadata=Get-Content -LiteralPath (Join-Path $distribution 'release.json') -Raw | ConvertFrom-Json
            if ((Get-FileHash -LiteralPath $localPackage -Algorithm SHA256).Hash -ine $metadata.sha256) { throw 'Release package checksum incorrect.' }
            $gamePath=Join-Path $testRoot 'game'
            Expand-VerifiedZip $localPackage $gamePath 268435456
            if (-not (Test-Path -LiteralPath (Join-Path $gamePath 'Tabletop Poopbox/project.godot'))) { throw 'Release project missing.' }
            Write-Host 'PASS: actual game release archive'
        }
    } finally { Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue }
    Write-Host 'PASS: launcher version, metadata and archive safety'
}
if ($env:POOPBOX_SELF_TEST -eq '1') { Test-Launcher; return }
if (-not [Environment]::Is64BitOperatingSystem) { throw 'Windows 64-bit is required.' }
[IO.Directory]::CreateDirectory($versions) | Out-Null
$mutex=[Threading.Mutex]::new($false,'Local\TabletopPoopboxLauncher')
$locked=$false
try {
    try { $locked=$mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $locked=$true }
    if (-not $locked) { throw 'The launcher is already running.' }
    $installed=Get-Installed
    Write-Host 'Checking for updates...'
    $update=$null
    try { $update=Get-Update } catch { if (-not $installed) { throw }; Write-Host 'Update check unavailable. Starting the installed game.' }
    Ensure-Engine
    if ($update -and (-not $installed -or $update.Version -gt $installed.Version)) {
        try { Install-Game $update; $installed=Get-Installed } catch {
            if (-not $installed) { throw }
            Write-Host ('Update failed; using installed version. ' + $_.Exception.Message) -ForegroundColor Yellow
        }
    }
    if (-not $installed) { throw 'No working game installation was found.' }
    Write-Host ('Starting Tabletop Poopbox ' + $installed.Version + '...')
    Start-Process -FilePath (Join-Path $runtime $engineName) -ArgumentList ('--path "{0}"' -f $installed.Project)
} finally { if ($locked) { $mutex.ReleaseMutex() }; $mutex.Dispose() }
