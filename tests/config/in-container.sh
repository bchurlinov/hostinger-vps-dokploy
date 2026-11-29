#!/usr/bin/env bash
# Runs inside a throwaway ubuntu:24.04 container started by tests/config/run.sh.
# Mounted read-only: /skill (the skill folder), /filled (templates with fixture values filled in).
# Every check prints PASS / FAIL / SKIP / WARN; the exit code is the number of FAILs.
set -u
fails=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1: $2"; fails=$((fails + 1)); }
skip() { echo "SKIP $1: $2"; }
warn() { echo "WARN $1"; }

export DEBIAN_FRONTEND=noninteractive
if ! { apt-get update -qq && apt-get install -y -qq --no-install-recommends \
    openssh-server openssh-client fail2ban python3-systemd nftables systemd perl \
    unattended-upgrades ca-certificates curl gnupg; } >/tmp/apt.log 2>&1; then
  echo "FAIL setup: apt-get install failed (needs internet)"; tail -5 /tmp/apt.log; exit 1
fi

# ---------- SSH (phase 2, step 7) ----------
mkdir -p /run/sshd; ssh-keygen -A >/dev/null 2>&1
# Simulate Ubuntu's cloud image, which turns password login ON in 50-cloud-init.conf.
printf 'PasswordAuthentication yes\nKbdInteractiveAuthentication yes\n' > /etc/ssh/sshd_config.d/50-cloud-init.conf
cp /filled/sshd-01-hardening.conf /etc/ssh/sshd_config.d/01-hardening.conf
if out=$(sshd -t 2>&1); then pass "sshd: syntax check (sshd -t)"; else fail "sshd: syntax check" "$out"; fi
T=$(sshd -T 2>/dev/null)
for want in "permitrootlogin (without-password|prohibit-password)" "passwordauthentication no" \
            "kbdinteractiveauthentication no" "authenticationmethods publickey" "maxauthtries 3" \
            "allowtcpforwarding local" "x11forwarding no" "allowagentforwarding no"; do
  if grep -qxE "$want" <<<"$T"; then pass "sshd: effective '$want' (beats 50-cloud-init.conf)"
  else fail "sshd: effective '$want'" "got: $(grep -iE "^${want%% *} " <<<"$T")"; fi
done

# ---------- fail2ban (phase 3, step 9) ----------
cp /filled/fail2ban-jail.local /etc/fail2ban/jail.d/myproj.local
if out=$(fail2ban-client -t 2>&1) && grep -q "OK: configuration test is successful" <<<"$out"; then
  pass "fail2ban: configuration test"
else fail "fail2ban: configuration test" "$(tail -3 <<<"$out")"; fi
D=$(fail2ban-client -d 2>/dev/null)
grep -q "203.0.113.7" <<<"$D" && pass "fail2ban: owner IP in ignoreip" || fail "fail2ban: owner IP in ignoreip" "not in dump"
# aggressive mode = normal + ddos patterns; "Did not receive identification string" only appears with ddos/aggressive
if grep -q "Did not receive identification string" <<<"$D"; then pass "fail2ban: sshd jail in aggressive mode (scanner patterns active)"
else fail "fail2ban: aggressive mode" "ddos/aggressive patterns not active"; fi
grep -q "nftables" <<<"$D" && pass "fail2ban: bans go to nftables" || fail "fail2ban: banaction" "nftables not in dump"

# ---------- automatic updates (phase 3, step 10) ----------
cp /filled/apt-20auto-upgrades /etc/apt/apt.conf.d/20auto-upgrades
cp /filled/apt-52unattended-upgrades-local /etc/apt/apt.conf.d/52unattended-upgrades-myproj
A=$(apt-config dump 2>&1)
for want in 'APT::Periodic::Update-Package-Lists "1";' 'APT::Periodic::Unattended-Upgrade "1";' \
            'Unattended-Upgrade::Automatic-Reboot "true";' 'Unattended-Upgrade::Automatic-Reboot-Time "02:30";' \
            'Unattended-Upgrade::Remove-Unused-Kernel-Packages "true";'; do
  grep -qF "$want" <<<"$A" && pass "apt: $want" || fail "apt: $want" "not in apt-config dump"
done
grep -A3 "Unattended-Upgrade::Allowed-Origins" <<<"$A" | grep -q -- "-security" \
  && pass "apt: allowed origins include the security pocket" || fail "apt: allowed origins" "no -security origin"
if out=$(unattended-upgrade --dry-run 2>&1); then pass "apt: unattended-upgrade --dry-run runs"
else fail "apt: unattended-upgrade --dry-run" "$(tail -2 <<<"$out")"; fi
cal=$(sed -n 's/^OnCalendar=\(..*\)$/\1/p' /filled/apt-daily-upgrade-override.conf)
if [ "$cal" = "*-*-* 01:30" ] && systemd-analyze calendar "$cal" >/dev/null 2>&1; then
  pass "apt: update timer OnCalendar '$cal' is valid"; else fail "apt: update timer" "OnCalendar='$cal'"; fi
