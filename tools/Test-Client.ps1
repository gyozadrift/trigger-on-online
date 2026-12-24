# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
param(
    [Parameter(Mandatory)][string]$Godot,
    [switch]$WindowsExport,
    [switch]$CodeOnly
)
$ErrorActionPreference = 'Stop'
$engine = (Get-Command $Godot -CommandType Application).Source
$arguments = @((Join-Path $PSScriptRoot 'build_player.py'), '--godot', $engine)
if ($WindowsExport) { $arguments += '--windows' }
if ($CodeOnly) { $arguments += '--code-only' }
& python @arguments
if ($LASTEXITCODE -ne 0) { throw "Player build failed (exit $LASTEXITCODE)" }
