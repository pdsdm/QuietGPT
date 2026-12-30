const { clamp, mix, ease, spring } = Brand
const TURN = Math.PI * 2
const REST = [-0.42, 0.16]
const LOGO = [-0.5, 0.16]
const shapes = {}, words = {}

const shape = name => shapes[name] ??= Brand.drawing(Brand.DRAWINGS[name])
const lettering = (text, w, h, share) => words[[text, w, h, share]] ??= Brand.lettering(text, w, h, share)

const field = (g, w, h, light) => { g.globalAlpha = 1; g.fillStyle = light ? '#fff' : '#000'; g.fillRect(0, 0, w, h) }

function hinge(t, opens, closes, lift = 0.46, swing = -0.62) {
  let up = 0, side = 0, flash = 0
  for (const a of opens) { up += spring(t - a, 0.38, 0.62); side += spring(t - a - 0.2, 0.5, 0.7) }
  for (const b of closes) {
    up -= spring(t - b, 0.38, 0.62)
    side -= spring(t - b, 0.5, 0.7)
    if (t > b + 0.15 && t < b + 1.05) flash = (t - b - 0.15) / 0.9
  }
  return { open: [Math.max(0, up) * lift, side * swing], flash }
}

function circle(g, x, y, r, draw) {
  if (r <= 0) return
  g.save()
  g.beginPath()
  g.arc(x, y, r, 0, TURN)
  g.clip()
  draw()
  g.restore()
}

function line(g, text, x, y, size, alpha, color = '#fff', weight = 400, align = 'center', full = text) {
  if (alpha <= 0) return
  g.save()
  g.globalAlpha = clamp(alpha)
  g.fillStyle = color
  g.font = `${weight} ${size}px ${Brand.FACE}`
  g.letterSpacing = -size * 0.02 + 'px'
  g.textAlign = 'left'
  g.textBaseline = 'middle'
  g.fillText(text, align === 'center' ? x - g.measureText(full).width / 2 : x, y)
  g.restore()
}

const typed = (text, k) => [...text].map((c, i) => {
  const n = k * (text.length + 8) - i
  return n > 6 || c === ' ' ? c : n > 0 ? Brand.RAMP[1 + (i * 7 + Math.floor(n * 3)) % 10] : ' '
}).join('')

function film(w, h) {
  const tall = h > w, s = Math.min(w, h), cy = tall ? h * 0.46 : h * 0.47
  const captionY = tall ? h * 0.76 : h * 0.91, size = s * (tall ? 0.062 : 0.05)
  return (g, t) => {
    field(g, w, h)
    const off = [0, h / 2 - cy]
    const say = (text, a, b) => line(g, typed(text, ease(a, a + 0.9, t)), w / 2, captionY, size, ease(a, a + 0.3, t) * (1 - ease(b - 0.35, b, t)), '#fff', 400, 'center', text)
    if (t < 10.4) {
      const h1 = hinge(t, [-2, 6.3], [3.3, 7.5])
      const sway = 0.34 * Math.sin((t - 3) * 0.62)
      const spin = ease(9.5, 10.4, t) * Math.PI * 0.5
      const zoom = mix(tall ? 0.94 : 0.8, tall ? 1.04 : 0.88, ease(0, 5, t))
      const o = { w, h, t, zoom, off, rot: [REST[0] + sway + 0.3 - spin, 0.16 + 0.06 * Math.sin(t * 0.8)], open: h1.open, flash: h1.flash }
      const reach = Math.hypot(w, h) * 0.62
      if (t < 5.6) {
        g.globalAlpha = ease(0, 0.7, t)
        Brand.object(g, { ...o, material: 'words', form: ease(1.3, 2.9, t) })
        g.globalAlpha = 1
      }
      const metal = ease(4.6, 5.6, t) * reach
      circle(g, w / 2, cy, metal, () => { field(g, w, h); Brand.object(g, { ...o, material: 'metal' }) })
      const ascii = ease(7.7, 8.6, t) * reach
      circle(g, w / 2, cy, ascii, () => { field(g, w, h); Brand.object(g, { ...o, material: 'ascii', cell: s / 72 }) })
      say('Your words', 1.7, 3.3)
      say('stay on your iPhone.', 3.5, 6)
      say('Your chats. Your files. Your rules.', 6.5, 9.3)
    } else {
      const k = ease(10.4, 11.7, t), rest = ease(12, 13.1, t)
      const yaw = LOGO[0] + (Math.PI * 0.5 + 0.5) * (1 - k) - TURN * (1 - k)
      const y = mix(cy, h * (tall ? 0.36 : 0.29), rest)
      const h2 = hinge(t, [], [11.6], 0.37, 0)
      Brand.object(g, { w, h, t, shape: 'logo', zoom: mix(tall ? 0.86 : 0.74, tall ? 0.56 : 0.44, rest), off: [0, h / 2 - y], rot: [yaw, 0.16], open: [Math.max(0, 1 - spring(t - 11.6, 0.38, 0.62)) * 0.37, 0], flash: h2.flash })
      if (t > 12.2) {
        const W = Math.round(w * (tall ? 0.9 : 0.66)), H = Math.round(W * 0.26)
        const r = ease(12.3, 13.8, t)
        g.globalAlpha = ease(12.3, 12.7, t)
        Brand.word(g, { x: Math.round((w - W) / 2), y: Math.round(h * (tall ? 0.48 : 0.5)), w: W, h: H, t, texture: lettering('QuietGPT', W, H, 0.94), cell: Math.max(7, s / 120), from: 1, to: 0, ring: [W / 2, H / 2, r * W * 0.75 + 0.01] })
        g.globalAlpha = 1
      }
      line(g, typed('Private AI for iPhone', ease(13.7, 14.8, t)), w / 2, tall ? h * 0.65 : h * 0.87, size, ease(13.7, 14, t), '#fff', 400, 'center', 'Private AI for iPhone')
    }
    const out = ease(17.4, 18, t)
    if (out > 0) { g.globalAlpha = out; g.fillStyle = '#000'; g.fillRect(0, 0, w, h); g.globalAlpha = 1 }
  }
}

