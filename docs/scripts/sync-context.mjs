import {
  copyFileSync,
  mkdirSync,
  readFileSync,
  readdirSync,
  rmSync,
  writeFileSync,
} from 'node:fs'

const from = new URL('../../context/', import.meta.url)
const to = new URL('../src/pages/context/', import.meta.url)
const subgraphReadme = new URL('../../subgraph/README.md', import.meta.url)
const subgraphPage = new URL('../src/pages/context/SUBGRAPH.mdx', import.meta.url)

function copyFilesFromContextToDocumentation() {
  rmSync(to, { recursive: true, force: true })
  mkdirSync(to, { recursive: true })

  const files = readdirSync(from).filter((file) => file.endsWith('.md'))

  files.forEach((file) => {
    copyFileSync(new URL(file, from), new URL(file.replace(/\.md$/, '.mdx'), to))
  })

  const subgraphDocumentation = readFileSync(subgraphReadme, 'utf8')
    .replace(
      '(../src/Council.sol)',
      '(https://github.com/council-cx/council-protocol-evm/blob/main/src/Council.sol)'
    )
    .replace(
      '(./subgraph.yaml)',
      '(https://github.com/council-cx/council-protocol-evm/blob/main/subgraph/subgraph.yaml)'
    )

  writeFileSync(subgraphPage, subgraphDocumentation)
}

copyFilesFromContextToDocumentation()
