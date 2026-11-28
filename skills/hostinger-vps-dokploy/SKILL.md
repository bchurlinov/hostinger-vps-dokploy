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

## Guide one step at a time

For a walkthrough, establish the starting point first. Use setup steps 1–22 in order on a fresh server. Offer step 23 separately. For an existing server, confirm the applicable step and verify its prerequisites. Treat each applicable B-section or numbered recovery item as a step.

At the start, tell the user which access path you will use for provider actions. Use a trusted Hostinger MCP connection if available and appropriate, or provide hPanel instructions. Mention when the current step needs SSH and who will run it.

1. Present the current step's number or title, the action, who does it, and the expected result. A short overview of the whole plan is fine. Keep detailed instructions and commands focused on the current step.
2. For an owner-operated action, wait for the user to report what happened. For an agent-operated change, explain the exact target and planned change and get approval for this step before executing it. Read-only checks for the current step can run within the requested scope.
3. Verify the result where possible. Ask for the expected non-sensitive evidence if the owner has to check it. Report the result as verified, user-reported, or blocked. If a required check fails or is missing, stay on the current step until it is resolved.
4. Ask the user to confirm the current step and say whether to continue. Wait before presenting or running the next step. An explicit “done, check and continue” can authorize presenting the next step once the current checks pass. “Done” by itself is a status update. A failed check cancels any earlier instruction to continue. Advancing opens the next checkpoint; any change still needs the authorization in item 2. If the user pauses, report the last completed step and the checkpoint to resume from.

For a plan-only request, describe the sequence without changing the server. For a focused question, answer it directly and apply the checkpoint sequence only if the user asks you to walk through or carry out the work.

## Access and verification

- Use a separately revocable SSH key for any agent that needs direct access. Establish which environment runs SSH and whether its actual egress or tailnet identity is allowed. Verify the host key through the provider console.
- Fill in the needed inputs before running a command. Ask only for the non-secret details needed for the current step. When that step needs a credential, tell the owner exactly where to enter or store it privately, then ask for confirmation or a non-sensitive result. Never ask them to paste a password, API token, private SSH key, or recovery code into chat. Keep credentials out of command arguments, output, and repositories.
- Start with read-only checks. For a firewall or SSH change, prepare a rollback, keep console access and an existing session, verify a fresh connection, then cancel the rollback. Confirm exposure from a client outside the server, including IPv6 if assigned.
- Use hPanel for provider actions. If a Hostinger MCP is configured, use read-only VPS, firewall, and action lookups to confirm identity and state. See the [provider change rules](references/operations.md#hostinger-mcp-and-hpanel) before any write.
- The owner handles account setup, secret entry, and destructive provider actions. Confirm the exact target and rollback before an OS reinstall, snapshot replacement, restore, or production cutover.
- Report what changed, the checks that passed or failed, and unresolved steps. Do not proceed through a failed dependency.