const lockLoop = (material, light) => (g, t, w, h) => {
  field(g, w, h, light)
  const { open, flash } = hinge(t, [0.6], [2.4], 0.46, material === 'ascii' ? -0.75 : -0.45)
  const a = t / 4 * TURN
  Brand.object(g, { w, h, t, light, material, cell: w / 68, zoom: 0.95, rot: [REST[0] + 0.32 * Math.sin(a), 0.16 + 0.05 * Math.sin(a * 2)], open, flash })
}

const NAMES = ['chat', 'key', 'phone', 'keyboard', 'calendar', 'file', 'chip', 'plane', 'pen']

function parade(g, t, w, h) {
  field(g, w, h)
  const each = 1.25, i = Math.floor(((t + 60 * each) / each)) % NAMES.length, k = (t / each) - Math.floor(t / each)
  const yaw = k < 0.5 ? mix(Math.PI / 2, 0, spring(k * each + 0.02, 0.5, 0.8)) - 0.42 * ease(0, 0.4, k) : -0.42 - ease(0.7, 1, k) * (Math.PI / 2 - 0.42)
  const o = { w, h, t, shape: shape(NAMES[i]), rot: [yaw, 0.16], zoom: 0.9 }
  Brand.object(g, { ...o, material: i % 2 ? 'ascii' : 'metal', cell: w / 68 })
}

const pose = (i, t) => [-0.3 + 0.36 * Math.sin(t / 6 * TURN + i * 0.8), 0.2 + 0.08 * Math.cos(t / 6 * TURN + i)]

function family(g, t, w, h) {
  field(g, w, h)
  const all = ['lock', ...NAMES], c = w / 5, r = h / 2
  all.forEach((n, i) => {
    const x = (i % 5) * c, y = Math.floor(i / 5) * r
    Brand.object(g, { x: Math.round(x), y: Math.round(y), w: c, h: r, t: t + i, shape: n === 'lock' ? 'logo' : shape(n), material: (i + Math.floor(i / 5)) % 2 ? 'ascii' : 'metal', cell: c / 52, zoom: 0.92, rot: pose(i, t) })
  })
}

const seaLoop = light => (g, t, w, h) => { field(g, w, h, light); Brand.sea(g, { w, h, t: t * 1.6, light, strength: 0.9, folds: 5 }) }

const CLIPS = {
  'quietgpt-film': { w: 1920, h: 1080, length: 18, fps: 60, draw: film(1920, 1080) },
  'quietgpt-film-vertical': { w: 1080, h: 1920, length: 18, fps: 60, draw: film(1080, 1920) },
  'lock-metal': { w: 1080, h: 1080, length: 4, fps: 60, loop: 0.6, draw: lockLoop('metal') },
  'lock-ascii': { w: 1080, h: 1080, length: 4, fps: 60, loop: 0.6, draw: lockLoop('ascii') },
  'lock-words': { w: 1080, h: 1080, length: 4, fps: 60, loop: 0.6, draw: lockLoop('words') },
  'lock-metal-light': { w: 1080, h: 1080, length: 4, fps: 60, loop: 0.6, draw: lockLoop('metal', true) },
  'logo-turn': {
    w: 1080, h: 1080, length: 3, fps: 60, loop: 0.6,
    draw(g, t, w, h) {
      field(g, w, h)
      const k = t < 0 ? 0 : spring(t - 0.5, 1.1, 0.82)
      Brand.object(g, { w, h, t, shape: 'logo', zoom: 0.92, rot: [LOGO[0] + k * TURN, 0.16], flash: t > 1.3 && t < 2.2 ? (t - 1.3) / 0.9 : 0 })
    },
  },
  wordmark: {
    w: 1600, h: 480, length: 6, fps: 60, loop: 0.8,
    draw(g, t, w, h) {
      field(g, w, h)
      const back = t > 3.6, k = back ? ease(3.6, 5, t) : ease(0.8, 2.2, t)
      Brand.word(g, { w, h, t, texture: lettering('QuietGPT', w, h, 0.9), cell: 11, from: back ? 1 : 0, to: back ? 0 : 1, ring: [w * (back ? 0.85 : 0.15), h / 2, k * w * 1.05 + 0.01] })
    },
  },
  'drawings-parade': { w: 1080, h: 1080, length: 11.25, fps: 60, draw: parade },
  'drawings-family': { w: 1920, h: 768, length: 6, fps: 60, loop: 0.8, draw: family },
  'metal-sea': { w: 1920, h: 1080, length: 8, fps: 60, loop: 1.5, draw: seaLoop(false) },
}

