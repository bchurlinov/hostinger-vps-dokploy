# Hostinger VPS + Dokploy

An agent skill and human-readable runbook for setting up and operating Dokploy on a single Hostinger VPS running Ubuntu 24.04 LTS. It covers the provider and host firewalls, SSH, deployment through Traefik, backups, and recovery. The hPanel workflow works without a Hostinger MCP connection.

## Install and use

Download or clone this repository and copy the entire `skills/hostinger-vps-dokploy` folder to the skills directory for your agent.

| Agent | All projects | One project |
| --- | --- | --- |
| Codex | `~/.agents/skills/` | `.agents/skills/` |
| Claude Code | `~/.claude/skills/` | `.claude/skills/` |

Start a new session and ask, for example, “Use the hostinger-vps-dokploy skill to walk me through setting up a fresh VPS. Draft the plan first.” You can also use the runbook directly.

- [Skill entry point](skills/hostinger-vps-dokploy/SKILL.md)
- [Server setup, steps 1–23](skills/hostinger-vps-dokploy/references/setup.md)
- [App deployment, sections B1–B9](skills/hostinger-vps-dokploy/references/deploy.md)
- [Maintenance and recovery](skills/hostinger-vps-dokploy/references/operations.md)
- [Coverage map](skills/hostinger-vps-dokploy/references/coverage.md)

This runbook assumes a single VPS with its own public interface. Adapt it before applying it to a host that routes traffic for other machines, a shared host, or a multi-node Swarm. Check the linked upstream docs against the versions on your server.
