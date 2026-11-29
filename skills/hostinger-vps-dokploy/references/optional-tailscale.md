# Step 23 (optional, recommended): take SSH off the internet with Tailscale

Legend: 👤 owner · 🤖 agent · ✅ check · 🛑 stop · ⚠️ trap. "On the server" = as root through `ssh -o BatchMode=yes <name>-vps-agent`.

**Why:** after phase 2, SSH is open to one IP. Every time the owner's provider changes that IP, owner and agent are locked out until two places are edited (Hostinger firewall and fail2ban), and port 22 is still visible to the internet. With Tailscale, the server joins your **tailnet** (a private WireGuard network), SSH goes through it, and port 22 is **closed to the internet entirely**.

What stays the same: normal OpenSSH with keys, so step 7's hardening, fail2ban and the agent's separate key all still apply. This step deliberately doesn't use *Tailscale SSH* (`tailscale up --ssh`), which replaces key logins with Tailscale identities. The Dokploy panel and your apps stay on public HTTPS.

Trade-offs to accept first:
- **A new dependency.** Tailscale's coordination servers see device metadata (names, IPs, who connects to what), not your traffic. If Tailscale is down, new connections may fail. Self-hosted alternatives: Headscale, or plain WireGuard (more work, no NAT traversal).
- **The owner's computer must be on the tailnet** (Tailscale app logged in) for owner and local agent to reach SSH. Cloud agents still can't.
- **Break-glass is the hPanel browser console**, as before (or a temporary hPanel port 22 rule).

Prerequisite: phases 1–5 done, and an SSH session to the server kept open until the end of 23.4.

---

## 23.1 Tailnet policy (👤, before the server joins)

- [ ] 👤 Create a Tailscale account with 2FA (or use your existing one), install the Tailscale app on your computer and log in.
- [ ] 👤 **Admin console → Access controls:** merge [`templates/tailscale-policy.json`](../templates/tailscale-policy.json) into your policy, replacing the default "everyone can reach everything" rule unless your other devices rely on it.

A tagged server can't start connections to your laptop (nothing grants `tag:server` → your devices), so a compromised server can't use the tailnet to reach you. Tagged devices get **key expiry turned off automatically**, so the server won't drop off the tailnet after 180 days.

✅ The policy saves without errors in the admin console.

## 23.2 Install and join (🤖, with one 👤 click)

- [ ] 🤖 Install from Tailscale's signed apt repository, on the server:

```bash
curl -fsSL https://pkgs.tailscale.com/stable/ubuntu/noble.noarmor.gpg -o /usr/share/keyrings/tailscale-archive-keyring.gpg
curl -fsSL https://pkgs.tailscale.com/stable/ubuntu/noble.tailscale-keyring.list -o /etc/apt/sources.list.d/tailscale.list
cat /etc/apt/sources.list.d/tailscale.list        # must contain signed-by=/usr/share/keyrings/tailscale-archive-keyring.gpg
apt-get update && apt-get install -y tailscale
systemctl is-active tailscaled                    # expected: active
```

- [ ] 🤖 Start the login in the background (it waits for a browser click, which would block an SSH command) and hand the owner the login URL. The URL is single-use and only works for someone who can log in to your tailnet; no auth key passes through the conversation:

```bash
nohup tailscale up --hostname=<name>-vps --advertise-tags=tag:server >/tmp/ts-up.log 2>&1 </dev/null &
sleep 5; grep -o 'https://login.tailscale.com/[^ ]*' /tmp/ts-up.log
```

- [ ] 👤 Open the URL, log in, approve the device.
- [ ] 🤖 ✅ Check on the server:

```bash
tailscale status --self | head -1     # expected: the server, tagged, online
tailscale ip -4                       # its tailnet IPv4 (100.x.y.z) → write down as <VPS_TS_IP>
rm /tmp/ts-up.log
```

- [ ] 👤 ✅ Admin console → Machines: the server shows `tag:server` and "Expiry disabled".

## 23.3 Switch SSH to the tailnet

- [ ] 🤖 On your computer, change `HostName` in **both** aliases in `~/.ssh/config` from `<VPS_IPV4>` to `<VPS_TS_IP>` (or the MagicDNS name `<name>-vps`), and add the host key for the new address (same key, so the fingerprint must still match `<HOST_KEY_FP>`):

