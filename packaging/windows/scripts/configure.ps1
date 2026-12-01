# Sets up (or, after an upgrade, restarts) ShopOS on this computer. The installer runs it as
# administrator once the program files are in place. Safe to run again: existing data is kept.
. (Join-Path $PSScriptRoot 'common.ps1')

if (-not (Test-Administrator)) { throw 'Run this as administrator.' }
New-Item -ItemType Directory -Force -Path $DataDir, $ConfigDir, $FilesDir, $BackupDir, $LogDir | Out-Null
Start-Transcript -Path (Join-Path $LogDir 'install.log') -Append | Out-Null

# Well-known account ids, the same in every Windows language.
$System = '*S-1-5-18'
$Administrators = '*S-1-5-32-544'
$Users = '*S-1-5-32-545'
$LocalService = '*S-1-5-19'
$Everything = '(OI)(CI)F'

function Set-Access([string]$Path, [string[]]$Grants) {
  $arguments = @($Path, '/inheritance:r')
  foreach ($grant in $Grants) { $arguments += @('/grant:r', $grant) }
  Invoke-Tool icacls.exe $arguments | Out-Null
}

function New-Secret([int]$Length = 32) {
  $alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789'
  $bytes = New-Object byte[] $Length
  (New-Object Security.Cryptography.RNGCryptoServiceProvider).GetBytes($bytes)
  return -join ($bytes | ForEach-Object { $alphabet[$_ % $alphabet.Length] })
}

function Find-FreePort([int]$Preferred) {
  foreach ($port in $Preferred..($Preferred + 50)) {
    $listener = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback, $port)
    try { $listener.Start(); $listener.Stop() } catch { continue }
    if (-not (Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue)) { return $port }
  }
  throw "No free port found from $Preferred."
}

function Write-Text([string]$Path, [string[]]$Lines) {
  # Without a byte order mark: Node and MariaDB would read it as part of the first line.
  [IO.File]::WriteAllLines($Path, $Lines, (New-Object Text.UTF8Encoding($false)))
}

function New-Shortcut([string]$Path, [string]$Url) {
  $shell = New-Object -ComObject WScript.Shell
  $shortcut = $shell.CreateShortcut($Path)
  $edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") |
    Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
  if ($edge) {
    # An app window: no tabs or address bar.
    $shortcut.TargetPath = $edge
    $shortcut.Arguments = "--app=$Url"
  } else {
    $shortcut.TargetPath = "$env:SystemRoot\explorer.exe"
    $shortcut.Arguments = $Url
  }
  $icon = Join-Path $InstallDir 'shopos.ico'
  if (Test-Path -LiteralPath $icon) { $shortcut.IconLocation = $icon }
  $shortcut.Description = 'Open ShopOS'
  $shortcut.Save()
}

