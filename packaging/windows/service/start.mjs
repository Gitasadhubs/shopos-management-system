// Starts the ShopOS web app on a Windows install: reads the settings file, then runs the Next.js
// standalone server. The service wrapper (shopos-app.xml) runs this with the bundled node.exe.
import { readFileSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'
import { parseEnv } from 'node:util'

const here = dirname(fileURLToPath(import.meta.url))
const dataDir = process.env.SHOPOS_DATA_DIR || join(process.env.ProgramData || 'C:\\ProgramData', 'ShopOS')

// The file wins over variables of the same name already set on the machine (PORT, HOSTNAME...).
Object.assign(process.env, parseEnv(readFileSync(join(dataDir, 'config', 'shopos.env'), 'utf8')))

await import(pathToFileURL(join(here, '..', 'app', 'server.js')).href)
