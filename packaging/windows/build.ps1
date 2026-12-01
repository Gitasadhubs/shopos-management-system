# Builds the Windows installer: dist-windows\ShopOS-Setup-<version>.exe
#
#   powershell -ExecutionPolicy Bypass -File packaging\windows\build.ps1
#
# Needs Node.js 22, git and Inno Setup 6 (https://jrsoftware.org/isinfo.php). -PayloadOnly stops before
# the installer, leaving the files it would contain in <WorkDir>\payload.
#
# The app is built from a copy of the source files git knows about, never from this folder: a Next.js
# standalone build copies .env files into its output, and the installer is public.
param(
  [string]$WorkDir = (Join-Path $env:LOCALAPPDATA 'Temp\shopos-win-build'),
  [string]$Version,
  [string]$Iscc,
  [switch]$PayloadOnly
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$Here = $PSScriptRoot
$Repo = (Resolve-Path (Join-Path $Here '..\..')).Path
$Source = Join-Path $WorkDir 'src'
$Cache = Join-Path $WorkDir 'cache'
$Unpacked = Join-Path $WorkDir 'unpacked'
$Payload = Join-Path $WorkDir 'payload'
$Tar = Join-Path $env:SystemRoot 'System32\tar.exe'
if (-not $Version) { $Version = (Get-Content (Join-Path $Repo 'package.json') -Raw | ConvertFrom-Json).version }
if ($Version -notmatch '^\d+\.\d+\.\d+$') { throw "Version must look like 1.2.3, not '$Version'." }

function Step([string]$Text) { Write-Host "`n== $Text" -ForegroundColor Cyan }

function Invoke-Checked([string]$Exe, [string[]]$Arguments) {
  $previous = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try { & $Exe @Arguments }
  finally { $ErrorActionPreference = $previous }
  if ($LASTEXITCODE -ne 0) { throw "$Exe $($Arguments -join ' ') failed ($LASTEXITCODE)." }
}

# Copies a folder, long paths included. Robocopy's exit codes below 8 mean success.
function Copy-Folder([string]$From, [string]$To, [string[]]$Extra = @()) {
  $arguments = @($From, $To, '/E', '/NFL', '/NDL', '/NJH', '/NJS', '/NP') + $Extra
  & robocopy.exe @arguments | Out-Null
  if ($LASTEXITCODE -ge 8) { throw "Copying $From failed ($LASTEXITCODE)." }
}

# Empties one of this script's own folders inside $WorkDir.
function Reset-Folder([string]$Path) {
  if (-not $Path.StartsWith($WorkDir + '\')) { throw "Refusing to empty $Path, which is outside $WorkDir." }
  if (Test-Path -LiteralPath $Path) { Remove-Item -LiteralPath $Path -Recurse -Force }
  New-Item -ItemType Directory -Force -Path $Path | Out-Null
}

# A pinned download (versions.json), checked against its SHA-256 every time.
function Get-Pinned($Item) {
  $file = Join-Path $Cache (Split-Path -Leaf ([Uri]$Item.url).AbsolutePath)
  if (-not (Test-Path -LiteralPath $file)) {
    Write-Host "Downloading $($Item.url)"
    Invoke-WebRequest -Uri $Item.url -OutFile $file -UseBasicParsing
  }
  $actual = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant()
  if ($actual -ne $Item.sha256) {
    Remove-Item -LiteralPath $file -Force
    throw "Checksum of $file does not match versions.json. It was deleted; try again."
  }
  return $file
}

$pins = Get-Content (Join-Path $Here 'versions.json') -Raw | ConvertFrom-Json
New-Item -ItemType Directory -Force -Path $WorkDir, $Cache | Out-Null

Step 'Copying the source'
Reset-Folder $Source
# Only what the app is built from. Ignored files (.env*, backups, node_modules) are never listed.
$wanted = @('app', 'components', 'hooks', 'lib', 'messages', 'public', 'package.json', 'package-lock.json', 'next.config.mjs', 'tsconfig.json', 'postcss.config.mjs', 'proxy.ts', 'instrumentation.ts', 'instrumentation-node.ts', 'components.json')
$files = & git.exe -C $Repo ls-files --cached --others --exclude-standard -- $wanted
if ($LASTEXITCODE -ne 0 -or -not $files) { throw 'Could not list the source files with git.' }
foreach ($relative in $files) {
  $from = Join-Path $Repo $relative
  if (-not (Test-Path -LiteralPath $from)) { continue }
  if ((Split-Path -Leaf $relative) -like '.env*') { throw "Refusing to build with $relative in the source." }
  $to = Join-Path $Source $relative
  New-Item -ItemType Directory -Force -Path (Split-Path -Parent $to) | Out-Null
  Copy-Item -LiteralPath $from -Destination $to
}
$commit = (& git.exe -C $Repo rev-parse HEAD).Trim()
$dirty = [bool](& git.exe -C $Repo status --porcelain --untracked-files=normal -- $wanted)

Step 'Building the app'
$env:NEXT_TELEMETRY_DISABLED = '1'
Push-Location $Source
try {
  Invoke-Checked npm.cmd @('ci', '--no-audit', '--no-fund')
  Invoke-Checked npm.cmd @('run', 'typecheck')
  Invoke-Checked npm.cmd @('run', 'build')
} finally { Pop-Location }
$standalone = Join-Path $Source '.next\standalone'
if (-not (Test-Path -LiteralPath (Join-Path $standalone 'server.js'))) { throw "The build made no $standalone\server.js." }

Step 'Assembling the program files'
Reset-Folder $Payload
$app = Join-Path $Payload 'app'
Copy-Folder $standalone $app
Copy-Folder (Join-Path $Source '.next\static') (Join-Path $app '.next\static')
Copy-Folder (Join-Path $Source 'public') (Join-Path $app 'public')

Reset-Folder $Unpacked
$nodeZip = Get-Pinned $pins.node
$mariaZip = Get-Pinned $pins.mariadb
$winsw = Get-Pinned $pins.winsw
$winswLicense = Get-Pinned $pins.winswLicense
Invoke-Checked $Tar @('-xf', $nodeZip, '-C', $Unpacked)
Invoke-Checked $Tar @('-xf', $mariaZip, '-C', $Unpacked)
$node = Join-Path $Unpacked "node-v$($pins.node.version)-win-x64"
$maria = Join-Path $Unpacked "mariadb-$($pins.mariadb.version)-winx64"

New-Item -ItemType Directory -Force -Path (Join-Path $Payload 'node'), (Join-Path $Payload 'service'), (Join-Path $Payload 'scripts'), (Join-Path $Payload 'licenses') | Out-Null
Copy-Item (Join-Path $node 'node.exe') (Join-Path $Payload 'node')

# Only the database programs the scripts run, with the libraries they need; no debug symbols.
# mysqld.exe: mariadb-install-db starts the server under that name.
$programs = 'mariadbd.exe', 'mysqld.exe', 'mariadb.exe','mariadb-install-db.exe', 'mariadb-dump.exe', 'mariadb-admin.exe', 'mariadb-upgrade.exe', 'mariadb-check.exe'
$bin = Join-Path $Payload 'mariadb\bin'
New-Item -ItemType Directory -Force -Path $bin | Out-Null
foreach ($program in $programs) { Copy-Item (Join-Path $maria "bin\$program") $bin }
Copy-Item (Join-Path $maria 'bin\*.dll') $bin
Copy-Folder (Join-Path $maria 'share') (Join-Path $Payload 'mariadb\share')
Copy-Folder (Join-Path $maria 'lib\plugin') (Join-Path $Payload 'mariadb\lib\plugin') @('/XF', '*.pdb')

Copy-Item $winsw (Join-Path $Payload 'service\shopos-app.exe')
Copy-Item (Join-Path $Here 'service\*') (Join-Path $Payload 'service')
Copy-Item (Join-Path $Here 'scripts\*') (Join-Path $Payload 'scripts')

# An .ico holding the 192 px app icon, for the shortcuts and the installer.
$png = [IO.File]::ReadAllBytes((Join-Path $Repo 'public\icons\icon-192.png'))
$ico = New-Object IO.MemoryStream
$writer = New-Object IO.BinaryWriter($ico)
foreach ($value in 0, 1, 1) { $writer.Write([uint16]$value) }
foreach ($value in 192, 192, 0, 0) { $writer.Write([byte]$value) }
foreach ($value in 1, 32) { $writer.Write([uint16]$value) }
foreach ($value in $png.Length, 22) { $writer.Write([uint32]$value) }
$writer.Write($png)
$writer.Flush()
[IO.File]::WriteAllBytes((Join-Path $Payload 'shopos.ico'), $ico.ToArray())

Step 'Licenses and source notice'
$licenses = Join-Path $Payload 'licenses'
Copy-Item (Join-Path $Repo 'LICENSE') (Join-Path $licenses 'ShopOS-AGPL-3.0.txt')
Copy-Item (Join-Path $node 'LICENSE') (Join-Path $licenses 'Node.js.txt')
Copy-Item (Join-Path $maria 'COPYING') (Join-Path $licenses 'MariaDB-GPL-2.0.txt')
Copy-Item (Join-Path $maria 'THIRDPARTY') (Join-Path $licenses 'MariaDB-third-party.txt')
Copy-Item $winswLicense (Join-Path $licenses 'WinSW-MIT.txt')
Invoke-Checked node.exe @((Join-Path $Here 'npm-licenses.mjs'), $Source, (Join-Path $licenses 'npm-packages.txt'))
$note = "built from commit $commit$(if ($dirty) { ' with uncommitted changes' })"
$notice = @"
ShopOS $Version, $note.

ShopOS is free software under the GNU Affero General Public License, version 3 (ShopOS-AGPL-3.0.txt).
Source code: https://github.com/Gitasadhubs/shopos-management-system

Also included, each under its own license (in this folder):
  Node.js $($pins.node.version)    https://github.com/nodejs/node
  MariaDB $($pins.mariadb.version)   source: https://archive.mariadb.org/mariadb-$($pins.mariadb.version)/source/
  WinSW $($pins.winsw.version)       https://github.com/winsw/winsw
  npm packages      listed in npm-packages.txt
"@
Set-Content -LiteralPath (Join-Path $licenses 'NOTICE.txt') -Value $notice -Encoding UTF8

# Last check before anything is published: no environment file of the app's own.
$leaked = Get-ChildItem -LiteralPath $Payload -Recurse -Force -File -Filter '.env*' | Where-Object { $_.FullName -notmatch '\\node_modules\\' }
if ($leaked) { throw "Environment files ended up in the payload: $($leaked.FullName -join ', ')" }
$size = (Get-ChildItem -LiteralPath $Payload -Recurse -File | Measure-Object Length -Sum).Sum / 1MB
Write-Host ('Program files: {0:N0} MB in {1}' -f $size, $Payload)
if ($PayloadOnly) { return }

Step 'Compiling the installer'
if (-not $Iscc) {
  $Iscc = @("${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe", "$env:ProgramFiles\Inno Setup 6\ISCC.exe", "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe") |
    Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
}
if (-not $Iscc) { throw 'Inno Setup 6 was not found. Install it (winget install JRSoftware.InnoSetup) or pass -Iscc <path to ISCC.exe>.' }
$out = Join-Path $Repo 'dist-windows'
New-Item -ItemType Directory -Force -Path $out | Out-Null
Invoke-Checked $Iscc @('/Qp', "/DAppVersion=$Version", "/DPayloadDir=$Payload", "/DOutputDir=$out", (Join-Path $Here 'shopos.iss'))
$setup = Join-Path $out "ShopOS-Setup-$Version.exe"
$hash = (Get-FileHash -LiteralPath $setup -Algorithm SHA256).Hash.ToLowerInvariant()
Set-Content -LiteralPath "$setup.sha256" -Value "$hash  ShopOS-Setup-$Version.exe" -Encoding ASCII
Write-Host "`nInstaller: $setup`nSHA-256:   $hash"
