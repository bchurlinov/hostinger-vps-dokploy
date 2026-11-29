#!/usr/bin/env bash
# One-shot, read-only health check of a server built with this skill.
# Run it from a machine whose IP (or tailnet identity) is allowed to SSH in, e.g. the owner's computer.
#
# Usage: bash scripts/health-check.sh <ssh-alias> <name> <vps-ipv4> <panel-domain> [app-health-url]
# Example: bash scripts/health-check.sh myproj-vps-agent myproj 198.51.100.10 panel.example.com https://api.example.com/health
#
# Expected output is printed next to each section. It changes nothing on the server.
set -u

if [ "$#" -lt 4 ]; then
  echo "Usage: bash scripts/health-check.sh <ssh-alias> <name> <vps-ipv4> <panel-domain> [app-health-url]" >&2
  exit 2
fi

ALIAS="$1"; NAME="$2"; VPS_IPV4="$3"; PANEL_DOMAIN="$4"; APP_HEALTH_URL="${5:-}"

echo "##### On the server ($ALIAS)"
ssh -o BatchMode=yes "$ALIAS" "NAME='$NAME' bash -s" <<'EOF'
echo "== sshd (expect: permitrootlogin without-password|prohibit-password, passwordauthentication no, kbdinteractiveauthentication no, authenticationmethods publickey, maxauthtries 3)"
sshd -T | grep -E "^(permitrootlogin|passwordauthentication|kbdinteractiveauthentication|authenticationmethods|maxauthtries) "
echo "== fail2ban, host firewall, docker (expect: active active active)"
systemctl is-active fail2ban "${NAME}-firewall" docker | tr '\n' ' '; echo
echo "== stock nftables.service (expect: masked)"
systemctl is-enabled nftables 2>&1
echo "== fail2ban sshd jail"
fail2ban-client status sshd | grep -E "Currently (failed|banned)"
echo "== update timers (expect: apt-daily-upgrade at <UPDATE_TIME_UTC>)"
systemctl list-timers "apt-daily*" --no-pager | head -4
echo "== swap (expect: /swapfile listed)"
swapon --show
echo "== kernel (expect: 2 1 1)"
sysctl -n kernel.kptr_restrict kernel.unprivileged_bpf_disabled kernel.kexec_load_disabled | tr '\n' ' '; echo
echo "== docker version and holds (expect: the pinned version; docker-ce docker-ce-cli docker-ce-rootless-extras held)"
docker version --format "{{.Server.Version}}"; apt-mark showhold
echo "== swarm services (expect: every service N/N)"
docker service ls --format "{{.Name}} {{.Replicas}} {{.Image}}"
echo "== Dokploy direct port (expect: 3000 closed)"
ss -tlnH | grep ":3000 " || echo "3000 closed"
echo "== newest Dokploy backup log folder (expect: a recent date)"
b=$(ls -td /etc/dokploy/logs/backup-*/ 2>/dev/null | head -1); echo "${b:-no backup logs yet}"
echo "== clock synchronised (expect: yes)"
timedatectl show -p NTPSynchronized --value
echo "== tailscale (only after the optional step: the server's tailnet line)"
if command -v tailscale >/dev/null 2>&1; then tailscale status --self | head -1; else echo "tailscale not installed"; fi
echo "== disk (expect: under 70%), memory, failed units (expect: 0)"
df -h / | tail -1; free -h | head -2; systemctl --failed --no-legend | wc -l
EOF

echo
echo "##### From outside (this machine)"
if command -v nmap >/dev/null 2>&1; then
  echo "== ports (expect: 22 open, or filtered after the Tailscale step; 80 and 443 open; everything else filtered)"
  nmap -Pn -p 22,80,443,2377,3000,4789,7946,8080,8081 --max-retries 1 "$VPS_IPV4"
else
  echo "== nmap not installed (macOS: brew install nmap; Debian/Ubuntu: sudo apt install nmap); port check skipped"
fi
echo "== panel (expect: HTTP/2 200 or a redirect to the login page)"
curl -sI "https://$PANEL_DOMAIN" | head -1
if [ -n "$APP_HEALTH_URL" ]; then
  echo "== app health (expect: 200)"
  curl -s -o /dev/null -w "%{http_code}\n" "$APP_HEALTH_URL"
fi
