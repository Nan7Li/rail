import assert from 'node:assert/strict'
import net from 'node:net'
import http from 'node:http'
import dgram from 'node:dgram'
import { readFileSync } from 'node:fs'
const wait = ms => new Promise(r => setTimeout(r, ms))
function session(secret = 'test') {
  const socket = net.connect(19091, '127.0.0.1'), waiting = new Map(), events = []
  let text = '', id = 0
  socket.write(secret + '\n'); socket.on('error', () => {}); setInterval(() => {}, 1000).unref()
  socket.on('data', d => { text += d; for (let n; (n = text.indexOf('\n')) >= 0; text = text.slice(n + 1)) { const m = JSON.parse(text.slice(0, n)); m.method ? events.push(m.params) : waiting.get(m.id)?.(m) } })
  const raw = (method, params = {}) => new Promise((r, no) => { waiting.set(++id, r); socket.write(JSON.stringify({ jsonrpc: '2.0', id, method, params }) + '\n'); setTimeout(no, 15000, Error("no answer: " + method)) })
  return { socket, events, raw, call: async (m, p) => { const a = await raw(m, p); if (a.error) throw Error(m + ': ' + JSON.stringify(a.error)); return a.result } }
}
const rest = async (path, options = {}) => { const r = await fetch('http://127.0.0.1:19090' + path, { ...options, headers: { Authorization: 'Bearer test' } }); return { status: r.status, body: await r.text() } }
const config = (extra = {}) => JSON.stringify({ 'mixed-port': 17890, 'external-controller': '0.0.0.0:1', secret: 'other', mode: 'rule', ipv6: false, proxies: [{ name: 'P 1/香港', type: 'http', server: '127.0.0.1', port: 19999 }],
  'proxy-groups': [{ name: 'Main', type: 'select', proxies: ['DIRECT', 'P 1/香港'] }], rules: ['DOMAIN-SUFFIX,ads.test,REJECT', 'GEOSITE,cn,DIRECT', 'GEOIP,cn,DIRECT', 'MATCH,Main'], ...extra })

