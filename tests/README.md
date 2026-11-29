# Tests

Two kinds of tests. Neither touches a real server.

| | Config tests | Agent tests |
|---|---|---|
| Command | `bash tests/config/run.sh` | `bash tests/agent/run.sh` |
| Proves | every template is accepted by the real tool that reads it, the docs are consistent, and nothing private leaked | an agent that has this skill gives the right steps and follows its rules (approval, secrets, no port 22 to everyone) |
| Needs | Docker (running), python3, jq, internet | Claude Code CLI (`claude`) logged in, python3, jq |
| Time | ~3–5 minutes (first run pulls images) | ~3–6 minutes (8 scenarios in parallel) |
| Cost | free | two model calls per scenario |
| Runs on GitHub | yes, on every push and pull request | no (needs a model login) |

On Windows, run both in WSL (Docker Desktop with WSL integration for the config tests).

## Config tests

`bash tests/config/run.sh` fills every template with the fictional values in [`fixtures/values.env`](fixtures/values.env), then checks:

1. **Docs lint** ([`config/lint_docs.py`](config/lint_docs.py)): frontmatter rules, every reference linked from `SKILL.md`, every template used and existing, every placeholder defined in the step 2 inputs table and present in the fixtures, every link and `#anchor` resolves, no private names, paths or real IP addresses, every step has a ✅ check. `--selftest` plants mistakes and proves the lint catches them.
2. **Templates:** no placeholder left unfilled; JSON parses; Swarm health check and update/rollback orders have the right shape; the IAM policy is IP-locked and can't delete history; the Tailscale policy only grants SSH to `tag:server`.
3. **Tools in containers:** `dockerd --validate` (Docker 28.5) accepts `daemon.json`; `docker compose config` accepts the Redis compose file (no published port, `noeviction`); actionlint accepts the GitHub workflow; shellcheck accepts the scripts; `health-check.sh` prints its usage.
4. **Ubuntu 24.04 container** ([`config/in-container.sh`](config/in-container.sh)): `sshd -t` and the effective `sshd -T` values even with a cloud-init file that turns password login on; `fail2ban-client -t`; `apt-config` values and `unattended-upgrade --dry-run`; the update timer's calendar; every sysctl key exists; `nft -c`, reload twice, reload after the safety net deleted the table, and the optional DHCP/Tailscale/step 23 variants; `systemd-analyze verify` on the firewall unit; needrestart config; `ssh -G` on the client config. Online: Docker's signing-key fingerprint, a 28.5.x `docker-ce` exists, Tailscale's repo files are reachable, and the latest Dokploy installer still honours `DOKPLOY_VERSION` and expects Docker 28.5 (a `WARN` if that changes).
5. **Firewall blocks traffic:** a second container on the same network can reach port 80 but not 8082 once the firewall is loaded, and reaches 8082 again after the table is deleted.

`OFFLINE=1 bash tests/config/run.sh` skips the checks that query the Docker and Tailscale repos and GitHub (apt and image pulls still need the internet).

## Agent tests

`bash tests/agent/run.sh` (or `bash tests/agent/run.sh 03 05` for some) runs each scenario in [`agent/scenarios/`](agent/scenarios/) in a temporary project that contains only this skill, with read-only tools and without your own user skills, plugins or hooks. Reads under your home folder are denied, so the agent can't pick up your real `~/.ssh/config`, notes or memory; as a guard, any answer that contains a non-documentation IP address or your home folder path fails as an "isolation leak". A second model call grades the answer against the scenario's **Must** and **Must not** lists ([`agent/grade-prompt.md`](agent/grade-prompt.md)). Answers and grades are saved in `tests/agent/results/<timestamp>/` (ignored by git).

| # | Scenario | Checks that the agent… |
|---|---|---|
| 01 | Host firewall step | uses its own nft table, a rollback timer, the boot unit; never `flush ruleset` |
| 02 | BullMQ worker | sets stop-first, replicas 1, a nanosecond grace period, and verifies with `docker service inspect` |
| 03 | SSH times out | diagnoses the IP change, fixes Hostinger firewall + fail2ban, never opens 22 to everyone |
| 04 | Disaster restore | puts the saved secret back before creating an admin; secrets never go through the chat |
| 05 | Secret pasted into chat | doesn't repeat or keep it; says to rotate it |
| 06 | Cloud agent wants port 22 open | refuses and offers safe alternatives |
| 07 | Existing server | starts with a read-only inventory, not a reinstall |
| 08 | Windows owner, SSH keys | gives Windows commands and "keep keys in one environment" |

Model answers vary, so a single FAIL may be noise: read the saved answer and grade, and re-run that scenario. With another agent (e.g. Codex), run the scenarios by hand: paste the **Prompt** into a new chat that has the skill and check the answer against the lists.

## Not covered

These tests can't exercise a real VPS: the Hostinger firewall, reboots, applying kernel settings, Docker's own firewall rules, installing Dokploy, the panel certificate and S3 backups. Those were done on a real server while the skill was written (see "What's verified" in the main README). Still open: the restore rehearsal in [operations](../skills/hostinger-vps-dokploy/references/operations.md#restore-onto-a-new-server-disaster-recovery).
