// Copyright 2026 Contextual, Inc. https://agentrq.com
// This notice may not be modified or removed.
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-AgentRQ-Commercial

import { spawnSync } from 'node:child_process'
import { access, cp, rm } from 'node:fs/promises'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = fileURLToPath(new URL('../', import.meta.url))
const frontendDist = join(root, 'frontend', 'dist')
const publicDir = join(root, 'backend', 'cmd', 'server', 'public')

function run(command, args, cwd) {
  console.log(`[build] ${command} ${args.join(' ')}`)
  const result = spawnSync(command, args, { cwd, stdio: 'inherit' })
  if (result.error) throw result.error
  if (result.status !== 0) {
    process.exitCode = result.status || 1
    throw new Error(`${command} failed (${result.signal || `exit ${result.status}`})`)
  }
}

try {
  // frontend：构建生产资源，再复制到 backend 的 public 目录供 Go 编译时嵌入。
  run('pnpm', ['--filter', 'frontend', 'run', 'build'], root)

  await access(join(frontendDist, 'index.html'))
  console.log(`[build] Copying ${frontendDist} to ${publicDir}`)
  await rm(publicDir, { recursive: true, force: true })
  await cp(frontendDist, publicDir, { recursive: true })

  // backend：调用 Makefile 的 build-backend 目标，只编译。
  run('make', ['build-backend'], root)

  // agentrqd：调用 Makefile 的 build-agentrqd 目标，只编译。
  run('make', ['build-agentrqd'], root)

} catch (error) {
  console.error(`[build] ${error.message}`)
  process.exitCode ||= 1
}
