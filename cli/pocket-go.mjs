#!/usr/bin/env bun
import { createRequire } from 'node:module'
import { isIPv4 } from 'node:net'
import { networkInterfaces } from 'node:os'
import { resolve } from 'node:path'
import { parseArgs } from 'node:util'

function privateIP(ip) {
  return isIPv4(ip) && /^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)/.test(ip)
}

function detectHost() {
  for (const [name, entries] of Object.entries(networkInterfaces())) {
    if (/^(docker|br-|veth|virbr|tun|tailscale)/.test(name)) {
      continue
    }
    for (const entry of entries ?? []) {
      if (!entry.internal && privateIP(entry.address)) {
        return entry.address
      }
    }
  }
  throw Error('Informe --host com o IPv4 da rede local ou 127.0.0.1 para o simulador.')
}

function choosePort() {
  const configured = process.env.NITRO_DEV_SERVER_URL
  if (configured) {
    const url = new URL(configured)
    if (url.protocol !== 'http:' || Number(url.port) < 1024) {
      throw Error('NITRO_DEV_SERVER_URL exige HTTP e porta entre 1024 e 65535.')
    }
    return Number(url.port)
  }
  for (let port = 8081; port <= 8099; port++) {
    try {
      const listener = Bun.listen({ hostname: '0.0.0.0', port, socket: { data() {} } })
      listener.stop()
      return port
    } catch (error) {
      if (error.code !== 'EADDRINUSE') {
        throw error
      }
    }
  }
  throw Error('Nenhuma porta disponível entre 8081 e 8099.')
}

async function main() {
  const { values, positionals } = parseArgs({
    allowPositionals: true,
    options: { host: { type: 'string' }, help: { type: 'boolean', short: 'h' } },
  })
  if (values.help || positionals.length !== 1 || positionals[0] !== 'start') {
    console.log('Uso: pocket-go.mjs start [--host IPv4]')
    process.exitCode = values.help ? 0 : 2
    return
  }
  const host = values.host ?? detectHost()
  if (!privateIP(host) && host !== '127.0.0.1') {
    throw Error('--host deve ser um IPv4 privado ou 127.0.0.1.')
  }
  const local = createRequire(resolve('package.json'))
  const { version } = local('nitro-ui-core/package.json')
  if (!['0.8.0', '0.4.0'].includes(version)) {
    throw Error(`NitroUI ${version} incompatível. Use 0.8.0 ou 0.4.0 (experimental).`)
  }
  const port = choosePort()
  const link = `pocketgo://open/${host}/${port}/${version}`
  const qr = Bun.spawnSync(['qrencode', '-t', 'ANSIUTF8', '-m', '4', link])
  if (!qr.success) {
    throw Error(`Falha no qrencode: ${qr.stderr.toString()}`)
  }

  // Keep keyboard input with NitroUI and forward signals to the entire CLI process group.
  const child = Bun.spawn([process.execPath, 'run', 'nitro-ui', 'start'], {
    env: { ...process.env, NITRO_DEV_SERVER_URL: `http://${host}:${port}` },
    detached: true, stdin: 'inherit', stderr: 'inherit', stdout: 'pipe',
  })
  for (const signal of ['SIGINT', 'SIGTERM', 'SIGHUP']) {
    process.once(signal, () => {
      if (child.exitCode === null) {
        process.kill(-child.pid, signal)
      }
    })
  }
  // Only advertise after the official server has bound its port.
  let buffer = ''
  for await (const chunk of child.stdout) {
    process.stdout.write(chunk)
    buffer += Buffer.from(chunk).toString()
    if (buffer.includes('NitroUI waiting on')) {
      process.stdout.write(`\nPocket Go: ${link}\n${qr.stdout.toString()}\n`)
      buffer = ''
    }
    buffer = buffer.slice(-64)
  }
  process.exitCode = await child.exited
}

try {
  await main()
} catch (error) {
  console.error(error.message)
  process.exitCode = 1
}