```bash
hk=$(mktemp); ssh-keyscan -t ed25519 <VPS_TS_IP> 2>/dev/null > "$hk"; ssh-keygen -lf "$hk"   # must show <HOST_KEY_FP>
cat "$hk" >> ~/.ssh/known_hosts; rm "$hk"
ssh -o BatchMode=yes -S none <name>-vps-agent 'echo ok via tailnet'      # expected: ok via tailnet
```

- [ ] 🤖 fail2ban: add the tailnet ranges to `ignoreip` in `/etc/fail2ban/jail.d/<name>.local` (only your own devices can reach SSH there, per 23.1), then `fail2ban-client -t && systemctl restart fail2ban`:

```ini
ignoreip = 127.0.0.1/8 ::1 <OWNER_IP> 100.64.0.0/10 fd7a:115c:a1e0::/48
```

✅ The fingerprint for `<VPS_TS_IP>` matches `<HOST_KEY_FP>`, `ssh … 'echo ok via tailnet'` prints `ok via tailnet`, and `fail2ban-client get sshd ignoreip` lists `100.64.0.0/10`.

## 23.4 Close port 22 to the internet

Both layers, host first (it has the safety net). The host firewall already lets tailnet traffic through: its rules only filter `<PUBLIC_IF>`, and SSH over Tailscale arrives on `tailscale0`.

- [ ] 🤖 In `/etc/<name>/firewall.nft`, change the input rule from `{ 22, 80, 443 }` to `{ 80, 443 }`. Optional, for direct (faster) tailnet connections instead of relays: uncomment `meta nfproto ipv4 udp dport 41641 accept`. Apply with the safety net, on the server:

```bash
nft -c -f /etc/<name>/firewall.nft
systemctl reset-failed <name>-fw-rollback.service <name>-fw-rollback.timer 2>/dev/null || true
systemd-run --on-active=180 --unit=<name>-fw-rollback /usr/sbin/nft delete table inet <name>
systemctl reload <name>-firewall
```

On your computer:

```bash
ssh -o BatchMode=yes -S none <name>-vps-agent 'echo ok'                           # via the tailnet: must print ok
nc -z -w 5 <VPS_IPV4> 22 && echo "22 STILL OPEN" || echo "22 closed publicly"      # must print 22 closed publicly
```

Only after both checks pass, on the server: `systemctl stop <name>-fw-rollback.timer`.

- [ ] 👤 hPanel → VPS → Security → Firewall: **delete the TCP 22 rule** (and, if you enabled 41641 above, add `Accept UDP 41641 any`). Activate/sync.
- [ ] 🤖 ✅ From your computer: `nmap -Pn -p 22,80,443,3000,8081 --max-retries 1 <VPS_IPV4>` → **22 filtered**, 80/443 open, rest filtered. `ssh -S none <name>-vps-agent 'echo ok'` still works. Now close the old session.

From now on, an owner IP change no longer affects SSH. `<OWNER_IP>` in fail2ban's `ignoreip` is harmless; you can drop it.

## 23.5 Keep it updated

Tailscale comes from its own apt repo, so the nightly **security** updates (step 10) don't include it; the monthly `apt full-upgrade` does. To get Tailscale fixes nightly too: find its origin with `apt-cache policy tailscale` (the `o=` value) and uncomment the `Origins-Pattern` line in `/etc/apt/apt.conf.d/52unattended-upgrades-<name>`.

✅ `unattended-upgrade --dry-run --debug 2>&1 | grep -i tailscale` mentions the Tailscale origin. Quarterly: review the tailnet's devices in the admin console and remove any you don't recognise.

## 23.6 Later: the Dokploy panel off the internet too (advanced, not tested)

The panel stays public because GitHub Actions calls its API to deploy. Taking it off the internet removes the most powerful login on the server from public view, but it's its own project. Plan these three parts before touching anything:
1. **GitHub Actions must join the tailnet** to deploy: the official `tailscale/github-action` with an OAuth client, an ephemeral `tag:ci` device, and a grant from `tag:ci` to `tag:server` on the panel's port only.
2. **Certificates and DNS:** Let's Encrypt's HTTP check needs public port 80 for the panel domain. Either keep the public record and restrict the panel's Traefik route to the tailnet ranges (`100.64.0.0/10`, `fd7a:115c:a1e0::/48`) while tailnet clients resolve the domain to `<VPS_TS_IP>`, or move to a DNS-based certificate challenge.
3. **Dokploy manages the panel's Traefik file** and can overwrite hand edits. Check how your Dokploy version lets you add middleware to the panel route before relying on it.

Until then, the panel's protection is steps 16–17: one user, 2FA, HTTPS, monthly updates.
