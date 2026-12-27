<#
.SYNOPSIS
    Binary-safely pulls CU Pulse debug CUIMS captures from a connected Android device/emulator.
.DESCRIPTION
    Transfers cache/cuims_debug_capture/ from com.cupulse.academics into the git-ignored
    debug_captures/ folder using `adb exec-out` via cmd.exe (avoiding PowerShell text
    redirection which corrupts PNG bytes).
#>
param(
    [string]$Device = "",
    [string]$PackageName = "com.cupulse.academics",
    [string]$OutDir = ""
)

$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($OutDir)) {
    $OutDir = Join-Path $repoRoot "debug_captures"
}

$adb = Join-Path $env:LOCALAPPDATA "Android\Sdk\platform-tools\adb.exe"
if (-not (Test-Path $adb)) {
    $cmd = Get-Command adb -ErrorAction SilentlyContinue
    if ($null -eq $cmd) {
        throw "adb.exe not found in $adb or PATH."
    }
    $adb = $cmd.Source
}

$deviceArg = ""
if (-not [string]::IsNullOrWhiteSpace($Device)) {
    $deviceArg = "-s `"$Device`""
}

# Verify capture directory exists in app cache.
$checkCmd = if ($deviceArg) {
    "`"$adb`" -s `"$Device`" shell run-as $PackageName ls -la cache/cuims_debug_capture"
} else {
    "`"$adb`" shell run-as $PackageName ls -la cache/cuims_debug_capture"
}
Write-Host "Checking app cache on device..."
$listing = cmd.exe /c "$checkCmd 2>&1"
if ($LASTEXITCODE -ne 0) {
    throw "No debug captures found in cache/cuims_debug_capture (or app is not debuggable). Output: $listing"
}

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
Get-ChildItem -Path $OutDir -Force | Remove-Item -Recurse -Force

$tarPath = Join-Path $env:TEMP ("cupulse_capture_" + [Guid]::NewGuid().ToString("N") + ".tar")
$errPath = "$tarPath.err"

try {
    # Binary-safe redirect via cmd.exe so PowerShell never re-encodes stdout bytes.
    $execCmd = "`"$adb`" $deviceArg exec-out run-as $PackageName tar -cf - -C cache/cuims_debug_capture . > `"$tarPath`" 2> `"$errPath`""
    Write-Host "Pulling binary-safe tar archive..."
    cmd.exe /c $execCmd
    if ($LASTEXITCODE -ne 0) {
        $errText = if (Test-Path $errPath) { Get-Content $errPath -Raw } else { "" }
        throw "adb exec-out tar failed (exit $LASTEXITCODE): $errText"
    }
    if (-not (Test-Path $tarPath) -or (Get-Item $tarPath).Length -eq 0) {
        throw "Captured tar archive is empty."
    }

    tar.exe -xf "$tarPath" -C "$OutDir"
    if ($LASTEXITCODE -ne 0) {
        throw "tar extraction failed (exit $LASTEXITCODE)."
    }

    Write-Host "`nPulled files into $OutDir`:"
    Get-ChildItem -Path $OutDir -File | Sort-Object Name | ForEach-Object {
        if ($_.Extension -eq ".png") {
            $fs = [System.IO.File]::OpenRead($_.FullName)
            $sig = New-Object byte[] 8
            [void]$fs.Read($sig, 0, 8)
            $fs.Close()
            $pngOk = ($sig[0] -eq 0x89 -and $sig[1] -eq 0x50 -and $sig[2] -eq 0x4E -and $sig[3] -eq 0x47)
            Write-Host ("  {0,-28} {1,9} bytes  [PNG magic OK: {2}]" -f $_.Name, $_.Length, $pngOk)
        } else {
            Write-Host ("  {0,-28} {1,9} bytes" -f $_.Name, $_.Length)
        }
    }
} finally {
    Remove-Item -Path $tarPath, $errPath -Force -ErrorAction SilentlyContinue
}
