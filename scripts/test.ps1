$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
$lua = Get-Command lua -ErrorAction Stop
$luac = Get-Command luac -ErrorAction Stop

Push-Location $repoRoot
try {
    & $luac.Source -p 'KeepCrafting\Scripts\policy.lua'
    if ($LASTEXITCODE -ne 0) {
        throw 'policy.lua syntax validation failed'
    }

    & $luac.Source -p 'KeepCrafting\Scripts\main.lua'
    if ($LASTEXITCODE -ne 0) {
        throw 'main.lua syntax validation failed'
    }

    & $lua.Source 'tests\policy_spec.lua'
    if ($LASTEXITCODE -ne 0) {
        throw 'policy tests failed'
    }

    & $lua.Source 'tests\main_spec.lua'
    if ($LASTEXITCODE -ne 0) {
        throw 'main integration tests failed'
    }
}
finally {
    Pop-Location
}

Write-Output 'All Keep Crafting checks passed.'
