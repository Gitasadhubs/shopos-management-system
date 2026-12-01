# Contributing to ShopOS

Bug reports, fixes, translations and country settings are welcome.

## Before you start

- For anything larger than a small fix, open an issue first so we can agree on the approach.
- Read [AGENTS.md](AGENTS.md): this Next.js version differs from older ones.
- [docs/architecture.md](docs/architecture.md) shows how the code is laid out.

## Making a change

1. Branch from `dev`.
2. `docker compose -f docker-compose.dev.yml up -d --build --renew-anon-volumes`
3. `docker exec shopos-dev npm run check` (types and lint).
4. `.\scripts\e2e.ps1` (end-to-end tests; see [docs/testing.md](docs/testing.md)).
5. Open a pull request against `dev`, saying what changes for the person using the shop.

Never commit `.env` files, backups, or real customer data (names, phone numbers, bank details).

## Two kinds of install

The Docker stacks serve many shops with subscriptions. `SHOPOS_EDITION=standalone` (the Windows
installer, [docs/windows.md](docs/windows.md)) is one shop with none, see `lib/edition.ts`. Check which
your change affects.

## License

By contributing you agree that your contribution is licensed under the
[GNU AGPL v3.0](LICENSE), like the rest of ShopOS.
