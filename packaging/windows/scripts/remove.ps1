# Run by the uninstaller: removes the services, the backup task and the shortcuts. The data in
# %ProgramData%\ShopOS is left alone; the uninstaller asks about it separately.
. (Join-Path $PSScriptRoot 'common.ps1')
$ErrorActionPreference = 'Continue'

Stop-ShopService $AppService
Stop-ShopService $DbService
if (Get-Service -Name $AppService -ErrorAction SilentlyContinue) { & sc.exe delete $AppService | Out-Null }
if (Get-Service -Name $DbService -ErrorAction SilentlyContinue) { & sc.exe delete $DbService | Out-Null }
Unregister-ScheduledTask -TaskName $BackupTask -Confirm:$false -ErrorAction SilentlyContinue

$menu = Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\ShopOS'
foreach ($shortcut in (Join-Path $menu 'ShopOS.lnk'), (Join-Path $env:PUBLIC 'Desktop\ShopOS.lnk')) {
  if (Test-Path -LiteralPath $shortcut) { Remove-Item -LiteralPath $shortcut -Force }
}
exit 0
