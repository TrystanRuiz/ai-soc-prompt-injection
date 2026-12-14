[CmdletBinding()]
param([switch]$TearDown)
$ErrorActionPreference = 'Stop'
$node = Join-Path $PSScriptRoot 'wazuh-docker\single-node'
$stack = @('compose','-p','ai-soc','-f',"$node\docker-compose.yml",'-f',"$node\docker-compose.override.yml")
$lab = @('compose','-p','ai-soc-lab','-f',"$PSScriptRoot\compose.lab.yml")
if ($TearDown) {
    if ((Read-Host 'Delete both lab projects, named volumes, local lab images and stored alerts? Type DELETE') -cne 'DELETE') { return }
    $operation = @('down','--volumes','--rmi','local')
} else {
    $operation = @('stop')
}
& docker @lab @operation
if ($LASTEXITCODE -ne 0) { throw 'Endpoint project shutdown failed.' }
& docker @stack @operation
if ($LASTEXITCODE -ne 0) { throw 'Wazuh stack shutdown failed.' }
