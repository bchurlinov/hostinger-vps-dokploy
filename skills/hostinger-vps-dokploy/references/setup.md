# Server setup

Follow steps 1–22 in order for a fresh single-node VPS. Step 23 is optional. If the VPS already serves traffic, inventory listeners, containers, forwarding, DNS, backups, and access paths before changing anything. Use [Operations](operations.md) for live changes.

**Access sequence:** provider firewall → verified SSH and recovery access → OS firewall → Docker → test both layers → private Dokploy setup → HTTPS → backups and restore checks. Keep hPanel console access throughout.

### 1. Secure the Hostinger account

Enable MFA, save recovery codes, and confirm access to the owner account. If a VPS already exists, identify it and confirm you can reach its console. If the account has no VPS, verify the account setup before moving to step 2.

### 2. Record the inputs

If you don't have a VPS yet, have the owner select and provision one in hPanel. If provisioning requires choosing an image, select plain Ubuntu 24.04 LTS. If the wizard supports key enrollment and the owner already has a dedicated operator key, enroll its public key. Otherwise, prepare the keys in step 3 and enroll them in step 6. Confirm that the owner can open the provider console. Complete the firewall step before the first public SSH login or any app setup.

Record the VPS name and ID, public IPv4 and any IPv6, public interface, OS image, operator source IPs or CIDRs, SSH usernames and aliases, panel and app domains, ACME contact, Docker and Dokploy versions, and maintenance timezone. Record the backup region, bucket and prefix, retention, and where recovery credentials live. Save only identifiers and references to secrets in the operator notes.

Use placeholders such as `VPS_IP`, `SSH_ALIAS`, and `panel.example.com` in plans. Replace them with the intended values before executing commands. Check which system runs SSH. Its source address can differ from your browser or laptop.

### 3. Create SSH keys

Generate a passphrase-protected Ed25519 key for the operator and a separate, revocable key if an agent needs access. Assign explicit identities in local SSH config with `IdentitiesOnly yes`. Share public keys only. Test independent operator access in step 6 after the firewall is active and the keys are enrolled.

For example, generate an operator key with `ssh-keygen -t ed25519 -f ~/.ssh/hostinger-vps-operator -C hostinger-vps-operator`. Choose an unused file name. Enroll the corresponding `.pub` file only, using the console or an existing verified login.

### 4. Apply the Hostinger firewall first

