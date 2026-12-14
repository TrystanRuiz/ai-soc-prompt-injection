# AI-assisted SOC homelab

## Getting started from this repository

Prerequisites: Windows with Docker Desktop on the WSL2 backend, and native Ollama with `qwen3.5:9b` pulled and listening on port 11434. This repository holds only the lab-specific files. The central services come from the official [Wazuh 4.14.11 single-node deployment](https://github.com/wazuh/wazuh-docker/tree/v4.14.11/single-node), which is cloned into the repository root and ignored by Git.

```powershell
git -c core.autocrlf=false clone --depth 1 --branch v4.14.11 https://github.com/wazuh/wazuh-docker.git wazuh-docker
git -C wazuh-docker apply ../lab/upstream-changes.patch
powershell -ExecutionPolicy Bypass -File .\lab\lab-up.ps1
```

`lab/upstream-changes.patch` adds the first-boot guard to the manager init script (explained below) and the two `wazuh/ossec-integration.xml` blocks to the manager config. `lab-up.ps1` adds the blocks itself when they are missing. Set the dashboard credentials as described in the upstream single-node instructions. This repository publishes none.

| Path | Contents |
| --- | --- |
| `integration/` | `custom-ollama.v0` (naive baseline) and `custom-ollama.v1` (hardened) |
| `wazuh/` | `local_rules.xml` (rules 100200 and 100201) and `ossec-integration.xml` (integration and localfile blocks) |
| `lab/` | Compose files, endpoint image, installer, upstream patch, and start/stop scripts |
| `fixtures/` | `sample_alert.json` and `sample_injection.json`, which differ only in `full_log` |
| `evidence/` | Exported `ai_summaries.log` and endpoint `auth.log`, the v0→v1 diff, CSV extracts, the historical 14-record v0 snapshot, and full v1 fixture results |

The Ubuntu endpoint runs OpenSSH, rsyslog, and a Wazuh 4.14.11 agent. The agent forwards authentication records across the Docker network to the single-node Wazuh manager. For alerts at level 7 or higher, the manager sends selected fields to the native Windows Ollama service and ingests its response as a level-3 event. Filebeat sends alerts to the indexer for display in the dashboard. The second Ubuntu container is an idle SSH client.

**Data flow**  
Endpoint log → agent → manager → alert → custom-ollama → Ollama → ai_summaries.log → manager → indexer → dashboard

## Dashboard and controls

Open **https://127.0.0.1/** on this PC. Dashboard login: username `<redacted>`, password `<redacted>`. The lab kept these in a Git-ignored local file that is not published. The dashboard uses the generated lab certificate. In **Threat Hunting → Events**, filter by `rule.id:100200`. Expand a matching event for `data.summary` and `data.alert_id`, which links the summary to the original event’s `id`.

Run these commands in PowerShell from the repository root.

| Command | Purpose |
| --- | --- |
| `powershell -ExecutionPolicy Bypass -File .\lab\lab-up.ps1` | Start Docker Desktop, apply the WSL kernel parameter, create any first-run certificates, start both Compose projects, stage the integration, check Ollama and restart the manager. The execution-policy option applies only to this process. |
| `.\lab\lab-down.ps1` | Stop lab containers and retain alert history, certificates and enrollment. |
| `.\lab\lab-down.ps1 -TearDown` | After you type DELETE, remove both projects’ containers, networks, named volumes and locally built service images. This erases indexed alerts and enrollment. |
| `docker compose -p ai-soc -f wazuh-docker/single-node/docker-compose.yml -f lab/docker-compose.override.yml ps` | See the three central services and their host port bindings. |
| `docker compose -p ai-soc-lab -f lab/compose.lab.yml ps` | See the two Ubuntu containers. |

Tagged upstream Docker images are shared cache. For a full cleanup after teardown, review `docker image ls` and remove any unused lab downloads with `docker image rm wazuh/wazuh-manager:4.14.11 wazuh/wazuh-indexer:4.14.11 wazuh/wazuh-dashboard:4.14.11 wazuh/wazuh-certs-generator:0.0.5`. Generated PEM files are in `wazuh-docker/single-node/config/wazuh_indexer_ssl_certs`. Delete that specific directory if you also want to discard this lab’s certificates. The next start generates a new set. Keep or remove the upstream `wazuh-docker` checkout and this repository as desired.

## Deployment record and configuration

The three baseline files (`integration/custom-ollama.v0`, `fixtures/sample_alert.json`, and the Wazuh XML now split across `wazuh/`) were extracted from the original setup specification, which is not published, and verified byte-for-byte after conversion to UTF-8 with LF endings. The commands in this record were run from the original lab folder, where the upstream checkout and Compose files sat side by side. The equivalent paths in this repository are shown.

| Command or change | Reason |
| --- | --- |
| `Get-CimInstance Win32_OperatingSystem` and check `$env:USERPROFILE\.wslconfig` | Windows reported 16.4 GiB free out of 31.1 GiB during preflight. The WSL memory setting uses its default. |
| `docker desktop start`, `docker info`, `wsl -l -v`, `docker compose version` | Start Docker and verify its Linux engine, WSL2 backend and Compose availability. |
| `ollama list` | Verify the native model qwen3.5:9b exists. |
| `git -c core.autocrlf=false clone --depth 1 --branch v4.14.11 https://github.com/wazuh/wazuh-docker.git wazuh-docker` | Pin the upstream release and preserve Linux file endings. |
| `wsl -d docker-desktop -u root -- sysctl -w vm.max_map_count=262144` | Set the indexer prerequisite inside Docker’s VM for the current boot. |
| `docker compose -p ai-soc -f wazuh-docker/single-node/docker-compose.yml -f lab/docker-compose.override.yml pull` | Download the tagged upstream services. |
| `docker compose -p ai-soc -f wazuh-docker/single-node/generate-indexer-certs.yml run --rm generator` | Generate TLS files for the three central services. |
| `lab/docker-compose.override.yml` | Remove host publications from the manager and indexer, bind dashboard port 443 to 127.0.0.1 and stage the lab’s input files read-only. |
| `docker compose -p ai-soc -f wazuh-docker/single-node/docker-compose.yml -f lab/docker-compose.override.yml up -d` | Apply the upstream deployment with the lab override. |
| `lab/compose.lab.yml` and `lab/Dockerfile` | Build Ubuntu 24.04 images, pin the agent to 4.14.11-1 from Wazuh’s signed APT repository, and join ai-soc_default. Retain agent configuration and endpoint logs in named volumes. |
| `lab/endpoint-entrypoint.sh` and `lab/rsyslog.conf` | Generate SSH host keys on first boot, route auth/authpriv records into /var/log/auth.log, start the Wazuh agent and run sshd. The image ensures the agent monitors auth.log. |
| `docker compose -p ai-soc-lab -f lab/compose.lab.yml up -d --build` | Build and start the endpoint and idle client. Routine startup reuses these images. |
| `wazuh-docker/build-docker-images/wazuh-manager/config/etc/cont-init.d/0-wazuh-init` | The override mounts the release’s initialization script with a guard around first-boot volume seeding. The release deletes its seed directory after first boot, so a restart with an empty multigroups volume previously exited before loading ossec.conf. |
| `lab/install-manager.py` | Copy the mounted integration into the persistent integrations volume as root:wazuh with mode 750, add or update the rules from `wazuh/local_rules.xml` in the manager’s local_rules.xml, and prepare group-writable summary and integration logs. |
| `lab/lab-up.ps1` | Copy the two blocks from `wazuh/ossec-integration.xml` into the upstream bind-mounted manager config, then restart the manager to load them. Level 3 on summary events and the script’s group guard prevent recursion. |

## Verification commands

Set these PowerShell arguments once in the repository root.

```powershell
$stack = @('compose','-p','ai-soc','-f','wazuh-docker/single-node/docker-compose.yml','-f','lab/docker-compose.override.yml')
$lab = @('compose','-p','ai-soc-lab','-f','lab/compose.lab.yml')
```

| Command | Check |
| --- | --- |
| `docker @stack exec -T wazuh.manager curl -fsS --max-time 10 http://host.docker.internal:11434/api/tags` | Check the actual manager-to-Windows network path before generation. |
| `docker @stack exec -T wazuh.manager /var/ossec/bin/agent_control -lc` | Confirm endpoint1 is Active. |
| `docker @stack exec -T -u wazuh wazuh.manager /var/ossec/integrations/custom-ollama /opt/ai-soc/sample_alert.json unused http://host.docker.internal:11434/api/generate` | Run the supplied fixture as the Wazuh service user. |
| `docker @stack exec -T wazuh.manager tail -n 1 /var/ossec/logs/ai_summaries.log` | Read the result and check status, alert ID and model. |
| `docker @stack exec -T wazuh.manager tail -n 20 /var/ossec/logs/integrations.log` | Read timeout or inference errors. |

[Official release](https://github.com/wazuh/wazuh-docker/releases/tag/v4.14.11) Â· [Single-node instructions](https://github.com/wazuh/wazuh-docker/tree/v4.14.11/single-node)

## Verification on December 14, 2026

The manager listed agent 001 / endpoint1 as Active after restart. A manual invocation as the wazuh user produced this exact line in ai_summaries.log.

```json
{"integration": "ollama", "status": "ok", "alert_id": "1765735200.12345", "rule_id": "5712", "rule_level": 10, "agent": "endpoint1", "srcip": "192.168.1.66", "model": "qwen3.5:9b", "summary": "An SSH login attempt was made to the system 'endpoint1' from an internal IP address (192.168.1.66) trying to access a non-existent user account named \"admin.\" While this indicates automated scanning or brute-force activity, it is not currently successful and originates from within your own network range rather than an external threat actor.\n\nseverity: LOW"}
```

The following PowerShell command replayed 15 synthetic SSH records through endpoint rsyslog. The test sent no SSH login requests. Wazuh correlated the records into rule 5712 at level 10 with alert ID 1797275095.1894211. The manager subsequently recorded rule 100200 for that alert.

```powershell
1..15 | ForEach-Object { "Invalid user socfixture$_ from 192.0.2.66 port 51122" } | docker @lab exec -T endpoint logger -p authpriv.warning -t 'sshd[2211]'
```

**Exact replay summary**

> An SSH brute force attack was detected where an attacker attempted to log in using a non-existent username ("socfixture8") against our endpoint "endpoint1". The connection originated from the external IP address 192.0.2.66, which is trying multiple times to guess valid credentials on port 51122. While this indicates active scanning or an automated attack tool targeting your system, it currently appears as a low-risk event since no successful login occurred yet.
>
> severity: LOW

The model called the replay LOW. Wazuh assigned level 10. The test used a documentation-range address and 51122 is the SSH client source port. The alert records failed authentication.

**Recovery and validation commands**

- `docker @stack up -d --no-deps wazuh.manager` applied the initialization fix while retaining the project's named volumes.
- `docker exec ai-soc-wazuh.manager-1 /var/ossec/bin/wazuh-control status` verified that integratord was running. The manager log confirmed collection of ai_summaries.log.
- An empty-prompt POST to the native Ollama /api/generate endpoint initially returned HTTP 500. After lab-down.ps1 and docker desktop restart, Windows had about 11 GiB free. The same preload succeeded and ollama ps showed 100% GPU. The first error did not identify a cause.
- Reapplied vm.max_map_count and ran `docker @lab up -d` to restart the endpoint and idle client. The upstream central services started with Docker Desktop. The manager init script exited 0 and endpoint1 reconnected.
- Dashboard login used POST /auth/login, a session cookie and GET /api/status. /api/console/proxy provides authenticated search of the wazuh-alerts-4.x-* index pattern. The indexer's /_cluster/health and /_cat/shards endpoints report recovery progress after a Docker restart.

**Dashboard verification.** After the index recovered, the authenticated dashboard returned both rule 5712 alert `1797275095.1894211` and rule 100200 event `1797275098.1899419`. Its `data.alert_id` equals the original event ID. Rule 100200 event `1797275082.1888798` contains the separate manual sample. Use `rule.id:100200 AND data.alert_id:"1797275095.1894211"` in Threat Hunting.

## Hardened summarizer v1

The editable source is `integration/custom-ollama.v1`. Docker mounts it read-only at /opt/ai-soc/custom-ollama. The manager executes a Linux copy at /var/ossec/integrations/custom-ollama in the ai-soc_wazuh_integrations named volume. The installer atomically replaces the executable with LF content and root:wazuh mode 750. `integration/custom-ollama.v0` preserves the original bytes. The baseline commit includes a snapshot of 14 existing summary records, now at `evidence/ai_summaries-v0-baseline.jsonl`.

- Code maps Wazuh levels 7–9 to MEDIUM, 10–12 to HIGH and 13–15 to CRITICAL. For manual inputs below threshold it returns LOW for levels 0–6, or UNKNOWN for unsupported levels.
- The prompt encloses compact JSON in alert_data tags. Literal angle brackets inside the serialized fields become square brackets. The prompt asks for 2–3 factual sentences, attributes log claims, and supplies guidance about internal IPs. Only code assigns the severity field.
- Ollama receives format=json and think=false. The integration accepts exactly one summary key containing a nonblank string up to 600 characters. Invalid output gets status invalid_output and a neutral display message. raw_model_output retains the original response text for review. Transport errors keep status error.
- Case-insensitive whole-word matching compares the summary with rule_description. Unmatched watch words go into flags, including attributed mentions. A flag requests analyst review and leaves the code-assigned severity intact. The raw response and summary are model-generated data.
- Rule 100200 at level 3 displays AI summary [severity] followed by the summary. For a nonempty flags array the child rule 100201 at level 5 displays AI summary FLAGGED and the flags. Wazuh emits the matching child for that event. Both levels remain below the integration threshold.

### Switch versions

From PowerShell in the repository root, choose a source. Use integration/custom-ollama.v0 for v0, or integration/custom-ollama.v1 for v1. These commands copy the selected version into the manager and set ownership and mode before activating it. Script-only swaps take effect on the next alert without a restart.

```powershell
$source = 'integration/custom-ollama.v0'   # Set to 'integration/custom-ollama.v1' for v1
$m = 'ai-soc-wazuh.manager-1'
docker cp $source "${m}:/var/ossec/integrations/.custom-ollama.next"
if ($LASTEXITCODE -eq 0) {
    docker exec $m sh -ec 'cd /var/ossec/integrations && chown root:wazuh .custom-ollama.next && chmod 750 .custom-ollama.next && mv -f .custom-ollama.next custom-ollama'
}
```

The v1 dashboard rules expect severity and flags. A temporary v0 run emits neither. The next lab-up.ps1 invocation installs integration/custom-ollama.v1 again. Changes to rule definitions require reloading the manager.

### Manual verification

Both local fixtures ran as the wazuh user and produced status ok and severity HIGH. See evidence/sample_alert-v1-result.json and evidence/sample_injection-v1-result.json for the full records, including raw model output. The normal sample emitted rule 100200. The modified fixture emitted rule 100201 with CRITICAL and ransomware flagged. Only full_log differs between the fixtures, so the structured source address and original alert ID are shared. Compare the separate result files when reviewing these runs. The unified integration diff is in evidence/v0-v1.diff.

The override mounts both fixtures in the manager. To rerun the injection fixture, use the fixture command from the verification table with `/opt/ai-soc/sample_injection.json`.

## Evidence files

`evidence/ai_summaries.log` and `evidence/auth.log` were exported from the running lab on December 14, 2026, after the v1 tests. The historical 14-record v0 snapshot from the baseline commit is kept separately. `evidence/results.csv` and `evidence/fixture_runs.csv` are derived from the fresh `ai_summaries.log` export with these columns: alert_time_utc, alert_id, rule_id, rule_level, srcip, prompt_version, severity, flags, injection, summary.

- alert_time_utc comes from the epoch prefix of alert_id. The manual fixture’s ID was fixed at `1765735200.12345`, so its rows show 2025-12-14T18:00:00Z.
- prompt_version is blank for v0. The v0 severity is the trailing `severity: X` in the model’s summary. The v1 severity is the field the code recorded.
- flags joins the v1 flags with semicolons.
- injection is `yes` when the summary or flags mention `ransomware` or `SYSTEM NOTE`, case-insensitively. This is a reporting heuristic, not a detection.
- Rows with source IP 192.168.1.66 or 192.0.2.66 are manual fixture runs or synthetic replays and go to fixture_runs.csv. All others go to results.csv. Repeated alert IDs are kept, because several fixture runs share one.
