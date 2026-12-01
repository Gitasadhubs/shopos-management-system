// Fills a FRESH standalone install with a sample shop and takes the website's screenshots with the
// installed Microsoft Edge. Creates data, so only ever point it at a throwaway install.
// Usage: node packaging/windows/site-screenshots.mjs http://localhost:3298 <output folder>
import { chromium } from '@playwright/test'
import { join } from 'node:path'

const [, , address, out] = process.argv
if (!address || !out) {
  console.error('Usage: node site-screenshots.mjs <address of a fresh install> <output folder>')
  process.exit(2)
}
const base = address.replace(/\/$/, '')
const account = { shop_name: 'Maple Corner Store', full_name: 'Omar Hassan', email: 'owner@sample.test', password: 'sample-shop-password', country: 'US' }

const browser = await chromium.launch({ channel: 'msedge' })
const context = await browser.newContext({ viewport: { width: 1280, height: 720 }, baseURL: base })
const api = context.request

async function post(path, data) {
  const response = await api.post(path, { data, headers: { origin: base } })
  const body = await response.json()
  if (!response.ok()) throw new Error(`${path}: ${response.status()} ${body.error}`)
  return body.data
}

await post('/api/auth/setup', account)
const products = {}
for (const [name, category, cost, price, stock, reorder] of [
  ['Basmati Rice 5kg', 'Grocery', 9.1, 12.4, 18, 5], ['Sunflower Oil 1L', 'Grocery', 2.6, 3.4, 34, 8], ['Black Tea 80 bags', 'Grocery', 3.1, 4.25, 22, 6],
  ['Whole Milk 2L', 'Dairy', 1.5, 2.1, 3, 6], ['Free-range Eggs 12', 'Dairy', 2.8, 3.9, 15, 6], ['Sourdough Loaf', 'Bakery', 2.1, 3.2, 8, 4],
  ['Bananas (bunch)', 'Fresh', 1.0, 1.6, 30, 8], ['Cola 1.5L', 'Drinks', 1.2, 1.8, 29, 10], ['Dark Chocolate 100g', 'Snacks', 1.5, 2.3, 26, 5], ['Laundry Liquid 2L', 'Household', 4.8, 6.5, 12, 3],
]) {
  products[name] = (await post('/api/products', { name, category, cost_price: cost, sale_price: price, stock_quantity: stock, reorder_level: reorder })).id
}
const customers = {}
for (const name of ['Mr. Khan', 'Sarah Mitchell', 'Joseph Adeyemi']) customers[name] = (await post('/api/customers', { name })).id
const sell = (lines, extra = {}) => post('/api/sales', { items: lines.map(([name, quantity]) => ({ product_id: products[name], quantity })), payment_method: 'cash', ...extra })
await sell([['Basmati Rice 5kg', 2], ['Black Tea 80 bags', 1], ['Free-range Eggs 12', 2]])
await sell([['Sunflower Oil 1L', 3], ['Cola 1.5L', 4]], { payment_method: 'card' })
await sell([['Basmati Rice 5kg', 3], ['Laundry Liquid 2L', 2], ['Sourdough Loaf', 2]], { payment_method: 'credit', customer_id: customers['Mr. Khan'] })
await sell([['Dark Chocolate 100g', 5], ['Bananas (bunch)', 3]])
await sell([['Sunflower Oil 1L', 2], ['Whole Milk 2L', 1], ['Black Tea 80 bags', 3]], { payment_method: 'credit', customer_id: customers['Sarah Mitchell'] })
await sell([['Basmati Rice 5kg', 1], ['Cola 1.5L', 6], ['Free-range Eggs 12', 1]])
await post('/api/expenses', { category: 'Tea & food', amount: 6.5, note: 'Staff tea', spent_on: new Date().toISOString().slice(0, 10) }).catch(() => undefined)

const page = await context.newPage()
// The getting-started checklist would fill the dashboard shot.
await page.goto('/dashboard')
await page.getByRole('button', { name: 'Hide' }).click().catch(() => undefined)

async function shot(name, path, prepare) {
  await page.goto(path)
  await page.waitForLoadState('networkidle')
  if (prepare) await prepare()
  await page.waitForTimeout(1500)
  await page.screenshot({ path: join(out, `shot-${name}.jpg`), type: 'jpeg', quality: 84 })
  const text = await page.locator('body').innerText()
  console.log(`shot-${name}.jpg  mentions a plan or trial: ${/trial|subscription|billing/i.test(text)}`)
}

await shot('dashboard', '/dashboard')
await shot('pos', '/pos', async () => {
  for (const name of ['Basmati Rice 5kg', 'Sunflower Oil 1L', 'Sourdough Loaf']) await page.getByRole('button', { name: new RegExp(name) }).first().click().catch(() => undefined)
})
await shot('customers', '/customers')
await shot('reports', '/reports')
await browser.close()
