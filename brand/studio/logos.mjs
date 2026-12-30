import { execFileSync } from 'node:child_process'
import { writeFileSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

const here = dirname(fileURLToPath(import.meta.url)), logo = join(here, '../logo')
const word = JSON.parse(execFileSync('swift', [join(here, 'outline.swift'), join(here, '../fonts/Geist-SemiBold.ttf'), 'QuietGPT']))
const MARK = ['.XXX.', 'X...X', 'XXXXX', 'XX.XX', 'XXXXX']
const n = v => +v.toFixed(2)
const mark = u => MARK.flatMap((line, y) => [...line.matchAll(/X+/g)].map(m => `M${n(m.index * u)} ${n(y * u)}h${n(m[0].length * u)}v${n(u)}h-${n(m[0].length * u)}z`)).join('')
const colors = { black: '#0A0A0A', white: '#FFFFFF' }
const svg = (w, h, body) => `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${n(w)} ${n(h)}">${body}</svg>\n`

const unit = word.cap / 5, gap = unit * 2, drop = -word.bottom, rise = word.top - word.cap
for (const [name, fill] of Object.entries(colors)) {
  writeFileSync(join(logo, `mark-${name}.svg`), svg(5, 5, `<path fill="${fill}" shape-rendering="crispEdges" d="${mark(1)}"/>`))
  writeFileSync(join(logo, `wordmark-${name}.svg`), svg(word.width, word.top + drop, `<path fill="${fill}" transform="translate(${n(-word.x)} ${n(word.top)})" d="${word.path}"/>`))
  writeFileSync(join(logo, `lockup-${name}.svg`), svg(word.cap + gap + word.width, word.top + drop, `<g fill="${fill}"><path transform="translate(0 ${n(rise)})" d="${mark(unit)}"/><path transform="translate(${n(word.cap + gap - word.x)} ${n(word.top)})" d="${word.path}"/></g>`))
  const m = 60
  writeFileSync(join(logo, `stacked-${name}.svg`), svg(word.width, m * 3.2 + word.top + drop, `<g fill="${fill}"><path transform="translate(${n((word.width - m * 2.5) / 2)} 0)" d="${mark(m / 2)}"/><path transform="translate(${n(-word.x)} ${n(m * 3.2 + word.top)})" d="${word.path}"/></g>`))
}
