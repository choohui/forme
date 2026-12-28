param(
  [string]$Dir = (Join-Path $env:LOCALAPPDATA 'orchestrate'),
  [string]$Source = 'https://github.com/choohui/forme/releases/latest/download',
  [switch]$ExtractOnly, [switch]$Yes, [switch]$NoInstall,
  [switch]$Caddy, [switch]$NoCaddy, [switch]$NoTask, [switch]$NoPython, [switch]$NoStart,
  [switch]$NoOpen, [int]$Port, [int]$JavisPort, [switch]$TestMode
)
$ErrorActionPreference = 'Stop'
$versionPattern = '^\d{8}-[A-Za-z0-9._+-]+$'
$formeUpdateKey = 'MCowBQYDK2VwAyEAy4DbgsW5fIInNvKpMNUNOHPjCNhVP1C56bOpTkPziKc='
$pending = '.orchestrate-setup-pending'
$modeName = '.orchestrate-install-mode'
$stage = $null
$download = $null

function Copy-Asset([string]$Name, [string]$Destination) {
  if ($sourceFolder) {
    if ($TestMode) { Assert-LocalItem (Join-Path $sourceFolder $Name) }
    Copy-Item -LiteralPath (Join-Path $sourceFolder $Name) -Destination $Destination
    return
  }
  $uri = [uri]::new($baseUri, $Name)
  for ($redirect = 0; $redirect -le 5; $redirect++) {
    if ($uri.Scheme -ne 'https' -and !($uri.Scheme -eq 'http' -and $uri.IsLoopback -and $baseUri.Scheme -eq 'http')) {
      throw 'The download redirected to an unsupported URL'
    }
    $request = [Net.HttpWebRequest]::Create($uri)
    $request.AllowAutoRedirect = $false
    $request.Timeout = 120000
    $request.ReadWriteTimeout = 120000
    $response = $request.GetResponse()
    try {
      $status = [int]$response.StatusCode
      if ($status -in @(301, 302, 303, 307, 308) -and $response.Headers['Location']) {
        $uri = [uri]::new($uri, $response.Headers['Location'])
        continue
      }
      if ($status -ne 200) { throw "Unexpected download response: HTTP $status" }
      $file = [IO.File]::Open($Destination, [IO.FileMode]::CreateNew)
      try { $response.GetResponseStream().CopyTo($file) } finally { $file.Dispose() }
      return
    } finally { $response.Dispose() }
  }
  throw 'Too many download redirects'
}

function Assert-LocalAncestors([string]$Path) {
  if ($Path -notmatch '^[A-Za-z]:\\') { throw 'Expected a local path' }
  if ([IO.DriveInfo]::new($Path.Substring(0, 3)).DriveType -eq [IO.DriveType]::Network) { throw 'Expected a local drive' }
  for ($part = $Path; $part; $part = Split-Path -Parent $part) {
    if (Test-Path -LiteralPath $part) { Assert-LocalItem $part -Folder }
  }
}

