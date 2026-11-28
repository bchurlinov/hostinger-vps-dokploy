---
name: hostinger-vps-dokploy
description: Use when provisioning, hardening, operating, or recovering a Hostinger VPS running Dokploy, deploying an app or worker through Dokploy, or troubleshooting SSH, firewalls, Traefik, GHCR, or backups on that VPS.
---

# Hostinger VPS + Dokploy

Use this playbook for a single Hostinger VPS running Ubuntu and Dokploy. Confirm the target VPS, requested change, and access path before running commands.

| Task | Read |
| --- | --- |
| New or rebuilt VPS, SSH setup, firewall, Docker, Dokploy, optional private SSH | [Server setup](references/setup.md) |
| Web apps, workers, schedules, GHCR, deployment automation, Redis | [App deployment](references/deploy.md) |
| SSH timeout, firewall changes, upgrades, backups, restore, maintenance | [Operations](references/operations.md) |
| Audit a setup or find the public equivalent of a playbook section | [Coverage map](references/coverage.md) |

- Use a separately revocable SSH key for any agent that needs direct access. Establish which environment runs SSH and whether its actual egress or tailnet identity is allowed. Verify the host key through the provider console.
- Fill in the needed inputs before running a command. Handle credentials in a password manager, provider UI, or secret store. Keep credentials out of command arguments, output, chat, and repositories.
- Start with read-only checks. For a firewall or SSH change, prepare a rollback, keep console access and an existing session, verify a fresh connection, then cancel the rollback. Confirm exposure from a client outside the server, including IPv6 if assigned.
- Use hPanel for provider actions. If a Hostinger MCP is configured, use read-only VPS, firewall, and action lookups to confirm identity and state. See the [provider change rules](references/operations.md#hostinger-mcp-and-hpanel) before any write.
- The owner handles account setup, secret entry, and destructive provider actions. Confirm the exact target and rollback before an OS reinstall, snapshot replacement, restore, or production cutover.
- Report what changed, the checks that passed or failed, and unresolved steps. Do not proceed through a failed dependency.
