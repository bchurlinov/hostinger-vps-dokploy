#!/usr/bin/env bash
# Config tests for the hostinger-vps-dokploy skill. Nothing here touches a real server.
#
# Usage:   bash tests/config/run.sh
# Needs:   Docker (running), python3, jq. Internet for image pulls and apt.
#          OFFLINE=1 skips the checks that query the Docker/Tailscale repos and GitHub.
# Output:  one PASS / FAIL / SKIP / WARN line per check, then a summary. Exit code 0 only if nothing failed.
set -uo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/../.." && pwd)
SKILL="$REPO/skills/hostinger-vps-dokploy"
WORK=$(mktemp -d)
NET="hvd-test-$$"
cleanup() {
  docker rm -f "hvd-fw-$$" >/dev/null 2>&1
  docker network rm "$NET" >/dev/null 2>&1
  rm -rf "$WORK"
}
trap cleanup EXIT

fails=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1: $2"; fails=$((fails + 1)); }

for tool in docker python3 jq; do
  command -v "$tool" >/dev/null 2>&1 || { echo "Missing $tool. Install it and re-run."; exit 2; }
done
docker info >/dev/null 2>&1 || { echo "Docker is installed but not running. Start it and re-run."; exit 2; }

echo "== 1. Docs lint"
python3 "$HERE/lint_docs.py" "$REPO" || fails=$((fails + $?))
python3 "$HERE/lint_docs.py" --selftest || fails=$((fails + 1))

echo "== 2. Templates with fixture values"
bash "$HERE/fill.sh" "$REPO/tests/fixtures/values.env" "$SKILL/templates" "$WORK/filled"
if awk '{ l=$0; sub(/^[ \t]+/, "", l); if (l ~ /^(#|\/\/)/) next
          if (match(l, /<[A-Za-z_][A-Za-z0-9_]*>/)) { print "  " FILENAME ":" FNR ": " $0; bad=1 } }
        END { exit bad }' "$WORK"/filled/*; then
  pass "templates: every placeholder outside comments has a fixture value"
else fail "templates: unfilled placeholders" "see lines above"; fi