grep -q '^OnCalendar=$' /filled/apt-daily-upgrade-override.conf \
  && pass "apt: timer override resets the default OnCalendar first" || fail "apt: timer override" "missing empty OnCalendar= reset"

# ---------- swap and kernel (phase 3, steps 11–12) ----------
# Containers share the host's kernel. Docker Desktop's kernel isn't Ubuntu's and lacks some keys a VPS has,
# so a missing key is a FAIL only on an Ubuntu kernel (e.g. GitHub's runners) and a WARN elsewhere.
kernel=$(uname -r)
ubuntu_kernel=0; [[ "$kernel" =~ -(generic|azure|aws|gcp|kvm|oracle|virtual)$ ]] && ubuntu_kernel=1
bad=0; n=0; missing=()
while IFS= read -r line; do
  case "$line" in ''|\#*) continue ;; esac
  if ! [[ "$line" =~ ^[a-z0-9_.]+\ =\ [0-9]+$ ]]; then fail "sysctl: line format" "'$line'"; bad=1; continue; fi
  key=${line%% =*}; n=$((n + 1))
  [ -e "/proc/sys/${key//.//}" ] || missing+=("$key")
done < <(cat /filled/sysctl-99-hardening.conf /filled/sysctl-99-redis.conf)
if [ "${#missing[@]}" -gt 0 ]; then
  if [ "$ubuntu_kernel" = 1 ]; then fail "sysctl: keys exist" "not in Ubuntu kernel $kernel: ${missing[*]}"; bad=1
  else warn "sysctl: kernel $kernel is not Ubuntu's; it lacks ${missing[*]} (present on Ubuntu VPS kernels; checked in CI)"; fi
fi
[ "$bad" = 0 ] && pass "sysctl: all $n lines are well-formed; $((n - ${#missing[@]})) keys exist in this kernel"
grep -q 'vm.swappiness = 10' /skill/references/phase-3-harden.md && [ -e /proc/sys/vm/swappiness ] \
  && pass "sysctl: vm.swappiness exists" || fail "sysctl: vm.swappiness" "missing"

# ---------- host firewall (phase 3, step 13) ----------
mkdir -p /etc/myproj
cp /filled/firewall.nft /etc/myproj/firewall.nft
cp /filled/host-firewall.service /etc/systemd/system/myproj-firewall.service
if out=$(nft -c -f /etc/myproj/firewall.nft 2>&1); then pass "nft: syntax check (nft -c)"; else fail "nft: syntax check" "$out"; fi
if nft -f /etc/myproj/firewall.nft 2>/dev/null && nft -f /etc/myproj/firewall.nft 2>/dev/null; then
  pass "nft: loading twice replaces the table (reload is atomic)"; else fail "nft: reload" "second load failed"; fi
R=$(nft list table inet myproj 2>/dev/null)
grep -q "hook input priority filter - 10" <<<"$R" && pass "nft: input chain present" || fail "nft: input chain" "missing"
grep -q "hook forward priority filter - 10" <<<"$R" && pass "nft: forward chain present" || fail "nft: forward chain" "missing"
grep -q 'ct original proto-dst { 80, 443 }' <<<"$R" && pass "nft: forward matches the ORIGINAL port (before Docker DNAT)" || fail "nft: forward rule" "no ct original proto-dst { 80, 443 }"
grep -q 'tcp dport { 22, 80, 443 } accept' <<<"$R" && pass "nft: input allows 22, 80, 443" || fail "nft: input rule" "no tcp dport { 22, 80, 443 }"
grep -q 'iifname != "eth0" accept' <<<"$R" && pass "nft: only the public interface is filtered" || fail "nft: interface" "no iifname != eth0"
nft delete table inet myproj
nft -f /etc/myproj/firewall.nft 2>/dev/null && pass "nft: loads again after the safety net deleted the table" || fail "nft: load after delete" "failed"
sed -e 's/^\( *\)# \(meta nfproto ipv4 udp dport 41641 accept\)/\1\2/' -e 's/^\( *\)# \(meta nfproto ipv4 udp sport 67 udp dport 68 accept\)/\1\2/' \
    /etc/myproj/firewall.nft > /tmp/fw-optional.nft
if [ "$(grep -c '^ *meta nfproto ipv4 udp' /tmp/fw-optional.nft)" = 2 ] && nft -c -f /tmp/fw-optional.nft 2>/dev/null; then
  pass "nft: optional DHCP and Tailscale lines are valid when uncommented"; else fail "nft: optional lines" "don't compile"; fi
sed 's/tcp dport { 22, 80, 443 }/tcp dport { 80, 443 }/' /etc/myproj/firewall.nft > /tmp/fw-tailscale.nft
nft -c -f /tmp/fw-tailscale.nft 2>/dev/null && pass "nft: step 23 variant (port 22 closed) is valid" || fail "nft: step 23 variant" "doesn't compile"
if out=$(systemd-analyze verify /etc/systemd/system/myproj-firewall.service 2>&1); then pass "systemd: firewall unit verifies"
else fail "systemd: firewall unit" "$out"; fi
grep -q '^WantedBy=sysinit.target' /etc/systemd/system/myproj-firewall.service && grep -q '^Before=.*docker.service fail2ban.service' /etc/systemd/system/myproj-firewall.service \
  && pass "systemd: firewall loads at boot before Docker and fail2ban" || fail "systemd: unit ordering" "WantedBy/Before wrong"

