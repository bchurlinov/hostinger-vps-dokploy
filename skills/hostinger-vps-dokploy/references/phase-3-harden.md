# Phase 3: Harden the OS (steps 8–13)

Legend: 👤 owner · 🤖 agent · ✅ check · 🛑 stop · ⚠️ trap. "On the server" = as root through `ssh -o BatchMode=yes <name>-vps-agent`. All steps here are 🤖 agent steps unless marked.

Paste-to-agent for this phase: "Continue the hostinger-vps-dokploy skill, phase 3, steps 8 to 13, on `<name>-vps-agent`. Do each step's check before the next one and tell me what changed."

---

## Step 8: Full update, UTC clock, reboot

**Why:** a fresh image is weeks old and missing security fixes, often including a new kernel.

- [ ] 🤖 On the server:

```bash
timedatectl set-timezone UTC          # the host clock stays UTC; all times in this skill are UTC
apt update && apt full-upgrade -y
reboot
```

✅ After about a minute, on your computer: `ssh -o BatchMode=yes <name>-vps-agent 'uname -r; systemctl --failed --no-legend | wc -l'` → a kernel version (newer than in step 6 if one was installed) and `0`.

- [ ] 🤖 **The clock is synchronised.** A wrong clock breaks things quietly: TLS checks, Let's Encrypt, Dokploy's 2FA codes, log timestamps, and **S3 backups** (AWS rejects signed requests more than 15 minutes off, so backups fail with no other symptom).

```bash
timedatectl show -p NTP --value               # expected: yes (a time sync service is enabled)
timedatectl show -p NTPSynchronized --value   # expected: yes (in sync right now)
systemctl is-active systemd-timesyncd chrony 2>/dev/null   # expected: one of them active (Ubuntu uses systemd-timesyncd)
```

If either prints `no`: `timedatectl set-ntp true`, wait a minute, check again. Outbound NTP (UDP 123) isn't blocked by either firewall.

- [ ] (optional) `hostnamectl set-hostname <name>-vps-1`. Keeping Hostinger's `srv…` name is fine too.

---

## Step 9: fail2ban

**Why:** watches the systemd journal for failed SSH logins and bans the source IP in nftables. With SSH limited to `<OWNER_IP>` it rarely has work to do: it's the safety net for the day the SSH rule is relaxed.

- [ ] 🤖 On the server: `apt install -y fail2ban`, then write [`templates/fail2ban-jail.local`](../templates/fail2ban-jail.local) to `/etc/fail2ban/jail.d/<name>.local` with `<OWNER_IP>` filled in.

| Setting | Value | Meaning |
|---|---|---|
| `maxretry` / `findtime` | 5 / 10m | 5 failures within 10 minutes → ban |
| `bantime` + `bantime.increment` + `bantime.maxtime` | 1h, doubling, max 1w | repeat offenders get longer bans |
| `mode = aggressive` | | also counts pre-auth disconnects and scanners |
| `ignoreip` | localhost + `<OWNER_IP>` | owner and local agent can't be banned |

- [ ] 🤖 Apply and check on the server:

```bash
fail2ban-client -t                    # expected: OK: configuration test is successful
systemctl enable fail2ban && systemctl restart fail2ban
fail2ban-client status sshd           # expected: jail listed with "Currently failed" / "Currently banned" counters
fail2ban-regex --journalmatch="_COMM=sshd" systemd-journal "sshd[mode=aggressive]"
```

✅ `fail2ban-client status` lists jail `sshd`; the `fail2ban-regex` summary shows at least one matched line (the refused password attempt from step 7).

Good to know:
- **fail2ban protects host processes (SSH) only.** Docker routes container traffic through its own chains, so bans don't block traffic to your apps. App abuse protection is the app's own rate limiting.
- The nftables ban table appears only after the first ban; its absence before that is normal.

---

## Step 10: Automatic security updates

**Why:** unpatched servers are the most common way in. Ubuntu **security** updates install every night; if one needs a reboot (usually a kernel), the server reboots at a fixed quiet hour. About a minute of downtime, a few times a month.

- [ ] 🤖 On the server (`unattended-upgrades` is preinstalled; `apt install -y unattended-upgrades` if not), write:
  - [`templates/apt-20auto-upgrades`](../templates/apt-20auto-upgrades) → `/etc/apt/apt.conf.d/20auto-upgrades`
  - [`templates/apt-52unattended-upgrades-local`](../templates/apt-52unattended-upgrades-local) → `/etc/apt/apt.conf.d/52unattended-upgrades-<name>` (fill `<REBOOT_TIME_UTC>`)
  - [`templates/apt-daily-upgrade-override.conf`](../templates/apt-daily-upgrade-override.conf) → `/etc/systemd/system/apt-daily-upgrade.timer.d/override.conf` (fill `<UPDATE_TIME_UTC>`; `mkdir -p` the folder first)

