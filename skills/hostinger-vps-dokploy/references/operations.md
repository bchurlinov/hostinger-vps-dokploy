# Operations and recovery

### Hostinger MCP and hPanel

The hPanel workflow is the baseline. If a trusted Hostinger MCP is already connected, list the VPS and match the intended VM by ID and IP, then inspect firewall assignment, keys, backups, snapshots, or action state as needed. If the lookup is empty, confirm which account owns the VPS and fall back to hPanel.

For an authorized additive change, confirm the exact target and side effects. A shared firewall group can affect other servers when synced. Check queued action state before retrying. Treat reinstall, restore, firewall or key removal, ruleset replacement, snapshot replacement, and disruptive power actions as owner-operated hPanel changes. This package has no dependency on a specific MCP server, token layout, or client hook.

### SSH timeout and alternate access

Check that the VPS is running and whether the app responds. Identify the SSH client's actual source address or confirm it is on the tailnet. Inspect both firewalls and fail2ban. If the approved source changed, add the new exact source to both firewalls while retaining the old access path. Use the existing session or provider console for guest changes. Update any required fail2ban exception and clear a confirmed ban for that source if needed. Verify a fresh login with `ssh -S none SSH_ALIAS`, then retire the obsolete rules and exceptions. Avoid opening SSH to all sources. For a tailnet connection, check device authorization, ACLs or grants, interface state, and the SSH alias destination.

### SSH and firewall changes

1. Save the active config, confirm console access, and keep the working session open. Plan the inverse of each change separately for hPanel and the guest.
2. Syntax-check the proposed changes. For host changes, schedule a timed rollback that restores the old config and reloads the relevant service. For example, after reviewing a root-owned rollback script and its absolute path, arm it with `sudo systemd-run --unit=vps-config-rollback --on-active=3min /usr/local/sbin/vps-config-rollback`. Confirm the timer is running, and use a longer interval if verification needs it.
3. Apply one layer at a time. Verify a new SSH connection with `ssh -S none SSH_ALIAS` and check sudo, then check intended public services and blocked ports externally on each assigned address family. Confirm the provider group's rules and assignment after any provider write.
4. Once verified, cancel the rollback with `sudo systemctl stop vps-config-rollback.timer` and confirm it is no longer armed. If the rollback has already run, verify the actual state and start from that state. Persist the tested configuration and confirm it survives a reboot.

Keep separate firewall tables for systems that manage their own rules. Avoid clearing Docker, fail2ban, or Tailscale rules during a reload. When changing SSH, verify the effective configuration for the user and origin, not just the contents of the edited file.

### Fail2ban, patches, and upgrades

Check the jail and its logs before clearing a block. Confirm the identity or source that should be allowed, and update the firewall and jail allowlist together when access changes. Monitor unattended security updates and reboot requirements.

For Docker, Dokploy, or OS upgrades, review release notes and support constraints, record the current versions, and verify an independent backup. Coordinate an owner snapshot if needed. Schedule a maintenance window and define success and rollback before upgrading. Apply one change at a time. Recheck container networking, Swarm services, Traefik, deployment, backups, and external exposure. If the upgrade migrates state, prove that the application and backup can be restored together before attempting a downgrade.

### Break-glass panel access

Try the panel domain, DNS, certificate, proxy, and service health. If the direct port was unpublished and is needed for a recovery tunnel, confirm both firewalls still block public TCP 3000 and use the recovery command shown by the installed Dokploy version or the [Web Server guide](https://docs.dokploy.com/docs/core/web-server). Access the panel through the local-only tunnel in [Setup](setup.md#16-install-dokploy-and-create-the-first-admin-privately). After repair, unpublish the port and verify external access is blocked again.

### Backups and recovery

Record what each backup layer can restore, its schedule, retention, and who has access.

| Layer | Contents and check |
| --- | --- |
| Dokploy Web Server backup | Dokploy's database and server files. Verify upload, object age, archive readability, and what encryption material the version requires. Treat the archive as sensitive because it can hold credentials and private keys. |
| Application data | Back up app databases, volumes, and external state separately. Verify restore consistency and backup age for each system. |
| Provider backup and snapshot | Disk recovery for the VPS. Confirm current retention and whether a new snapshot replaces an older restore point. |
| Independent recovery secrets | Store the material needed for decryption, backup access, and owner recovery in a separate controlled store. Test access before a failure. |

Use an encrypted private backup destination and narrowly scoped credentials. Where supported, use versioning or a protected recovery copy and a retention policy. Test listing and downloading an archive into a protected location. An archive listing checks readability. A restore drill checks recovery. See [Dokploy backup and restore](https://docs.dokploy.com/docs/core/backups).

#### Restore onto a replacement server

1. Choose a restore point, record expected data loss, and keep the existing system available while building the replacement if possible.
2. Provision and harden the replacement using [Setup](setup.md), confirm recovery access, and install a matching or documented compatible Dokploy version. Use the SSH tunnel, a staging name, or temporary client-side name resolution during validation. Leave production DNS pointing at the original host.
3. Make the backup destination reachable from the replacement and prepare the release-specific encryption material. Inject secrets through a secure channel. Avoid putting them in shell history, command arguments, or logs.
4. Before restoring, isolate the replacement from production queues and outbound services that could receive duplicate jobs or notifications. Keep schedules, webhooks, and deployment automation from taking writes during the drill. Open the panel privately, bootstrap temporary credentials if required, and use Web Server → Backups → Restore Backup. Confirm the destination first because restore replaces Dokploy's own database and files. Restore the application data and volumes separately.
5. Check the restored owner login, secret decryption, registry access, upstream allowlists, and the new server IP in Dokploy. Redeploy from known-good images. Check app health, queues, and backups before moving traffic.
6. For a real cutover, update DNS after checks pass and coordinate the worker and schedule handover. Stop the old consumers before connecting replacements to live queues if overlap is unsafe. Recheck TLS, the unpublished panel port, and future backups. Document actual recovery time, restored data age, and any follow-up.

For an in-place provider snapshot restore, the owner first confirms the exact target, what the snapshot will overwrite, and how to preserve any data written after it.

### Secret rotation and account recovery

If a credential was exposed, revoke or replace it, then verify the affected service and remove the old credential from every active integration. Check SSH keys, backup keys, registry credentials, API and webhook tokens, and any exposed Swarm join tokens. For encryption or auth secrets, follow the installed release's process and verify what must be re-encrypted, re-entered, or restored. Keep any key required by historical backups in a controlled recovery store until those backups expire or migrate. Update owner recovery codes and access notes when appropriate.

### Maintenance checklist

Review security updates and advisories, SSH key ownership, firewall assignments, TLS renewal, disk and memory, app health, backup age, and restoration evidence. Verify monitor notifications and provider console access. If adding a CDN or proxy, verify how it authenticates to the origin and supplies the real client IP, and ensure changes preserve ACME, SSH, and health checks.

### Health and configuration checks

For a read-only host baseline, check:

```bash
timedatectl
systemctl --failed
df -h
free -h
sudo sshd -t
sudo nft list tables
sudo docker service ls
sudo docker ps --format '{{.Names}} {{.Status}}'
```

Compare safe, relevant effective settings with a known-good baseline before cloning a configuration. Record versions, intended firewall policy, service counts, and health checks. Avoid exporting entire configurations or environment variables to logs. From an authorized external client, verify a new connection over the intended SSH route, client-visible DNS and TLS, app health, closed administrative ports, and the timestamp of the latest successful backup.
