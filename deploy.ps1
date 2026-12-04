#Requires -Version 5.1
[CmdletBinding()]
param(
    [string]$CompilerPath,

    [string]$AutoHotkeyBasePath,

    [string]$ImagePath,
    [string]$Destination = '\\ntshare\helpdesk\scripts\WinPE_HW\media\sources',
    [string]$ApplicationDestination = '\\ntshare\helpdesk\scripts\WimLoader'
)

$ErrorActionPreference = 'Stop'
$localRoot = Join-Path $PSScriptRoot 'local'
if (-not $CompilerPath) {
    $CompilerPath = Join-Path $localRoot 'Ahk2Exe.exe'
}
if (-not $AutoHotkeyBasePath) {
    $AutoHotkeyBasePath = Join-Path $localRoot 'AutoHotkey64.exe'
}
if (-not $ImagePath) {
    $ImagePath = Join-Path $localRoot 'WinPE_HW\media\sources\boot.wim'
}
if (-not (Test-Path -LiteralPath $CompilerPath -PathType Leaf)) {
    throw "Ahk2Exe compiler not found: $CompilerPath. Place Ahk2Exe.exe in $localRoot or specify -CompilerPath."
}
if (-not (Test-Path -LiteralPath $AutoHotkeyBasePath -PathType Leaf)) {
    throw "AutoHotkey v2 base executable not found: $AutoHotkeyBasePath. Place AutoHotkey64.exe in $localRoot or specify -AutoHotkeyBasePath."
}

$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run this script from an elevated PowerShell session.'
}

$sourcePath = Join-Path $PSScriptRoot 'WimLoader.ahk'
$workRoot = Join-Path $localRoot 'WinPE_HW'
foreach ($file in @($ImagePath, $sourcePath)) {
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
        throw "Required file not found: $file"
    }
}
if (-not (Test-Path -LiteralPath $workRoot -PathType Container)) {
    throw "WinPE working directory not found: $workRoot"
}
if (-not (Test-Path -LiteralPath $Destination -PathType Container)) {
    throw "Destination directory is not accessible: $Destination"
}
if (-not (Test-Path -LiteralPath $ApplicationDestination -PathType Container)) {
    throw "Application destination directory is not accessible: $ApplicationDestination"
}

$imageFile = (Resolve-Path -LiteralPath $ImagePath).ProviderPath
$destinationPath = (Resolve-Path -LiteralPath $Destination).ProviderPath
$applicationDestinationPath = (Resolve-Path -LiteralPath $ApplicationDestination).ProviderPath
$publishedImage = Join-Path $destinationPath 'boot.wim'
$publishedManifest = Join-Path $destinationPath 'winpe-update.ini'
if ([string]::Equals($imageFile, $publishedImage, [StringComparison]::OrdinalIgnoreCase)) {
    throw 'The source image and published image must be different files.'
}

