// Copies ../context/*.md into src/pages/context so they render on the site.
import { copyFileSync, mkdirSync, readdirSync, rmSync } from 'node:fs'

const from = new URL('../../context/', import.meta.url)
const to = new URL('../src/pages/context/', import.meta.url)

rmSync(to, { recursive: true, force: true })
mkdirSync(to, { recursive: true })
for (const f of readdirSync(from).filter((f) => f.endsWith('.md'))) {
  copyFileSync(new URL(f, from), new URL(f.replace(/\.md$/, '.mdx'), to))
}
