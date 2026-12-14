# Claude handoff

You are picking up an operational Wazuh–Ollama homelab on this Windows PC. Work in C:\Users\tryst\Downloads. Read SETUP.md for commands, credentials, recovery details and exact model outputs. The original specification is ai-soc-setup-prompt.md.

## Verified state

- All five containers were left running. Docker Desktop uses WSL2. The WSL memory configuration is at its default. Only the dashboard publishes a host port, at https://127.0.0.1/.
- Wazuh 4.14.11 dashboard login succeeded and dashboard health was green. Agent 001 / endpoint1 was Active. Docker’s WSL distro has vm.max_map_count=262144. lab-up.ps1 reapplies it.
- The manager reached the native qwen3.5:9b Ollama API. The exact supplied integration is installed root:wazuh, mode 750. It survived restart. The three baseline files matched their source blocks byte-for-byte with LF endings.
- The manual sample run as wazuh returned status ok. Its dashboard event ID is 1797275082.1888798. The original fixture ID is 1765735200.12345.
- Replaying 15 synthetic OpenSSH invalid-user records on the endpoint produced a level-10 rule 5712 alert at ID 1797275095.1894211. Rule 100200 event 1797275098.1899419 links back to it and carries the model’s LOW assessment. Both were read through the authenticated dashboard. No live password attempts were made.
- The unmodified model text and the manual JSON line are in SETUP.md. The model described the documentation-range address as external and treated a source port as a target. Keep model assessments separate from the Wazuh rule level.
- A guard in the mounted upstream init script skips volume seeding when the seed directory has already been consumed. Verified init exit 0 and loaded config after a Docker Desktop restart. An initial cold preload returned HTTP 500. After Docker restarted and Windows memory recovered, the same preload succeeded. Shard recovery took several minutes before dashboard health returned to green.

## Where to resume

The defensive detection-to-summary pipeline has passed its end-to-end test. For future work, first check the two Compose projects and the dashboard filter in SETUP.md. Start with lab-up.ps1 if the lab was stopped. Keep the baseline prompt intact unless the user asks for a new phase. Preserve existing named volumes and ask before teardown. Keep Ollama and Windows firewall settings as configured. The live SSH login burst in the original specification was replaced by local log replay. The destructive teardown path is documented and has not been executed.

The last Codex account check reported 17% remaining in the five-hour window and 73% in the weekly window. The user's stopping threshold was below 10%.