In hPanel → VPS → Security → Firewall, create and activate a group on the intended VPS. Allow TCP 22 from the operator's approved source CIDR only. Keep TCP 3000, Docker and Swarm ports, database ports, and dashboard ports closed. Permit TCP 80/443 where public web ingress or ACME requires it. Review IPv6 explicitly and allow required network control traffic where applicable. Verify the active rules and assignment. See [Hostinger's managed firewall guide](https://www.hostinger.com/support/8172641-how-to-use-a-managed-vps-firewall-at-hostinger/).

### 5. Install Ubuntu

For a fresh VPS, confirm plain Ubuntu 24.04 LTS is installed or select it in hPanel and enroll the operator key with the image if supported. If the fresh VPS already has the correct image, verify it and mark this step complete without reinstalling. The owner carries out any reinstall after confirming that it erases the target disk and that the required backups can be recovered. Keep the provider firewall active during installation or reinstallation.

### 6. Verify the host key and enroll identities

From the provider console, get the server's Ed25519 fingerprint with `ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub`. Compare it with the SSH client's prompt before trusting it. For a rebuilt server, verify the new fingerprint before replacing the old known-host entry. Create a named administrative user, verify sudo and key login, then add any separately authorized agent public key. Verify a second login for each identity.

### 7. Lock down SSH

Back up the active SSH configuration and inspect include order, cloud-init overrides, and any `Match` rules. Set `PubkeyAuthentication yes`, `PasswordAuthentication no`, `KbdInteractiveAuthentication no`, and `PermitRootLogin no` after named administrative access works. If the existing platform requires a root key, document the dependency and choose a key-only exception only after confirming it. Keep local forwarding available to authorized operators who need the panel tunnel.

Run `sudo sshd -t` and verify the effective settings with `sudo sshd -T`, or `sshd -T -C …` for connection-specific rules. Stage a timed rollback as in [Operations](operations.md#ssh-and-firewall-changes). Reload the actual SSH service, check a fresh key login and sudo, and test that password authentication is refused. Cancel the rollback after verification.

### 8. Patch, set the clock, and reboot

Run `sudo apt update` and review the changes proposed by `sudo apt upgrade`. Set the host timezone with `sudo timedatectl set-timezone UTC` if it suits the deployment and confirm network time is synchronized with `timedatectl`. Reboot if required during a maintenance window. Confirm SSH, sudo, clock sync, and failed units after the reboot.

### 9. Configure fail2ban

Enable the `sshd` jail in a local file under `/etc/fail2ban/jail.d/`. Check the installed filter, log backend, and firewall action before overriding defaults. A starting policy is five failures within ten minutes and a one-hour ban. Put trusted sources in `ignoreip` only where needed and keep that list aligned with your access path. Test with `sudo fail2ban-client -t`, confirm the live jail with `sudo fail2ban-client status sshd`, and use `fail2ban-regex` against the active log source to verify that the filter matches actual SSH failures.

### 10. Enable unattended security updates

Enable Ubuntu security updates with `unattended-upgrades`. Confirm allowed origins, the apt timers, and the maintenance window. Choose a deliberate reboot policy and test with `sudo unattended-upgrade --dry-run`. Audit what package upgrades can restart on this host. Schedule container runtime restarts when a service interruption is acceptable.

### 11. Size swap

Check RAM, current swap, disk space, filesystem support, and the workload's peak memory demand. If swap is warranted, create it with restrictive permissions, persist it, and verify `swapon --show` after reboot. Treat recurring swapping as a sizing or workload problem.

On a filesystem that supports swap files, create a new, non-sparse file with mode `0600`; use `mkswap` and `swapon` on that file only after checking its path. For a file at `/swapfile`, the persistent `/etc/fstab` entry is `/swapfile none swap sw 0 0`. Check for an existing entry before adding it.

### 12. Add kernel hardening

Review Ubuntu defaults and workload compatibility before adding a dedicated `/etc/sysctl.d/` drop-in. Cover ICMP redirects and source routing, TCP SYN cookies and time-wait handling, broadcast echo and bogus ICMP error responses, kernel pointer and log exposure, unprivileged BPF and JIT hardening, privileged process dumps, and symlink, hardlink, FIFO, or regular-file protections. Consider kexec policy separately because enabling its disable switch may require a reboot to undo. Preserve Docker's forwarding requirements and essential IPv6 control traffic. Apply reviewed settings, read them back individually, and recheck connectivity and containers.

For a baseline check, run `sysctl net.ipv4.conf.all.accept_redirects net.ipv4.tcp_syncookies kernel.kptr_restrict fs.protected_symlinks`. The corresponding values in the source playbook were `0`, `1`, `2`, and `1`. Inspect per-interface settings and version-specific controls before assuming one global setting covers the host.

### 13. Add the host firewall

Use an independent nftables table. Keep Docker, Tailscale, and fail2ban rules intact. Never reload a rules file containing a global `flush ruleset` on the running host. Restrict new public SSH to the approved source. Keep public web ingress on TCP 80/443 when required, and allow established traffic, loopback, and necessary ICMP/ICMPv6. Include a check before Docker's destination NAT so a published container port cannot escape an input-only policy. Check the public interface from both routing tables and account for every public interface.

This template is for a single public interface, a single operator IPv4 source, and public HTTP/HTTPS. Replace `eth0` and the documentation-only address. Determine whether the interface uses static addressing, DHCPv4, DHCPv6, or SLAAC before applying it. For DHCP, add the required inbound reply rules before the final drop (UDP source 67 to destination 68 for IPv4, source 547 to destination 546 for IPv6), scoped to the family, interface, and known DHCP server where feasible. Add any narrowly scoped IPv6 SSH rules. The table must coexist with the host's existing input and forwarding policies.

```nft
table inet vps_public_ingress {
    chain before_dnat {
        type filter hook prerouting priority -110; policy accept;
        iifname != "eth0" accept
        ct state established,related accept
        ct state invalid drop
        meta l4proto { icmp, ipv6-icmp } accept
        ip saddr 198.51.100.24/32 tcp dport 22 accept
        tcp dport { 80, 443 } accept
        counter drop
    }
}
```

For a first application, ensure that table name is unused. Run `sudo nft -c -f FILE` first, and schedule removal of the new table if verification fails. Apply with `sudo nft -f FILE` and test fresh SSH. For edits, save the current table and use a transaction that replaces only that table. Arrange persistence with a dedicated systemd unit or a compatible system configuration without a global flush during reload. Reboot in a maintenance window and recheck both layers.

### 14. Install Docker from the official repository

Use the [Docker Ubuntu installation guide](https://docs.docker.com/engine/install/ubuntu/) and select a Docker version compatible with your Dokploy release. Inspect that release's installer for Docker version assumptions before installing Docker. Use a repository-specific signing key and verify it against a trusted Docker source. Record installed package versions and any package holds, and track security updates for held packages. Verify the server version, logging and security options, host firewall, and container DNS and networking. Set bounded log rotation if needed and preserve Docker's own firewall management and Swarm support. Treat Docker socket and group access as privileged. See [Docker packet filtering](https://docs.docker.com/engine/network/packet-filtering-firewalls/).

### 15. Verify both firewall layers externally

From the authorized network, verify a fresh SSH connection using `ssh -S none SSH_ALIAS` so an existing multiplexed session cannot mask a failed connection. From an independent source, verify SSH is blocked and only intended web ports are reachable. Check IPv4 and IPv6 if assigned. Verify that TCP 3000, Docker and Swarm listeners, and database ports are unreachable externally. Inspect the active hPanel rules and host drop counters independently.

A closed, unused port does not prove that a firewall blocked traffic. For a layer-specific test, use a temporary benign listener or published container on a disposable VPS or in an approved maintenance test, restricted to the test client's address. Verify the other layer still blocks it, then remove the listener and temporary changes. Keep the panel protected throughout. Repeat exposure checks after Dokploy is installed.

### 16. Install Dokploy and create the first admin privately

Verify the intended release and open the matching [Dokploy installation instructions](https://docs.dokploy.com/docs/core/installation). Download and review the release installer before running it with privileges. Record its checksum and verify a publisher checksum if available. Confirm the Docker and Swarm assumptions, advertised address, ports, and destinations. Keep public access to 3000 blocked by both layers. Run the reviewed installer on the confirmed host and keep any printed Swarm join tokens out of shared output. Rotate a join token if it was exposed. Check the Dokploy and database services, Traefik, and permissions on Dokploy data directories.

From an authorized client, replace `SSH_ALIAS` and open a local-only tunnel:

```bash
ssh -N -o ExitOnForwardFailure=yes -L 127.0.0.1:3300:127.0.0.1:3000 SSH_ALIAS
```

The owner opens `http://127.0.0.1:3300`, creates the initial admin, enables MFA where supported, and stores recovery codes. Close the tunnel when finished. Keep panel membership limited to trusted operators.

### 17. Set the panel domain and close the direct panel port

Set the panel's DNS record to the target VPS. Publish AAAA only after IPv6 firewalls and routing have been verified. Configure the domain and certificate in Dokploy Web Server settings. Verify DNS, a trusted HTTPS certificate, login, renewal configuration, and HTTP redirection where expected. From the panel domain, use **Disable Port 3000** and record the recovery instructions. Verify the direct port is unpublished and unreachable externally. Leave the Traefik dashboard unpublished. Use supported Dokploy settings for proxy changes. Review cleanup and image retention together so rollback images remain retrievable. See [Web Server settings](https://docs.dokploy.com/docs/core/web-server).

### 18. Create a provider snapshot

Have the owner check the current snapshot and provider retention before creating or replacing one. Record the time, contents, and restore consequences. Preserve an independent backup for recovery if the host or account is lost.

### 19. Set up S3 backups

Create a private S3-compatible destination with encryption, scoped credentials, retention, and access monitoring. For AWS S3, enable Block Public Access, add versioning and lifecycle retention as appropriate, and scope access to the backup bucket and prefix. If restricting the credentials by source IP, include the replacement-server workflow in the recovery notes. Test the destination in Dokploy, set the schedule and retention under Web Server → Backups, and run an initial backup. Check the backup result, object timestamp, and whether encryption material was included as intended. Verify separate backups for application data and volumes and confirm the provider backup status. See [Backups and recovery](operations.md#backups-and-recovery).

### 20. Preserve the encryption material

Determine how this Dokploy release stores its encryption or authentication material and what its backups include. If the version uses `BETTER_AUTH_SECRET` or a separate encryption key, confirm what the restore needs. Store the required material securely apart from the archive unless your documented recovery design uses encrypted, access-controlled key inclusion. Record the location and verify successful decryption during a restore drill.

### 21. Set alerts and uptime monitoring

Monitor external app health, TLS expiry, disk, memory, and backup age. Route alerts to a real operator and test delivery. Use health endpoints that expose minimal information.

### 22. Run final checks and document access

Verify fresh SSH and sudo, effective firewalls, reboot persistence, container health, TLS, backup completion, and alert delivery. Record intended public ports, versions, recovery steps, and key owners. Remove temporary keys, listeners, and admin access you no longer need. See the [health and configuration checks](operations.md#health-and-configuration-checks).

### 23. Optionally move SSH onto Tailscale

Set a restrictive [tailnet access policy](https://tailscale.com/docs/features/access-control). Install Tailscale on the VPS and approved operator devices using the [official instructions](https://tailscale.com/docs/install/linux). For conventional OpenSSH, keep existing SSH key checks and allow port 22 over the tailnet interface only for authorized devices. If you choose Tailscale SSH instead, configure its separate user and destination rules and verify the login mode.

While the old access path is still available, verify new connections, sudo, and the panel tunnel using the tailnet address or DNS name. Update client aliases. Remove the public SSH rule from the host and Hostinger firewalls in stages, confirming a fresh tailnet login after each change. From outside the tailnet, verify that public TCP 22 is unreachable on each address family. Document provider console recovery and retest after reboot.
