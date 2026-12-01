# Saves the database and the uploaded photos into one zip in %ProgramData%\ShopOS\backups.
# Run daily by the "ShopOS daily backup" task, from the Start menu (-Interactive) and before upgrades.
param([switch]$Interactive, [int]$Keep = 30)
. (Join-Path $PSScriptRoot 'common.ps1')
if ($Interactive) { Confirm-Elevated $PSCommandPath @('-Interactive') }

$stage = Join-Path $BackupDir ('.working-' + [Guid]::NewGuid().ToString('N'))
$failed = $false
try {
  New-Item -ItemType Directory -Force -Path $stage | Out-Null
  $dump = Join-Path $stage 'database.sql'
  $config = Read-Config
  Invoke-Database 'mariadb-dump.exe' @('--single-transaction', '--default-character-set=utf8mb4', "--result-file=$dump", $config.SHOPOS_DB_NAME) | Out-Null
  if (Test-Path -LiteralPath $FilesDir) { Copy-Item -LiteralPath $FilesDir -Destination (Join-Path $stage 'files') -Recurse }

  Add-Type -AssemblyName System.IO.Compression.FileSystem
  $zip = Join-Path $BackupDir ('shopos-{0:yyyyMMdd-HHmmss}.zip' -f (Get-Date))
  [IO.Compression.ZipFile]::CreateFromDirectory($stage, $zip)
  # The oldest beyond $Keep go.
  Get-ChildItem -LiteralPath $BackupDir -Filter 'shopos-*.zip' | Sort-Object Name -Descending | Select-Object -Skip $Keep | Remove-Item -Force
  Write-Host "Backup saved: $zip"
  if ($Interactive) { Write-Host 'Copy it to a USB stick or another computer too.' }
} catch {
  $failed = $true
  Write-Host "BACKUP FAILED: $($_.Exception.Message)"
  Add-Content -LiteralPath (Join-Path $LogDir 'backup.log') -Value "$(Get-Date -Format s) $($_.Exception.Message)"
} finally {
  # Only the folder this run made, inside the backups folder.
  if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
}
if ($Interactive) { Read-Host 'Press Enter to close' | Out-Null }
if ($failed) { exit 1 }
exit 0
