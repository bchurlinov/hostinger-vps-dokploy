# Hostinger VPS + Dokploy

[![Test](https://github.com/bchurlinov/hostinger-vps-dokploy/actions/workflows/test.yml/badge.svg)](https://github.com/bchurlinov/hostinger-vps-dokploy/actions/workflows/test.yml)

An agent skill that walks you through building, securing and running a Hostinger VPS with Ubuntu 24.04 LTS and Dokploy, one checked step at a time. Each step says who does it (you or the agent), the exact commands or config files, and what a passing check looks like. It includes ready-to-copy config files, a one-shot health check, and tests.

You end up with:

- two firewalls: Hostinger's outside the VM and nftables inside it, both tested from outside
- SSH with keys only, root key-only login, fail2ban, and a separate, revocable SSH key for the agent
- nightly security updates, a hardened kernel, and Docker pinned to the version Dokploy expects
- the Dokploy panel on your own domain over HTTPS, with one admin, 2FA and no public port 3000
- daily S3 backups that a stolen key can't erase, a saved master secret, and a written restore plan
- apps deployed from GitHub Container Registry, with health checks, zero-downtime deploys, safe queue workers and auto-deploy
- optionally, SSH taken off the internet with Tailscale

## Install

```bash
npx skills add https://github.com/bchurlinov/hostinger-vps-dokploy --skill hostinger-vps-dokploy
```

Add `-a codex` or `-a claude-code` to choose your agent and `-g` to install for all projects. Or copy the `skills/hostinger-vps-dokploy` folder into your agent's skills directory (for Claude Code: `~/.claude/skills/` or a project's `.claude/skills/`).

## Use

Start a new chat and say: "Use the hostinger-vps-dokploy skill to walk me through setting up a fresh VPS."

| Phase | Steps | What happens |
|---|---|---|
| 1. Prepare | 1–3 | 2FA on your accounts, fill in the inputs (domains, IPs, schedule times), create your SSH key and the agent's |
| 2. Secure access | 4–7 | Hostinger firewall **before** the OS install, plain Ubuntu 24.04, verify the host key, SSH keys only |
| 3. Harden the OS | 8–13 | updates and clock sync, fail2ban, automatic security updates, swap, kernel settings, nftables host firewall |
| 4. Docker and Dokploy | 14–17 | pinned Docker, outside firewall test, Dokploy admin created through an SSH tunnel, panel on HTTPS, port 3000 closed |
| 5. Recovery readiness | 18–22 | snapshot, S3 backups, save the master secret, alerts, full health check |
| Optional | 23 | move SSH onto Tailscale and close port 22 to the internet |
| Deploy | B1–B10 | web apps, workers, schedules, GitHub auto-deploy, Redis, moving from another host |
| Operate | | SSH timeouts, firewall changes, upgrades, backups, disaster recovery, secret rotation, maintenance |

The agent shows one step at a time: what it is, who does it, and how you'll know it worked. When you finish an owner step, say "Done, please check and continue." The agent runs the check and moves on only after it passes and you confirm. It asks before changing anything on the server. Already have a server? Say so: the agent starts with a read-only health check and picks up at the first step that fails.

## What you need

- A Hostinger account (the skill helps you pick and set up a KVM VPS) and a domain whose DNS you control.
- An AWS account or another S3-compatible store for backups.
- A computer with OpenSSH: macOS, Linux, or Windows (see below).
- Optional: a GitHub account (for building and deploying apps), a Tailscale account (step 23), and a Hostinger MCP connection.

## macOS, Linux and Windows

The server side is always Ubuntu, so only the commands on **your** computer differ.

| Your computer | Status |
|---|---|
| **macOS** | Works as written. Keys are kept in the macOS Keychain. |
| **Linux** | Works as written. Each OS-specific step (SSH agent, clipboard) has a Linux line. |
| **Windows + WSL** (recommended) | Works as written: every command runs unchanged inside WSL (Ubuntu). Use WSL's own `~/.ssh`. |
| **Windows + Git Bash** | Works. Claude Code on Windows runs its commands in Git Bash. Install `nmap` from nmap.org for the firewall tests. |
| **Windows PowerShell only** | Partly. `ssh`, `ssh-keygen`, `scp` and `ssh-add` work (Windows' built-in OpenSSH), and the SSH agent and clipboard steps have PowerShell lines. The check commands (`mktemp`, `dig`, `nc`, `shasum`, `scripts/health-check.sh`) need WSL or Git Bash. |

⚠️ On Windows, pick **one** of PowerShell, WSL or Git Bash and do every step there. Each has its own `.ssh` folder and its own SSH agent, so a key created in one isn't visible in the others.

## Access and secrets

- **SSH:** the agent can reach your server only if it runs on your computer (Claude Code, Codex CLI…), because SSH is limited to your IP. A cloud-hosted agent can still guide you; you run the commands. You can follow everything without giving the agent server access at all.
- **Hostinger:** the guide uses hPanel. A Hostinger MCP connection is optional; installing this skill doesn't set one up. With one, the agent can read your VPS, firewall, keys and snapshots, and make small additive changes you approve.
- **Secrets:** passwords, tokens, private keys, recovery codes and Dokploy's master secret never go into the chat. The agent tells you where to paste each one yourself.

## Tests

Two test suites live in [`tests/`](tests/README.md). They aren't installed with the skill, and neither touches a real server.

```bash
bash tests/config/run.sh     # needs Docker, python3, jq; ~3–5 minutes
```

Fills every template with fictional values and checks it with the real tool inside throwaway Ubuntu 24.04 containers: `sshd -t`/`-T`, `fail2ban-client -t`, `apt-config`, `nft -c`, `systemd-analyze verify`, `dockerd --validate`, `docker compose config`, actionlint, shellcheck. A second container proves the nftables firewall really drops a port it doesn't allow. It also checks the docs (links, placeholders, a ✅ check on every step, no private data) and whether the latest Dokploy installer still matches the skill. It runs on GitHub for every push.

```bash
bash tests/agent/run.sh      # needs the Claude Code CLI (`claude`); costs model usage
```

Runs 8 scenarios (host firewall, queue worker, SSH timeout, disaster restore, a pasted secret, a request to open port 22 to everyone, an existing server, a Windows owner) against an agent that has only this skill, and grades each answer against must / must-not rules.

## What's verified, and what isn't

| Part | Status |
|---|---|
| Setup steps 1–22 on a real Hostinger VPS (Ubuntu 24.04, Docker 28.5, Dokploy v0.30.x) | Done, then generalized for public use: both firewalls tested from outside (they caught two real Hostinger firewall mistakes), reboots and nightly updates, pinned Docker, Dokploy behind HTTPS with port 3000 closed, S3 backups uploading, a real `BETTER_AUTH_SECRET` rotation |
| Deploy B1–B9: web app, workers, schedule, GitHub auto-deploy | Done on the same server, including zero-downtime deploys and an automatic rollback of a broken release |
| Config files (templates) | Rebuilt from the settings recorded on that server, and each one checked by the config tests with the real tool. Not yet compared line by line with a live server |
| Agent behaviour (approval, secrets, refusing unsafe shortcuts) | Checked by the agent tests above |
| Tailscale (step 23), Windows and Linux client variants | Written from the official docs; not yet run end to end |
| Disaster recovery onto a new server | Written, **not yet rehearsed**. Rehearse it on a throwaway VPS before you depend on it |

Versions verified November 2026: Ubuntu 24.04 LTS, Docker 28.5.x, Dokploy v0.30.x (the config tests also read the latest Dokploy installer and warn if it stops expecting Docker 28.5). The skill assumes a single VPS with its own public interface, not a shared host or a multi-node Swarm.

## Files

- [`skills/hostinger-vps-dokploy/SKILL.md`](skills/hostinger-vps-dokploy/SKILL.md): entry point, step loop, rules for the agent
- [`references/`](skills/hostinger-vps-dokploy/references/): the five phases, Tailscale, deploy, operate and recover
- [`templates/`](skills/hostinger-vps-dokploy/templates/): sshd, fail2ban, apt, sysctl, nftables and its systemd unit, Docker, S3 IAM policy, Tailscale policy, SSH client config, Redis compose, Swarm health/update settings, GitHub deploy workflow
- [`scripts/health-check.sh`](skills/hostinger-vps-dokploy/scripts/health-check.sh): read-only check of the whole server with expected values
- [`tests/`](tests/README.md): config tests and agent tests