$versionMatches = @([regex]::Matches(
    (Get-Content -LiteralPath $sourcePath -Raw),
    '(?m)^\s*version\s*:=\s*"(\d+\.\d+\.\d+(?:\.\d+)?)"\s*$'
))
if ($versionMatches.Count -ne 1) {
    throw 'Expected exactly one valid version assignment in WimLoader.ahk.'
}
$version = $versionMatches[0].Groups[1].Value
$git = (Get-Command git.exe -ErrorAction Stop).Source
$tags = @(& $git -C $PSScriptRoot tag --merged HEAD --list 'v[0-9]*')
if ($LASTEXITCODE -ne 0) {
    throw 'Could not read Git release tags.'
}
$releaseTags = @($tags | Where-Object {
    $_ -match '^v\d+\.\d+\.\d+(?:\.\d+)?$' -and
    [version]$_.Substring(1) -ge [version]'3.0.0' -and
    [version]$_.Substring(1) -le [version]$version
} | Sort-Object { [version]$_.Substring(1) })
if ($releaseTags.Count -eq 0 -or $releaseTags[0] -ne 'v3.0.0') {
    throw 'The v3.0.0 tag must be available and reachable from HEAD to generate the change list.'
}
$null = & $git -C $PSScriptRoot rev-parse --verify --quiet 'refs/tags/2.1.2^{commit}'
if ($LASTEXITCODE -ne 0) {
    throw 'The 2.1.2 tag must be available to generate the change list.'
}
$releaseTags = @('2.1.2') + $releaseTags
$changeLines = @('WimLoader release history', '')
for ($i = 1; $i -lt $releaseTags.Count; $i++) {
    $fromTag = $releaseTags[$i - 1]
    $toTag = $releaseTags[$i]
    $fromRef = 'refs/tags/' + $fromTag
    $toRef = 'refs/tags/' + $toTag
    & $git -C $PSScriptRoot merge-base --is-ancestor $fromRef $toRef
    if ($LASTEXITCODE -ne 0) {
        throw "Release tag $fromTag is not an ancestor of $toTag."
    }
    $commits = @(& $git -C $PSScriptRoot log --reverse '--format=%h %s%n%b' "$fromRef..$toRef")
    if ($LASTEXITCODE -ne 0) {
        throw "Could not read Git history from $fromTag to $toTag."
    }
    $changeLines += @("$fromTag -> $toTag", '')
    if ($commits.Count -gt 0) {
        $changeLines += $commits
    } else {
        $changeLines += 'No commits.'
    }
    $changeLines += ''
}
if ($releaseTags[-1] -ne ('v' + $version)) {
    Write-Warning "No reachable tag for version $version; change history ends at $($releaseTags[-1])."
}
$sourceChanges = @(& $git -C $PSScriptRoot status --porcelain -- 'WimLoader.ahk' 'lib')
if ($LASTEXITCODE -ne 0) {
    throw 'Could not check the working tree for uncommitted application changes.'
}
if ($sourceChanges.Count -gt 0) {
    Write-Warning 'The application has uncommitted changes; they will not appear in the tagged release history.'
}
$dism = (Get-Command dism.exe -ErrorAction Stop).Source
$id = [guid]::NewGuid().ToString('N')
$workDir = Join-Path $workRoot ".deploy-$id"
$mountDir = Join-Path $workDir 'mount'
$workingImage = Join-Path $workDir 'boot.wim'
$executable = Join-Path $workDir 'WimLoader.exe'
$changeList = Join-Path $workDir 'changes.txt'
$publishDir = Join-Path $destinationPath "wimloader-deploy-$id"
$lock = $null
$mountMayExist = $false
$failure = $null
$cleanupFailures = @()

