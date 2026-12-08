// Copyright 2026 Contextual, Inc. https://agentrq.com
// This notice may not be modified or removed.
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-AgentRQ-Commercial

import { spawn } from 'node:child_process'
import { setTimeout as delay } from 'node:timers/promises'
import { fileURLToPath } from 'node:url'

const root = fileURLToPath(new URL('../', import.meta.url))
const env = { ...process.env, ENV: 'development' }
const services = []
let stopping = false
let shutdown

// Each command has its own process group, including make's shell and binary.
function signalGroup(service, signal) {
  if (!service.child.pid) return false
  try {
    process.kill(-service.child.pid, signal)
    return true
  } catch (error) {
    if (error.code !== 'ESRCH') throw error
    return false
  }
}

function stop(code) {
  if (shutdown) return shutdown
  stopping = true
  process.exitCode = code
  shutdown = (async () => {
    for (const service of services) signalGroup(service, 'SIGINT')
    const deadline = Date.now() + 5000
    while (services.some((service) => signalGroup(service, 0)) && Date.now() < deadline) {
      await delay(100)
    }
    for (const service of services) signalGroup(service, 'SIGKILL')
    await Promise.all(services.map((service) => service.closed))
  })()
  return shutdown
}

function start(name, command, args) {
  console.log(`[dev] Starting ${name}: ${command} ${args.join(' ')}`)
  const child = spawn(command, args, {
    cwd: root,
    env,
    stdio: ['ignore', 'inherit', 'inherit'],
    detached: true,
  })
  const service = { name, child }
  service.closed = new Promise((resolve) => child.once('close', resolve))
  services.push(service)
  child.once('error', (error) => {
    if (stopping) return
    console.error(`[dev] ${name}: ${error.message}`)
    void stop(1)
  })
  child.once('exit', (code, signal) => {
    if (stopping) return
    console.error(`[dev] ${name} exited (${signal || `code ${code}`}). Stopping development services.`)
    void stop(code || 1)
  })
}

async function waitFor(name, url) {
  const deadline = Date.now() + 120000
  while (!stopping && Date.now() < deadline) {
    let ready = false
    try {
      const response = await fetch(url, { signal: AbortSignal.timeout(1000) })
      ready = response.ok
      await response.body?.cancel()
    } catch {
      // Compilation and server startup happen while the probe is retried.
    }
    if (stopping) return false
    if (ready) {
      console.log(`[dev] ${name} ready.`)
      return true
    }
    await delay(250)
  }
  if (stopping) return false
  throw new Error(`${name} did not become ready within 120 seconds: ${url}`)
}

process.on('SIGINT', () => { void stop(130) })
process.on('SIGTERM', () => { void stop(143) })

try {
  start('backend', 'make', ['backend'])
  if (await waitFor('backend', `http://127.0.0.1:${env.PORT || 3000}/readyz`)) {
    start('frontend', 'pnpm', ['--filter', 'frontend', 'run', 'dev'])
    if (await waitFor('frontend', 'http://127.0.0.1:5173/@vite/client')) {
      start('agentrqd', 'make', ['agentrqd'])
    }
  }
} catch (error) {
  if (!stopping) {
    console.error(`[dev] ${error.message}`)
    await stop(1)
  }
}
