# Phase 1: Prepare (steps 1–3)

Legend: 👤 owner · 🤖 agent · ✅ check (don't move on until it passes) · 🛑 stop and wait for the owner · ⚠️ trap.
Commands marked "on the server" run as root through the agent's alias: `ssh -o BatchMode=yes <name>-vps-agent '<cmd>'`, or for several lines `ssh -o BatchMode=yes <name>-vps-agent 'bash -se' <<'EOF' … EOF`. Commands marked "on your computer" run where the owner (and a local agent) work. Windows owners: run the shell commands in WSL (recommended) or Git Bash, and keep your keys in that one environment ([step 3](#step-3-ssh-keys-owners-and-agents)).

---

## Step 1: Account security (before you buy)

**Why:** whoever takes over one of these accounts owns the server or the domain, however well the box is hardened.

- [ ] 👤 **2FA with an authenticator app (not SMS)** on: Hostinger (hPanel has the console, the firewall and the OS reinstall), your DNS provider (whoever has it can point your domains anywhere), the domain registrar (controls the nameservers), GitHub (auto-deploy means a push runs on the server), AWS or your S3 provider (root user **and** your day-to-day login), your database and Redis providers, and any old host you're moving away from.
- [ ] 👤 **AWS root user:** never used day to day, has 2FA, has no access keys.
- [ ] 👤 Every password unique and stored only in a password manager. No secrets in Downloads, Desktop, chats, screenshots, tickets or shell history.
- [ ] 👤 2FA **recovery codes** (Hostinger, GitHub, AWS, later Dokploy) saved in the password manager.
- [ ] 👤 GitHub → `Dokploy/dokploy` → **Watch → Custom → Security alerts**, so you hear about Dokploy vulnerabilities.

✅ Owner confirms each box. Nothing for the agent to verify.

---

## Step 2: Fill in the inputs

**Why:** every later command uses these values. None of them is secret. The agent never runs a command that still contains `<…>`.

### 2a. Decide where the agent runs (it decides who can reach SSH)

SSH will only accept connections from one source IP (later: from your private tailnet). The agent's SSH traffic leaves from **the machine the agent runs on**:

| Agent runs… | Its SSH source | Result |
|---|---|---|
| On the owner's computer (Claude Code / Codex CLI in a local terminal) | the owner's public IP | ✅ use `<OWNER_IP>` for both owner and agent |
| In the cloud (web sessions, hosted agents) | an unknown, changing IP | it **can't** reach SSH. That's intended. The owner runs the server commands it prepares, or uses a local agent. **Never open port 22 to "Any" for it.** |

Find `<OWNER_IP>` **on the machine that will run SSH**, forcing IPv4 (the SSH aliases connect over IPv4, and a dual-stack client may otherwise report its IPv6 address):

```bash
curl -4 -s https://ifconfig.me; echo      # on your computer
```

### 2b. The inputs table

Examples below are fictional (documentation address ranges and `example.com`).

| Placeholder | What | Example | Where you find it |
|---|---|---|---|
| `<name>` | short lowercase project name, used in file names, the nftables table, SSH aliases | `myproj` | you choose |
| `<OWNER_IP>` | public IPv4 the owner's (and local agent's) SSH leaves from | `203.0.113.7` | 2a above |
| plan / datacenter | VPS size and region: same region as your database | KVM 2 (2 vCPU, 8 GB RAM), Frankfurt | hPanel order |
| `<VPS_IPV4>` | server IPv4 | `198.51.100.10` | hPanel → VPS → Overview |
| `<VPS_IPV6>` | server IPv6 | `2001:db8:1::1` | hPanel → VPS → Overview |
| `<VPS_HOSTNAME>` | Hostinger hostname | `srv000000.hstgr.cloud` | hPanel → VPS → Overview |
| `<HOST_KEY_FP>` | server's SSH host key fingerprint (ED25519) | `SHA256:…` | step 6, from the browser console |
| `<PUBLIC_IF>` | public network interface | `eth0` | step 6 (`ip -br addr`) |
| `<PANEL_DOMAIN>` | Dokploy panel hostname | `panel.example.com` | you choose |
| `<APP_DOMAIN>` | first app's hostname | `api.example.com` | you choose |
| `<APP_PORT>` | port the first app listens on inside its container | `3000` | your app's config (deploy B3) |
| DNS provider | where you add A records | any | |
| `<LE_EMAIL>` | email for Let's Encrypt notices | `ops@example.com` | |
| `<DOKPLOY_VERSION>` | Dokploy release to pin | `v0.30.x` (verified 2026-11; re-check) | step 14 |
| `<DOCKER_VERSION>` | exact Docker package version to pin | `5:28.5.2-1~ubuntu.24.04~noble` (verified 2026-11; re-check) | step 14 |
| `<SWAP_SIZE>` | swap file size | `2G` if images are built in CI; `4G` if you build on the VPS | |
| `<UPDATE_TIME_UTC>` / `<REBOOT_TIME_UTC>` | nightly security install / reboot-if-needed | `01:30` / `02:30` | a quiet hour, in UTC |
| `<BACKUP_BUCKET>` / `<AWS_REGION>` | S3 bucket for Dokploy backups | `myproj-dokploy-backups` / `eu-central-1` | step 19 |
| `<SCHEDULE_TZ>` | timezone for app schedules (the host stays UTC) | `Europe/Berlin` | |
| `<VPS_TS_IP>` | the server's tailnet IPv4 (only with step 23) | `100.64.0.10` | step 23.2 (`tailscale ip -4`) |