- [ ] 🤖 Apply and check:

```bash
systemctl daemon-reload && systemctl restart apt-daily-upgrade.timer
apt-config dump | grep -A4 "Allowed-Origins"     # expected: only ${distro_codename}-security and ESM origins
unattended-upgrade --dry-run --debug 2>&1 | tail -20   # expected: no errors
systemctl list-timers 'apt-daily*'               # expected: apt-daily-upgrade next run at <UPDATE_TIME_UTC> (+ up to 20 min)
```

✅ Allowed origins show only the security pocket and ESM, the dry run ends without errors, and `apt-daily-upgrade.timer` is scheduled at `<UPDATE_TIME_UTC>`.

| What | When (host clock UTC) |
|---|---|
| Download package lists | ~06:00, random (Ubuntu default) |
| Install security updates | `<UPDATE_TIME_UTC>` + up to 20 min |
| Reboot, **only if an update needs it** (`/var/run/reboot-required`) | `<REBOOT_TIME_UTC>` |

- Only Ubuntu **security** sources are installed automatically. Normal bug-fix updates and **Docker** wait for the monthly manual upgrade on purpose: a Docker upgrade restarts every container.
- Old kernels and unused dependencies are removed automatically, so `/boot` doesn't fill up.
- Log: `/var/log/unattended-upgrades/unattended-upgrades.log`.
- **Phased updates:** `apt` sometimes reports "N not upgraded" and `apt-cache policy <pkg>` shows `phased 40%`. Ubuntu is rolling it out gradually; it arrives by itself.
- Optional: **Ubuntu Pro** (free for up to 5 machines): 👤 get a token at ubuntu.com/pro, then `pro attach <token>` (typed by the owner) for Livepatch and ESM.

---

## Step 11: Swap

**Why:** an emergency memory cushion, so a brief spike during a deploy slows things down instead of killing a container. Not extra RAM.

- [ ] 🤖 Check first: `swapon --show`. If it prints nothing, on the server:

```bash
fallocate -l <SWAP_SIZE> /swapfile && chmod 600 /swapfile && mkswap /swapfile && swapon /swapfile
grep -q '^/swapfile ' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
echo 'vm.swappiness = 10' > /etc/sysctl.d/99-swap.conf && sysctl --system >/dev/null
```

✅ `swapon --show` lists `/swapfile` with `<SWAP_SIZE>`; `sysctl vm.swappiness` → `vm.swappiness = 10`. After the next reboot, `swapon --show` still lists it.

If `free -h` later shows swap in use most of the time, the box needs more RAM or lower container memory limits.

---

## Step 12: Kernel hardening

**Why:** the server ignores forged network redirects, hides kernel memory addresses from attackers, blocks a class of kernel exploits (BPF) for non-root code including a compromised container, and refuses to load a different kernel while running.

- [ ] 🤖 On the server, write [`templates/sysctl-99-hardening.conf`](../templates/sysctl-99-hardening.conf) to `/etc/sysctl.d/99-<name>-hardening.conf`.

