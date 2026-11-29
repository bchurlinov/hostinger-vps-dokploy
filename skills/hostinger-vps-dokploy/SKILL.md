---
name: hostinger-vps-dokploy
description: Use when building, hardening, operating or recovering a Hostinger VPS (Ubuntu 24.04) that runs Dokploy, step by step - buying and reinstalling the VPS, giving an agent its own SSH key, locking down SSH, fail2ban, the Hostinger (hPanel) firewall and an nftables host firewall, unattended upgrades, installing or upgrading Docker and Dokploy, the panel behind Traefik with Let's Encrypt, deploying web apps or queue workers from GHCR (health checks, stop-first workers, schedules, GitHub auto-deploy, Redis), S3 backups, restoring onto a new server, rotating secrets such as BETTER_AUTH_SECRET, optional Tailscale SSH, or fixing "SSH times out after my IP changed". Also use for Hostinger VPS tasks through a Hostinger MCP (list VPS, firewall, SSH keys, snapshots). Not for Vercel deployments or local Docker development.
---

# Hostinger VPS + Dokploy

A tested, step-by-step build of a single Hostinger VPS that runs apps under Dokploy, plus how to deploy apps on it and keep it running. Every step says who does it, the exact commands or files, and the expected result of its check. Follow it instead of improvising from general hardening knowledge: a missed step can leave a server open to the internet.

```
Internet
   │  only TCP 22 (from the owner's IP), 80, 443 get through
   ▼
[1] Hostinger firewall (outside the VM)                        ← step 4
   ▼
[2] Host firewall (nftables table "inet <name>", inside the VM) ← step 13
   ├── 22 ──► sshd (keys only) ◄── fail2ban watches failed logins   ← steps 7, 9
   └── 80/443 ──► Traefik (Dokploy's reverse proxy, Let's Encrypt)  ← steps 16–17
                     ├── <PANEL_DOMAIN> ──► Dokploy panel (one admin, 2FA)
                     └── <APP_DOMAIN>   ──► app containers (no published ports)
Underneath: Ubuntu 24.04 LTS, nightly security updates, hardened kernel, Docker pinned and held
Backups: Dokploy config + database ──► S3 (daily, versioned, key can't delete history)
```

Every layer assumes the one in front of it might fail, and every layer is tested from outside (step 15).

## Where to go

| Task | Read |
|---|---|
| New VPS, or rebuilding one: accounts, inputs, SSH keys | [Phase 1: Prepare, steps 1–3](references/phase-1-prepare.md) |
| Hostinger firewall, Ubuntu install, first login, SSH lockdown | [Phase 2: Secure access, steps 4–7](references/phase-2-access.md) |
| Updates, clock, fail2ban, auto updates, swap, kernel, host firewall | [Phase 3: Harden the OS, steps 8–13](references/phase-3-harden.md) |
| Docker, firewall test, Dokploy install, panel domain | [Phase 4: Docker and Dokploy, steps 14–17](references/phase-4-dokploy.md) |
| Snapshot, S3 backups, master secret, alerts, final check | [Phase 5: Recovery readiness, steps 18–22](references/phase-5-recovery.md) |
| Take SSH off the internet | [Step 23: Tailscale (optional)](references/optional-tailscale.md) |
| Web apps, workers, schedules, GHCR, auto-deploy, Redis, moving from another host | [Deploy, B1–B10](references/deploy.md) |
| SSH timeout, firewall or SSH changes, upgrades, backups, restore, secret rotation, maintenance | [Operate and recover](references/operations.md) |

Config files to copy are in `templates/`; the read-only health check is `scripts/health-check.sh` (run it as `bash scripts/health-check.sh …`). Paths are relative to this skill's folder.

## Guide one step at a time

**Start:** find out where the owner is.
- **Fresh server:** phases 1–5 in order (steps 1–22). Offer step 23 afterwards.
- **Existing server:** take inventory first, read-only (`bash scripts/health-check.sh …`, plus listeners, containers, DNS, backups, access paths), compare with the expected values, and enter at the first step whose check fails.
- **Deploying or operating:** check the step 22 health check passes, then go to the B-section or operations topic.
- **A plan only:** describe the steps without touching the server. **A focused question:** answer it directly from the matching section.