**Never give the agent** (the owner types these into hPanel, Dokploy, AWS or GitHub directly): the root password, the Dokploy password or 2FA codes, recovery codes, `BETTER_AUTH_SECRET`, AWS secret keys, the GHCR token, the Dokploy API key, app environment variable values.

Paste-to-agent template:

```
Use the hostinger-vps-dokploy skill. Walk me through building my Hostinger VPS, one step at a time.
name=…  OWNER_IP=…  VPS_IPV4=…  VPS_IPV6=…  VPS_HOSTNAME=…
PANEL_DOMAIN=…  APP_DOMAIN=…  LE_EMAIL=…  SWAP_SIZE=2G  UPDATE_TIME_UTC=01:30  REBOOT_TIME_UTC=02:30
You run on my computer (or: in the cloud). Stop at every owner step and tell me exactly what to do.
```

✅ Every placeholder needed for the next phase has a value (the VPS values may wait until the VPS exists in step 4).

---

## Step 3: SSH keys (owner's and agent's)

**Why:** two keys. The owner's is the owner's way in. The agent gets **its own key**, so the owner can cut the agent off later by deleting one line on the server without touching their own access. Both keys get a passphrase, so a copied key file is useless on its own.

⚠️ **Windows: pick one environment and stay in it.** PowerShell (built-in OpenSSH), WSL and Git Bash each have their **own** `.ssh` folder and their own SSH agent. A key made in PowerShell isn't visible in WSL, and the reverse. WSL is recommended, because every command in this skill runs there unchanged. Git Bash works too (Claude Code on Windows runs its commands in Git Bash). Plain PowerShell covers `ssh`, `ssh-keygen`, `scp` and `ssh-add`, but not the check commands (`mktemp`, `dig`, `nc`, `shasum`, `scripts/health-check.sh`).

- [ ] 👤 In **your own terminal** (an agent can't type passphrases). Skip the first line if you already have `~/.ssh/id_ed25519`:

```bash
ssh-keygen -t ed25519 -C "<name>-vps" -f ~/.ssh/id_ed25519
ssh-keygen -t ed25519 -C "agent-<name>" -f ~/.ssh/<name>_vps_agent
```

Load both into your SSH agent so the passphrase isn't asked every time:

| Owner's OS | Command |
|---|---|
| macOS | `ssh-add --apple-use-keychain ~/.ssh/id_ed25519 ~/.ssh/<name>_vps_agent` |
| Linux | `eval "$(ssh-agent -s)"; ssh-add ~/.ssh/id_ed25519 ~/.ssh/<name>_vps_agent` (or your desktop's keyring) |
| Windows (PowerShell, admin once) | `Get-Service ssh-agent \| Set-Service -StartupType Automatic; Start-Service ssh-agent` then `ssh-add $env:USERPROFILE\.ssh\id_ed25519 $env:USERPROFILE\.ssh\<name>_vps_agent` |

- [ ] 👤 or 🤖 Append [`templates/ssh-config`](../templates/ssh-config) to `~/.ssh/config`, with `<name>` and `<VPS_IPV4>` filled in (the IP can be added once the VPS exists).

The comment `agent-<name>` at the end of the agent's public key is how you find and delete it on the server later.

**Why root and not a sudo user:** whoever can use Docker (and Dokploy) is effectively root anyway. A separate sudo user adds steps without adding real protection on this kind of server. Root logs in **with keys only** (step 7).

✅ Check, on your computer:

```bash
ls ~/.ssh/id_ed25519.pub ~/.ssh/<name>_vps_agent.pub     # both exist
ssh-add -l                                                # lists both fingerprints
ssh -G <name>-vps-agent | grep -E "^(hostname|user|identityfile) "   # hostname <VPS_IPV4>, user root, the agent key
```

⚠️ Share **public** keys (`.pub`) only. The private key files never leave the owner's computer and never go into a chat.

Next: [Phase 2: Secure access](phase-2-access.md).
