# Generates a git-ignored Android upload keystore and key.properties for CU Pulse.
# Never hardcodes or prints passwords. Run locally before building a Play Store AAB/APK.
param(
    [string]$KeyAlias = "cupulse-upload",
    [string]$KeystoreFileName = "cupulse-upload.jks",
    [string]$DName = "CN=CU Pulse, OU=Student App, O=Independent, L=Mohali, ST=Punjab, C=IN"
)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
$androidDir = Join-Path $repoRoot "apps\mobile\android"
$keystorePath = Join-Path $androidDir $KeystoreFileName
$propsPath = Join-Path $androidDir "key.properties"

if (Test-Path $keystorePath) {
    Write-Error "Keystore already exists at $keystorePath. Move or remove it first to avoid overwriting your signing key."
    exit 1
}

$keytool = Get-Command keytool -ErrorAction SilentlyContinue
if (-not $keytool) {
    $candidates = @(
        "$env:JAVA_HOME\bin\keytool.exe",
        "C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe"
    )
    $found = $candidates | Where-Object { Test-Path $_ } | Select-Object -First 1
    if (-not $found) {
        Write-Error "keytool not found. Set JAVA_HOME or install Android Studio / JDK 17+."
        exit 1
    }
    $keytoolPath = $found
} else {
    $keytoolPath = $keytool.Source
}

$securePass = Read-Host "Enter keystore & key password (min 6 chars)" -AsSecureString
$secureConfirm = Read-Host "Confirm password" -AsSecureString

$bstr1 = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($securePass)
$bstr2 = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secureConfirm)
try {
    $pass1 = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr1)
    $pass2 = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr2)
    if ($pass1 -ne $pass2) {
        Write-Error "Passwords do not match."
        exit 1
    }
    if ($pass1.Length -lt 6) {
        Write-Error "Password must be at least 6 characters."
        exit 1
    }

    & $keytoolPath -genkeypair -v `
        -keystore $keystorePath `
        -alias $KeyAlias `
        -keyalg RSA -keysize 4096 -validity 10000 `
        -storepass $pass1 -keypass $pass1 `
        -dname $DName
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }

    $props = @(
        "storePassword=$pass1",
        "keyPassword=$pass1",
        "keyAlias=$KeyAlias",
        "storeFile=$KeystoreFileName"
    ) -join "`n"
    Set-Content -Path $propsPath -Value $props -Encoding UTF8 -NoNewline
} finally {
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr1)
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr2)
    $pass1 = $null
    $pass2 = $null
}

Write-Host ""
Write-Host "Generated git-ignored upload keystore:"
Write-Host "  Keystore : $keystorePath"
Write-Host "  Props    : $propsPath"
Write-Host "Keep a secure offline backup of both files — losing the key prevents app updates."
