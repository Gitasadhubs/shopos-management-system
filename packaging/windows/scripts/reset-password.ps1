# Start menu, ShopOS, "Reset a password". Needs administrator rights, so only whoever controls this
# computer can use it.
. (Join-Path $PSScriptRoot 'common.ps1')
Confirm-Elevated $PSCommandPath

& $NodeExe (Join-Path $PSScriptRoot 'reset-password.mjs') $DataDir (Join-Path $MariaDbBin 'mariadb.exe')
Read-Host 'Press Enter to close' | Out-Null