try {
    # Keep the lock file in place: deleting it can race with another publisher.
    $lockPath = Join-Path $destinationPath '.wimloader-deploy.lock'
    $lock = [System.IO.File]::Open($lockPath, [System.IO.FileMode]::OpenOrCreate,
        [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)

    New-Item -ItemType Directory -Path $workDir, $mountDir | Out-Null
    Write-Host "Compiling WimLoader $version..."
    $compilerArguments = '/in "{0}" /out "{1}" /base "{2}"' -f $sourcePath, $executable, $AutoHotkeyBasePath
    $compilerProcess = Start-Process -FilePath $CompilerPath -ArgumentList $compilerArguments -Wait -PassThru
    if ($compilerProcess.ExitCode -ne 0) {
        throw "AutoHotkey compilation failed (exit code $($compilerProcess.ExitCode))."
    }
    if (-not (Test-Path -LiteralPath $executable -PathType Leaf)) {
        throw "AutoHotkey compilation did not produce the executable: $executable"
    }
    Write-Host "Compilation completed: WimLoader $version."
    [System.IO.File]::WriteAllLines($changeList, [string[]]$changeLines, (New-Object System.Text.UTF8Encoding($false)))

    Write-Host 'Copying the source image to the working directory...'
    Copy-Item -LiteralPath $imageFile -Destination $workingImage
    Write-Host 'Mounting the working image...'
    $mountMayExist = $true
    & $dism /Mount-Image "/ImageFile:$workingImage" /Index:1 "/MountDir:$mountDir"
    if ($LASTEXITCODE -ne 0) {
        throw "DISM mount failed (exit code $LASTEXITCODE)."
    }

    Write-Host 'Copying WimLoader.exe to Windows\System32 in the mounted image...'
    Copy-Item -LiteralPath $executable -Destination (Join-Path $mountDir 'Windows\System32\WimLoader.exe') -Force
    Write-Host 'WimLoader.exe copied to the mounted image.'
    Write-Host 'Saving and unmounting the image...'
    & $dism /Unmount-Image "/MountDir:$mountDir" /Commit
    if ($LASTEXITCODE -ne 0) {
        throw "DISM commit failed (exit code $LASTEXITCODE)."
    }
    $mountMayExist = $false

    $hash = (Get-FileHash -LiteralPath $workingImage -Algorithm SHA256).Hash
    New-Item -ItemType Directory -Path $publishDir | Out-Null
    $stagedImage = Join-Path $publishDir 'boot.wim.new'
    $stagedManifest = Join-Path $publishDir 'winpe-update.ini.new'
    Write-Host 'Staging and verifying the image on the destination...'
    Copy-Item -LiteralPath $workingImage -Destination $stagedImage
    if ((Get-FileHash -LiteralPath $stagedImage -Algorithm SHA256).Hash -ne $hash) {
        throw 'The staged image hash does not match the local image.'
    }
    [System.IO.File]::WriteAllText($stagedManifest,
        "[WinPE]`r`nVersion=$version`r`nSHA256=$hash`r`n", [System.Text.Encoding]::ASCII)

    # Remove the old manifest first so new update checks cannot see a mismatched pair.
    if (Test-Path -LiteralPath $publishedManifest) {
        Remove-Item -LiteralPath $publishedManifest
    }
    Move-Item -LiteralPath $stagedImage -Destination $publishedImage -Force
    Move-Item -LiteralPath $stagedManifest -Destination $publishedManifest
    Write-Host "Published WimLoader $version to $destinationPath."
    Write-Host "Publishing the executable and change list to $applicationDestinationPath..."
    Copy-Item -LiteralPath $executable -Destination (Join-Path $applicationDestinationPath "WimLoader_$version.exe") -Force
    Copy-Item -LiteralPath $changeList -Destination (Join-Path $applicationDestinationPath 'changes.txt') -Force
    Write-Host 'Executable and change list published.'
    Remove-Item -LiteralPath $publishDir
} catch {
    $failure = $_
} finally {
    if ($mountMayExist) {
        Write-Warning "Attempting to discard the mounted image at $mountDir."
        & $dism /Unmount-Image "/MountDir:$mountDir" /Discard
        if ($LASTEXITCODE -eq 0) {
            $mountMayExist = $false
        } else {
            $cleanupFailures += "DISM discard failed (exit code $LASTEXITCODE); preserve and inspect $workDir."
        }
    }
    if (-not $mountMayExist -and (Test-Path -LiteralPath $workDir)) {
        try {
            Remove-Item -LiteralPath $workDir -Recurse -Force
        } catch {
            $cleanupFailures += "Could not remove working directory ${workDir}: $($_.Exception.Message)"
        }
    }
    if ($null -ne $lock) {
        $lock.Dispose()
    }
}

if ($null -ne $failure) {
    Write-Warning "Deployment failed. If publication started, inspect $publishDir and $destinationPath before retrying."
    foreach ($cleanupFailure in $cleanupFailures) {
        Write-Warning $cleanupFailure
    }
    throw $failure
}
if ($cleanupFailures.Count -gt 0) {
    throw ($cleanupFailures -join ' ')
}
