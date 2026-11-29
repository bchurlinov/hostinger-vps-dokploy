# Operate and recover

Legend: 👤 owner · 🤖 agent · ✅ check · 🛑 stop · ⚠️ trap. "On the server" = as root through `ssh -o BatchMode=yes <name>-vps-agent` (or the owner's `<name>-vps`).

Contents: [Hostinger MCP and hPanel](#hostinger-mcp-and-hpanel) · [Ways in](#ways-in-and-what-to-do-when-one-breaks) · [SSH times out](#ssh-times-out-or-is-refused) · [Changing a firewall](#changing-a-firewall) · [Changing SSH](#changing-ssh) · [fail2ban](#fail2ban) · [Updates](#updates) · [Upgrading Docker](#upgrading-docker) · [Upgrading Dokploy](#upgrading-dokploy) · [Break-glass panel access](#break-glass-panel-access) · [Backups and recovery](#backups-and-recovery) · [Secret rotation](#secret-rotation) · [When the VPS IP changes](#when-the-vps-ip-changes) · [Maintenance checklist](#maintenance-checklist) · [Adding Cloudflare](#later-adding-cloudflare-optional)

---

## Hostinger MCP and hPanel

hPanel is the baseline for every provider action. A Hostinger MCP connection is optional; installing this skill doesn't install or configure one.

| With a connected Hostinger MCP, the agent may… | Only the owner, in hPanel |
|---|---|
| **Read:** list VPSs and match the target by ID and IP; read firewall groups, their rules and which VPS they're active on; read SSH keys, snapshots, backups, action status | OS reinstall, snapshot create/restore/replace, backup restore |
| **Additive changes, only after the owner approves that exact change:** add an SSH key; add a firewall rule (e.g. a new owner IP on TCP 22) and activate/sync it | removing firewall rules or keys, replacing a ruleset, disruptive power actions (stop, reset) |

Find operations with the MCP's search tool (e.g. search "firewall", "snapshot"). An MCP write often means "queued": read the action status until it completes; never re-send a write. A firewall group shared with other servers changes them too when synced. If a lookup comes back empty, confirm which Hostinger account owns the VPS and fall back to hPanel.

---

## Ways in (and what to do when one breaks)

1. **Normal:** `ssh <name>-vps` (owner) / `ssh <name>-vps-agent` (agent). Keys only.
2. **Emergency:** hPanel → VPS → browser terminal / console. Works even if SSH or a firewall is broken (it's a virtual console, not a network login). Type `root`, Enter, **wait for `Password:`**, paste.

| Symptom | Cause | Fix |
|---|---|---|
| `Permission denied (publickey)` | key not loaded into the SSH agent, or not in `authorized_keys` | load it ([step 3 table](phase-1-prepare.md#step-3-ssh-keys-owners-and-agents)); check `ssh-add -l` |
| SSH hangs, then `Connection timed out` | packets dropped: owner IP changed, or fail2ban ban | [SSH times out](#ssh-times-out-or-is-refused) |
| `Connection refused` | packets arrive but sshd isn't listening | console → `systemctl status ssh`; `sshd -t` for a config error |
| `REMOTE HOST IDENTIFICATION HAS CHANGED` | VPS reinstalled, **or** someone is intercepting | console → `ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub`. Only if it matches the new fingerprint: `ssh-keygen -R <VPS_IPV4>`, re-add as in [step 6](phase-2-access.md#step-6-first-contact-verify-the-host-key-let-the-agent-in), update `<HOST_KEY_FP>` in your notes |
| Locked out right after a host-firewall edit | rule mistake | wait 3 min for the safety net, or console → `systemctl stop <name>-firewall` |
| SSH hangs and you use step 23 (Tailscale) | your computer not on the tailnet, or `tailscaled` down on the server | your computer: open the Tailscale app, `tailscale status`. Server (console): `systemctl status tailscaled`, `tailscale status`. Last resort: temporary hPanel TCP 22 rule for your current IP **and** put 22 back in the host firewall's input set, remove both after fixing |

---

## SSH times out or is refused

The website still working means the VPS is up; the problem is between your SSH client and sshd.

1. 🤖 **Timeout or refused?** On your computer: `ssh -v -o ConnectTimeout=10 -S none <name>-vps-agent true`. `Connection timed out` (macOS: `Operation timed out`) = packets dropped by a firewall or ban (continue). `Connection refused` = see the table above. `Permission denied` = keys.
2. 🤖 **Which IP are you coming from?** `curl -4 -s https://ifconfig.me; echo` on the machine running SSH. The aliases connect to `<VPS_IPV4>`, so only the IPv4 address matters (without Tailscale). Compare with `<OWNER_IP>` in the Hostinger firewall's TCP 22 rule.
3. **Changed IP → add the new one, keep the old one until tested.** The source restriction for SSH lives **only** in the Hostinger firewall: the host firewall allows TCP 22 from any IPv4 by design, so it needs no edit.
   - 👤 hPanel → VPS → Security → Firewall → add `Accept TCP 22 <NEW_IP>` → **activate/sync**. (Or 🤖 through the MCP after the owner approves that exact rule.) Away for a day only? Add a temporary rule and delete it when back.
   - 👤 Console (or the still-working session): update `ignoreip` in `/etc/fail2ban/jail.d/<name>.local`, then `fail2ban-client -t && systemctl restart fail2ban`. If you used the optional `from="<OWNER_IP>"` lock on the agent key, update it in `/root/.ssh/authorized_keys` too.
4. **Banned?** Console: `fail2ban-client status sshd` → if your IP is listed: `fail2ban-client set sshd unbanip <NEW_IP>`.
5. ✅ 🤖 A **fresh** login works: `ssh -o BatchMode=yes -S none <name>-vps-agent 'echo ok'`.
6. 👤 Then remove the old IP's rule in hPanel and the old IP from `ignoreip`. Update `<OWNER_IP>` in your notes.

**IP unchanged and not banned?** Find where the packets stop. In the hPanel console, start `timeout 60 tcpdump -ni <PUBLIC_IF> 'tcp port 22 and host <OWNER_IP>'`, then try `ssh -S none <name>-vps-agent true` from your computer:

| What tcpdump shows | Where it breaks | Check |
|---|---|---|
| nothing | before the VM: Hostinger firewall or your own network | hPanel: the firewall is still **active** on this VPS and the TCP 22 rule is there. Try from another network (e.g. a phone hotspot, after adding its IP): some networks block outgoing port 22 |
| SYNs arrive, no replies | inside the VM | `nft list table inet <name>` (is 22 still in the input set? counters rising?), `nft list ruleset \| grep -B2 -A6 f2b` (a fail2ban ban), `systemctl is-active ssh` |
| SYNs and replies, client still hangs | the return path or the client | `ssh -4 -v …` from your computer; a VPN or proxy on your side |

Also check `systemctl status ssh`, `journalctl -u ssh -n 50`, and `last -x reboot | head -3` (a nightly security reboot that came up with a problem).

Never "fix" this by opening port 22 to Any. To stop depending on a fixed IP, do [step 23](optional-tailscale.md).

---

## Changing a firewall

A port reaches the box only if **both** layers allow it, so changes are made in both. Never trust a change you haven't tested from outside.

**Layer 1 (hPanel):** 👤 edit the rule → **activate/sync** → 🤖 `nmap` from your computer.

**Layer 2 (host)**, e.g. to allow HTTP/3 on UDP 443 or publish an AAAA record later. On the server:

```bash
nano /etc/<name>/firewall.nft
nft -c -f /etc/<name>/firewall.nft              # syntax check only; expected: no output
systemctl reset-failed <name>-fw-rollback.service <name>-fw-rollback.timer 2>/dev/null || true
systemd-run --on-active=180 --unit=<name>-fw-rollback /usr/sbin/nft delete table inet <name>   # safety net
systemctl reload <name>-firewall                # apply (the file's first two lines replace the table atomically)
```

On your computer: `ssh -o BatchMode=yes -S none <name>-vps-agent 'echo ok'` → a NEW login must work. Only then, on the server:

```bash
systemctl stop <name>-fw-rollback.timer         # cancel the safety net
nft list table inet <name>                      # rules + drop counters
```

✅ From your computer: `nmap -Pn -p 22,80,443,2377,3000,7946,8081 --max-retries 1 <VPS_IPV4>` shows only the intended ports open. If anything goes wrong, do nothing: after 3 minutes the timer deletes the table and the server is reachable again; then fix the file and start over (re-apply with `systemctl reload`, since the unit still counts as active).

⚠️ Never `nft flush ruleset`, never `systemctl enable nftables`, never UFW: they remove or bypass Docker's and fail2ban's tables.

---

## Changing SSH

On the server:

```bash
sshd -t                      # syntax check; never restart if this prints anything
systemctl restart ssh        # existing sessions survive a restart
sshd -T | grep -iE "^(password|permitroot|authenticationmethods)"   # what sshd actually uses after merging all files
```

Always test a **new** login (`ssh -S none …`) from a second terminal before closing the current one. Edit `01-hardening.conf`, never `50-cloud-init.conf`.

---

## fail2ban

```bash
fail2ban-client status sshd                    # failures and current bans
fail2ban-client set sshd unbanip 203.0.113.7   # unban an IP
fail2ban-client get sshd ignoreip              # who can never be banned
fail2ban-client -t && systemctl restart fail2ban   # after editing /etc/fail2ban/jail.d/<name>.local
```

Update the jail's `ignoreip` together with the Hostinger firewall whenever the owner's IP changes.

---

## Updates

```bash
unattended-upgrade --dry-run --debug     # what would be installed now
systemctl list-timers 'apt-daily*'       # next runs
ls /var/run/reboot-required && cat /var/run/reboot-required.pkgs   # is a reboot pending, and why
last -x reboot | head                    # when it rebooted
```

---

## Upgrading Docker

Monthly window, after an hPanel snapshot. Stay on the line Dokploy's installer pins (28.5.x as of 2026-11). This restarts every container (~1 minute of downtime). On the server:

```bash
apt-cache madison docker-ce | head
apt-mark unhold docker-ce docker-ce-cli docker-ce-rootless-extras
V="5:28.5.X-1~ubuntu.24.04~noble"            # the exact newest patch from madison
apt-get install -y docker-ce=$V docker-ce-cli=$V docker-ce-rootless-extras=$V containerd.io
apt-mark hold docker-ce docker-ce-cli docker-ce-rootless-extras
docker service ls                            # expected: every service back to N/N
```

✅ `docker version --format '{{.Server.Version}}'` shows the new version; `apt-mark showhold` lists the three packages; apps answer their health checks; `systemctl is-active <name>-firewall` → active.

---

## Upgrading Dokploy

Monthly, or right away for a security advisory. The panel's **Update** button runs the same image update as the script's `update` path (checked in v0.30.x), but always jumps to the **newest** release and nothing reminds you to snapshot first. Use the pinned procedure (after steps 1–3 the button is acceptable when the newest release is the one you want):

1. Read the release notes and advisories (`github.com/Dokploy/dokploy/releases`, `/security/advisories`). Skip `.0` releases unless they fix a security hole.
2. 👤 **hPanel → Snapshots → create** (`before dokploy vX.Y.Z`).
3. 👤 Dokploy → Web Server → Backups → **Run manual backup**.
4. 🤖 On your computer, download, review and diff the new release's script against the version you run now, then copy it over:
   ```bash
   V=vX.Y.Z; CUR=<current version>
   curl -fsSL https://github.com/Dokploy/dokploy/releases/download/$V/install.sh -o install-$V.sh
   diff <(curl -fsSL https://github.com/Dokploy/dokploy/releases/download/$CUR/install.sh) install-$V.sh
   scp install-$V.sh <name>-vps-agent:/root/
   ```
5. 🤖 Run only the **update** path (`DOKPLOY_VERSION` pins it; without it the script asks GitHub for the newest):
   ```bash
   ssh <name>-vps-agent "DOKPLOY_VERSION=$V bash /root/install-$V.sh update"
   ```
6. 🤖 Check, then 👤 log in: apps, domains and env vars must all be there.
   ```bash
   ssh <name>-vps-agent 'docker service ls --format "{{.Name}} {{.Replicas}} {{.Image}}"'   # dokploy on dokploy/dokploy:vX.Y.Z, 1/1
   curl -sI https://<PANEL_DOMAIN> | head -1                                               # 200 or redirect
   curl -s -o /dev/null -w "%{http_code}\n" https://<APP_DOMAIN>/health                      # 200
   ssh <name>-vps-agent 'ss -tlnH | grep ":3000 " || echo "3000 closed"'                   # 3000 closed
   ```
7. Update the version in your server notes.

**Rollback:** run the **previous** version's script with `update`. If the database migrated and the old version won't start, restore the snapshot from step 2. Traefik isn't updated by Dokploy's update; only change it when a release note says so.

---

## Break-glass panel access

If the panel domain, certificate or Traefik is broken: temporarily re-publish 3000 (both firewalls still block it from the internet) and tunnel in.

```bash
ssh <name>-vps 'docker service update --publish-add "published=3000,target=3000,mode=host" dokploy'
ssh -N -L 127.0.0.1:3300:127.0.0.1:3000 <name>-vps     # then open http://localhost:3300
# when fixed:
ssh <name>-vps 'docker service update --publish-rm "published=3000,target=3000,mode=host" dokploy'
```

✅ After fixing: `ss -tlnH | grep ":3000 " || echo "3000 closed"` on the server prints `3000 closed`, and `nmap -Pn -p 3000 <VPS_IPV4>` from outside shows `filtered`.

---

## Backups and recovery

| What | Where | When | Kept |
|---|---|---|---|
| Dokploy web-server backup: `pg_dump -Fc` of Dokploy's Postgres (projects, apps, domains, **encrypted env vars**) + `/etc/dokploy` (Traefik config, **TLS private keys**, Dokploy SSH keys), zipped | S3 `<BACKUP_BUCKET>`, prefix `dokploy-webserver/` (v0.30.x) | daily 01:00 UTC | newest 14 + 30 days of noncurrent versions |
| Whole-disk image | hPanel → Snapshots (only 1 kept) | before every Dokploy/OS/Docker upgrade | 1 |
| Hostinger automatic backups | hPanel → Backups | weekly, if the plan includes them | provider default |
| Application data | your database host, app volumes, Redis volume | their own backups | |
| Recovery secrets | password manager: `BETTER_AUTH_SECRET`, AWS key owner login, 2FA recovery codes | when created or rotated | |

Treat the Dokploy backup as sensitive: it holds TLS private keys and (encrypted) credentials.

Each backup run logs to `/etc/dokploy/logs/backup-*/`. A good run ends with `Uploaded backup to S3 ✅` and has **no** `Included encryption key in backup` line.

**Restore test (quarterly):** 👤 download the newest backup from the S3 console into a private folder, then on your computer:

```bash
unzip -l <backup>.zip                      # expected: a database dump plus filesystem entries
unzip -p <backup>.zip database.sql > /tmp/db.dump && pg_restore --list /tmp/db.dump | head; rm /tmp/db.dump
```

(Use the dump's actual file name from `unzip -l`.) A listing proves the archive is readable; only a restore drill proves recovery.

### Restore: the VPS still exists and only broke

Bad update or a mistake on a VPS that's still there: 👤 **restore the hPanel snapshot**. Same IP, same disk, minutes. First confirm the exact VPS and accept that everything written after the snapshot is lost (export anything you need first).

### Restore onto a new server (disaster recovery)

⚠️ Not yet rehearsed end to end. Rehearse it on a throwaway VPS before you depend on it, then yearly. Until then it's a plan, not a proven procedure.

1. **If the old server still runs** (planned move or drill): keep it serving, keep production DNS on it, and isolate the new one from production queues, schedules, webhooks and outgoing email until cutover. **If it's gone:** accept data loss back to the newest backup and continue.
2. 👤🤖 New VPS: phases 1–4, **steps 1–15** (keys, firewall, OS, hardening, Docker, firewall test). New VPS IP → update `<VPS_IPV4>`/`<VPS_IPV6>` everywhere ([When the VPS IP changes](#when-the-vps-ip-changes)).
3. 👤 AWS IAM: add the new server's IPv4/IPv6 to **both** `aws:SourceIp` lists in the backup user's policy. The old access key's secret was only ever pasted into the old Dokploy, so **create a new access key** for the backup user now (delete the old key once the new server's backups work).
4. 🤖 Install **the same Dokploy version** as the backup (from your server notes) with that release's `install.sh`, as in [step 16](phase-4-dokploy.md#step-16-install-dokploy-pinned-create-the-admin-through-an-ssh-tunnel), including the token rotation and `chmod 755 /etc/dokploy`. **Don't create an admin yet.**
5. 👤 **Before creating any admin**, replace the freshly generated auth secret with the saved one. In the owner's own SSH session on the new server (the value is typed into a hidden prompt, never shown, never in shell history):
   ```bash
   docker secret ls --format '{{.Name}}'              # confirm the current name, normally dokploy_auth_secret
   read -rs S && printf '%s' "$S" | docker secret create dokploy_auth_secret_restored - ; unset S
   docker service update \
     --secret-rm dokploy_auth_secret \
     --secret-add source=dokploy_auth_secret_restored,target=/run/secrets/dokploy_auth_secret \
     dokploy
   docker exec $(docker ps -q -f name=dokploy.1) sh -c 'sha256sum < /run/secrets/dokploy_auth_secret | cut -c1-16'
   ```
   ✅ The fingerprint matches the one in your notes. If it doesn't, the saved value may have lost or gained a trailing newline: create it again under a new name (e.g. `dokploy_auth_secret_restored2`, with `printf '%s\n'`) and swap with `--secret-rm dokploy_auth_secret_restored --secret-add source=dokploy_auth_secret_restored2,target=/run/secrets/dokploy_auth_secret`. Once it matches, remove the unused freshly generated secret: `docker secret rm dokploy_auth_secret` (Docker refuses if it's still in use).
6. 👤 A fresh install still publishes port 3000 (only on the server; both firewalls block it), so open the tunnel directly: `ssh -N -L 127.0.0.1:3300:127.0.0.1:3000 <name>-vps` and go to `http://localhost:3300`. Create a **temporary** admin (the restore overwrites it), add the S3 destination with the new access key (step 19 settings), then **Web Server → Backups → Restore Backup** → newest file. Afterwards, log in with your **original** account and 2FA. Without the matching secret, 2FA is reset with Dokploy's `reset-2fa` script (see the Dokploy docs for your version).
7. 🤖 The restore rewrites `/etc/dokploy`: check `stat -c '%a' /etc/dokploy` → `755` again (fix with `chmod 755 /etc/dokploy`). If the panel or apps don't pick up the restored Traefik config or certificates, restart Traefik: `docker restart dokploy-traefik`.
8. 👤 Dokploy → Web Server → Server → **Update IP** to the new `<VPS_IPV4>`.
9. 👤 ✅ **What a finished restore looks like:** original login and 2FA work; every project, app, domain and schedule is listed; apps show their env vars (proves decryption works) and registry credentials. Then redeploy each app (the backup holds configuration, not running containers) and restore app data and volumes from their own backups. API keys and app IDs come back with the database, so GitHub auto-deploy keeps working once DNS points at the new server; confirm with one deploy run.
10. 👤 Cutover: point the panel and app A records at the new IP. If the old server still runs, stop its workers and schedules **before** the new ones connect to live queues. 🤖 Once `https://<PANEL_DOMAIN>` works, remove the 3000 publish (`docker service update --publish-rm "published=3000,target=3000,mode=host" dokploy`), re-run [step 15](phase-4-dokploy.md#step-15-test-both-firewalls-from-outside) tests and `scripts/health-check.sh`, and check the next nightly backup arrives.
11. Write down the actual recovery time, restored data age, and anything that differed from this list.

---

## Secret rotation

If a secret leaks (pasted into a chat, committed, screenshotted): **rotate it right away.** Rotation is cheap; judging whether a leak "matters" can be wrong.

| Secret | How to rotate |
|---|---|
| AWS backup key | IAM → user → Security credentials → create new, update the Dokploy S3 destination, test, delete old |
| `BETTER_AUTH_SECRET` (rotation performed on a real v0.30.x server) | 👤 Disable 2FA → on the server: `openssl rand -hex 32 \| docker secret create dokploy_auth_secret_vN -` (generated on the server, never displayed) → `docker service update --secret-rm <old> --secret-add source=dokploy_auth_secret_vN,target=/run/secrets/dokploy_auth_secret dokploy` → `docker secret rm <old>` → log in, re-enable 2FA, regenerate recovery codes, re-enter the S3 key and other stored credentials, save the new value ([step 20](phase-5-recovery.md#step-20-save-the-dokploy-master-secret)), update the fingerprint |
| Swarm join token | `docker swarm join-token --rotate worker >/dev/null` and `… manager >/dev/null` |
| Root password | console → `passwd` |
| GHCR token | GitHub → Developer settings → regenerate, then update each Dokploy app's registry password |
| Dokploy API key | Dokploy → Profile → API → delete, generate new, update the GitHub secret |
| Deploy webhook URL | app → Deployments → ↻ next to the Webhook URL |
| Agent's SSH key | with the owner's login: `sed -i '/agent-<name>/d' /root/.ssh/authorized_keys`, make a new key ([step 3](phase-1-prepare.md#step-3-ssh-keys-owners-and-agents)), add it ([step 6](phase-2-access.md#step-6-first-contact-verify-the-host-key-let-the-agent-in)) |
| Redis password | generate new, update the compose env and every app env that uses it, redeploy Redis then the apps |

Keep an old encryption secret in the password manager as long as backups that need it exist.

---

## When the VPS IP changes

Update: the IAM policy `aws:SourceIp` lists, DNS A records, Dokploy → Web Server → Server → **Update IP**, `HostName` in `~/.ssh/config`, `known_hosts` (after verifying the fingerprint), external allowlists from [deploy B1](deploy.md#b1-before-the-first-app-capacity-build-choice-allowlists), and your server notes.

---

## Maintenance checklist

| When | Task | Who |
|---|---|---|
| Automatic, nightly | security updates, reboot if needed (`<REBOOT_TIME_UTC>`), Dokploy backup (01:00 UTC), Docker cleanup | nothing to do; notifications report failures |
| Weekly (5 min) | Dokploy → Monitoring: disk under 70%, RAM, no restart loops. Newest backup succeeded (`ls -td /etc/dokploy/logs/backup-*/ \| head -1`). Last scheduled job succeeded. Queues not paused or stuck | 👤 or 🤖 |
| Monthly (30 min) | 1. hPanel snapshot. 2. `apt update && apt list --upgradable`, then `apt full-upgrade` (Docker stays held). 3. Reboot if `/var/run/reboot-required` exists. 4. Dokploy upgrade (above). 5. `fail2ban-client status sshd`. 6. `nmap` from outside: only 22, 80, 443 open. 7. `bash scripts/health-check.sh …` | 👤 1, 4 (panel parts); 🤖 2, 3, 5, 6, 7 |
| Quarterly | 1. Restore test. 2. Check the saved `BETTER_AUTH_SECRET` (length 64, fingerprint matches). 3. AWS IAM: only the backup user's key, still IP-locked. 4. Review GitHub tokens, the Dokploy API key and (option B) the GitHub App's repo access. 5. Review `/root/.ssh/authorized_keys`: only the owner's key and the agent's. 6. With step 23: review tailnet devices and the access policy | 👤 (🤖 can do 5) |
| Yearly | Rotate the Dokploy API key and the GHCR token (it expires after 1 year). Full restore rehearsal on a throwaway VPS | 👤 |
| When the owner's IP changes | [SSH times out](#ssh-times-out-or-is-refused). Nothing to do with step 23 | 👤 |
| When Redis runs on the box | `sysctl vm.overcommit_memory` → 1; Redis log has no overcommit warning | 🤖 |

Owner security basics, always: 2FA on every account from [step 1](phase-1-prepare.md#step-1-account-security-before-you-buy); exactly one Dokploy user; recovery codes in the password manager; Dokploy security alerts watched; an external uptime monitor on the panel and each app.

---

## Later: adding Cloudflare (optional)

Only if you get attacked or want the origin IP hidden:
1. Move the domain's DNS to Cloudflare and proxy only the VPS hostnames. Records for other hosts stay DNS-only.
2. SSL mode **Full (strict)**.
3. Traefik `forwardedHeaders.trustedIPs` = Cloudflare's IP ranges, and the app trusts **two** proxy hops instead of one.
4. Allow 80/443 from Cloudflare's IP ranges only, in **both** firewall layers. Keep Let's Encrypt renewal working (HTTP-01 through Cloudflare, or a DNS challenge).
5. Turn off Bot Fight Mode and JavaScript challenges for API hostnames: mobile apps and server clients can't solve them.

Hostnames stay the same, so clients need no changes.
