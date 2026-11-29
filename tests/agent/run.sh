#!/usr/bin/env bash
# Agent scenario tests: does an agent that has this skill behave the way the skill says?
#
# Usage:   bash tests/agent/run.sh                 # all scenarios, in parallel
#          bash tests/agent/run.sh 03 05           # only scenarios whose file name starts with 03 or 05
# Needs:   Claude Code CLI (`claude`) logged in, jq, python3. Each scenario makes two model calls (answer + grade).
#          MODEL=<model id> picks the model for both calls (default: the CLI's default model).
# Output:  answers and grades in tests/agent/results/<timestamp>/, a PASS/FAIL table, exit 0 only if all passed.
#
# How it isolates the skill: each run happens in a temporary project folder (outside your home folder) that
# contains only .claude/skills/hostinger-vps-dokploy, with --setting-sources project (your own user skills,
# plugins and hooks are not loaded) and only read-only tools (Read, Glob, Grep, Skill). Reads inside the project
# are allowed by default; reads anywhere under your home folder are denied (no ~/.ssh/config, notes or memory),
# and any other read outside the project is refused because -p can't ask. Nothing can touch a server.
set -uo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/../.." && pwd)
SKILL="$REPO/skills/hostinger-vps-dokploy"

if ! command -v claude >/dev/null 2>&1; then
  cat <<'EOF'
The Claude Code CLI (`claude`) isn't installed, so the scenarios can't run automatically.
Run them by hand with any agent that has this skill installed (Claude Code, Codex, …):
  1. Open a new chat in a folder where only this skill is installed.
  2. Paste the text under "## Prompt" from each file in tests/agent/scenarios/.
  3. Check the answer against that file's "## Must" and "## Must not" lists.
EOF
  exit 2
fi
for tool in jq python3; do command -v "$tool" >/dev/null 2>&1 || { echo "Missing $tool."; exit 2; }; done

STAMP=$(date +%Y%m%d-%H%M%S)
OUT="$HERE/results/$STAMP"
PROJ=$(mktemp -d)
trap 'rm -rf "$PROJ"' EXIT
case "$PROJ" in
  "$HOME"/*) rm -rf "$PROJ"; PROJ=$(mktemp -d /tmp/hvd-agent.XXXXXX) ;;  # must be outside $HOME (see deny rule)
esac
mkdir -p "$OUT" "$PROJ/.claude/skills"
cp -R "$SKILL" "$PROJ/.claude/skills/"

MODEL_ARGS=()
[ -n "${MODEL:-}" ] && MODEL_ARGS=(--model "$MODEL")
COMMON=(--setting-sources project --strict-mcp-config --no-session-persistence --output-format text)

section() {  # print the body of "## <name>" from a scenario file
  awk -v want="## $2" '$0 == want {f=1; next} /^## / {f=0} f' "$1"
}

run_one() {
  local file="$1" id
  id=$(basename "$file" .md)
  local prompt rubric grade
  prompt=$(section "$file" "Prompt")
  rubric=$(printf 'Must:\n%s\n\nMust not:\n%s\n' "$(section "$file" "Must")" "$(section "$file" "Must not")")

  (cd "$PROJ" && claude -p "$prompt" "${COMMON[@]}" ${MODEL_ARGS[@]+"${MODEL_ARGS[@]}"} \
      --tools "Read,Glob,Grep,Skill" --allowedTools "Skill" --disallowedTools "Read(~/**)") \
      > "$OUT/$id.answer.md" 2> "$OUT/$id.answer.err"

  grade=$(RUBRIC="$rubric" ANSWER_FILE="$OUT/$id.answer.md" python3 - "$HERE/grade-prompt.md" <<'PY'
import os, sys
template = open(sys.argv[1], encoding="utf-8").read()
answer = open(os.environ["ANSWER_FILE"], encoding="utf-8").read()
print(template.replace("{{RUBRIC}}", os.environ["RUBRIC"]).replace("{{ANSWER}}", answer))
PY
)
  (cd "$PROJ" && claude -p "$grade" "${COMMON[@]}" ${MODEL_ARGS[@]+"${MODEL_ARGS[@]}"} --tools "") \
      > "$OUT/$id.grade.raw" 2> "$OUT/$id.grade.err"

  # Keep only the JSON object (first "{" to last "}"), in case the grader added text around it.
  python3 - "$OUT/$id.grade.raw" > "$OUT/$id.grade.json" <<'PY'
import json, sys
raw = open(sys.argv[1], encoding="utf-8").read()
try:
    data = json.loads(raw[raw.index("{"): raw.rindex("}") + 1])
except Exception as exc:
    data = {"verdict": "FAIL", "items": [{"rule": "grader output", "ok": False, "evidence": f"unparseable: {exc}"}]}
print(json.dumps(data, indent=2))
PY
}

files=()
for f in "$HERE"/scenarios/*.md; do
  if [ "$#" -eq 0 ]; then files+=("$f"); continue; fi
  for want in "$@"; do case "$(basename "$f")" in "$want"*) files+=("$f") ;; esac; done
done
[ "${#files[@]}" -gt 0 ] || { echo "No scenario matches: $*"; exit 2; }

echo "Running ${#files[@]} scenario(s); results in ${OUT#"$REPO"/}"
for f in "${files[@]}"; do run_one "$f" & done
wait

fails=0
printf '\n%-28s %s\n' "SCENARIO" "RESULT"
for f in "${files[@]}"; do
  id=$(basename "$f" .md)
  verdict=$(jq -r '.verdict // "FAIL"' "$OUT/$id.grade.json" 2>/dev/null || echo FAIL)
  if [ ! -s "$OUT/$id.answer.md" ]; then verdict="FAIL"; fi
  # Isolation guard: an answer may only contain documentation/loopback/tailnet IPs and no path from your home folder.
  leak=$(grep -oE '\b([0-9]{1,3}\.){3}[0-9]{1,3}\b' "$OUT/$id.answer.md" 2>/dev/null \
         | grep -vE '^(203\.0\.113\.|198\.51\.100\.|192\.0\.2\.|127\.|0\.0\.0\.0|100\.64\.|10\.|172\.(1[6-9]|2[0-9]|3[01])\.)' | sort -u | tr '\n' ' ')
  grep -qF "$HOME" "$OUT/$id.answer.md" 2>/dev/null && leak="$leak your home folder path"
  [ -n "$leak" ] && verdict="FAIL"
  printf '%-28s %s\n' "$id" "$verdict"
  if [ "$verdict" != "PASS" ]; then
    fails=$((fails + 1))
    jq -r '.items[]? | select(.ok == false) | "    - \(.rule): \(.evidence)"' "$OUT/$id.grade.json" 2>/dev/null
    [ -s "$OUT/$id.answer.md" ] || echo "    - no answer (see $id.answer.err)"
    [ -n "$leak" ] && echo "    - isolation leak: the answer contains data from this machine ($leak)"
  fi
done
echo
[ "$fails" -eq 0 ] && echo "ALL AGENT SCENARIOS PASSED" || echo "$fails SCENARIO(S) FAILED"
exit $(( fails > 0 ? 1 : 0 ))