Deliberately **not** changed: `ip_forward` (Docker sets it to 1), `rp_filter` (strict breaks Swarm), `accept_ra`. Running Redis on the box later? It also needs `vm.overcommit_memory = 1` in its own file: see [deploy B7](deploy.md#b7-redis-on-the-vps-optional).

- [ ] 🤖 Apply and check:

```bash
sysctl --system >/dev/null
sysctl kernel.kptr_restrict kernel.unprivileged_bpf_disabled kernel.kexec_load_disabled net.ipv4.conf.all.accept_redirects
```

✅ Expected values `2`, `1`, `1`, `0`. After the next reboot run it again: same values, and `systemctl --failed` is empty.

⚠️ `kernel.kexec_load_disabled = 1` can't be turned off until the next reboot.

---

## Step 13: Host firewall (layer 2, nftables)

**Why:** a second firewall on the VM itself, in case the Hostinger one is misconfigured, and to cover **IPv6**: the server has a public IPv6 address and Docker publishes every port on IPv6 too.

It lives in its **own table** `inet <name>` and never runs `flush ruleset`. Ubuntu's stock `/etc/nftables.conf` starts with `flush ruleset`, which would delete Docker's tables (containers lose networking) and fail2ban's bans. **Never enable `nftables.service`** on this box. Don't use UFW either: it can't see Docker's ports.

Only traffic arriving on `<PUBLIC_IF>` is filtered:

| Chain | Allows | Drops |
|---|---|---|
| `input` (to the server itself) | replies to the server's own connections; IPv4 TCP 22, 80, 443; IPv4 ping and ICMP errors; the ICMPv6 IPv6 needs (neighbour discovery, packet-too-big, errors, ping) | every other IPv4 port (Swarm 2377/7946, docker-proxy ports); **all new inbound IPv6** |
| `forward` (Docker forwarding into containers) | replies; new connections whose *original* port (`ct original proto-dst`, before Docker's DNAT) is TCP 80 or 443 (Traefik) | everything else, including any port published by mistake, UDP 443 (HTTP/3), all inbound IPv6 |

Outbound traffic (server and containers to your database, Redis, email, GHCR, apt) isn't restricted. Swarm listens on `*:2377` and `*:7946` on the host; that's normal for a Swarm manager, and both firewalls block them from outside.

- [ ] 🤖 Pre-check on the server: `nft --version` (expected: `nftables v1.…`) and `ufw status` (expected: `Status: inactive`; if active, run `ufw disable`: UFW can't see Docker's ports and would compete with this table).
- [ ] 🤖 Check how `<PUBLIC_IF>` gets its address, on the server: `grep -rn "dhcp4\|dhcp6" /etc/netplan/`. Hostinger VPS images normally use static addresses (nothing printed or `dhcp4: false`). If you see `dhcp4: true`, uncomment the DHCP line in the template in the next step.
- [ ] 🤖 Write the rules: `mkdir -p /etc/<name>`, then [`templates/firewall.nft`](../templates/firewall.nft) → `/etc/<name>/firewall.nft` with `<name>` and `<PUBLIC_IF>` filled in.
- [ ] 🤖 Write the boot unit: [`templates/host-firewall.service`](../templates/host-firewall.service) → `/etc/systemd/system/<name>-firewall.service`. It loads the table at boot, before Docker and fail2ban.
- [ ] 🤖 Apply **with the 3-minute safety net**. If anything goes wrong, do nothing: after 3 minutes the timer deletes the table and the server is reachable again. On the server:

```bash
nft -c -f /etc/<name>/firewall.nft                 # syntax check only; expected: no output
systemctl daemon-reload
systemctl reset-failed <name>-fw-rollback.service <name>-fw-rollback.timer 2>/dev/null || true   # clears a leftover from an earlier run
systemd-run --on-active=180 --unit=<name>-fw-rollback /usr/sbin/nft delete table inet <name>   # safety net
systemctl list-timers <name>-fw-rollback.timer --no-pager   # expected: the timer, ~3 min left
systemctl start <name>-firewall                    # apply
```

On your computer, a **new** login must work:

```bash
ssh -o BatchMode=yes -S none <name>-vps-agent 'echo ok'   # expected: ok
```

Only after that succeeds, on the server:

```bash
systemctl stop <name>-fw-rollback.timer            # cancel the safety net
systemctl enable <name>-firewall
systemctl mask nftables.service                    # the stock flush-ruleset service can never be enabled by accident
systemctl is-active <name>-firewall; nft list table inet <name> | head -5
```

✅ Expected: `active`, the table header `table inet <name> {` is listed, the new login worked, and `systemctl list-timers --all | grep fw-rollback` shows nothing. The outside test is step 15 (after Docker, so the forward chain can be tested too).

⚠️ If the safety net already fired (`nft list tables` no longer shows `table inet <name>`): fix the file, run the syntax check, `reset-failed` and arm the timer again as above, then apply with **`systemctl reload <name>-firewall`**, not `start`: the oneshot unit still counts as active after the timer deleted the table, so `start` does nothing. `reload` runs the file, whose first two lines recreate the table whether or not it exists.

✅ **Survives a reboot:** on the server `reboot`; after about a minute, from your computer `ssh -o BatchMode=yes -S none <name>-vps-agent 'systemctl is-active <name>-firewall; nft list tables | grep "inet <name>"; systemctl is-enabled nftables'` → `active`, `table inet <name>`, `masked`.

To change these rules later, follow [operations → Changing a firewall](operations.md#changing-a-firewall): edit the file, syntax check, safety net, `systemctl reload <name>-firewall`, new login, cancel.

Next: [Phase 4: Docker and Dokploy](phase-4-dokploy.md).
