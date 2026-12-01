# ShopOS on a Windows computer

One shop, on one computer, with everything stored on it. The installer brings Node.js and the MariaDB
database with it; Docker is not needed. 64-bit Windows 10 (1809) or later, about 600 MB of disk.

## Install

[Download ShopOS-Setup.exe](https://github.com/Gitasadhubs/shopos-management-system/releases/latest/download/ShopOS-Setup.exe)
and run it as an administrator. It is not code-signed yet, so Windows SmartScreen
may say the publisher is unknown: **More info**, **Run anyway**. Then open **ShopOS** from the desktop,
and enter your shop's name, country and your own sign-in. That account is the owner.

What gets set up:

| What | Where |
|---|---|
| Program | `C:\Program Files\ShopOS` |
| Settings | `C:\ProgramData\ShopOS\config\shopos.env` |
| Database | `C:\ProgramData\ShopOS\database` |
| Product photos | `C:\ProgramData\ShopOS\files` |
| Backups | `C:\ProgramData\ShopOS\backups` |
| Logs | `C:\ProgramData\ShopOS\logs` |
| Services | `ShopOS` (the app) and `ShopOSDatabase`, started with Windows |

The app and database listen on this computer only (`127.0.0.1`). Phones, tablets and other computers
cannot open it. The address is `http://localhost:3210`, or the next free port.

## Staff

**Staff** in the app: add a name, email, password and role. The email is only the sign-in name; nothing
is sent to it, so a made-up address works. The owner can set a new password for any of them.

## Forgotten owner password

Start menu, **ShopOS**, **Reset a password**. It needs an administrator of the computer.

## Backups

A backup (database and photos) is made every day at 14:00, or when the computer is next on, and before
each upgrade. The newest 30 are kept. **Copy them to a USB stick or another computer**: a backup on the
same disk does not survive the disk failing.

- Start menu, **ShopOS**, **Back up now** makes one at once.
- Start menu, **ShopOS**, **Restore a backup** replaces everything with a chosen backup. The present
  state is backed up first.

To move to a new computer: install ShopOS there, copy a backup zip into its backups folder, restore it,
then sign in with the old accounts.

## Update

Download the newer installer and run it over the old one. It backs up, replaces the program, keeps the
data and settings, and the database updates itself on first start.

## Uninstall

Windows Settings, Apps, ShopOS. The data in `C:\ProgramData\ShopOS` is kept unless you answer **Yes**
twice to deleting it.

## Email (optional)

Only the day-end report uses email. Open `C:\ProgramData\ShopOS\config\shopos.env` in Notepad run as
administrator, fill in the `SHOPOS_SMTP_*` lines from your mail provider, remove the `#` in front of
them, and restart the computer.

## When it does not open

1. In **Services** (`services.msc`) check that `ShopOS` and `ShopOSDatabase` are running; start them.
2. Look in `C:\ProgramData\ShopOS\logs`. `install.log` is the setup, `shopos-app.err.log` the app.
3. Running the installer again is safe: it keeps the data and sets the services up again.

## Building the installer

Needs Node.js 22, git and [Inno Setup 6](https://jrsoftware.org/isinfo.php):

```powershell
powershell -ExecutionPolicy Bypass -File packaging\windows\build.ps1
```

The result is `dist-windows\ShopOS-Setup-<version>.exe`, with the version from `package.json`
(`-Version 1.2.3` overrides it). It builds from the files git knows about, so `.env` files cannot end
up inside. The bundled Node.js, MariaDB and WinSW versions and their checksums are pinned in
`packaging/windows/versions.json`.

On GitHub, **Actions → Windows installer** builds it, installs it on a clean Windows machine and tests
it. Pushing a tag such as `v1.0.0` does the same and, if it passes, publishes the release with the
installer, which the website's download button then serves.

`packaging/windows/site-screenshots.mjs` takes the website's screenshots from a fresh throwaway install.

`packaging/windows/smoke-test.mjs <address>` checks a fresh install. It creates data, so never run it
against a shop in use.
