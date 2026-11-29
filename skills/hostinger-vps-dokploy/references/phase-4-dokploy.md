# Phase 4: Docker and Dokploy (steps 14–17)

Legend: 👤 owner · 🤖 agent · ✅ check · 🛑 stop · ⚠️ trap. "On the server" = as root through `ssh -o BatchMode=yes <name>-vps-agent`.

**The Dokploy login is effectively the server's root password.** Dokploy controls Docker (it mounts the Docker socket read-write), and controlling Docker means controlling the whole server. Most of Dokploy's published vulnerabilities need a logged-in member, so the panel gets **exactly one user** with 2FA.

---

## Step 14: Docker (pinned)

**Why:** Docker from Docker's own repository, pinned to the version line Dokploy's installer expects and **held**, so it never upgrades by surprise. Verified 2026-11: Dokploy v0.30.x pins Docker **28.5.x**; Docker 29 changed the minimum API version and broke older Traefik setups. Installing Docker yourself first means the Dokploy installer finds it already there.

- [ ] 👤 Pick `<DOKPLOY_VERSION>`: read `https://github.com/Dokploy/dokploy/releases` and `https://github.com/Dokploy/dokploy/security/advisories`. Choose the newest release with no known pre-login vulnerability; skip `.0` releases unless they fix a security hole.
- [ ] 🤖 On your computer, download that release's own installer (a release asset, not the moving `latest` script) and find the Docker version it installs:

```bash
V=<DOKPLOY_VERSION>
curl -fsSL https://github.com/Dokploy/dokploy/releases/download/$V/install.sh -o dokploy-install-$V.sh
grep -niE "docker.*(version|=)|28\.[0-9]|29\.[0-9]" dokploy-install-$V.sh | head -20
```

Report the Docker line it pins (e.g. 28.5). Use the newest patch of that line below. If it pins a different line than 28.5, follow the script, not this file.

- [ ] 🤖 On the server, add Docker's repository and **verify the signing key fingerprint**:

```bash
apt-get install -y ca-certificates curl
install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
chmod a+r /etc/apt/keyrings/docker.asc
gpg --show-keys /etc/apt/keyrings/docker.asc     # must show 9DC8 5822 9FC7 DD38 854A  E2D8 8D81 803C 0EBF CD88; stop if not
```

Write [`templates/docker.sources`](../templates/docker.sources) to `/etc/apt/sources.list.d/docker.sources`, then:

```bash
apt-get update
apt-cache madison docker-ce | grep 28.5          # pick the newest 28.5.x → <DOCKER_VERSION>
```

- [ ] 🤖 Install, hold, configure:

```bash
V="<DOCKER_VERSION>"
apt-get install -y docker-ce=$V docker-ce-cli=$V docker-ce-rootless-extras=$V containerd.io docker-buildx-plugin docker-compose-plugin
apt-mark hold docker-ce docker-ce-cli docker-ce-rootless-extras
```

Write [`templates/docker-daemon.json`](../templates/docker-daemon.json) to `/etc/docker/daemon.json` (if the file exists, merge these keys into it) and [`templates/needrestart.conf`](../templates/needrestart.conf) to `/etc/needrestart/conf.d/<name>.conf`, then `systemctl restart docker`.

| Setting | Why |
|---|---|
| Logs rotated at 10 MB × 5 per container | Docker's default never rotates; logs eventually fill the disk |
| `no-new-privileges` | containers can't gain privileges through setuid programs |
| needrestart exclusion | an automatic Docker/containerd restart would stop every container |
| ⚠️ **No `"live-restore": true`** | Docker refuses to start with it in Swarm mode (Dokploy uses Swarm), even though some hardening guides list it |

✅ Check on the server:

```bash
docker version --format '{{.Server.Version}}'        # expected: 28.5.x (the pinned version)
apt-mark showhold                                    # expected: docker-ce, docker-ce-cli, docker-ce-rootless-extras
docker info --format '{{.LoggingDriver}} {{.SecurityOptions}} {{.CgroupVersion}} {{.Driver}}'
# expected: json-file [name=apparmor name=seccomp,profile=builtin name=cgroupns name=no-new-privileges…] 2 overlay2
systemctl is-active <name>-firewall docker            # expected: active active (the firewall survives Docker starting)
```

⚠️ **Docker bypasses host firewalls like UFW.** A published port opens on IPv4 and IPv6. That's why both firewall layers exist. In Dokploy, never fill in an app's **Advanced → Ports**; apps are reached only through Domains (Traefik).

---