# ---------- needrestart (phase 4, step 14) ----------
if perl -c /filled/needrestart.conf >/dev/null 2>&1 && \
   perl -e 'our %nrconf; do "/filled/needrestart.conf"; die $@ if $@; exit((keys %{$nrconf{override_rc}}) == 2 ? 0 : 1)'; then
  pass "needrestart: config parses and excludes docker + containerd"; else fail "needrestart: config" "perl parse or keys wrong"; fi

# ---------- SSH client config (phase 1, step 3) ----------
mkdir -p /root/.ssh; touch /root/.ssh/id_ed25519 /root/.ssh/myproj_vps_agent
if out=$(ssh -G -F /filled/ssh-config myproj-vps-agent 2>&1); then
  ok=1
  for want in "hostname 198.51.100.10" "user root" "identitiesonly yes"; do grep -qx "$want" <<<"$out" || { ok=0; fail "ssh client config: $want" "missing"; }; done
  grep -q "^identityfile .*myproj_vps_agent$" <<<"$out" || { ok=0; fail "ssh client config: agent key" "wrong identityfile"; }
  [ "$ok" = 1 ] && pass "ssh client config: agent alias resolves (and UseKeychain is ignored on Linux)"
else fail "ssh client config" "$out"; fi

# ---------- online: Docker repo, Tailscale repo, Dokploy installer ----------
if [ "${OFFLINE:-0}" = 1 ]; then
  skip "docker repo" "OFFLINE=1"; skip "tailscale repo" "OFFLINE=1"; skip "dokploy installer" "OFFLINE=1"
else
  install -m 0755 -d /etc/apt/keyrings
  if curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc; then
    fp=$(gpg --show-keys --with-colons /etc/apt/keyrings/docker.asc 2>/dev/null | awk -F: '/^fpr:/{print $10; exit}')
    if [ "$fp" = "9DC858229FC7DD38854AE2D88D81803C0EBFCD88" ] && grep -q "9DC8 5822 9FC7 DD38 854A  E2D8 8D81 803C 0EBF CD88" /skill/references/phase-4-dokploy.md; then
      pass "docker repo: signing key fingerprint matches the one in step 14"; else fail "docker repo: fingerprint" "got $fp"; fi
    cp /filled/docker.sources /etc/apt/sources.list.d/docker.sources
    chmod a+r /etc/apt/keyrings/docker.asc
    if apt-get update -qq >/dev/null 2>&1; then pass "docker repo: docker.sources works with apt"; else fail "docker repo" "apt-get update failed"; fi
    if apt-cache madison docker-ce 2>/dev/null | grep -q ' 5:28\.5\.'; then
      pass "docker repo: a 28.5.x docker-ce exists ($(apt-cache madison docker-ce | grep ' 5:28\.5\.' | head -1 | awk -F'|' '{gsub(/ /,"",$2); print $2}'))"
    else fail "docker repo: 28.5.x" "no 5:28.5.* docker-ce in the repo"; fi
  else fail "docker repo" "could not download the signing key"; fi

  for u in https://pkgs.tailscale.com/stable/ubuntu/noble.noarmor.gpg https://pkgs.tailscale.com/stable/ubuntu/noble.tailscale-keyring.list; do
    curl -fsI "$u" >/dev/null 2>&1 && pass "tailscale repo: $(basename "$u") reachable" || fail "tailscale repo" "$u not reachable"
  done

  tag=$(curl -fsSL https://api.github.com/repos/Dokploy/dokploy/releases/latest 2>/dev/null | sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' | head -1)
  if [ -n "$tag" ] && curl -fsSL "https://github.com/Dokploy/dokploy/releases/download/$tag/install.sh" -o /tmp/dokploy-install.sh 2>/dev/null; then
    pass "dokploy installer: release asset URL pattern works (latest: $tag)"
    grep -q 'DOKPLOY_VERSION' /tmp/dokploy-install.sh && pass "dokploy installer: honours DOKPLOY_VERSION (pinning works)" || fail "dokploy installer" "no DOKPLOY_VERSION in $tag installer"
    grep -qE '(^|[^a-z])update\)?' /tmp/dokploy-install.sh && pass "dokploy installer: has an update path" || warn "dokploy installer: no 'update' path found in $tag; re-check operations.md"
    if grep -qE '28\.5' /tmp/dokploy-install.sh; then pass "dokploy installer: $tag still expects Docker 28.5"
    else warn "dokploy installer: $tag does not mention Docker 28.5; re-check step 14 ($(grep -oE '(docker[^ ]*|VERSION=)[^ ]*2[0-9]\.[0-9]+' /tmp/dokploy-install.sh | head -2 | tr '\n' ' '))"; fi
  else warn "dokploy installer: could not fetch the latest release (GitHub API rate limit?)"; fi
fi

exit "$fails"
