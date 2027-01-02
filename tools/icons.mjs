// Draws the other app icons from the first one, which has two colours: node tools/icons.mjs
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs'
import { inflateSync, deflateSync, crc32 } from 'node:zlib'
const base = 'Resources/Assets.xcassets/AppIcon.appiconset/'
// name: [ground, line] in the light, and in the dark
const looks = { ink: [[0xf6f5f1, 0x17171a], [0x141416, 0xf2f2f0]], night: [[0x17171a, 0xf6f5f1], [0x141416, 0xf2f2f0]], cobalt: [[0x4a7fd6, 0xffffff], [0x141416, 0x8db4f5]], violet: [[0x8566cc, 0xffffff], [0x141416, 0xb9a2f0]], pine: [[0x2f8f78, 0xffffff], [0x141416, 0x6fc7ae]] }
const rgb = n => [n >> 16 & 255, n >> 8 & 255, n & 255]
function read(file) {
  const b = readFileSync(file), data = []; let at = 8, w, h, type
  while (at < b.length) { const n = b.readUInt32BE(at), name = b.toString('latin1', at + 4, at + 8), body = b.subarray(at + 8, at + 8 + n); if (name === 'IHDR') { w = body.readUInt32BE(0); h = body.readUInt32BE(4); type = body[9]; if (body[8] !== 8 || body[12]) throw Error('not a plain 8 bit PNG') } if (name === 'IDAT') data.push(body); at += n + 12 }
  const c = { 2: 3, 6: 4 }[type] ?? (() => { throw Error('colour type ' + type) })(), raw = inflateSync(Buffer.concat(data)), line = w * c, out = Buffer.alloc(line * h)
  for (let y = 0; y < h; y++) { const f = raw[y * (line + 1)]
    for (let x = 0; x < line; x++) { const a = x >= c ? out[y * line + x - c] : 0, u = y ? out[(y - 1) * line + x] : 0, d = x >= c && y ? out[(y - 1) * line + x - c] : 0, p = a + u - d, [pa, pu, pd] = [a, u, d].map(v => Math.abs(p - v))
      out[y * line + x] = raw[y * (line + 1) + 1 + x] + [0, a, u, a + u >> 1, pa <= pu && pa <= pd ? a : pu <= pd ? u : d][f] } }
  return { w, h, c, out }
}
const chunk = (name, body) => { const b = Buffer.alloc(body.length + 12); b.writeUInt32BE(body.length); b.write(name, 4, 'latin1'); body.copy(b, 8); b.writeUInt32BE(crc32(b.subarray(4, 8 + body.length)), 8 + body.length); return b }
// How much of the line's white is in each pixel.
const { w, h, c, out } = read(base + 'icon.png'), ground = out[2], share = Float32Array.from({ length: w * h }, (_, i) => Math.min(1, Math.max(0, (out[i * c + 2] - ground) / (255 - ground))))
function draw([from, to]) {
  const a = rgb(from), b = rgb(to), raw = Buffer.alloc(h * (w * 3 + 1))
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) for (let k = 0; k < 3; k++) raw[y * (w * 3 + 1) + 1 + x * 3 + k] = Math.round(a[k] + (b[k] - a[k]) * share[y * w + x])
  const head = Buffer.from([0, 0, 0, 0, 0, 0, 0, 0, 8, 2, 0, 0, 0]); head.writeUInt32BE(w, 0); head.writeUInt32BE(h, 4)
  return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk('IHDR', head), chunk('IDAT', deflateSync(raw, { level: 9 })), chunk('IEND', Buffer.alloc(0))])
}
for (const [name, pair] of Object.entries(looks)) {
  const dir = base.replace('AppIcon.', `AppIcon-${name}.`); mkdirSync(dir, { recursive: true })
  writeFileSync(dir + 'icon.png', draw(pair[0])); writeFileSync(dir + 'icon-dark.png', draw(pair[1])); writeFileSync(dir + 'Contents.json', readFileSync(base + 'Contents.json'))
}
