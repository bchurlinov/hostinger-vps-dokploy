# Phase 5: Recovery readiness (steps 18–22)

Legend: 👤 owner · 🤖 agent · ✅ check · 🛑 stop · ⚠️ trap. "On the server" = as root through `ssh -o BatchMode=yes <name>-vps-agent`.

---

## Step 18: Snapshot

- [ ] 👤 **hPanel → VPS → Snapshots → create** `hardened OS + Docker + Dokploy`. ⚠️ Hostinger keeps **only one** snapshot; a new one replaces the old one. Take one before every Dokploy, OS or Docker upgrade.

✅ hPanel shows the snapshot with today's date. Write its name and date into your server notes.

A snapshot lives with the same provider and account. It doesn't help if the account is lost, so step 19's off-site backup is still needed.

---

## Step 19: Backups to S3

**Why:** if the server is hacked, the attacker can't wipe backup history; if a backup file leaks, it's useless on its own. These backups rebuild the **server configuration**: projects, apps, domains, encrypted env vars, Traefik config, certificates. App data (databases, volumes) needs its own backups.

Below uses AWS S3. Another S3-compatible provider works too: keep the same ideas (private bucket, versioning, lifecycle, a key that can't delete history); IP-locking the key may not exist there.

- [ ] 👤 **AWS S3 → create bucket** `<BACKUP_BUCKET>` in `<AWS_REGION>` (same region as the VPS): Block Public Access **on**, SSE-S3 encryption, **versioning on**, lifecycle rule `expire-old-versions`: noncurrent versions deleted after 30 days, expired delete markers and incomplete multipart uploads after 7 days.
- [ ] 👤 **AWS IAM → new user** (no console access) with the inline policy from [`templates/s3-backup-iam-policy.json`](../templates/s3-backup-iam-policy.json). 🤖 The agent can fill `<BACKUP_BUCKET>`, `<VPS_IPV4>`, `<VPS_IPV6>` and hand the JSON to the owner.

The key only works **from the VPS IPs**, and it's explicitly forbidden from erasing old versions, turning off versioning or lifecycle, and deleting the bucket or its policy. ⚠️ **New VPS IP → edit both `aws:SourceIp` lists first**, or backups and restores fail with AccessDenied.

- [ ] 👤 Create an access key for that user and paste it **only** into Dokploy. Never into a chat; a key that reaches a chat gets rotated ([operations → Secret rotation](operations.md#secret-rotation)).
- [ ] 👤 **Dokploy → Settings → S3 Destinations:** provider AWS S3, bucket `<BACKUP_BUCKET>`, region `<AWS_REGION>`, endpoint `https://s3.<AWS_REGION>.amazonaws.com` (no bucket name in the endpoint). **Test** the connection.
- [ ] 👤 **Dokploy → Web Server → Backups:** daily `0 1 * * *` (01:00 UTC), keep the newest **14**, **"Include encryption key" OFF** (a stolen backup file then doesn't reveal your env vars; the key is saved separately in step 20). Click **Run manual backup**.
- [ ] 🤖 ✅ On the server, the newest backup log ends with an upload success line and has **no** encryption-key line:

```bash
d=$(ls -td /etc/dokploy/logs/backup-*/ | head -1); f="$d$(ls -t "$d" | head -1)"
tail -3 "$f"                               # expected (v0.30.x): Uploaded backup to S3 ✅
grep -c "Included encryption key" "$d"/* || true   # expected: 0 for every file
```

- [ ] 👤 **hPanel → VPS → Backups:** confirm Hostinger's automatic weekly backups are on, if your plan includes them.

✅ Test connection passed, the manual backup's log shows the upload, the object is visible in the S3 console with today's timestamp.

---

## Step 20: Save the Dokploy master secret

**Why:** Dokploy (verified v0.30.x) encrypts stored secrets (`enc:v1:…`) with a key derived from `BETTER_AUTH_SECRET`, a Docker secret mounted at `/run/secrets/dokploy_auth_secret` (`ENCRYPTION_KEY` isn't set). It also signs logins and protects the admin's 2FA. A restore onto a new server needs it to decrypt env vars and 2FA, and a leaked copy is a key to the panel. On a newer Dokploy, first confirm where it lives: `docker secret ls --format '{{.Name}}'` on the server.

- [ ] 👤 In **your own terminal**, copy it straight into the clipboard (never on screen, never in a chat). Paste the command first, then press Enter:

| Owner's OS | Command |
|---|---|
| macOS | `ssh <name>-vps 'docker exec $(docker ps -q -f name=dokploy.1) cat /run/secrets/dokploy_auth_secret' \| pbcopy && echo "ends with: $(pbpaste \| tr -d '[:space:]' \| tail -c4)"` |
| Linux (X11 / Wayland) | same `ssh … cat …` piped to `xclip -selection clipboard` / `wl-copy` |
| Windows (PowerShell) | `ssh <name>-vps 'docker exec $(docker ps -q -f name=dokploy.1) cat /run/secrets/dokploy_auth_secret' \| Set-Clipboard` |

Paste it right away into a password-manager entry "Dokploy BETTER_AUTH_SECRET (<name>)", then clear the clipboard (macOS `pbcopy < /dev/null`, Linux `xclip -selection clipboard < /dev/null`, Windows `Set-Clipboard -Value $null`).

⚠️ Copying a command from a chat or this file **replaces** the clipboard. Paste the command into the terminal first, then run it.

- [ ] 🤖 Record the fingerprint (safe to show) in your server notes, on the server:

```bash
docker exec $(docker ps -q -f name=dokploy.1) sh -c 'sha256sum < /run/secrets/dokploy_auth_secret | cut -c1-16'
docker secret ls --format '{{.Name}}'     # names only, e.g. dokploy_postgres_password, dokploy_auth_secret
```

✅ The password-manager entry exists, its value is 64 characters (owner checks the length, not the value), and the fingerprint is in the notes.

If the secret ever leaks: rotate it ([operations → Secret rotation](operations.md#secret-rotation)). Second fallback: keep your apps' env vars in the password manager too. Without the secret, a restore still brings back projects, apps, domains and certificates, but env vars and stored credentials (registry token, S3 key, SMTP) must be re-entered, and 2FA is reset with Dokploy's `reset-2fa` script.

---

## Step 21: Alerts and uptime monitor

- [ ] 👤 **Dokploy → Settings → Notifications:** email (SMTP with its **own** credentials, e.g. a dedicated SES IAM user), Telegram, Discord or Slack, for **build failed**, **deploy failed**, **server thresholds** (CPU/RAM/disk), and backup failures if offered. Send a test notification.
- [ ] 👤 External uptime monitor (e.g. UptimeRobot or Better Stack, free tiers) on `https://<PANEL_DOMAIN>` and each app's health URL, with email or phone alerts.

✅ The test notification arrived; the uptime monitor shows the panel up.

---

## Step 22: Final check, and the agent's access afterwards

- [ ] 🤖 Run the one-shot health check from your computer and compare each section with its printed expectation:

```bash
bash scripts/health-check.sh <name>-vps-agent <name> <VPS_IPV4> <PANEL_DOMAIN>
```

✅ Expected: the SSH values from step 7; `active active active` and `masked`; timers at `<UPDATE_TIME_UTC>`; swap on; `2 1 1`; the pinned Docker version with three held packages; all services N/N; `3000 closed`; a recent backup folder; clock synchronised `yes`; disk under 70%; `0` failed units; nmap shows only 22, 80, 443 open; panel `HTTP/2 200` (or a redirect to login).

- [ ] 👤 Write the server's facts into your own **private** notes (not a public repo): IPs, hostname, host key fingerprint, interface, Docker and Dokploy versions, snapshot name and date, backup bucket and region, where each secret is stored, the `BETTER_AUTH_SECRET` fingerprint, and the health-check output as "verified state" with today's date.
- [ ] 👤 Remove anything temporary: test listeners, extra keys, temporary firewall rules.
- [ ] 👤 Decide whether the agent keeps access:
  - **Keep it** for maintenance. A local agent can only connect while your computer is on and the agent key is loaded.
  - **Remove it** with your own login: `ssh <name>-vps "sed -i '/agent-<name>/d' /root/.ssh/authorized_keys"`. Give it back later with the `cat >> authorized_keys` command from [step 6](phase-2-access.md#step-6-first-contact-verify-the-host-key-let-the-agent-in).

The server is built. Optional next: [step 23, Tailscale](optional-tailscale.md) (takes SSH off the internet). Then: [deploy apps](deploy.md).
