# SPDX-License-Identifier: GPL-3.0-or-later
param(
    [switch]$Offline,
    [switch]$FailOnChange
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$pinnedCommit = '91cf89c'

Push-Location $repoRoot
try {
    $upstreamUrl = (git remote get-url upstream 2>$null)
    if (-not $upstreamUrl) {
        throw 'Git remote "upstream" is not configured. Run: git remote add upstream https://github.com/pviotti/readeck-flutter.git'
    }

    if (-not $Offline) {
        git fetch upstream --tags --prune | Out-Null
    }

    $upstreamHead = (git rev-parse --short upstream/main 2>$null)
    if (-not $upstreamHead) {
        $upstreamHead = (git rev-parse --short upstream/HEAD 2>$null)
    }
    $behindCount = [int](git rev-list --count "$pinnedCommit..$upstreamHead" 2>$null)

    Write-Output "Upstream remote : $upstreamUrl"
    Write-Output "Pinned base     : $pinnedCommit (v0.3.4)"
    Write-Output "Upstream HEAD   : $upstreamHead"
    Write-Output "New commits     : $behindCount"

    if ($behindCount -gt 0) {
        Write-Output "Recent upstream commits since ${pinnedCommit}:"
        git log --oneline "$pinnedCommit..$upstreamHead"
        if ($FailOnChange) {
            exit 2
        }
    } else {
        Write-Output 'Up to date with pinned upstream base.'
    }
} finally {
    Pop-Location
}
