// Lists the npm packages the app is built with and their licenses, for the installer.
// Usage: node npm-licenses.mjs <folder with package-lock.json> <output file>
import { readFileSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'

const [, , root, out] = process.argv
const lock = JSON.parse(readFileSync(join(root, 'package-lock.json'), 'utf8'))
const lines = new Set()
for (const [path, info] of Object.entries(lock.packages)) {
  if (!path.startsWith('node_modules/') || info.dev) continue
  const name = path.slice(path.lastIndexOf('node_modules/') + 'node_modules/'.length)
  lines.add(`${name}@${info.version}  ${info.license ?? 'see the package'}`)
}
writeFileSync(out, `${[...lines].sort().join('\n')}\n`)