for f in "$WORK"/filled/*.json; do
  jq -e . "$f" >/dev/null 2>&1 && pass "json: $(basename "$f") parses" || fail "json: $(basename "$f")" "invalid JSON"
done
jq -e '(.Test | length == 4 and .[0] == "CMD") and .Interval >= 1000000000 and .Timeout >= 1000000000 and .StartPeriod >= 1000000000 and .Retries >= 1' \
  "$WORK/filled/swarm-healthcheck.json" >/dev/null && pass "swarm: health check is a 4-item CMD list with nanosecond durations" || fail "swarm: health check" "shape"
for f in swarm-update-web swarm-rollback-web; do
  jq -e '.Order == "start-first" and .Parallelism == 1' "$WORK/filled/$f.json" >/dev/null && pass "swarm: $f is start-first" || fail "swarm: $f" "not start-first"
done
for f in swarm-update-worker swarm-rollback-worker; do
  jq -e '.Order == "stop-first" and .Parallelism == 1' "$WORK/filled/$f.json" >/dev/null && pass "swarm: $f is stop-first" || fail "swarm: $f" "not stop-first"
done
jq -e '[.Statement[] | select(.Effect == "Allow") | .Condition.IpAddress["aws:SourceIp"] | length == 2] | all and length == 2' \
  "$WORK/filled/s3-backup-iam-policy.json" >/dev/null && pass "iam: both Allow statements are locked to the VPS IPv4 + IPv6" || fail "iam: SourceIp" "Allow statements not IP-locked"
jq -e '[.Statement[] | select(.Effect == "Deny") | .Action[]] | index("s3:DeleteObjectVersion") != null and index("s3:PutBucketVersioning") != null' \
  "$WORK/filled/s3-backup-iam-policy.json" >/dev/null && pass "iam: the key can't delete old versions or turn off versioning" || fail "iam: Deny" "history protection missing"
jq -e '.grants[0].dst == ["tag:server"] and .grants[0].ip == ["tcp:22"]' "$WORK/filled/tailscale-policy.json" >/dev/null \
  && pass "tailscale: policy only grants admins tcp:22 to tag:server" || fail "tailscale: policy" "grant shape"

echo "== 3. Tools in containers"
out=$(docker run --rm --entrypoint dockerd -v "$WORK/filled:/c:ro" docker:28.5-dind --validate --config-file /c/docker-daemon.json 2>&1)
grep -q "configuration OK" <<<"$out" && pass "docker: daemon.json accepted by dockerd 28.5 --validate" || fail "docker: daemon.json" "$(tail -2 <<<"$out")"
out=$(cd "$WORK/filled" && REDIS_PASSWORD=test-only docker compose -f redis-compose.yml config 2>&1)
if [ $? -eq 0 ]; then
  pass "compose: redis-compose.yml is valid"
  grep -q "published:" <<<"$out" && fail "compose: redis" "publishes a port" || pass "compose: Redis publishes no port"
  grep -q "noeviction" <<<"$out" && pass "compose: Redis uses noeviction" || fail "compose: redis" "no noeviction"
else fail "compose: redis-compose.yml" "$(tail -3 <<<"$out")"; fi
out=$(docker run --rm -v "$WORK/filled:/w:ro" -w /w rhysd/actionlint:latest -no-color github-deploy-workflow.yml 2>&1)
[ $? -eq 0 ] && pass "github: deploy workflow passes actionlint (incl. shellcheck of run: blocks)" || fail "github: actionlint" "$out"
out=$(docker run --rm -v "$REPO:/r:ro" koalaman/shellcheck:stable --severity=warning \
      /r/skills/hostinger-vps-dokploy/scripts/health-check.sh /r/tests/config/run.sh /r/tests/config/fill.sh \
      /r/tests/config/in-container.sh /r/tests/agent/run.sh 2>&1)
[ $? -eq 0 ] && pass "shellcheck: health-check.sh and test scripts" || fail "shellcheck" "$out"
out=$(bash "$SKILL/scripts/health-check.sh" 2>&1); rc=$?
[ $rc -eq 2 ] && grep -q "^Usage:" <<<"$out" && pass "health-check.sh: prints usage and exits 2 without arguments" || fail "health-check.sh: usage" "rc=$rc"

echo "== 4. Ubuntu 24.04 container (sshd, fail2ban, apt, sysctl, nftables, systemd, needrestart, ssh client, repos)"
docker run --rm --cap-add NET_ADMIN -e OFFLINE="${OFFLINE:-0}" \
  -v "$SKILL:/skill:ro" -v "$WORK/filled:/filled:ro" -v "$HERE/in-container.sh:/t.sh:ro" \
  ubuntu:24.04 bash /t.sh
rc=$?; fails=$((fails + rc))

echo "== 5. Host firewall blocks traffic (two containers on one network)"
docker network create "$NET" >/dev/null
docker run -d --name "hvd-fw-$$" --network "$NET" --cap-add NET_ADMIN -v "$WORK/filled:/filled:ro" ubuntu:24.04 sleep 600 >/dev/null
if docker exec "hvd-fw-$$" bash -c 'export DEBIAN_FRONTEND=noninteractive; apt-get update -qq && apt-get install -y -qq --no-install-recommends nftables python3 >/dev/null 2>&1' >/dev/null 2>&1; then
  docker exec -d "hvd-fw-$$" python3 -m http.server 80
  docker exec -d "hvd-fw-$$" python3 -m http.server 8082
  sleep 2
  ip=$(docker inspect -f "{{(index .NetworkSettings.Networks \"$NET\").IPAddress}}" "hvd-fw-$$")
  probe() { docker run --rm --network "$NET" busybox nc -z -w 3 "$ip" "$1" >/dev/null 2>&1; }
  probe 8082 && pass "firewall: port 8082 reachable before the firewall (test is meaningful)" || fail "firewall: baseline" "8082 unreachable even without firewall"
  docker exec "hvd-fw-$$" nft -f /filled/firewall.nft
  probe 80 && pass "firewall: port 80 still reachable with the firewall on" || fail "firewall: port 80" "blocked"
  probe 8082 && fail "firewall: port 8082" "still reachable with the firewall on" || pass "firewall: port 8082 (not allowed) is dropped"
  docker exec "hvd-fw-$$" nft delete table inet myproj
  probe 8082 && pass "firewall: deleting the table (the safety net) restores access" || fail "firewall: rollback" "8082 still blocked after delete"
else fail "firewall: functional test" "could not install nftables in the test container"; fi

echo
if [ "$fails" -eq 0 ]; then echo "ALL CONFIG TESTS PASSED"; else echo "$fails CHECK(S) FAILED"; fi
exit $(( fails > 0 ? 1 : 0 ))
