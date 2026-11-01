[CmdletBinding()]
param(
    [string]$Passphrase,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'

$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$repo = Split-Path -Parent $here

$jksTarget   = Join-Path $repo 'flutter_app\android\app\upload-keystore.jks'
$propsTarget = Join-Path $repo 'flutter_app\android\key.properties'

function Find-Openssl {
    $cmd = (Get-Command openssl -ErrorAction SilentlyContinue).Source
    if ($cmd) { return $cmd }
    foreach ($candidate in @(
        'C:\Program Files\Git\usr\bin\openssl.exe',
        'C:\Program Files (x86)\Git\usr\bin\openssl.exe'
    )) {
        if (Test-Path $candidate) { return $candidate }
    }
    throw 'openssl not found. Install Git for Windows (it bundles openssl) or OpenSSL.'
}

function Find-Keytool {
    $cmd = (Get-Command keytool -ErrorAction SilentlyContinue).Source
    if ($cmd) { return $cmd }
    $candidates = @(
        'C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe',
        "$env:LOCALAPPDATA\Programs\Android Studio\jbr\bin\keytool.exe"
    )
    if ($env:JAVA_HOME) { $candidates += (Join-Path $env:JAVA_HOME 'bin\keytool.exe') }
    foreach ($candidate in $candidates) {
        if (Test-Path $candidate) { return $candidate }
    }
    return $null
}

$openssl = Find-Openssl

# ---- refuse to clobber unless asked ----
foreach ($target in @($jksTarget, $propsTarget)) {
    if ((Test-Path $target) -and -not $Force) {
        throw "$target already exists. Re-run with -Force to overwrite it."
    }
}

# ---- get the passphrase ----
if (-not $Passphrase) {
    $secure = Read-Host -AsSecureString -Prompt 'Keystore passphrase'
    $Passphrase = [System.Net.NetworkCredential]::new('', $secure).Password
}
if ([string]::IsNullOrWhiteSpace($Passphrase)) { throw 'No passphrase supplied.' }

$encJks   = Join-Path $here 'upload-keystore.jks.enc'
$encProps = Join-Path $here 'key.properties.enc'

New-Item -ItemType Directory -Force -Path (Split-Path -Parent $jksTarget) | Out-Null

$env:KS_PASS = $Passphrase
try {
    & $openssl enc -d -aes-256-cbc -pbkdf2 -iter 300000 -md sha256 -in $encJks   -out $jksTarget   -pass env:KS_PASS
    if ($LASTEXITCODE -ne 0) { throw 'Failed to decrypt upload-keystore.jks.enc (wrong passphrase?)' }

    & $openssl enc -d -aes-256-cbc -pbkdf2 -iter 300000 -md sha256 -in $encProps -out $propsTarget -pass env:KS_PASS
    if ($LASTEXITCODE -ne 0) { throw 'Failed to decrypt key.properties.enc (wrong passphrase?)' }
}
finally {
    Remove-Item Env:\KS_PASS -ErrorAction SilentlyContinue
}

# ---- sanity check 1: recognised keystore container format ----
# JKS starts with FE ED FE ED. PKCS12 is DER and starts with 0x30 (SEQUENCE).
$bytes = [System.IO.File]::ReadAllBytes($jksTarget)
if ($bytes.Length -lt 8) { throw 'Decrypted keystore is suspiciously small. Restore aborted.' }

$isJks    = ($bytes[0] -eq 0xFE) -and ($bytes[1] -eq 0xED) -and ($bytes[2] -eq 0xFE) -and ($bytes[3] -eq 0xED)
$isPkcs12 = ($bytes[0] -eq 0x30)
if (-not ($isJks -or $isPkcs12)) {
    throw 'Decrypted keystore is neither JKS nor PKCS12. Restore aborted.'
}
$format = if ($isJks) { 'JKS' } else { 'PKCS12' }

# ---- sanity check 2: open it with the store password ----
$storePassword = $null
$keyAlias      = $null
foreach ($line in Get-Content $propsTarget) {
    if ($line -match '^\s*storePassword\s*=\s*(.+?)\s*$') { $storePassword = $Matches[1] }
    if ($line -match '^\s*keyAlias\s*=\s*(.+?)\s*$')      { $keyAlias      = $Matches[1] }
}

$keytool = Find-Keytool
$verified = $false
if ($keytool -and $storePassword) {
    $listing = & $keytool -list -keystore $jksTarget -storepass $storePassword 2>&1
    if ($LASTEXITCODE -eq 0) {
        $verified = $true
        if ($keyAlias -and ($listing -join "`n") -notmatch [regex]::Escape($keyAlias)) {
            Write-Warning "Keystore opened fine, but alias '$keyAlias' was not found in it."
        }
    }
    else {
        throw "Restored files but keytool could not open the keystore with the password in key.properties:`n$($listing -join "`n")"
    }
}
elseif (-not $keytool) {
    Write-Warning 'keytool not found, so the keystore could not be opened for verification. Only the file format was checked.'
}

Write-Host ''
Write-Host 'Restored:' -ForegroundColor Green
Write-Host "  $jksTarget  ($format, $($bytes.Length) bytes)"
Write-Host "  $propsTarget"
if ($verified) {
    Write-Host ''
    Write-Host 'Verified: keytool opened the keystore with the store password.' -ForegroundColor Green
}
Write-Host ''
Write-Host 'Both paths are gitignored, so the working tree stays clean.'
Write-Host 'You can now run: flutter build appbundle --release'
