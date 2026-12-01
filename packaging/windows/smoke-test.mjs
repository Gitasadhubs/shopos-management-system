// Checks a freshly installed standalone ShopOS over HTTP: first-run setup, selling, photos, staff and
// the pages that must not exist. Creates data, so only ever point it at a throwaway install.
// Usage: node smoke-test.mjs http://localhost:3210
import assert from 'node:assert/strict'

const base = (process.argv[2] ?? '').replace(/\/$/, '')
if (!base) {
  console.error('Usage: node smoke-test.mjs <address of a fresh install>')
  process.exit(2)
}

function client() {
  let cookie = ''
  return async function request(path, { method = 'GET', json, form } = {}) {
    const headers = { origin: base, ...(cookie ? { cookie } : {}), ...(json ? { 'content-type': 'application/json' } : {}) }
    const response = await fetch(base + path, { method, headers, body: json ? JSON.stringify(json) : form, redirect: 'manual' })
    const set = response.headers.getSetCookie()[0]
    if (set) cookie = set.split(';')[0]
    const type = response.headers.get('content-type') ?? ''
    const body = type.includes('application/json') ? await response.json() : Buffer.from(await response.arrayBuffer())
    return { status: response.status, body, location: response.headers.get('location'), type }
  }
}

let step = ''
async function check(name, work) {
  step = name
  await work()
  console.log(`ok  ${name}`)
}

const owner = client()
const stranger = client()
const account = { shop_name: 'Smoke Test Shop', full_name: 'Test Owner', email: 'owner@smoke.test', password: 'smoke-test-password', country: 'PK' }
let product

try {
  await check('health: database and photo folder', async () => {
    const { status, body } = await owner('/api/health')
    assert.equal(status, 200)
    assert.deepEqual([body.ok, body.files], [true, 'ok'])
  })
  await check('a fresh install leads to setup', async () => {
    const { status, location } = await stranger('/dashboard')
    assert.equal(status, 307)
    assert.match(location, /\/setup$/)
    assert.equal((await stranger('/setup')).status, 200)
  })
  await check('there is no public sign-up', async () => {
    assert.equal((await stranger('/api/auth/signup', { method: 'POST', json: account })).status, 404)
  })
  await check('setup creates the shop and signs the owner in', async () => {
    assert.equal((await owner('/api/auth/setup', { method: 'POST', json: account })).status, 201)
    const { body } = await owner('/api/auth/me')
    assert.equal(body.data.user.role, 'owner')
    assert.equal(body.data.user.shop.name, account.shop_name)
    assert.equal(body.data.user.shop.currency, 'PKR')
    const { subscription } = body.data.user.shop
    assert.deepEqual([subscription.unlimited, subscription.can_write, subscription.state], [true, true, 'active'])
  })
  await check('setup is closed afterwards', async () => {
    assert.equal((await stranger('/api/auth/setup', { method: 'POST', json: { ...account, email: 'second@smoke.test' } })).status, 409)
  })
  await check('billing, sign-up and admin pages redirect away', async () => {
    for (const path of ['/billing', '/signup', '/admin', '/partner']) assert.equal((await owner(path)).status, 307, path)
    assert.equal((await owner('/dashboard')).status, 200)
  })
  await check('a product with a photo', async () => {
    const png = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==', 'base64')
    const form = new FormData()
    form.set('file', new Blob([png], { type: 'image/png' }), 'dot.png')
    const upload = await owner('/api/products/image', { method: 'POST', form })
    assert.equal(upload.status, 201, JSON.stringify(upload.body))
    const url = upload.body.data.url
    const stored = await owner(url)
    assert.equal(stored.status, 200)
    assert.equal(stored.type, 'image/png')
    assert.ok(stored.body.equals(png))
    assert.equal((await stranger(url)).status, 401)
    const created = await owner('/api/products', { method: 'POST', json: { name: 'Tea 250g', sale_price: 450, cost_price: 380, stock_quantity: 10, image_url: url } })
    assert.equal(created.status, 201, JSON.stringify(created.body))
    product = created.body.data
  })
  await check('a sale takes the stock down', async () => {
    const sale = await owner('/api/sales', { method: 'POST', json: { items: [{ product_id: product.id, quantity: 3 }], payment_method: 'cash' } })
    assert.equal(sale.status, 201, JSON.stringify(sale.body))
    assert.equal(sale.body.data.total, 1350)
    const { body } = await owner('/api/products')
    assert.equal(body.data.find((item) => item.id === product.id).stock_quantity, 7)
  })
  await check('the owner adds a cashier and resets their password', async () => {
    const cashier = { email: 'cashier@smoke.test', full_name: 'Test Cashier', role: 'cashier', password: 'first-password-1' }
    assert.equal((await owner('/api/users', { method: 'POST', json: cashier })).status, 201)
    const list = await owner('/api/users')
    assert.equal(list.body.data.direct_accounts, true)
    const { id } = list.body.data.users.find((user) => user.email === cashier.email)
    const till = client()
    assert.equal((await till('/api/auth/login', { method: 'POST', json: cashier })).status, 200)
    assert.equal((await till('/api/users')).status, 403)
    assert.equal((await owner(`/api/users/${id}`, { method: 'PATCH', json: { password: 'second-password-2' } })).status, 200)
    assert.equal((await till('/api/auth/me')).status, 401)
    assert.equal((await client()('/api/auth/login', { method: 'POST', json: { ...cashier, password: 'second-password-2' } })).status, 200)
  })
  console.log('\nAll checks passed.')
} catch (error) {
  console.error(`FAILED  ${step}\n`, error)
  process.exit(1)
}
