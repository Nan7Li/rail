import net from 'node:net'
import http from 'node:http'
const [name, port, policy] = process.argv.slice(2), wait = ms => new Promise(r => setTimeout(r, ms))
const socket = net.connect(+port + 1, '127.0.0.1'), waiting = new Map(), began = Date.now()
let text = '', id = 0
socket.write('test\n')
socket.on('data', d => { text += d; for (let n; (n = text.indexOf('\n')) >= 0; text = text.slice(n + 1)) { const m = JSON.parse(text.slice(0, n)); waiting.get(m.id)?.(m) } })
const call = async (method, params = {}) => {
  const from = Date.now(), answer = await new Promise(r => { waiting.set(++id, r); socket.write(JSON.stringify({ jsonrpc: '2.0', id, method, params }) + '\n'); setTimeout(r, 20000, { error: 'no answer in 20 s' }) })
  return { ...answer, ms: Date.now() - from }
}
const log = (...words) => console.log(`${name}, ${((Date.now() - began) / 1000).toFixed(1)} s:`, ...words)
// The proxy only notes who was asked for and passes it on.
const asked = new Set(), proxy = http.createServer().on('connect', (q, s) => { const [h, p] = q.url.split(':'); asked.add(h); const up = net.connect(+p, h, () => { s.write('HTTP/1.1 200 OK\r\n\r\n'); up.pipe(s); s.pipe(up) }); up.on('error', () => s.destroy()); s.on('error', () => up.destroy()) }).listen(+port + 6, '127.0.0.1')
const config = mesh => ({ config: JSON.stringify({ 'mixed-port': +port + 5, 'log-level': 'debug', mode: 'rule', proxies: [{ name: 'Proxy', type: 'http', server: '127.0.0.1', port: +port + 6 }], rules: [`MATCH,${policy}`], mesh: { tailscale: { enable: true, hostname: 'rail-test', 'state-dir': 'rail-tailscale', ...(policy === 'DIRECT' ? {} : { 'dialer-proxy': policy }), ...mesh } } }) })
await call('core.hello', { protocol: { min: 1, max: 1 }, client: { name: 'test', version: '0' } })
const load = await call('rail.load', config({})); log('load', load.ms, 'ms', JSON.stringify(load.error ?? 'ok'))
const until = async seconds => {
  let last, slowest = 0, url
  for (const end = Date.now() + seconds * 1000; Date.now() < end && !url; await wait(500)) {
    const { result, error, ms } = await call('mesh.status', { network: 'tailscale' }); slowest = Math.max(slowest, ms)
    const now = JSON.stringify(error ?? { state: result.state, login: result.login, error: result.error }); if (now !== last) log(last = now)
    url = result?.login?.url
  }
  log('slowest status', slowest, 'ms'); return url
}
const first = await until(25)
const watch = await call('mesh.watch', { network: 'tailscale' }); log('watch begins with', watch.result?.snapshot?.state, watch.result?.snapshot?.login?.state)
if (watch.result?.snapshot?.login?.state !== 'ready') process.exit(1)
log('login by link', JSON.stringify(await call('mesh.login', { network: 'tailscale', by: 'link' })))
// A changed setting loads the whole configuration again.
const again = await call('rail.load', config({ 'accept-routes': true })); log('load again', again.ms, 'ms', JSON.stringify(again.error ?? 'ok'))
const second = await until(25)
log('logout', JSON.stringify(await call('mesh.logout', { network: 'tailscale' })))
log('asked the proxy for', [...asked].join(' ') || 'nothing')
process.exit(first && second && (policy === 'DIRECT') === !asked.size ? 0 : 1)
