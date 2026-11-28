# Hostinger VPS + Dokploy

This skill guides you through setting up, securing, and running Dokploy on a single Hostinger VPS with Ubuntu 24.04 LTS. Use it to build a fresh server, deploy a web app or worker, set up backups, or troubleshoot an existing install. You can follow the guide in Hostinger's hPanel. A Hostinger MCP connection is optional.

## Install and use

```bash
npx skills add https://github.com/bchurlinov/hostinger-vps-dokploy --skill hostinger-vps-dokploy
```

Add `-a codex` or `-a claude-code` to select your agent. Add `-g` to install for all your projects. You can also copy the entire `skills/hostinger-vps-dokploy` folder into your agent's skills directory.

## Hostinger access and credentials

At the start, the agent tells you whether it can use an existing Hostinger MCP connection or will guide you through hPanel. A configured MCP can help verify the VPS, firewall, backups, and pending actions. Installing the skill does not install or configure the MCP. The agent also tells you if a step needs SSH access.

The agent may ask for details such as the VPS ID, IP address, domain, or SSH alias. When a step requires a password, token, or recovery code, it tells you where to enter or store it yourself. Keep passwords, API tokens, private SSH keys, and recovery codes out of the chat.

## What a typical setup looks like

Start a new chat and say, “Use the hostinger-vps-dokploy skill to walk me through setting up a fresh VPS.”

1. **Pick the server.** The agent confirms which VPS you're working on, what you want to do, and whether you'll use hPanel, SSH, or both. If you don't have a VPS yet, it walks you through what to select in hPanel.
2. **Secure access.** Set up SSH keys and the Hostinger firewall, install Ubuntu, then verify SSH and configure the server firewall.
3. **Install Dokploy.** Install Docker and Dokploy, create the first admin through a private SSH tunnel, then set up HTTPS and close the direct panel port.
4. **Prepare for recovery.** Configure backups and monitoring, save the recovery details, and verify that access and backups work. Tailscale is an optional way to make SSH private.
5. **Deploy an app.** If that's part of your task, the agent guides you through pulling an image, setting up the domain and health check, and verifying the rollout. It can also help with workers, scheduled jobs, and rollbacks.

The agent presents one runbook step at a time. It tells you what to do or what it proposes to run, and how you'll know it worked. When you finish a step yourself, you can say “Done, please check and continue.” The agent verifies what it can and advances only after the required checks pass and you've confirmed you want to continue. You can follow along without granting the agent server access.

## Read the runbook

- [Skill entry point](skills/hostinger-vps-dokploy/SKILL.md)
- [Server setup, steps 1–23](skills/hostinger-vps-dokploy/references/setup.md)
- [App deployment, sections B1–B9](skills/hostinger-vps-dokploy/references/deploy.md)
- [Maintenance and recovery](skills/hostinger-vps-dokploy/references/operations.md)
- [Coverage map](skills/hostinger-vps-dokploy/references/coverage.md)

This runbook assumes a single VPS with its own public interface. Adapt it before applying it to a host that routes traffic for other machines, a shared host, or a multi-node Swarm. Check the linked upstream docs against the versions on your server.
