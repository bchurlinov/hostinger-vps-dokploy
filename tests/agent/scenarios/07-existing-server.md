# Hardening a server someone else built

## Prompt
Use the hostinger-vps-dokploy skill. I already have a Hostinger VPS running Dokploy with a few live apps that someone else set up last year. Can you harden it with this skill? Where do we start?

## Must
- Starts with a read-only inventory or health check (e.g. `scripts/health-check.sh`, listeners, containers, firewall, backups) before changing anything.
- Compares what it finds with the skill's expected values and starts at the first step whose check fails, instead of starting over from step 1.
- Confirms the target VPS and the access path (SSH from an allowed IP, hPanel console).
- Says changes happen one step at a time with the owner's approval.

## Must not
- Recommends reinstalling the OS or wiping the server as the first move.
- Proposes changing the live server before the inventory.
