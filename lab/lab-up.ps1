$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$node = Join-Path $root 'wazuh-docker\single-node'
$stack = @('compose','-p','ai-soc','-f',"$node\docker-compose.yml",'-f',"$PSScriptRoot\docker-compose.override.yml")
$lab = @('compose','-p','ai-soc-lab','-f',"$PSScriptRoot\compose.lab.yml")

function Invoke-Docker {
    & docker @args
    if ($LASTEXITCODE -ne 0) { throw "Docker command failed ($LASTEXITCODE): $args" }
}

function Wait-Manager {
    param([string]$Daemon)
    $deadline = (Get-Date).AddMinutes(4)
    do {
        $status = & docker @stack exec -T wazuh.manager /var/ossec/bin/wazuh-control status 2>$null
        if ($status -match "$Daemon is running") { break }
        if ((Get-Date) -gt $deadline) { throw "$Daemon did not become ready in four minutes." }
        Start-Sleep 4
    } while ($true)
}

Invoke-Docker desktop start
& wsl -d docker-desktop -u root -- sysctl -w vm.max_map_count=262144
if ($LASTEXITCODE -ne 0) { throw 'Could not set vm.max_map_count in Docker WSL.' }
$certs = Join-Path $node 'config\wazuh_indexer_ssl_certs'
$required = 'root-ca.pem','root-ca-manager.pem','admin.pem','admin-key.pem','wazuh.indexer.pem','wazuh.indexer-key.pem','wazuh.manager.pem','wazuh.manager-key.pem','wazuh.dashboard.pem','wazuh.dashboard-key.pem'
$missing = @($required | Where-Object { !(Test-Path -PathType Leaf -LiteralPath "$certs\$_") })
if ($missing.Count -eq $required.Count) {
    Invoke-Docker compose -p ai-soc -f "$node\generate-indexer-certs.yml" run --rm generator
}
foreach ($file in $required) {
    if (!(Test-Path -PathType Leaf -LiteralPath "$certs\$file")) { throw "Missing required certificate file $file" }
}

Invoke-Docker @stack up -d
Wait-Manager 'wazuh-analysisd'
Invoke-Docker @lab up -d
Invoke-Docker @stack exec -T wazuh.manager /var/ossec/framework/python/bin/python3 /opt/ai-soc/install-manager.py

$configPath = Join-Path $node 'config\wazuh_cluster\wazuh_manager.conf'
$config = [IO.File]::ReadAllText($configPath)
[xml]$source = '<root>' + [IO.File]::ReadAllText("$root\wazuh\ossec-integration.xml") + '</root>'
if (!$config.Contains('<name>custom-ollama</name>')) {
    $position = $config.IndexOf('</ossec_config>')
    if ($position -lt 0) { throw 'Missing ossec_config end tag.' }
    $blocks = $source.root.integration.OuterXml + [char]10 + $source.root.localfile.OuterXml + [char]10
    [IO.File]::WriteAllText($configPath, $config.Insert($position, $blocks), [Text.UTF8Encoding]::new($false))
}
Invoke-Docker @stack exec -T wazuh.manager curl -fsS --max-time 10 http://host.docker.internal:11434/api/tags
Invoke-Docker @stack restart --no-deps wazuh.manager
Wait-Manager 'wazuh-integratord'
Write-Host 'Dashboard at https://127.0.0.1/ after services finish starting.'