try {
  # Windows lets any user add files under ProgramData; here only administrators may.
  Invoke-Tool icacls.exe @($DataDir, '/setowner', $Administrators) | Out-Null
  Set-Access $DataDir @("${System}:$Everything", "${Administrators}:$Everything", "${Users}:(OI)(CI)RX")

  $fresh = -not (Test-Path -LiteralPath $ConfigFile)
  $rootFile = Join-Path $ConfigDir 'database-root.txt'

  if ($fresh) {
    Write-Host 'First install: creating the database.'
    # Left over from an install that did not finish, or kept by an uninstall without its settings:
    # moved aside, never deleted.
    if ((Test-Path -LiteralPath $DatabaseDir) -and (Get-ChildItem -LiteralPath $DatabaseDir -Force)) {
      Rename-Item -LiteralPath $DatabaseDir -NewName ('database-old-{0:yyyyMMdd-HHmmss}' -f (Get-Date))
    }
    $dbPort = Find-FreePort 3307
    $appPort = Find-FreePort 3210
    $rootPassword = New-Secret
    $appPassword = New-Secret

    Invoke-Tool (Join-Path $MariaDbBin 'mariadb-install-db.exe') @("--datadir=$DatabaseDir", "--service=$DbService", "--password=$rootPassword", "--port=$dbPort") | Out-Null

    # Reachable from this computer only; times stored in UTC, text as utf8mb4 (as in docker-compose.yml).
    $iniPath = Join-Path $DatabaseDir 'my.ini'
    $settings = @('[mysqld]', 'bind-address=127.0.0.1', 'skip-name-resolve', 'default-time-zone=+00:00', 'character-set-server=utf8mb4', 'collation-server=utf8mb4_unicode_ci', 'innodb-buffer-pool-size=128M')
    $ini = @(Get-Content -LiteralPath $iniPath)
    Write-Text $iniPath ($ini + $settings)
    Write-Text $rootFile @($rootPassword)
    Set-Access $rootFile @("${System}:F", "${Administrators}:F")
  } else {
    Write-Host 'Existing install: keeping the data and settings.'
    $config = Read-Config
    $dbPort = [int]$config.SHOPOS_DB_PORT
    $appPort = [int]$config.PORT
    if (-not (Get-Service -Name $DbService -ErrorAction SilentlyContinue)) {
      Invoke-Tool (Join-Path $MariaDbBin 'mariadbd.exe') @('--install', $DbService, "--defaults-file=$(Join-Path $DatabaseDir 'my.ini')") | Out-Null
    }
  }

  # The database runs as its own account and only it (and administrators) may read the data.
  Invoke-Tool sc.exe @('config', $DbService, 'obj=', "NT SERVICE\$DbService", 'start=', 'auto') | Out-Null
  Invoke-Tool sc.exe @('failure', $DbService, 'reset=', '86400', 'actions=', 'restart/5000/restart/30000/restart/60000') | Out-Null
  Set-Access $DatabaseDir @("${System}:$Everything", "${Administrators}:$Everything", "NT SERVICE\${DbService}:$Everything")
  Start-ShopService $DbService

  $env:MYSQL_PWD = (Get-Content -LiteralPath $rootFile -TotalCount 1)
  try {
    $root = @('--protocol=tcp', '--skip-ssl', '-h','127.0.0.1', '-P', "$dbPort", '-u', 'root')
    $deadline = (Get-Date).AddSeconds(60)
    while ($true) {
      try { Invoke-Tool (Join-Path $MariaDbBin 'mariadb-admin.exe') ($root + 'ping') | Out-Null; break }
      catch { if ((Get-Date) -gt $deadline) { throw }; Start-Sleep -Seconds 2 }
    }
    if ($fresh) {
      $statements = @("CREATE DATABASE IF NOT EXISTS shopos CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci")
      foreach ($address in '127.0.0.1', 'localhost') {
        $statements += "CREATE USER IF NOT EXISTS 'shopos'@'$address' IDENTIFIED BY '$appPassword'"
        $statements += "ALTER USER 'shopos'@'$address' IDENTIFIED BY '$appPassword'"
        $statements += "GRANT ALL PRIVILEGES ON shopos.* TO 'shopos'@'$address'"
      }
      # The client repeats a failing statement, password included: keep that out of the log.
      try { Invoke-Tool (Join-Path $MariaDbBin 'mariadb.exe') ($root + @('-e', ($statements -join '; '))) | Out-Null }
      catch { throw "Creating the database and its user failed. See the .err file in $DatabaseDir." }
    } else {
      # After a newer MariaDB is installed; does nothing otherwise.
      Invoke-Tool (Join-Path $MariaDbBin 'mariadb-upgrade.exe') $root | Out-Null
    }
  } finally { Remove-Item Env:MYSQL_PWD -ErrorAction SilentlyContinue }

  # Written last, so a failed first install is done over from the start next time.
  if ($fresh) {
    Write-Text $ConfigFile @(
      '# ShopOS settings. After a change, restart the "ShopOS" service (or the computer).'
      'SHOPOS_EDITION=standalone'
      'SHOPOS_STORAGE=mariadb'
      'NODE_ENV=production'
      '# Only this computer can open the app.'
      'HOSTNAME=127.0.0.1'
      "PORT=$appPort"
      "SHOPOS_PUBLIC_URL=http://localhost:$appPort"
      'SHOPOS_DB_HOST=127.0.0.1'
      "SHOPOS_DB_PORT=$dbPort"
      'SHOPOS_DB_NAME=shopos'
      'SHOPOS_DB_USER=shopos'
      "SHOPOS_DB_PASSWORD=$appPassword"
      "SHOPOS_FILES_DIR=$FilesDir"
      ''
      '# Optional: email the day-end report. Fill in what your mail provider gives you and remove the #.'
      '# SHOPOS_SMTP_HOST='
      '# SHOPOS_SMTP_PORT=587'
      '# SHOPOS_SMTP_SECURE=false'
      '# SHOPOS_SMTP_USER='
      '# SHOPOS_SMTP_PASSWORD='
      "# SHOPOS_MAIL_FROM='My Shop <you@example.com>'"
    )
  }

  if (-not (Get-Service -Name $AppService -ErrorAction SilentlyContinue)) { Invoke-Tool $ServiceExe @('install') | Out-Null }
  # The app runs with the least rights Windows offers a service. (A built-in account takes no password.)
  Invoke-Tool sc.exe @('config', $AppService, 'obj=', 'NT AUTHORITY\LocalService') | Out-Null

  Set-Access $ConfigFile @("${System}:F", "${Administrators}:F", "${LocalService}:R")
  Set-Access $FilesDir @("${System}:$Everything", "${Administrators}:$Everything", "${LocalService}:(OI)(CI)M")
  Set-Access $LogDir @("${System}:$Everything", "${Administrators}:$Everything", "${LocalService}:(OI)(CI)M", "${Users}:(OI)(CI)RX")
  Set-Access $BackupDir @("${System}:$Everything", "${Administrators}:$Everything", "${Users}:(OI)(CI)RX")

  Start-ShopService $AppService
  Write-Host 'Waiting for ShopOS to answer.'
  Wait-ForApp "$appPort"

  $url = "http://localhost:$appPort"
  Write-Text (Join-Path $ConfigDir 'url.txt') @($url)
  $menu = Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\ShopOS'
  New-Item -ItemType Directory -Force -Path $menu | Out-Null
  New-Shortcut (Join-Path $menu 'ShopOS.lnk') $url
  New-Shortcut (Join-Path $env:PUBLIC 'Desktop\ShopOS.lnk') $url

  # One backup a day; if the computer was off at the time, as soon as it is on again.
  $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$(Join-Path $PSScriptRoot 'backup.ps1')`""
  $trigger = New-ScheduledTaskTrigger -Daily -At '14:00'
  $taskSettings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
  Register-ScheduledTask -TaskName $BackupTask -Action $action -Trigger $trigger -Settings $taskSettings -User 'SYSTEM' -RunLevel Highest -Force | Out-Null

  Write-Host "ShopOS is running at $url"
} catch {
  Write-Host "SETUP FAILED: $($_.Exception.Message)"
  Stop-Transcript | Out-Null
  exit 1
}
Stop-Transcript | Out-Null
exit 0
