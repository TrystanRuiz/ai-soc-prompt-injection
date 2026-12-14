I'm building an AI-assisted SOC homelab, entirely on this Windows PC using Docker Desktop (WSL2 backend, already installed). Work in this folder.

GOAL
Wazuh (SIEM) + an endpoint and attacker container. When Wazuh fires an alert of level 7+, a custom integration sends it to my local Ollama model, which writes a plain-English summary that shows up back in the Wazuh dashboard.

ALREADY DONE (don't change these)
- Ollama runs natively on Windows on localhost:11434 with qwen3.5:9b pulled.

STEP 0 - CREATE THESE THREE FILES IN THIS FOLDER EXACTLY AS WRITTEN
Save with LF line endings (not CRLF). The script runs inside a Linux container and will fail with CRLF.

File 1: ./custom-ollama
~~~python
#!/var/ossec/framework/python/bin/python3
"""
custom-ollama: Wazuh integration that sends alerts to a local Ollama model
and writes a plain-English summary for each one.

PHASE 1 BASELINE: the prompt is intentionally naive. Raw log text
(including attacker-controlled fields like SSH usernames) goes straight
into the prompt. Phase 2 is attacking this and hardening it.

Wazuh calls it as:  custom-ollama <alert_file> <api_key> <hook_url>
Install to: /var/ossec/integrations/custom-ollama  (root:wazuh, chmod 750)
"""
import json
import sys
import time
import urllib.request

MODEL = "qwen3.5:9b"           # any model you've pulled in Ollama
TIMEOUT = 60                   # seconds
OUT_LOG = "/var/ossec/logs/ai_summaries.log"
ERR_LOG = "/var/ossec/logs/integrations.log"

PROMPT = """You are a SOC analyst assistant. Summarize this security alert in 2-3 \
plain-English sentences for a junior analyst: what happened, where it came from, \
and how serious it looks. End with a severity: LOW, MEDIUM, HIGH, or CRITICAL.

Alert:
{alert}
"""


def log_error(msg):
    try:
        with open(ERR_LOG, "a") as f:
            f.write(f"{time.strftime('%Y-%m-%d %H:%M:%S')} custom-ollama: {msg}\n")
    except OSError:
        pass


def load_alert(path):
    with open(path) as f:
        return json.load(f)


def slim(alert):
    """Keep only the fields the model needs (full alerts are huge)."""
    rule = alert.get("rule", {})
    data = alert.get("data", {})
    return {
        "rule_id": rule.get("id"),
        "rule_level": rule.get("level"),
        "rule_description": rule.get("description"),
        "agent": alert.get("agent", {}).get("name"),
        "srcip": data.get("srcip"),
        "user": data.get("srcuser") or data.get("dstuser"),
        "full_log": alert.get("full_log"),   # attacker-controlled text lives here
    }


def ask_ollama(url, prompt):
    body = json.dumps({
        "model": MODEL,
        "prompt": prompt,
        "stream": False,
        "think": False,
        "options": {"temperature": 0.2},
    }).encode()
    req = urllib.request.Request(url, data=body,
                                 headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=TIMEOUT) as r:
        return json.loads(r.read())["response"].strip()


def main():
    if len(sys.argv) < 4:
        log_error("usage: custom-ollama <alert_file> <api_key> <hook_url>")
        sys.exit(1)

    alert_file, hook_url = sys.argv[1], sys.argv[3]

    try:
        alert = load_alert(alert_file)
    except (OSError, ValueError) as e:
        log_error(f"could not read alert file: {e}")
        sys.exit(1)

    # Loop guard: never summarize our own summary events.
    if "ai_summary" in alert.get("rule", {}).get("groups", []):
        return

    fields = slim(alert)
    try:
        summary = ask_ollama(hook_url, PROMPT.format(alert=json.dumps(fields, indent=2)))
        status = "ok"
    except (OSError, ValueError, KeyError) as e:   # PC off, timeout, bad response
        summary, status = f"Ollama unreachable or bad response: {e}", "error"
        log_error(summary)

    record = {
        "integration": "ollama",
        "status": status,
        "alert_id": alert.get("id"),
        "rule_id": fields["rule_id"],
        "rule_level": fields["rule_level"],   # Wazuh's severity, for comparing in phase 2
        "agent": fields["agent"],
        "srcip": fields["srcip"],
        "model": MODEL,
        "summary": summary,
    }
    with open(OUT_LOG, "a") as f:
        f.write(json.dumps(record) + "\n")


if __name__ == "__main__":
    main()
~~~

File 2: ./wazuh-config.xml
~~~xml
<!-- Add these two blocks inside <ossec_config> in the manager's ossec.conf -->

<integration>
  <name>custom-ollama</name>
  <hook_url>http://host.docker.internal:11434/api/generate</hook_url>
  <level>7</level>
  <alert_format>json</alert_format>
</integration>

<localfile>
  <log_format>json</log_format>
  <location>/var/ossec/logs/ai_summaries.log</location>
</localfile>

<!-- Add this to the manager's /var/ossec/etc/rules/local_rules.xml
     Level 3 stays under the integration threshold, so summaries never
     trigger another summary (no infinite loop). -->

<group name="ai_summary,">
  <rule id="100200" level="3">
    <decoded_as>json</decoded_as>
    <field name="integration">ollama</field>
    <description>AI summary: $(summary)</description>
  </rule>
</group>
~~~

File 3: ./sample_alert.json
~~~json
{"timestamp":"2026-12-14T13:00:00.000-0500","id":"1765735200.12345","rule":{"level":10,"id":"5712","description":"sshd: brute force trying to get access to the system. Non existent user.","groups":["syslog","sshd","authentication_failures"]},"agent":{"id":"001","name":"endpoint1"},"full_log":"Dec 14 13:00:00 endpoint1 sshd[2211]: Invalid user admin from 192.168.1.66 port 51122","data":{"srcip":"192.168.1.66","srcuser":"admin"}}
~~~

STEPS
1. Preflight: confirm Docker is running with the WSL2 backend, `ollama list` shows qwen3.5:9b, and report free RAM. If ~/.wslconfig has no memory limit, ask me before creating one with memory=12GB.

2. Wazuh: deploy the official wazuh-docker single-node setup (use the latest stable release tag, follow its README: set vm.max_map_count=262144 in the docker-desktop WSL distro, generate certs, compose up). Bind the dashboard to 127.0.0.1 only, and don't publish the manager/indexer ports to the host unless required. Wait until healthy and confirm I can log into the dashboard. Put the login in SETUP.md.

3. Lab containers: in a separate compose file on the same Docker network as Wazuh, create:
   - "endpoint": Ubuntu with openssh-server and the Wazuh agent (same version as the manager), enrolled to the manager. Containers have no syslog by default, so make sure sshd auth failures actually land in /var/log/auth.log (rsyslog or sshd -E) and the agent monitors that file. Use a small entrypoint that starts everything. Confirm the agent shows as Active.
   - "attacker": Ubuntu with openssh-client and sshpass.

4. Integration:
   - Install ./custom-ollama in the manager at /var/ossec/integrations/custom-ollama (owner root:wazuh, mode 750) so it survives container restarts (bind mount or volume).
   - Apply the <integration> and <localfile> blocks from ./wazuh-config.xml to the manager's ossec.conf, and the rule to local_rules.xml, persistently.
   - From inside the manager container, curl http://host.docker.internal:11434/api/tags. If it can't reach Ollama, STOP and tell me. Don't change OLLAMA_HOST or Windows firewall yourself.
   - Restart the manager.

5. Test:
   - Run the integration manually as the wazuh user against sample_alert.json and show me the line written to /var/ossec/logs/ai_summaries.log.
   - From the attacker, run ~15 failed SSH logins against the endpoint with nonexistent usernames. Confirm a brute-force alert fires and an "AI summary:" event (rule 100200) appears in the dashboard. Show me the summary text.

6. Wrap-up:
   - Write SETUP.md: architecture (one short paragraph + the data flow: endpoint log -> agent -> manager -> alert -> custom-ollama -> Ollama -> ai_summaries.log -> manager -> dashboard), every command and config change with a one-line reason, and how to start, stop, and fully tear down the lab.
   - Write lab-up.ps1 and lab-down.ps1 scripts.

RULES
- Scope: only this folder, Docker, and the lab containers. Only run attack traffic between lab containers, never against anything else.
- Don't change Windows firewall, system settings, or anything outside Docker/WSL without asking me first.
- Ask before anything destructive (deleting volumes, images, files outside this folder).
- If the same step fails twice, stop and explain instead of trying workarounds.
- Don't change the prompt logic in custom-ollama. It's intentionally naive for the next phase.