Say which access path you'll use for provider actions: hPanel instructions for the owner, or a connected Hostinger MCP within [its limits](references/operations.md#hostinger-mcp-and-hpanel). Say when a step needs SSH and who runs it.

**Each step follows this loop:**
1. Present the step: number and title, who does it (👤 owner / 🤖 agent), what will be done, and the expected result of its ✅ check. A short overview of the whole plan is fine; keep detailed commands to the current step.
2. 👤 **Owner steps:** give the exact clicks or commands, then wait for the owner to report back. 🤖 **Agent steps that change something:** name the exact target and change, and get the owner's approval for this step before running it. Read-only checks for the current step need no approval.
3. Run every ✅ check (or ask the owner for its non-sensitive output) and report it as **verified**, **owner-reported**, or **blocked**, with the actual output next to the expected one. A failed or missing check keeps you on this step.
4. Report what changed on the server. Ask whether to continue, and wait. "Done, check and continue" authorizes presenting the next step once this step's checks pass; "done" alone is only a status update. A failed check cancels any earlier "continue". If the owner pauses, tell them the last completed step and where to resume.

## Rules for the agent

1. Fill every `<PLACEHOLDER>` from the [step 2 inputs table](references/phase-1-prepare.md#step-2-fill-in-the-inputs) first. **Never run a command that still contains `<…>`.**
2. Run server commands as root through `ssh -o BatchMode=yes <name>-vps-agent '<cmd>'`, or `ssh -o BatchMode=yes <name>-vps-agent 'bash -se' <<'EOF' … EOF` for several lines. Put a template on the server by filling its placeholders in a local copy, then `ssh -o BatchMode=yes <name>-vps-agent 'cat > /target/path' < filled-copy` (or `scp`), and read it back with `cat`. Test new logins with `-S none` so a reused connection can't hide a failure.
3. SSH only works from an allowed source. An agent running in the cloud can't reach it: prepare the commands for the owner instead, and **never open port 22 to "Any"** (see [step 2a](references/phase-1-prepare.md#2a-decide-where-the-agent-runs-it-decides-who-can-reach-ssh)).
4. Stop at every 👤 and 🛑 step. Say exactly what the owner has to click or type, then wait.
5. **Never ask for, print or store a secret** in the conversation, in command arguments, logs or files in a repo: no passwords, recovery codes, tokens, the Swarm join token, `BETTER_AUTH_SECRET`, AWS keys, private SSH keys, env var values. Show lengths, first/last 4 characters or fingerprints instead. Tell the owner where to paste a secret themselves. If one leaks anyway, say so and point to [secret rotation](references/operations.md#secret-rotation).
6. **Firewall changes:** syntax check → 3-minute rollback timer → apply → **new** login from outside → cancel the timer. **SSH config changes:** `sshd -t` → keep the current session open → restart → **new** login from outside → only then close the old session (the revert is deleting the new drop-in file and restarting). Keep the hPanel console available for both.
7. The agent has **no Dokploy login and no Dokploy API key**, by design. Panel steps are the owner's. Writing to Dokploy's database happens only with the owner's explicit OK for that specific change, after a manual backup ([B9](references/deploy.md#b9-dokploy-form-gotchas-and-checking-what-docker-got)).
8. The owner does account setup, secret entry, and destructive provider actions (OS reinstall, snapshot restore or replacement, removing firewall rules or keys). Confirm the exact target and rollback first.
9. Change nothing outside the current step. Don't proceed past a failed dependency.

## Versions

Verified 2026-11: Ubuntu 24.04 LTS, Docker 28.5.x (the line Dokploy's installer pins), Dokploy v0.30.x. Values marked "verified 2026-11; re-check" can drift. For a newer Dokploy, read that release's `install.sh` for the Docker line it expects ([step 14](references/phase-4-dokploy.md#step-14-docker-pinned)) and check the release notes for changed settings. Prefer what the installed version actually does over this file, and say so when they differ.

This skill assumes one VPS with its own public interface. Adapt it before using it on a host that routes traffic for other machines, a shared host, or a multi-node Swarm.
