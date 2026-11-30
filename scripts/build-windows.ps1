param([switch]$SkipTests)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$project = Split-Path -Parent $PSScriptRoot
Push-Location $project
try {
    $testRoot = Join-Path ([IO.Path]::GetTempPath()) ('SchoolHub Clean ' + [Guid]::NewGuid())
    New-Item $testRoot -ItemType Directory -Force | Out-Null
    $nsisRoot = Join-Path $testRoot 'nsis'
    $nsisZip = Join-Path $testRoot 'nsis.zip'
    $nsisDownloaded = $false
    foreach ($downloadUrl in @(
        'https://downloads.sourceforge.net/project/nsis/NSIS%203/3.12/nsis-3.12.zip',
        'https://netix.dl.sourceforge.net/project/nsis/NSIS%203/3.12/nsis-3.12.zip',
        'https://phoenixnap.dl.sourceforge.net/project/nsis/NSIS%203/3.12/nsis-3.12.zip',
        'https://distfiles.macports.org/nsis/nsis-3.12.zip'
    )) {
        try {
            & curl.exe --fail --location --retry 1 --connect-timeout 20 --max-time 90 --output $nsisZip $downloadUrl
            if ($LASTEXITCODE -ne 0) { throw 'Download failed' }
            Write-Host "NSIS response: $((Get-Item $nsisZip).Length) bytes; SHA-256 $((Get-FileHash $nsisZip -Algorithm SHA256).Hash)"
            if ((Get-FileHash $nsisZip -Algorithm SHA256).Hash.ToLowerInvariant() -eq '56581f90db321581c5381193d796fffcf2d24b2f8fed2160a6c6a3baa67f2c4f') {
                $nsisDownloaded = $true
                break
            }
            Write-Host 'Rejected NSIS mirror response: checksum mismatch'
        } catch {
            Write-Host "NSIS mirror unavailable: $($_.Exception.Message)"
        }
    }
    if (-not $nsisDownloaded) { throw 'No NSIS mirror returned the verified archive' }
    Expand-Archive $nsisZip $nsisRoot
    $compiler = Join-Path $nsisRoot 'nsis-3.12/makensis.exe'
    $flutter = (Get-Command flutter -ErrorAction Stop).Source
    if ((& $flutter --version --machine | ConvertFrom-Json).frameworkVersion -ne '3.50.1') { throw 'Flutter 3.50.1 is required' }
    & $flutter config --enable-windows-desktop
    & $flutter pub get --enforce-lockfile
    if ($LASTEXITCODE -ne 0) { throw 'Dependency resolution failed' }
    $versionText = (Select-String '^version: ' pubspec.yaml).Line.Substring(9)
    $version, $buildNumber = $versionText.Split('+')
    $numericVersion = $version.Split('-')[0]
    $env:SCHOOLHUB_SQLITE_TEST_LIBRARY = Join-Path $project 'windows/vendor/sqlite3.dll'
    $expected = ((Get-Content windows/vendor/README.md | Select-String '^DLL SHA-256: ').Line).Substring(13)
    if ((Get-FileHash $env:SCHOOLHUB_SQLITE_TEST_LIBRARY -Algorithm SHA256).Hash.ToLowerInvariant() -ne $expected) { throw 'SQLite checksum mismatch' }
    & $flutter analyze --no-pub lib test
    if ($LASTEXITCODE -ne 0) { throw 'Analysis failed' }
    if (-not $SkipTests) {
        & $flutter test --no-pub --concurrency=1 --reporter expanded
        if ($LASTEXITCODE -ne 0) { throw 'Tests failed' }
    }
    & $flutter build windows --release --no-pub
    if ($LASTEXITCODE -ne 0) { throw 'Windows build failed' }
    $bundle = Join-Path $project 'build/windows/x64/runner/Release'
    $vswhere = "${env:ProgramFiles(x86)}/Microsoft Visual Studio/Installer/vswhere.exe"
    $vs = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    $runtimeRoot = Join-Path $vs 'VC/Redist/MSVC'
    foreach ($name in @('msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll')) {
        $source = Get-ChildItem $runtimeRoot -Filter $name -Recurse -File |
            Where-Object { $_.FullName -match '[\\/]x64[\\/]' -and $_.FullName -notmatch 'onecore|debug_nonredist' } |
            Sort-Object { [version]::new($_.VersionInfo.FileMajorPart, $_.VersionInfo.FileMinorPart, $_.VersionInfo.FileBuildPart, $_.VersionInfo.FilePrivatePart) } -Descending |
            Select-Object -First 1
        if (-not $source) { throw "Missing x64 VC runtime: $name" }
        Write-Host "Bundling $name ($($source.VersionInfo.FileVersion))"
        Copy-Item $source.FullName (Join-Path $bundle $name) -Force
    }
    New-Item dist -ItemType Directory -Force | Out-Null
    Copy-Item LICENSE "$bundle/LICENSE.txt" -Force
    Copy-Item windows/vendor/README.md "$bundle/SQLite.txt" -Force
    $working = Join-Path $testRoot 'Read Only Working Directory'
    New-Item $working -ItemType Directory -Force | Out-Null
    $report = Join-Path $testRoot 'startup.json'
    $savedLocal = $env:LOCALAPPDATA
    $savedPath = $env:PATH
    try {
        # The app must resolve Known Folders, not trust inherited environment paths.
        Remove-Item Env:LOCALAPPDATA -ErrorAction SilentlyContinue
        $env:PATH = "$env:SystemRoot\System32;$env:SystemRoot"
        & icacls $working /deny "${env:USERNAME}:(OI)(CI)(W)" | Out-Null
        $diagnosticArgs = @('--self-test', '--glass', '--self-test-use-default-data', "`"--self-test-report=$report`"")
        if ($env:CI -eq 'true') { $diagnosticArgs += '--self-test-vault' }
        $process = Start-Process -FilePath "$bundle/SchoolHub.exe" -ArgumentList $diagnosticArgs -WorkingDirectory $working -PassThru
        if (-not $process.WaitForExit(120000)) { $process.Kill(); throw 'Fresh-profile self-test timed out' }
        $process.Refresh()
        if ($process.ExitCode -ne 0 -or -not (Test-Path $report)) { throw 'Fresh-profile self-test failed' }
        $diagnostic = Get-Content $report -Raw | ConvertFrom-Json
        if (-not $diagnostic.passed -or -not $diagnostic.defaultDataDirectory -or (($env:CI -eq 'true') -and $diagnostic.credentialsVault -ne 'passed')) { throw 'Invalid default-directory diagnostics' }
        if (-not (Test-Path $diagnostic.databasePath)) { throw 'Default database was not created' }
        $diagnostic.databasePath = '$LOCALAPPDATA\io.github.t3ns4ki.SchoolHub\schoolhub.sqlite3'
        $diagnostic | ConvertTo-Json -Depth 8 | Set-Content dist/windows-first-start.json -Encoding utf8
    } finally {
        $env:LOCALAPPDATA = $savedLocal
        $env:PATH = $savedPath
        & icacls $working /remove:d $env:USERNAME | Out-Null
    }
    Compress-Archive -Path "$bundle/*" -DestinationPath "dist/SchoolHub-$version-windows-x64.zip" -Force
    $setup = Join-Path $project "dist/SchoolHub-Setup-$version-windows-x64.exe"
    # Escape NSIS literals; do not treat a path as script source.
    function ConvertTo-NsisLiteral([string]$value) {
        return $value.Replace('$', '$$').Replace('"', '$\"').Replace("`r", '').Replace("`n", '')
    }
    $uninstallFiles = Join-Path $testRoot 'uninstall-files.nsh'
    $lines = [Collections.Generic.List[string]]::new()
    foreach ($file in Get-ChildItem $bundle -Recurse -File) {
        $relative = ConvertTo-NsisLiteral ($file.FullName.Substring($bundle.Length + 1))
        $lines.Add('Delete "$INSTDIR\' + $relative + '"')
    }
    foreach ($directory in Get-ChildItem $bundle -Recurse -Directory | Sort-Object { $_.FullName.Length } -Descending) {
        $relative = ConvertTo-NsisLiteral ($directory.FullName.Substring($bundle.Length + 1))
        $lines.Add('RMDir "$INSTDIR\' + $relative + '"')
    }
    $lines | Set-Content $uninstallFiles -Encoding utf8
    & $compiler "/DUNINSTALL_FILES=$uninstallFiles" "/DAPP_VERSION=$version" "/DPRODUCT_VERSION=$numericVersion.$buildNumber" "/DOUTPUT_FILE=$setup" "/DBUNDLE_DIR=$bundle" "/DICON_FILE=$project/windows/runner/resources/app_icon.ico" scripts/windows-installer.nsi
    if ($LASTEXITCODE -ne 0) { throw 'Installer compilation failed' }
    $installed = Join-Path $testRoot 'Installed App'
    $setupProcess = Start-Process $setup -ArgumentList @('/S', "/D=$installed") -Wait -PassThru
    if ($setupProcess.ExitCode -ne 0 -or -not (Test-Path "$installed/SchoolHub.exe")) { throw 'Per-user installer failed' }
    $installReport = Join-Path $testRoot 'installed.json'
    $process = Start-Process "$installed/SchoolHub.exe" -ArgumentList @('--self-test', "`"--self-test-report=$installReport`"") -WorkingDirectory $working -PassThru
    if (-not $process.WaitForExit(120000)) { $process.Kill(); throw 'Installed app timed out' }
    if (-not (Test-Path $installReport) -or -not ((Get-Content $installReport -Raw | ConvertFrom-Json).passed)) { throw 'Installed app self-test failed' }
    # Uninstall must preserve unrelated files even in generic bundle folders.
    New-Item "$installed/data" -ItemType Directory -Force | Out-Null
    New-Item "$installed/licenses" -ItemType Directory -Force | Out-Null
    'synthetic unrelated file' | Set-Content "$installed/data/unrelated.txt"
    'synthetic unrelated license' | Set-Content "$installed/licenses/unrelated.txt"
    $uninstall = Start-Process "$installed/Uninstall.exe" -ArgumentList @('/S', "_?=$installed") -Wait -PassThru
    if ($uninstall.ExitCode -ne 0 -or (Test-Path "$installed/SchoolHub.exe")) { throw 'Uninstall failed' }
    if (-not (Test-Path "$installed/data/unrelated.txt") -or -not (Test-Path "$installed/licenses/unrelated.txt")) { throw 'Uninstaller deleted unrelated files' }
    @{ passed = $true; unrelatedFilesPreserved = $true } | ConvertTo-Json | Set-Content dist/windows-uninstall-security.json
    Get-ChildItem dist -File | Where-Object { $_.Extension -in '.exe','.zip' } | ForEach-Object {
        $hash = (Get-FileHash $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
        "$hash  $($_.Name)" | Set-Content ($_.FullName + '.sha256') -Encoding ascii
    }
} finally {
    Remove-Item Env:SCHOOLHUB_SQLITE_TEST_LIBRARY -ErrorAction SilentlyContinue
    Pop-Location
}
