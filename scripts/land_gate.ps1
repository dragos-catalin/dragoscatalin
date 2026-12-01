<#
Land gate for the dragoscatalin repo - the `landGate.dragoscatalin` entry in agentq-config.json.

Why it exists: agentq runs a repo's land gate in a freshly reset slot and installs
dependencies only when the topic's diff touches pnpm-lock.yaml (Restore-LandDeps in
agentq-v2.ps1). A land that does not touch the lockfile therefore reaches the gate with
NO node_modules, so a bare `pnpm ...` gate would fail there and block every land. This
wrapper makes the slot self-sufficient: it installs when node_modules is missing, then
runs the repo's own CI checks and exits with the first failing exit code.

What it runs: the CI `ci` job's cheap, offline correctness + guard steps, in CI order -
`pnpm format:check`, `pnpm lint`, `pnpm typecheck`, `node scripts/check-messages.mjs`,
`node scripts/check-tracker.mjs`, `pnpm test`. VERIFIED 2026-12-01 in a freshly installed
bare slot: all six exit 0.

Three CI steps are deliberately NOT run here:
  * `pnpm audit --audit-level high` needs the npm registry (network) - a land gate should
    not fail on registry flakiness.
  * `pnpm build` / `pnpm size` and the `pnpm test:e2e` + `scan:contrast` / `scan:layout`
    gates need a production build, a running server and Playwright browsers - too heavy
    for a land slot (the repo's own scripts/ci-local.mjs runs those, under WSL/docker).

Exit 0 = the branch may land. Non-zero = it may not.
#>
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'

# This script lives at <repo>\scripts\land_gate.ps1, so the repo root is its parent.
# Resolve everything from the SCRIPT's directory: the caller's cwd is not our cwd.
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root
Write-Host "land_gate: repo root $root"

if (-not (Test-Path (Join-Path $root 'node_modules'))) {
    Write-Host 'land_gate: node_modules missing - installing (pnpm install --frozen-lockfile --prefer-offline)'
    pnpm install --frozen-lockfile --prefer-offline
    if ($LASTEXITCODE -ne 0) {
        Write-Host "land_gate: INSTALL FAILED ($LASTEXITCODE)"
        exit $LASTEXITCODE
    }
    Write-Host 'land_gate: install OK'
} else {
    Write-Host 'land_gate: node_modules present - skipping install'
}

# Run one CI step and stop the gate on its first failure.
function Invoke-Phase([string]$Exe, [string[]]$ArgList) {
    Write-Host "land_gate: $Exe $($ArgList -join ' ')"
    & $Exe @ArgList
    if ($LASTEXITCODE -ne 0) {
        Write-Host "land_gate: FAILED ($Exe $($ArgList -join ' ')) exit=$LASTEXITCODE"
        exit $LASTEXITCODE
    }
}

# The CI `ci` job's offline correctness + guard steps, in CI order.
Invoke-Phase pnpm @('format:check')
Invoke-Phase pnpm @('lint')
Invoke-Phase pnpm @('typecheck')
Invoke-Phase node @('scripts/check-messages.mjs')
Invoke-Phase node @('scripts/check-tracker.mjs')
Invoke-Phase pnpm @('test')

Write-Host 'land_gate: PASS'
exit $LASTEXITCODE
