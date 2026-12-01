# Run by the installer before it replaces the program files of an existing install: a backup first,
# then both services stop so their files are not in use.
. (Join-Path $PSScriptRoot 'common.ps1')

if ((Test-Path -LiteralPath $ConfigFile) -and (Get-Service -Name $DbService -ErrorAction SilentlyContinue)) {
  Start-ShopService $DbService
  & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'backup.ps1')
  if ($LASTEXITCODE -ne 0) { exit 1 }
}
Stop-ShopService $AppService
Stop-ShopService $DbService
exit 0
