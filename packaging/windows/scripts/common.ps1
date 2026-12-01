# Shared by the scripts of a ShopOS Windows install. Windows PowerShell 5.1.
$ErrorActionPreference = 'Stop'

$InstallDir = Split-Path -Parent $PSScriptRoot
$DataDir = Join-Path $env:ProgramData 'ShopOS'
$ConfigDir = Join-Path $DataDir 'config'
$ConfigFile = Join-Path $ConfigDir 'shopos.env'
$DatabaseDir = Join-Path $DataDir 'database'
$FilesDir = Join-Path $DataDir 'files'
$BackupDir = Join-Path $DataDir 'backups'
$LogDir = Join-Path $DataDir 'logs'

$MariaDbBin = Join-Path $InstallDir 'mariadb\bin'
$NodeExe = Join-Path $InstallDir 'node\node.exe'
$ServiceExe = Join-Path $InstallDir 'service\shopos-app.exe'

$AppService = 'ShopOSApp'
$DbService = 'ShopOSDatabase'
$BackupTask = 'ShopOS daily backup'

function Test-Administrator {
  $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
  return (New-Object Security.Principal.WindowsPrincipal($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# Starts the calling script again as administrator and ends this copy. For Start menu shortcuts.
function Confirm-Elevated([string]$ScriptPath, [string[]]$Extra = @()) {
  if (Test-Administrator) { return }
  $arguments = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$ScriptPath`"") + $Extra
  Start-Process powershell.exe -Verb RunAs -ArgumentList $arguments
  exit 0
}

# Runs a program and stops on a non-zero exit code, with what it printed.
function Invoke-Tool([string]$Exe, [string[]]$Arguments) {
  $previous = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try { $output = (& $Exe @Arguments 2>&1 | ForEach-Object { "$_" }) -join "`n" }
  finally { $ErrorActionPreference = $previous }
  if ($LASTEXITCODE -ne 0) { throw "$([IO.Path]::GetFileName($Exe)) failed ($LASTEXITCODE): $output" }
  return $output
}

function Read-Config {
  $values = @{}
  foreach ($line in Get-Content -LiteralPath $ConfigFile -Encoding UTF8) {
    if ($line -match '^\s*([A-Z0-9_]+)=(.*)$') { $values[$Matches[1]] = $Matches[2].Trim().Trim("'").Trim('"') }
  }
  return $values
}

# Runs one of the bundled database programs as the app's database user.
function Invoke-Database([string]$Program, [string[]]$Arguments) {
  $config = Read-Config
  $env:MYSQL_PWD = $config.SHOPOS_DB_PASSWORD
  try {
    # The connection never leaves this computer, so no TLS (which the client otherwise warns about).
    $login = @('--protocol=tcp', '--skip-ssl', '-h','127.0.0.1', '-P', $config.SHOPOS_DB_PORT, '-u', $config.SHOPOS_DB_USER)
    return Invoke-Tool (Join-Path $MariaDbBin $Program) ($login + $Arguments)
  } finally { Remove-Item Env:MYSQL_PWD -ErrorAction SilentlyContinue }
}

function Stop-ShopService([string]$Name) {
  $service = Get-Service -Name $Name -ErrorAction SilentlyContinue
  if ($service -and $service.Status -ne 'Stopped') {
    Stop-Service -Name $Name -Force
    $service.WaitForStatus('Stopped', [TimeSpan]::FromSeconds(60))
  }
}

function Start-ShopService([string]$Name) {
  Start-Service -Name $Name
  (Get-Service -Name $Name).WaitForStatus('Running', [TimeSpan]::FromSeconds(60))
}

function Wait-ForApp([string]$Port, [int]$Seconds = 120) {
  $deadline = (Get-Date).AddSeconds($Seconds)
  while ((Get-Date) -lt $deadline) {
    try {
      $health = Invoke-RestMethod -Uri "http://127.0.0.1:$Port/api/health" -TimeoutSec 5
      if ($health.ok) { return }
    } catch { Start-Sleep -Seconds 2 }
  }
  throw "ShopOS did not answer on port $Port within $Seconds seconds. See the logs in $LogDir."
}
