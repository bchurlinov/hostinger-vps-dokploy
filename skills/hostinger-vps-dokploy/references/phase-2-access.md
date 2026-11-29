# Phase 2: Secure access (steps 4–7)

Legend: 👤 owner · 🤖 agent · ✅ check · 🛑 stop · ⚠️ trap. "On the server" = as root through `ssh -o BatchMode=yes <name>-vps-agent`.

**Why this order:** the Hostinger firewall goes up **first, before the OS is installed**. A fresh Ubuntu image accepts password logins until step 7, and Dokploy's admin page is open to the first visitor until step 16. With SSH limited to `<OWNER_IP>` from the start, neither is ever reachable by anyone else. The owner and a local agent still get in, because both connect from `<OWNER_IP>`.

---

## Step 4: Hostinger firewall first (layer 1)

**Who:** 👤 owner in hPanel (an agent with a Hostinger MCP connection may read the result, see [operations](operations.md#hostinger-mcp-and-hpanel)).

If you bought the VPS with an OS already installed and running, do this step **now**, before anything else, then reinstall in step 5.

- [ ] 👤 Write `<VPS_IPV4>`, `<VPS_IPV6>` and `<VPS_HOSTNAME>` into the inputs table (hPanel → VPS → Overview).
- [ ] 👤 **hPanel → VPS → Security → Firewall → Create firewall** named `<name>-fw` with exactly these rules:

| Action | Protocol | Port | Source | Why |
|---|---|---|---|---|
| Accept | TCP | 22 | `<OWNER_IP>` only | SSH for the owner and a local agent |
| Accept | TCP | 80 | any | Let's Encrypt renews certificates through it; redirects to HTTPS |
| Accept | TCP | 443 | any | panel and apps |
| Drop | any | any | any | everything else (Swarm 2377/7946/4789, Dokploy 3000, any port Docker publishes by mistake) |

- [ ] 👤 **Activate / sync the firewall on this VPS.** ⚠️ Creating rules isn't enough: a created-but-inactive firewall leaves every port Docker opens reachable from the internet. This has happened on a real server and only the outside test (step 15) caught it.

Rules for this firewall, forever:
- Never add an "Accept TCP Any port" rule. It opens every port, including Docker Swarm's management ports.
- **Port 80 stays open** even though nobody uses plain HTTP. Closing it breaks HTTPS silently after ~90 days (certificate renewal fails).
- **No rule for 3000, ever.** The Dokploy admin is created through an SSH tunnel instead (step 16).
- It sits **outside the VM**, so it also covers ports Docker opens (Docker writes its own firewall rules and bypasses UFW). That's why it comes first.
- If the group is shared with other servers, a change here changes them too.
- Its IPv6 coverage is hard to test from many networks. The host firewall (step 13) drops all new inbound IPv6 for that reason.

✅ Check: hPanel → VPS → Security → Firewall shows `<name>-fw` **active on this VPS** with exactly the four rules. (Proof from outside comes in step 15.)

**When `<OWNER_IP>` changes** (SSH hangs for owner and agent): see [operations → SSH times out](operations.md#ssh-times-out-or-is-refused). Step 23 (Tailscale) removes the dependency on a fixed IP.

---

## Step 5: Install plain Ubuntu 24.04 LTS

**Who:** 👤 owner in hPanel.

- [ ] 👤 **hPanel → VPS → OS & Panel → Operating System → plain Ubuntu 24.04 LTS** (not "Ubuntu with Dokploy", not a newer non-LTS release).
  - SSH key: add the **owner's** public key (`~/.ssh/id_ed25519.pub`). If hPanel lets you add several keys, add the agent's (`~/.ssh/<name>_vps_agent.pub`) too; otherwise it's added in step 6.
  - Root password: long and random, saved in the password manager. It's only for the browser console (your way in if SSH breaks).
- 🛑 ⚠️ An OS (re)install **erases the disk**. On a VPS that already holds data, the owner confirms the target VPS and that backups can be restored before clicking.

**Why plain 24.04 LTS:**
- Non-LTS releases get 9 months of support and **Dokploy supports only LTS releases**. 24.04 gets security updates until 2029 (2034 with free Ubuntu Pro).
- The "with Dokploy" template starts Dokploy on port 3000 at first boot, and **the first person to open `http://VPS_IP:3000` becomes the admin**. The plain image lets you harden the OS first and install Dokploy without its admin page ever facing the internet.

✅ Check: hPanel → VPS → Overview shows Ubuntu 24.04 and status running. The firewall from step 4 is still active.

---

## Step 6: First contact: verify the host key, let the agent in

**Who:** 👤 owner (console, key), 🤖 agent (fingerprint compare, first login).

- [ ] 👤 **hPanel → VPS → browser terminal / console.** At `login:` type `root`, press Enter, **wait for `Password:`**, then paste the root password. ⚠️ Pasting the password at the `login:` prompt writes it into the server's logs as a username. If that happens, change it right away with `passwd`.
- [ ] 👤 In the console, run and write the result into `<HOST_KEY_FP>` (not secret):

```bash
ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
```

- [ ] 🤖 On your computer, check that the fingerprint the network shows matches the console's. A match proves nobody is intercepting the connection. Only add it to `known_hosts` after a match:

```bash
hk=$(mktemp); ssh-keyscan -t ed25519 <VPS_IPV4> 2>/dev/null > "$hk"
ssh-keygen -lf "$hk"                          # must show <HOST_KEY_FP>; stop if not
cat "$hk" >> ~/.ssh/known_hosts; rm "$hk"     # only after a match
```

If the IP had a server before (a reinstall), remove the old entry **after** the match: `ssh-keygen -R <VPS_IPV4>`, then append as above.

- [ ] 👤 If the agent's key wasn't added in hPanel, add it with the owner's login:

```bash
ssh <name>-vps 'cat >> /root/.ssh/authorized_keys' < ~/.ssh/<name>_vps_agent.pub
```

- [ ] (optional) 👤 Lock the agent's key to `<OWNER_IP>`: on the server, put `from="<OWNER_IP>" ` (with the trailing space) at the start of the agent's line in `/root/.ssh/authorized_keys`. A stolen copy of the agent key then can't be used from anywhere else. Cost: a third place to update when `<OWNER_IP>` changes.

✅ Check, 🤖 on your computer:

```bash
ssh -o BatchMode=yes <name>-vps-agent 'hostname; lsb_release -ds; uname -r; ip -br addr; timedatectl | grep "Time zone"'
```

Expected: no password prompt, `Ubuntu 24.04.x LTS`, and an interface line with `<VPS_IPV4>`. Write that interface name (usually `eth0`) into `<PUBLIC_IF>`.

`Permission denied (publickey)` → the key isn't loaded into the SSH agent (step 3 table) or wasn't added to `authorized_keys`.

---

## Step 7: Lock down SSH

**Who:** 🤖 agent. **Why:** password logins are what bots attack all day. With key-only login there's nothing to guess.

sshd keeps the **first** value it reads for each setting. Ubuntu's cloud image ships `/etc/ssh/sshd_config.d/50-cloud-init.conf` with `PasswordAuthentication yes`, so the hardening file is named `01-…` to be read first. **Never edit `50-cloud-init.conf`**; cloud-init may rewrite it.

- [ ] 🤖 On the server, write [`templates/sshd-01-hardening.conf`](../templates/sshd-01-hardening.conf) to `/etc/ssh/sshd_config.d/01-hardening.conf`.

| Setting | Effect |
|---|---|
| `PermitRootLogin prohibit-password` | root can log in with a key, never with a password |
| `PasswordAuthentication no`, `KbdInteractiveAuthentication no`, `AuthenticationMethods publickey` | keys are the only way in |
| `MaxAuthTries 3`, `LoginGraceTime 20`, `MaxStartups 10:30:60` | limits guessing and half-open connection floods |
| `X11Forwarding no`, `AllowAgentForwarding no`, `PermitTunnel no` | turns off features this server doesn't use |
| `AllowTcpForwarding local` | allows `ssh -L` tunnels (Dokploy admin setup, break-glass), blocks reverse tunnels |
| `ClientAliveInterval 300`, `ClientAliveCountMax 2` | drops dead sessions after ~10 min |

- [ ] 🤖 Apply on the server (existing sessions survive a restart). Keep the current session open:

```bash
sshd -t                      # syntax check; never restart if this prints anything
systemctl restart ssh
sshd -T | grep -E "^(permitrootlogin|passwordauthentication|kbdinteractiveauthentication|authenticationmethods|maxauthtries) "
```

✅ Expected from `sshd -T`: `permitrootlogin without-password` (newer OpenSSH may print `prohibit-password`), `passwordauthentication no`, `kbdinteractiveauthentication no`, `authenticationmethods publickey`, `maxauthtries 3`.

✅ A **new** login works before anything else is closed: agent runs `ssh -o BatchMode=yes -S none <name>-vps-agent 'echo ok'` (`-S none` so a reused connection can't hide a failure); owner tries `ssh <name>-vps` from a second terminal.

✅ A password attempt is refused **before** a password is asked, on your computer:

```bash
ssh -o PubkeyAuthentication=no -o PreferredAuthentications=password root@<VPS_IPV4>
# expected: root@<VPS_IPV4>: Permission denied (publickey).
```

⚠️ If the new login fails: don't close the existing session. Run `rm /etc/ssh/sshd_config.d/01-hardening.conf && systemctl restart ssh` in it (or in the browser console), then find the cause.

Next: [Phase 3: Harden the OS](phase-3-harden.md).
