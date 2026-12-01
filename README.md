# ShopOS

Free, open-source point of sale for independent shops. Install it on one Windows computer, or run it
on a server for many shops.

Website: [getshopos.online](https://getshopos.online)

## What it does

- **Sell:** search or scan a barcode, take cash, card or credit, print receipts, return items.
- **Stock:** products with photos and barcodes, low-stock alerts, purchases from suppliers.
- **Customer credit (khata):** balances, part payments, one-tap WhatsApp reminders.
- **Money:** expenses, profit reports and a day-end report.
- **Staff:** owner, manager and cashier roles.
- **Offline:** the till keeps selling when the connection drops and syncs afterwards.

## Install on a Windows computer

For one shop on one computer. Nothing else to install, no subscription, and the data stays on the
machine.

1. **[Download ShopOS-Setup.exe](https://github.com/Gitasadhubs/shopos-management-system/releases/latest/download/ShopOS-Setup.exe)**
   (older versions: [Releases](https://github.com/Gitasadhubs/shopos-management-system/releases)).
2. Run it. Windows may warn that the publisher is unknown (the installer is not code-signed yet):
   choose **More info**, then **Run anyway**.
3. Open **ShopOS** from the desktop and set up your shop.

Needs 64-bit Windows 10 (1809) or later. Backups, updates and uninstalling: [docs/windows.md](docs/windows.md).

## Put it on a server

For many shops on one service, each with a subscription and a platform admin panel
(Next.js 16 + MariaDB + MinIO + nginx, all in Docker):

```bash
sudo bash deploy/install.sh
```

See [docs/deployment.md](docs/deployment.md). Hosted for you instead:
[getshopos.online](https://getshopos.online).

## Documentation

Everything is in [docs/](docs/README.md).

## Developing

```bash
docker compose -f docker-compose.dev.yml up -d --build --renew-anon-volumes   # http://localhost:3000, Mailpit http://localhost:8027
docker exec shopos-dev npm run check                                          # types + lint
.\scripts\e2e.ps1                                                             # end-to-end tests
```

See [CONTRIBUTING.md](CONTRIBUTING.md). Read [AGENTS.md](AGENTS.md) before changing code (this
Next.js version has breaking changes). Report security problems privately: [SECURITY.md](SECURITY.md).

## License

[GNU Affero General Public License v3.0](LICENSE). You may use, change and share ShopOS. If you pass
on a changed copy, or let people use one over a network, you must offer them its source under the same
license.

---

Built by Asad Khan