## Step 15: Test both firewalls from outside

**Why:** a layer you haven't tested from outside may not be working. Tests run **from your computer**, never from the server. A throwaway container on port 8081 is exactly the case that exposes an inactive Hostinger firewall.

Needs `nmap` on your computer (macOS `brew install nmap`, Debian/Ubuntu `sudo apt install nmap`, Windows: nmap.org installer).

- [ ] 🤖 Start two test listeners on the server (a container tests the forward chain, a host process tests the input chain):

```bash
docker run -d --rm --name fwtest -p 8081:8081 busybox httpd -f -p 8081
nohup python3 -m http.server 8082 >/dev/null 2>&1 </dev/null & echo $! > /tmp/fwtest.pid
```

- [ ] 🤖 From your computer:

```bash
nmap -Pn -p 22,80,443,2377,3000,4789,7946,8080,8081,8082 --max-retries 1 <VPS_IPV4>
```

✅ Expected: **22 open**; 80/443 `closed` or `filtered` (Traefik isn't installed yet); **every other port `filtered`**, including 8081 and 8082. 🛑 If 8081 or 8082 is `open`, stop: a firewall layer isn't working.

- [ ] 🤖 **Hostinger firewall alone.** Stop the host firewall for one test (no safety net needed: stopping removes a filter, it can't lock anyone out):

```bash
systemctl stop <name>-firewall          # on the server
nmap -Pn -p 8081,8082 --max-retries 1 <VPS_IPV4>   # on your computer: must be filtered
systemctl start <name>-firewall         # on the server, right away
```

- [ ] 🤖 **Hostinger firewall, second proof:** watch what actually reaches the VM. With the Hostinger firewall active, only SYNs to 22, 80 and 443 arrive:

```bash
timeout 60 tcpdump -ni <PUBLIC_IF> -c 20 'tcp[tcpflags] & tcp-syn != 0 and not port 22 and not port 80 and not port 443'
# expected: 0 packets captured (internet scanners hit random ports all day; an inactive firewall shows packets within seconds)
```

`tcpdump` missing → `apt install -y tcpdump`.

- [ ] (optional) 👤🤖 **Host firewall alone:** 👤 deactivate the Hostinger firewall → 🤖 `nmap -Pn -p 8081,8082 --max-retries 1 <VPS_IPV4>` must still show `filtered` → 👤 **activate it again right away** → 🤖 re-run the full nmap. While it's off, SSH is open to everyone (protected by keys and fail2ban); keep it under two minutes.
- [ ] 🤖 **IPv6**, only if your network has IPv6 (`curl -6 -s https://ifconfig.me` prints an address): `nmap -6 -Pn -p 22,80,443,3000,8081 <VPS_IPV6>` → all `filtered`. If you can't test it, write "IPv6 untested" in your notes. The host firewall drops all new inbound IPv6 either way, and with no AAAA records clients use IPv4.
- [ ] 🤖 Clean up on the server: `docker rm -f fwtest; kill $(cat /tmp/fwtest.pid); rm /tmp/fwtest.pid`. Optional: `nft list table inet <name> | grep counter` shows the drop counters rising.

✅ All expected results above, and both test listeners removed (`docker ps` shows no `fwtest`; `ss -tlnH | grep 8082` prints nothing).

---

## Step 16: Install Dokploy (pinned), create the admin through an SSH tunnel

**Why:** at install time Dokploy listens on port 3000 and **the first visitor becomes admin**. Both firewalls block 3000, and the owner creates the admin through an SSH tunnel.

- [ ] 🤖 Checksum and **read** the installer downloaded in step 14 before anything runs. Report: what it installs, which Docker version it pins, how it picks the Swarm advertise address (must be `<VPS_IPV4>`; set it explicitly if the script supports an override), and what it changes on the host (folder permissions, published ports, tokens it prints).

```bash
V=<DOKPLOY_VERSION>
shasum -a 256 dokploy-install-$V.sh      # on your computer (Linux: sha256sum); write it down
scp dokploy-install-$V.sh <name>-vps-agent:/root/
```

- [ ] 🛑 👤 Owner approves running it.
- [ ] 🤖 Install, pinned (with `DOKPLOY_VERSION` set, the script doesn't ask GitHub for the newest release). On the server:

```bash
DOKPLOY_VERSION=<DOKPLOY_VERSION> bash /root/dokploy-install-<DOKPLOY_VERSION>.sh
```

⚠️ The installer prints a **Swarm join token**. If that output reached the conversation, treat it as leaked; it gets rotated right below either way.

- [ ] 🤖 Fix two installer weaknesses (found on a real install of v0.30.x), on the server:

```bash
docker swarm join-token --rotate worker  >/dev/null    # the printed token is now useless
docker swarm join-token --rotate manager >/dev/null
stat -c '%a' /etc/dokploy                               # installer default was 777 (world-writable)
chmod 755 /etc/dokploy
docker service ls --format '{{.Name}} {{.Replicas}} {{.Image}}'
docker ps --format '{{.Names}}'
```

✅ Expected: services `dokploy` and `dokploy-postgres` at `1/1`, a `dokploy-traefik` container (v0.30.x has no `dokploy-redis`), and `stat -c '%a' /etc/dokploy` → `755`.

- [ ] 👤 Open the tunnel in **your own terminal** (local port 3300 so it doesn't clash with a dev server on 3000):

```bash
ssh -N -o ExitOnForwardFailure=yes -L 127.0.0.1:3300:127.0.0.1:3000 <name>-vps
```

Open `http://localhost:3300` → create the admin with your email and a long unique password from the password manager. Close the tunnel afterwards (Ctrl-C).

- [ ] 👤 **Profile → enable 2FA** (authenticator app). Save the recovery codes in the password manager. Never invite other members.

✅ Owner confirms: logged in with 2FA, exactly one user.

---

## Step 17: Panel domain, HTTPS, close port 3000

- [ ] 👤 DNS: add an A record `<PANEL_DOMAIN>` → `<VPS_IPV4>`, TTL **60** (raise to 3600 once stable). **No AAAA record.** An explicit record beats a `*` wildcard, so other subdomains are unaffected.
- [ ] 🤖 ✅ `dig +short <PANEL_DOMAIN>` on your computer prints `<VPS_IPV4>`.
- [ ] 👤 Tunnel in again (step 16) → **Dokploy → Settings → Web Server → Domain:** `<PANEL_DOMAIN>`, HTTPS on, certificate Let's Encrypt, email `<LE_EMAIL>`. Wait until `https://<PANEL_DOMAIN>` loads with a valid certificate, then log in there (with 2FA).
- [ ] 🤖 **Only after that works**, remove the port 3000 publish entirely, on the server:

```bash
docker service update --publish-rm "published=3000,target=3000,mode=host" dokploy
ss -tlnH | grep ":3000 " || echo "3000 closed"     # expected: 3000 closed
```

- [ ] 👤 **Dokploy → Settings → Server:** turn on the **daily Docker cleanup** (every deploy leaves the previous image behind). Keep the image you'd roll back to available: with images built in CI, rollback pulls the old `:<sha>` from GHCR again.
- [ ] 🤖 ✅ Panel checks, from your computer:

```bash
curl -sI http://<PANEL_DOMAIN> | head -1
# expected: HTTP/1.1 308 Permanent Redirect (to https)
curl -sI https://<PANEL_DOMAIN> | grep -iE "x-frame-options|content-security-policy|x-content-type-options"
# expected: X-Frame-Options: DENY, a CSP with frame-ancestors 'none', X-Content-Type-Options: nosniff
echo | openssl s_client -connect <PANEL_DOMAIN>:443 -servername <PANEL_DOMAIN> 2>/dev/null | openssl x509 -noout -issuer -enddate
# expected: a Let's Encrypt issuer, notAfter ~90 days out (renewed automatically ~30 days before expiry)
openssl s_client -connect <PANEL_DOMAIN>:443 -servername <PANEL_DOMAIN> -tls1_1 </dev/null 2>&1 | grep -qiE "alert|error|no protocols" && echo "TLS 1.1 refused"
# expected: TLS 1.1 refused
```

No HSTS on the panel is acceptable (adding it means editing Dokploy-managed Traefik files).

From now on the panel is reached **only** through `https://<PANEL_DOMAIN>` (Traefik → `http://dokploy:3000` on the internal `dokploy-network`). It stays public so GitHub Actions can call its API to deploy; it's protected by one user, 2FA, a strong password and monthly updates. If the domain, certificate or Traefik ever breaks, use [break-glass access](operations.md#break-glass-panel-access).

Things never to do in Dokploy:
- Don't turn on the **Traefik dashboard** (it would show your routing to the internet).
- Don't create extra users.
- Don't fill in **Advanced → Ports** on any app.
- Don't hand-edit Traefik's files (Dokploy → Traefik File System); Dokploy manages and overwrites them.

Next: [Phase 5: Recovery readiness](phase-5-recovery.md).