const stranger = session('wrong'); await new Promise((r, no) => { stranger.socket.on('close', r); setTimeout(no, 3000, Error('a wrong secret was let in')).unref() })
const a = session()
await a.call('core.hello', { protocol: { min: 1, max: 1 }, client: { name: 'test', version: '0' } })
assert.deepEqual(await a.call('rail.state'), { loaded: false, capturing: false, logging: false, httpProxy: 0 })
await a.call('rail.load', { config: config() })
// The core opens this port with the first configuration, a moment after it was accepted.
for (let i = 0; i < 20; i++) { try { await fetch('http://127.0.0.1:19090/version'); break } catch { await wait(100) } }
assert.equal((await fetch('http://127.0.0.1:19090/version')).status, 401)
console.log('version', (await rest('/version')).body)
assert.deepEqual(await a.call('rail.state'), { loaded: true, capturing: false, logging: false, httpProxy: 0 })
for (const path of ['/configs', '/proxies', '/rules', '/providers/proxies', '/providers/rules', '/connections', '/dns/query?name=localhost&type=A']) { const r = await rest(path); console.log(path, r.status, r.body.slice(0, 330)) }
assert.equal((await rest('/proxies/Main', { method: 'PUT', body: JSON.stringify({ name: 'P 1/香港' }) })).status, 204)
// A wrong configuration is refused, and the running one stays with its selection.
assert.ok((await a.raw('rail.load', { config: config({ rules: ['MATCH,Nobody'] }) })).error)
assert.equal(JSON.parse((await rest('/proxies/Main')).body).now, 'P 1/香港')
await a.call('rail.load', { config: config({ mode: 'global' }) })
assert.equal(JSON.parse((await rest('/proxies/Main')).body).now, 'P 1/香港')
assert.equal(JSON.parse((await rest('/configs')).body).mode, 'global')
// The DNS log and a module that rewrites.
const web = http.createServer((q, r) => r.end('from the server')).listen(19093, '127.0.0.1')
const module = '#!name=Test\n[Map Local]\n^http://localhost:19093/hit data-type=text data="from the module"\n[MITM]\nhostname = localhost:0\n'
console.log('module', JSON.stringify(await a.call('mitm.readModule', { text: module })).slice(0, 500))
await a.call('rail.load', { config: config({ rules: ['MATCH,DIRECT'], mitm: { enable: true, hostname: ['localhost:0'], modules: [{ name: 'Test', enabled: true, text: module }] } }) })
console.log('warnings', JSON.stringify(await a.call('core.lastWarnings')))
await a.call('dns.watch')
const through = path => new Promise((r, no) => http.get({ host: '127.0.0.1', port: 17890, path: 'http://localhost:19093' + path, headers: { host: 'localhost:19093' } }, q => { let t = ''; q.on('data', d => t += d).on('end', () => r(t)) }).on('error', no))
assert.equal(await through('/other'), 'from the server')
assert.equal(await through('/hit'), 'from the module')
await a.raw('dns.query', { name: 'example.com', type: 'A' }); await wait(500)
console.log('dns events', JSON.stringify(a.events).slice(0, 400))
console.log('mitm', JSON.stringify(await a.call('mitm.query', {})).slice(0, 500))
await a.call('rail.capture', { on: true }); await a.call('rail.log', { on: true }); assert.equal((await a.call('rail.state')).logging, true)
// More batches than the core sends without an answer.
for (let i = 0; i < 12; i++) { await through('/seen'); await wait(40) }
await a.call('rail.log', { on: false }); assert.equal((await a.call('rail.state')).logging, false)
assert.ok(JSON.stringify(await a.call('mitm.query', {})).includes('/seen'))
const cer = await fetch('http://127.0.0.1:19091' + (await a.call('rail.certificate')).path)
assert.equal(cer.headers.get('content-type'), 'application/x-x509-ca-cert'); assert.equal(Buffer.from(await cer.arrayBuffer())[0], 0x30)
// A dead node is left for one that answers, and the switch can be taken back.
const proxy = http.createServer().on('connect', (q, s) => { const [h, p] = q.url.split(':'); const up = net.connect(+p, h, () => { s.write('HTTP/1.1 200 OK\r\n\r\n'); up.pipe(s); s.pipe(up) }); up.on('error', () => s.destroy()); s.on('error', () => up.destroy()) }).listen(19094, '127.0.0.1')
await a.call('rail.load', { selection: { Main: 'Dead' }, config: config({ proxies: [{ name: 'Dead', type: 'http', server: '127.0.0.1', port: 19999 }, { name: 'Good', type: 'http', server: '127.0.0.1', port: 19094 }], 'proxy-groups': [{ name: 'Main', type: 'select', proxies: ['DIRECT', 'Dead', 'Good'] }] }) })
await a.call('rail.setAutomation', { failover: { on: true, group: '', threshold: 2, cooldown: 60, interval: 1 }, scenes: [] })
let status; for (let i = 0; i < 40 && !(status = await a.call('rail.automation')).events.length; i++) await wait(500)
assert.equal(status.events[0]?.selected, 'Good', JSON.stringify(status))
// The switch is in the history, also while nobody wants to be told.
await a.call('rail.setNotices', { on: [], language: 'zh-Hant' })
const noted = async () => a.call('rail.notices'), notices = await noted()
assert.deepEqual(notices.kinds, ['group', 'script', 'resource', 'network'])
assert.deepEqual(notices.entries.filter(n => n.event === 'failover').map(n => [n.name, n.from, n.to, n.told]), [['Main', 'Dead', 'Good', false]])
await a.call('rail.clearNotices'); assert.deepEqual((await noted()).entries, [])
await a.call('rail.revert', { id: status.events[0].id })
assert.equal(JSON.parse((await rest('/proxies/Main')).body).now, 'Dead')
// What a configuration has no keys for: STUN that leaves directly, UDP that a node cannot carry, and the HTTP proxy of the phone.
const echo = dgram.createSocket('udp4').on('message', (m, from) => echo.send(m, from.port, from.address)); await new Promise(r => echo.bind(19095, '127.0.0.1', r))
const stun = Buffer.concat([Buffer.from('000100002112a442', 'hex'), Buffer.alloc(12, 7)]), talk = Buffer.from('just some words that are long enough')
// Whether it comes back through the core's SOCKS port.
const returns = async payload => {
  const control = net.connect(17890, '127.0.0.1'), next = () => new Promise((r, no) => { control.once('data', r); control.once('error', no) })
  control.write(Buffer.from([5, 1, 0])); await next()
  control.write(Buffer.from([5, 3, 0, 1, 0, 0, 0, 0, 0, 0])); const reply = await next(); assert.equal(reply[1], 0)
  const own = dgram.createSocket('udp4'), head = Buffer.from([0, 0, 0, 1, 127, 0, 0, 1, 19095 >> 8, 19095 & 255])
  const back = await new Promise(r => { own.on('message', m => r(m.subarray(10).equals(payload))); own.send(Buffer.concat([head, payload]), reply.readUInt16BE(reply.length - 2), '127.0.0.1'); setTimeout(r, 1500, false) })
  own.close(); control.destroy(); return back
}
const plain = { proxies: [{ name: 'NoUDP', type: 'http', server: '127.0.0.1', port: 19094 }], 'proxy-groups': [{ name: 'Main', type: 'select', proxies: ['NoUDP'] }] }
const results = async (rail, rule) => { await a.call('rail.load', { config: config({ ...plain, rules: ['MATCH,' + rule], ...(rail ? { rail } : {}) }) }); return Promise.all([talk, stun].map(returns)) }
assert.deepEqual(await results(null, 'DIRECT'), [true, true])
assert.deepEqual(await results({ dropSTUN: true }, 'DIRECT'), [true, false])
assert.deepEqual(await results({ udpFallback: 'reject' }, 'Main'), [false, false])
assert.deepEqual(await results({ udpFallback: 'direct' }, 'Main'), [true, true])
assert.deepEqual(await results(null, 'Main'), [true, true])
assert.equal((await a.call('rail.state')).httpProxy, 0)
await results({ httpProxy: 17890 }, 'DIRECT'); assert.equal((await a.call('rail.state')).httpProxy, 17890)
// A port that another program has is never given to the system.
const other = net.createServer(s => s.destroy()); await new Promise(r => other.listen(19096, '127.0.0.1', r))
await a.call('rail.load', { config: config({ 'mixed-port': 19096, rail: { httpProxy: 19096 } }) }); assert.equal((await a.call('rail.state')).httpProxy, 0)
await a.call('rail.load', { config: config() }); other.close(); echo.close()
// A list from the user's own address, which gets a new date also when it is the same file.
const served = []; const files = http.createServer((q, s) => { served.push(q.url); s.end(readFileSync('build/core/geosite.dat')) }); await new Promise(r => files.listen(19097, '127.0.0.1', r))
await a.call('rail.load', { config: config({ rules: ['GEOSITE,cn,DIRECT', 'MATCH,DIRECT'], rail: { lists: { geosite: 'http://127.0.0.1:19097/own.dat', hours: 168 } } }) })
const site = async () => (await a.call('rail.lists')).find(l => l.kind === 'GEOSITE'), old = await site(); assert.ok(old.size > 1e5)
await a.call('rail.updateList', { kind: 'GEOSITE' })
for (let i = 0; i < 40 && (await site()).date <= old.date; i++) await wait(250)
assert.ok((await site()).date > old.date); assert.ok(served.includes('/own.dat'))
await a.call('rail.load', { config: config() }); files.close()
console.log('tailscale', JSON.stringify(await a.raw('mesh.status', { network: 'tailscale' })))
const usage = await a.call('rail.usage'); console.log('usage', JSON.stringify(usage))
assert.ok(usage.all.down > 0 && usage.today.down === usage.all.down && usage.all.direct > 0)
console.log('stats', JSON.stringify(await a.call('core.stats', { view: 'summary' })))
console.log('ok'); process.exit(0)
