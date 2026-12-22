import { copyFileSync, mkdirSync, readdirSync, rmSync } from 'node:fs'

const from = new URL('../../context/', import.meta.url)
const to = new URL('../src/pages/context/', import.meta.url)

function copyFilesFromContextToDocumentation() {
  rmSync(to, { recursive: true, force: true })
  mkdirSync(to, { recursive: true })

  const files = readdirSync(from).filter((file) => file.endsWith('.md'))

  files.forEach((file) => {
    copyFileSync(new URL(file, from), new URL(file.replace(/\.md$/, '.mdx'), to))
  })
}

copyFilesFromContextToDocumentation()
