// Which kind of install this is. Server only.
//
// Unset (the default): a ShopOS service that many shops sign up to, with subscriptions, billing and a
// platform admin (the Docker stacks).
// SHOPOS_EDITION=standalone: one shop on its own computer, as the Windows installer sets it up
// (packaging/windows, docs/windows.md). Nothing to subscribe to, no public sign-up or platform admin,
// and no email server is assumed.
export const isStandalone = () => process.env.SHOPOS_EDITION === 'standalone'
