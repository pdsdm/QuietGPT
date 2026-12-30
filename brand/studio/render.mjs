import { spawn } from 'node:child_process'
import { once } from 'node:events'
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { createServer } from 'node:http'
import { tmpdir } from 'node:os'
import { dirname, extname, join, normalize } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = normalize(join(dirname(fileURLToPath(import.meta.url)), '..'))
const chrome = process.env.CHROME || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
const types = { '.html': 'text/html', '.js': 'text/javascript', '.ttf': 'font/ttf' }
const [mode, name, out = root] = process.argv.slice(2)
if (!['clip', 'sheet', 'stills'].includes(mode)) {
  console.log('Usage: node render.mjs clip <name> | sheet <name> <folder> | stills')
  process.exit(1)
}

const settings = { 'lock-metal': 480, 'logo-turn': 480, wordmark: 800 }
const run = (args, options) => spawn('ffmpeg', ['-hide_banner', '-loglevel', 'error', '-y', ...args], options)
let encoder
if (mode === 'clip') {
  mkdirSync(join(root, 'video'), { recursive: true })
  encoder = run(['-f', 'image2pipe', '-c:v', 'mjpeg', '-framerate', '60', '-i', '-', '-vf', 'scale=out_color_matrix=bt709:out_range=tv,format=yuv420p', '-c:v', 'libx264', '-preset', 'medium', '-crf', '20', '-colorspace', 'bt709', '-color_primaries', 'bt709', '-color_trc', 'bt709', '-movflags', '+faststart', join(root, 'video', name + '.mp4')], { stdio: ['pipe', 'inherit', 'inherit'] })
}

const body = async request => { const parts = []; for await (const p of request) parts.push(p); return Buffer.concat(parts) }
const profile = mkdtempSync(join(tmpdir(), 'quietgpt-brand-'))
let browser
let finish
const finished = new Promise(done => { finish = done })

const server = createServer(async (request, response) => {
  const url = new URL(request.url, 'http://x')
  if (request.method === 'POST') {
    const data = await body(request)
    if (url.pathname === '/frame' && !encoder.stdin.write(data)) await once(encoder.stdin, 'drain')
    if (url.pathname === '/log') console.log(data.toString())
    if (url.pathname === '/still') {
      const file = join(mode === 'sheet' ? out : root, normalize(url.searchParams.get('name')) + '.png')
      mkdirSync(dirname(file), { recursive: true })
      writeFileSync(file, data)
    }
    response.end('ok')
    if (url.pathname === '/done') finish()
    return
  }
  try {
    const file = normalize(join(root, decodeURIComponent(url.pathname)))
    if (!file.startsWith(root)) throw new Error('outside')
    const data = readFileSync(file)
    response.setHeader('content-type', types[extname(file)] || 'application/octet-stream')
    response.end(data)
  } catch {
    response.statusCode = 404
    response.end()
  }
})

server.listen(0, '127.0.0.1', () => {
  const query = mode === 'stills' ? '' : `?${mode}=${name}`
  browser = spawn(chrome, ['--headless=new', '--use-angle=metal', '--disable-background-timer-throttling', '--no-first-run', `--user-data-dir=${profile}`, `http://127.0.0.1:${server.address().port}/studio/render.html${query}`], { stdio: 'ignore' })
})

await finished
const closed = once(browser, 'exit')
browser.kill()
await closed
server.closeAllConnections()
server.close()
rmSync(profile, { recursive: true, force: true, maxRetries: 5 })

if (encoder) {
  encoder.stdin.end()
  await once(encoder, 'exit')
  const width = settings[name]
  if (width) {
    mkdirSync(join(root, 'gif'), { recursive: true })
    const gif = run(['-i', join(root, 'video', name + '.mp4'), '-vf', `fps=25,scale=${width}:-2:flags=lanczos,split[a][b];[a]palettegen=max_colors=48:stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle`, join(root, 'gif', name + '.gif')], { stdio: 'inherit' })
    await once(gif, 'exit')
  }
}
console.log(name || mode, 'ready')