function Test-Related([string]$First, [string]$Second) {
  $a = $First.TrimEnd('\') + '\'
  $b = $Second.TrimEnd('\') + '\'
  $a.StartsWith($b, [StringComparison]::OrdinalIgnoreCase) -or $b.StartsWith($a, [StringComparison]::OrdinalIgnoreCase)
}

function Test-Ready([string]$Folder) {
  $edition = (Read-Release (Join-Path $Folder 'release.json')).edition
  $entries = @(if ($edition -ceq 'forme') { 'scripts/migrate-forme.mjs'; 'app/import/forme.ts' } else { 'app/dist-server/server/hub/main.js' })
  foreach ($file in ($entries + @('app/dist/client/index.html','app/package.json','app/package-lock.json',
      'app/src/server/install.ts','app/src/server/mcp/main.ts','setup.ps1','update.ps1','uninstall.ps1','setup.sh','update.sh',
      'uninstall.sh','INSTALL.md','Caddyfile','LICENSE','apps/javis/THIRD_PARTY.md'))) {
    Assert-LocalItem (Join-Path $Folder $file)
  }
  foreach ($file in @('app.ts','serve.ts','platform/clock/clock.ts','platform/config/config.ts','platform/db/database.ts',
      'platform/files/files.ts','platform/http/server.ts','platform/log/log.ts')) {
    Assert-LocalItem (Join-Path $Folder "app/src/server/$file")
  }
  foreach ($file in @('archive.mjs','automation.mjs','compat.mjs','lifecycle.mjs','pc-release.mjs','release.mjs','safety.mjs','service.mjs','settings.mjs',
      'server-setup.mjs','server-setup.ps1','server-setup.sh','start.ps1','start.sh','stop.ps1','stop.sh','check.ps1','check.sh','control.sh','task-windows.ps1')) {
    Assert-LocalItem (Join-Path $Folder "scripts/$file")
  }
  foreach ($folderName in @('app','scripts','apps/javis/py','apps/javis/third_party')) { Assert-LocalItem (Join-Path $Folder $folderName) -Folder }
  $client = Join-Path $Folder 'app/dist/client'
  $html = [IO.File]::ReadAllText((Join-Path $client 'index.html'))
  $assets = @([regex]::Matches($html, '(?:src|href)="/(assets/[A-Za-z0-9._-]+)"') | ForEach-Object { $_.Groups[1].Value })
  if (!($assets -cmatch '\.js$') -or !($assets -cmatch '\.css$')) { throw 'Release is missing client JavaScript or CSS references' }
  foreach ($asset in $assets) { Assert-LocalItem (Join-Path $client $asset) }
}

function Assert-LocalItem([string]$Path, [switch]$Folder) {
  $item = Get-Item -LiteralPath $Path -Force
  if ($item.PSIsContainer -ne [bool]$Folder -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
    throw "Expected a local file or folder: $Path"
  }
}

function Read-Release([string]$Path) {
  Assert-LocalItem $Path
  $info = Get-Content -Raw -Encoding UTF8 -LiteralPath $Path | ConvertFrom-Json
  if ($info.name -cne 'orchestrate' -or $info.version -cnotmatch $versionPattern) { throw 'Invalid release.json' }
  $info
}

function Test-Built($Value) {
  $when = [DateTimeOffset]::MinValue
  ($Value -is [string] -or $Value -is [DateTime]) -and [DateTimeOffset]::TryParse([string]$Value, [ref]$when)
}

function Expand-Release([string]$Zip, [string]$Into, [string]$Top) {
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  $archive = [IO.Compression.ZipFile]::OpenRead($Zip)
  try {
    $entries = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($entry in $archive.Entries) {
      $name = $entry.FullName.TrimEnd('/')
      $parts = $name.Split('/')
      $mode = ($entry.ExternalAttributes -shr 16) -band 61440
      $invalid = $parts | Where-Object {
        $_ -eq '' -or $_ -eq '.' -or $_ -eq '..' -or $_ -match '[\\:*?"<>|\x00-\x1f]|[. ]$|^(con|prn|aux|nul|com[0-9]|lpt[0-9])(\.|$)'
      }
      if ($parts[0] -cne $Top -or $invalid -or $mode -notin @(0, 16384, 32768) -or !$entries.Add($name)) {
        throw "Invalid release zip path: $name"
      }
      if ($parts.Count -lt 2) { continue }
      $relative = $name.Substring($Top.Length + 1)
      $allowed = $relative -cin @('apps','apps/javis','apps/javis/THIRD_PARTY.md','release.json','setup.ps1','update.ps1','uninstall.ps1','setup.sh','update.sh','uninstall.sh','Caddyfile','INSTALL.md','LICENSE') -or
        $relative -cmatch '^(app|scripts|apps/javis/(py|third_party))(/|$)'
      if (!$allowed -or $relative -match '^(app/(node_modules|\.cache|library)|apps/javis/py/\.venv)(/|$)') {
        throw "Zip includes an unexpected path: $name"
      }
    }
  } finally { $archive.Dispose() }
  [IO.Compression.ZipFile]::ExtractToDirectory($Zip, $Into)
}

try {
  $Dir = [IO.Path]::GetFullPath($Dir)
  Assert-LocalAncestors $Dir
  $manifest = Join-Path $Dir 'release.json'
  $modePath = Join-Path $Dir $modeName
  $mode = $null
  if (Test-Path -LiteralPath $modePath) {
    Assert-LocalItem $modePath
    $mode = [IO.File]::ReadAllText($modePath).Trim()
    if ($mode -cnotin @('test','legacy-test','production')) { throw 'Unknown installation mode' }
  }
  $testState = Join-Path $Dir 'data/test/run/install.json'
  Assert-LocalAncestors (Split-Path -Parent $testState)
  $productionState = Join-Path $Dir 'data/run/install.json'
  Assert-LocalAncestors (Split-Path -Parent $productionState)
  $savedTest = Test-Path -LiteralPath $testState
  if ($savedTest) { Assert-LocalItem $testState }
  if (!$mode -and !$savedTest -and !(Test-Path -LiteralPath $productionState) -and (Test-Path -LiteralPath (Join-Path $Dir $pending))) {
    throw 'The unfinished installation mode is unknown. Keep the data and confirm the original mode before recovering.'
  }
  $knownTest = $mode -cin @('test','legacy-test') -or ($null -eq $mode -and $savedTest)
  if ($knownTest) { $TestMode = [switch]$true }
  if ($TestMode) {
    if ((Test-Related $Dir ([IO.Path]::GetFullPath((Join-Path $env:LOCALAPPDATA 'orchestrate')))) -or
        (Test-Path -LiteralPath $productionState) -or $mode -ceq 'production' -or
        ((Test-Path -LiteralPath $manifest) -and !$knownTest)) { throw 'Test mode requires a separate, identified test installation' }
    if (($PSBoundParameters.ContainsKey('Port') -and $Port -ne 18800) -or
        ($PSBoundParameters.ContainsKey('JavisPort') -and $JavisPort -ne 15180)) { throw 'Test mode requires ports 18800 and 15180' }
    if (($Source -match '^[A-Za-z][A-Za-z0-9+.-]+:' -and $Source -notmatch '^[A-Za-z]:[\\/]') -or $Source.StartsWith('\\') -or $Source.StartsWith('//')) {
      throw 'Test mode requires local release artifacts'
    }
    Assert-LocalAncestors ([IO.Path]::GetFullPath($Source))
  }
  if (Test-Path -LiteralPath $Source -PathType Container) {
    $sourceFolder = (Resolve-Path -LiteralPath $Source).ProviderPath
  } else {
    if ($TestMode) { throw 'Test mode requires local release artifacts' }
    $sourceFolder = $null
    $sourceUri = [uri]$Source
    if (!$sourceUri.IsAbsoluteUri -or ($sourceUri.Scheme -ne 'https' -and !($sourceUri.Scheme -eq 'http' -and $sourceUri.IsLoopback))) {
      throw 'Source must be a directory, HTTPS URL or loopback HTTP URL'
    }
    if ($sourceUri.AbsolutePath.EndsWith('/latest.json')) { $baseUri = [uri]::new($sourceUri, './') }
    else { $baseUri = [uri]($Source.TrimEnd('/') + '/') }
  }

  $installed = $null
  if (Test-Path -LiteralPath $Dir) {
    Assert-LocalItem $Dir -Folder
    if (Test-Path -LiteralPath $manifest) { $installed = Read-Release $manifest }
    elseif (Get-ChildItem -LiteralPath $Dir -Force | Select-Object -First 1) { throw 'The folder is not empty and is not an installation' }
  }
  $setupArgs = @{}
  foreach ($flag in @('Yes','NoInstall','Caddy','NoCaddy','NoTask','NoPython','NoStart','NoOpen','TestMode','Port','JavisPort')) {
    if ($PSBoundParameters.ContainsKey($flag)) { $setupArgs[$flag] = $PSBoundParameters[$flag] }
  }
  if ($TestMode) { $setupArgs['TestMode'] = $true }
  $download = Join-Path ([IO.Path]::GetTempPath()) ('orchestrate-' + [guid]::NewGuid().ToString('N'))
  [IO.Directory]::CreateDirectory($download) | Out-Null
  $latestPath = Join-Path $download 'latest.json'
  Copy-Asset 'latest.json' $latestPath
  if ($formeUpdateKey -cmatch '^[A-Za-z0-9+/]+={0,2}$') {
    $signature = Join-Path $download 'latest.json.sig'
    Copy-Asset 'latest.json.sig' $signature
    $verifier = Join-Path $download 'verify-feed.cjs'
    [IO.File]::WriteAllText($verifier, @'
const { createPublicKey, verify } = require('node:crypto');
const { readFileSync } = require('node:fs');
const [metadata, signature, anchor] = process.argv.slice(2);
try {
  const key = createPublicKey({ key: Buffer.from(anchor, 'base64'), format: 'der', type: 'spki' });
  const sig = readFileSync(signature);
  if (key.asymmetricKeyType !== 'ed25519' || sig.length !== 64 || !verify(null, readFileSync(metadata), key, sig)) {
    throw new Error('signature mismatch');
  }
} catch {
  console.error('Release metadata signature check failed');
  process.exitCode = 1;
}
'@)
    & node.exe $verifier $latestPath $signature $formeUpdateKey
    if ($LASTEXITCODE -ne 0) { throw 'Release metadata signature check failed' }
  }
  $latest = Get-Content -Raw -Encoding UTF8 -LiteralPath $latestPath | ConvertFrom-Json
  if ($latest.name -cne 'orchestrate' -or $latest.version -cnotmatch $versionPattern -or
      $latest.file -cne ('orchestrate-' + $latest.version + '.zip') -or $latest.sha256 -cnotmatch '^[a-f0-9]{64}$' -or !(Test-Built $latest.built)) {
    throw 'Invalid latest.json'
  }
  $setup = Join-Path $Dir 'setup.ps1'
  $pendingPath = Join-Path $Dir $pending
  $phase = $null
  if ($installed -and (Test-Path -LiteralPath $pendingPath)) {
    Assert-LocalItem $pendingPath
    $phase = [IO.File]::ReadAllText($pendingPath).Trim()
  }
  if ($installed -and $installed.version -ceq $latest.version -and $null -eq $phase) {
    if ($mode -or (Test-Path -LiteralPath (Join-Path $Dir 'scripts/safety.mjs'))) {
      $savedState = if ($TestMode) { $testState } else { $productionState }
      if (!(Test-Path -LiteralPath $savedState -PathType Leaf)) {
        throw 'Installation is incomplete. Restore its settings from a backup or install the verified zip in a separate folder and retain the original data.'
      }
      Assert-LocalItem $savedState
      try { Test-Ready $Dir } catch { throw "Installation is incomplete. Close the service and repair from a verified zip. $($_.Exception.Message)" }
    }
    Write-Host "orchestrate $($latest.version) already installed"
    Write-Host "& '$($Dir.Replace("'", "''"))\scripts\start.ps1'"
    return
  }
  if ($installed -and $ExtractOnly) { throw 'ExtractOnly requires an empty installation folder' }

  $zip = Join-Path $download $latest.file
  Copy-Asset $latest.file $zip
  if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLowerInvariant() -cne $latest.sha256) {
    throw 'Zip SHA-256 verification failed'
  }
  $verifiedStage = Join-Path $download 'payload'
  $top = 'orchestrate-' + $latest.version
  Expand-Release $zip $verifiedStage $top
  $payload = Join-Path $verifiedStage $top
  $verified = Read-Release (Join-Path $payload 'release.json')
  if ($verified.version -cne $latest.version) { throw 'Release version differs from latest.json' }
  if (!(Test-Built $verified.built) -or $verified.node -isnot [string] -or !$verified.node.Trim() -or
      $verified.contents -isnot [array] -or !$verified.contents.Count -or
      @($verified.contents | Where-Object { $_ -isnot [string] -or !$_.Trim() }).Count) { throw 'Release metadata is incomplete' }
  Test-Ready $payload
  if ($installed) {
    if ([string]$installed.edition -cne [string]$verified.edition) {
      throw 'Install the forme release in a separate folder. Use the legacy migration steps in INSTALL.md.'
    }
    $setupArgs.Remove('Caddy')
    [IO.File]::WriteAllText(($zip + '.sha256'), ($latest.sha256 + '  ' + $latest.file + [char]10))
    if ($phase -ceq 'replacing-stopped') {
      $recoveryArgs = @()
      foreach ($key in $setupArgs.Keys) {
        if ($key -in @('Port','JavisPort')) { $recoveryArgs += @("-$key", "$($setupArgs[$key])") }
        elseif ($setupArgs[$key]) { $recoveryArgs += "-$key" }
      }
      & node.exe (Join-Path $payload 'scripts/release.mjs') recover $Dir -Zip $zip @recoveryArgs
      if ($LASTEXITCODE -ne 0) { throw 'Recovery failed. Read the error above before retrying.' }
      return
    }
    $updater = Join-Path $Dir 'update.ps1'
    Assert-LocalItem $updater
    if (!(Test-Path -LiteralPath (Join-Path $Dir 'scripts/safety.mjs'))) {
      if ($TestMode -and $mode -cne 'legacy-test') { throw 'Test mode requires a prepared legacy test copy' }
      $preflight = @()
      if ($TestMode) {
        $preflight += '--test-mode'
        foreach ($flag in @('NoInstall','NoTask','NoPython','NoStart','NoOpen')) { $setupArgs[$flag] = $true }
      }
      & node.exe (Join-Path $payload 'scripts/release.mjs') preflight $Dir @preflight
      if ($LASTEXITCODE -ne 0) { throw 'Legacy install failed the safety check' }
      if (!$mode) { [IO.File]::WriteAllText($modePath, 'production') }
      [IO.File]::WriteAllText($pendingPath, 'legacy-replace')
    }
    & $updater -Zip $zip @setupArgs
    if ($LASTEXITCODE -ne 0) { throw 'Update failed. Run the installer again to retry.' }
    return
  }
  [IO.File]::WriteAllText((Join-Path $payload $pending), 'setup')
  [IO.File]::WriteAllText((Join-Path $payload $modeName), $(if ($TestMode) { 'test' } else { 'production' }))
  $parent = Split-Path -Parent $Dir
  [IO.Directory]::CreateDirectory($parent) | Out-Null
  $stage = Join-Path $parent ('.orchestrate-stage-' + [guid]::NewGuid().ToString('N'))
  [IO.Directory]::CreateDirectory($stage) | Out-Null
  Copy-Item -LiteralPath $payload -Destination $stage -Recurse
  $payload = Join-Path $stage $top
  if (Test-Path -LiteralPath $Dir) {
    Assert-LocalItem $Dir -Folder
    [IO.Directory]::Delete($Dir, $false)
  }
  [IO.Directory]::Move($payload, $Dir)
  if (!$ExtractOnly) {
    & $setup @setupArgs
    if ($LASTEXITCODE -ne 0) { throw 'Setup failed. Run the installer again to retry.' }
  } else {
    Write-Host "orchestrate $($latest.version) extracted"
  }
} catch {
  Write-Host ("orchestrate installer stopped: " + $_.Exception.Message) -ForegroundColor Red
  $global:LASTEXITCODE = 1
  if ($PSScriptRoot) { exit 1 }
} finally {
  foreach ($folder in @($download, $stage)) {
    if ($folder -and (Test-Path -LiteralPath $folder)) { Remove-Item -LiteralPath $folder -Recurse -Force }
  }
}