const icon = light => (g, w) => { field(g, w, w, light); Brand.mark(g, w * 0.25, w * 0.25, w * 0.5, light ? '#0A0A0A' : '#fff') }
const cut = (options) => (g, w, h) => Brand.object(g, { w, h, t: 2.2, zoom: 1.15, ...options })

function banner(g, w, h) {
  field(g, w, h)
  const s = h
  Brand.object(g, { x: Math.round(w - s * 1.12), y: 0, w: s, h: s, t: 2.2, zoom: 1.12, material: 'metal', rot: [-0.5, 0.2] })
  const W = Math.round(w - s * 1.22), H = Math.round(W * 0.26), x = Math.round(w * 0.05)
  Brand.word(g, { x, y: Math.round(h * 0.5 - H * 0.72), w: W, h: H, t: 3, texture: lettering('QuietGPT', W, H, 0.97) })
  line(g, 'Private AI for iPhone', x + W * 0.03, h * 0.5 + H * 0.52, h * 0.07, 1, '#A3A3A3', 400, 'left')
}

const wall = (material, zoom, rot, y = 0.02) => (g, w, h) => {
  field(g, w, h)
  Brand.object(g, { w, h, t: 3.4, material, cell: Math.min(w, h) / 78, zoom, rot, off: [0, -h * y] })
}

function drawingsPoster(g, w, h) {
  field(g, w, h)
  const all = ['lock', ...NAMES, 'lock', 'lock'], c = w / 3, r = h / 4
  all.forEach((n, i) => {
    const asciiTile = (i % 3 + Math.floor(i / 3)) % 2
    const o = { x: Math.round((i % 3) * c), y: Math.round(Math.floor(i / 3) * r), w: c, h: r, t: 2 + i, zoom: 0.9, rot: [(i % 2 ? -0.5 : 0.45) * (asciiTile ? 0.6 : 1), 0.2] }
    Brand.object(g, { ...o, shape: i === 10 ? 'lock' : n === 'lock' ? 'logo' : shape(n), material: asciiTile ? 'ascii' : 'metal', cell: c / 56 })
  })
}

const STILLS = {
  'logo/icon-black': { w: 1024, h: 1024, draw: icon(false) },
  'logo/icon-white': { w: 1024, h: 1024, draw: icon(true) },
  'logo/logo-metal': { w: 2048, h: 2048, draw: cut({ shape: 'logo', rot: LOGO }) },
  'logo/lock-metal': { w: 2048, h: 2048, draw: cut({ rot: REST }) },
  'logo/lock-ascii': { w: 2048, h: 2048, draw: cut({ rot: REST, material: 'ascii', cell: 30 }) },
  'logo/wordmark-metal': { w: 2400, h: 640, draw: (g, w, h) => Brand.word(g, { w, h, t: 3, texture: lettering('QuietGPT', w, h, 0.94) }) },
  'art/social-card': { w: 1200, h: 630, draw: banner },
  'art/banner': { w: 1500, h: 500, draw: banner },
  'art/wallpaper-metal': { w: 1320, h: 2868, draw: wall('metal', 1.05, [-0.46, 0.18]) },
  'art/wallpaper-ascii': { w: 1320, h: 2868, draw: wall('ascii', 1.05, [0.46, 0.18]) },
  'art/wallpaper-words': { w: 1320, h: 2868, draw: wall('words', 1.05, [-0.4, 0.14]) },
  'art/wallpaper-sea': { w: 1320, h: 2868, draw: (g, w, h) => { field(g, w, h); Brand.sea(g, { w, h, t: 21, strength: 0.95, folds: 3.2 }) } },
  'art/desktop-sea': { w: 3840, h: 2160, draw: (g, w, h) => { field(g, w, h); Brand.sea(g, { w, h, t: 6, strength: 0.95, folds: 5 }) } },
  'art/desktop-lock': { w: 3840, h: 2160, draw: wall('words', 1.25, [-0.44, 0.16], 0) },
  'art/poster-drawings': { w: 1800, h: 2400, draw: drawingsPoster },
}
for (const n of NAMES) for (const material of ['metal', 'ascii']) STILLS[`art/drawings/${n}-${material}`] = { w: 1024, h: 1024, draw: (g, w, h) => Brand.object(g, { w, h, t: 2.2, shape: shape(n), material, cell: 18, zoom: 1.1, rot: [material === 'ascii' ? -0.26 : -0.45, 0.18] }) }
