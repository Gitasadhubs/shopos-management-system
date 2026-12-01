// Sets a new password for an account of this install (a standalone ShopOS sends no email).
// Run through reset-password.ps1. Needs no packages: it hashes like lib/password.ts and hands the
// change to the bundled mariadb client.
import { execFileSync } from 'node:child_process'
import { randomBytes, scryptSync } from 'node:crypto'
import { readFileSync } from 'node:fs'
import { join } from 'node:path'
import { createInterface } from 'node:readline'
import { Writable } from 'node:stream'
import { parseEnv } from 'node:util'

const [, , dataDir, mariadb] = process.argv
if (!dataDir || !mariadb) {
  console.error('Usage: node reset-password.mjs <data folder> <path to mariadb.exe>')
  process.exit(2)
}
const config = parseEnv(readFileSync(join(dataDir, 'config', 'shopos.env'), 'utf8'))

function sql(statement) {
  // The connection never leaves this computer, so no TLS (which the client otherwise warns about).
  const args = ['--protocol=tcp', '--skip-ssl', '-h','127.0.0.1', '-P', config.SHOPOS_DB_PORT, '-u', config.SHOPOS_DB_USER, '--batch', '--skip-column-names', '--default-character-set=utf8mb4', config.SHOPOS_DB_NAME]
  return execFileSync(mariadb, args, { input: statement, env: { ...process.env, MYSQL_PWD: config.SHOPOS_DB_PASSWORD }, encoding: 'utf8' }).trim()
}
// Text goes into SQL as hex, so nothing typed here can change the statement. The collation is the tables'.
const text = (value) => `CONVERT(UNHEX('${Buffer.from(value, 'utf8').toString('hex')}') USING utf8mb4) COLLATE utf8mb4_unicode_ci`

let muted = false
const output = new Writable({
  write(chunk, encoding, done) {
    if (!muted) process.stdout.write(chunk, encoding)
    done()
  },
})
const terminal = createInterface({ input: process.stdin, output, terminal: Boolean(process.stdin.isTTY) })
const lines = terminal[Symbol.asyncIterator]()
async function ask(question, hidden = false) {
  process.stdout.write(question)
  muted = hidden
  const { value = '' } = await lines.next()
  muted = false
  if (hidden) process.stdout.write('\n')
  return value
}

function fail(message) {
  console.error(message)
  process.exit(1)
}

const accounts = sql("SELECT email, role FROM users WHERE is_active = 1 ORDER BY role = 'owner' DESC, email;")
if (!accounts) fail('There is no account yet. Open ShopOS and set up your shop.')
console.log('Accounts on this computer:')
for (const line of accounts.split(/\r?\n/)) console.log(`  ${line.replace('\t', '  (')})`)

const email = (await ask('\nEmail of the account to reset: ')).trim().toLowerCase()
if (!sql(`SELECT 1 FROM users WHERE email = ${text(email)};`)) fail('No account has that email.')
const password = await ask('New password (10 or more characters, not shown as you type): ', true)
if (password.length < 10 || password.length > 200) fail('Use 10 to 200 characters.')
if (password !== (await ask('Type it again: ', true))) fail('The two passwords do not match. Nothing was changed.')

// Same format and cost as lib/password.ts.
const cost = { N: 2 ** 15, r: 8, p: 1 }
const salt = randomBytes(16)
const key = scryptSync(password.normalize('NFKC'), salt, 64, { ...cost, maxmem: 128 * cost.N * cost.r * 2 })
const hash = ['scrypt', cost.N, cost.r, cost.p, salt.toString('base64url'), key.toString('base64url')].join('$')

// Signs the account out everywhere and clears the sign-in lock that wrong guesses may have set.
sql(`UPDATE users SET password_hash = '${hash}', updated_at = UTC_TIMESTAMP(3) WHERE email = ${text(email)};
DELETE sessions FROM sessions JOIN users ON users.id = sessions.user_id WHERE users.email = ${text(email)};
DELETE FROM auth_attempts WHERE bucket LIKE 'login:%';`)
console.log(`\nDone. Sign in as ${email} with the new password.`)
terminal.close()
