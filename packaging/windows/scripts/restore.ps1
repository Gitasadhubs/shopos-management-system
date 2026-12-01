# Puts a backup back: everything since it was made is replaced. A backup of the present state is
# taken first. -Backup <zip> picks the file; -Yes skips the question (for tests).
param([string]$Backup, [switch]$Yes)
. (Join-Path $PSScriptRoot 'common.ps1')
$extra = @()
if ($Backup) { $extra += @('-Backup', "`"$Backup`"") }
if ($Yes) { $extra += '-Yes' }
Confirm-Elevated $PSCommandPath $extra

$stage = $null
$failed = $false
try {
  if (-not $Backup) {
    $backups = @(Get-ChildItem -LiteralPath $BackupDir -Filter 'shopos-*.zip' | Sort-Object Name -Descending | Select-Object -First 15)
    if (-not $backups) { throw "There are no backups in $BackupDir." }
    for ($i = 0; $i -lt $backups.Count; $i++) { Write-Host ('{0,3}. {1}  ({2:N1} MB)' -f ($i + 1), $backups[$i].Name, ($backups[$i].Length / 1MB)) }
    $choice = 0
    if (-not [int]::TryParse((Read-Host 'Number of the backup to restore'), [ref]$choice) -or $choice -lt 1 -or $choice -gt $backups.Count) { throw 'Nothing was changed.' }
    $Backup = $backups[$choice - 1].FullName
  }
  if (-not (Test-Path -LiteralPath $Backup)) { throw "No such file: $Backup" }
  if (-not $Yes -and (Read-Host "Everything entered after this backup will be replaced. Type RESTORE to go on") -cne 'RESTORE') { throw 'Nothing was changed.' }

  $stage = Join-Path $env:TEMP ('shopos-restore-' + [Guid]::NewGuid().ToString('N'))
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  [IO.Compression.ZipFile]::ExtractToDirectory((Resolve-Path -LiteralPath $Backup).Path, $stage)
  $dump = Join-Path $stage 'database.sql'
  if (-not (Test-Path -LiteralPath $dump)) { throw 'This zip is not a ShopOS backup.' }

  Write-Host 'Saving the present state first.'
  & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'backup.ps1') -Keep 1000
  if ($LASTEXITCODE -ne 0) { throw 'Could not back up the present state, so nothing was changed.' }

  Stop-ShopService $AppService
  $config = Read-Config
  $name = $config.SHOPOS_DB_NAME
  Invoke-Database 'mariadb.exe' @('-e', "DROP DATABASE IF EXISTS $name; CREATE DATABASE $name CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci") | Out-Null
  Invoke-Database 'mariadb.exe' @('--default-character-set=utf8mb4', $name, '-e', "source $($dump -replace '\\', '/')") | Out-Null

  $saved = Join-Path $stage 'files'
  if (Test-Path -LiteralPath $saved) {
    # Photos are never overwritten under the same name, so copying the saved ones back is enough.
    Copy-Item -Path (Join-Path $saved '*') -Destination $FilesDir -Recurse -Force
  }
  Start-ShopService $AppService
  Wait-ForApp $config.PORT
  Write-Host 'Restored.'
} catch {
  $failed = $true
  Write-Host "RESTORE FAILED: $($_.Exception.Message)"
} finally {
  if ($stage -and (Test-Path -LiteralPath $stage)) { Remove-Item -LiteralPath $stage -Recurse -Force }
}
if (-not $Yes) { Read-Host 'Press Enter to close' | Out-Null }
if ($failed) { exit 1 }
exit 0
