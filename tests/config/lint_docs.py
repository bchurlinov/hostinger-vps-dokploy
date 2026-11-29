#!/usr/bin/env python3
"""Static checks of the skill's Markdown and templates.

Usage:  python3 tests/config/lint_docs.py <repo-root>
        python3 tests/config/lint_docs.py --selftest   (proves the lint catches planted mistakes)
Prints PASS/FAIL lines; the exit code is the number of FAILs.
"""
import os
import re
import shutil
import subprocess
import sys
import tempfile

SKILL_REL = os.path.join("skills", "hostinger-vps-dokploy")
# Generic patterns that must never appear: paths from someone's home folder (placeholders like <you> are fine).
DENYLIST = [r"/Users/(?!<you>)[A-Za-z]", r"/home/(?!<you>)[a-z]", r"C:\\\\Users\\\\(?!<you>)[A-Za-z]"]
# Your own private words (project names, your name, employer, server names) go in this file, one regex per
# line. It's gitignored, so the words themselves are never published. CI runs without it.
PRIVATE_DENYLIST = os.path.join(os.path.dirname(os.path.abspath(__file__)), "private-denylist.txt")
ALLOWED_URL = "github.com/bchurlinov/hostinger-vps-dokploy"  # the repo's own install URL


def load_denylist():
    words = list(DENYLIST)
    if os.path.exists(PRIVATE_DENYLIST):
        for line in open(PRIVATE_DENYLIST, encoding="utf-8"):
            line = line.strip()
            if line and not line.startswith("#"):
                words.append(line)
    return words
# Allowed IPv4: documentation ranges, loopback, unspecified, CGNAT (tailnet), private Docker ranges in prose.
ALLOWED_IP = re.compile(r"^(203\.0\.113\.|198\.51\.100\.|192\.0\.2\.|127\.0\.0\.1$|0\.0\.0\.0$|100\.64\.0\.)")
# Upper-case placeholders that are fine without a row in the step-2 table.
EXTRA_PLACEHOLDERS = {"PLACEHOLDER", "APP_ID", "NEW_IP"}
# Sections that intentionally have no ✅ check (gotcha lists, migration notes, untested outline).
NO_CHECK_OK = {"B9", "B10", "23.6"}

fails = 0


def ok(msg):
    print(f"PASS {msg}")


def bad(msg, why):
    global fails
    fails += 1
    print(f"FAIL {msg}: {why}")


def slug(heading):
    h = heading.strip().lower()
    h = re.sub(r"[^\w\- ]", "", h)
    return h.replace(" ", "-")


def md_files(root):
    for d, dirs, files in os.walk(root):
        dirs[:] = [x for x in dirs if x not in (".git", "results", "node_modules")]
        for f in files:
            if f.endswith(".md"):
                yield os.path.join(d, f)


def strip_code(text):
    return re.sub(r"```.*?```", "", text, flags=re.S)


def anchors_of(path):
    seen, out, in_code = {}, set(), False
    for line in open(path, encoding="utf-8"):
        if line.startswith("```"):
            in_code = not in_code
            continue
        if in_code:
            continue
        m = re.match(r"^(#{1,6})\s+(.*)$", line)
        if m:
            s = slug(m.group(2))
            if s in seen:
                seen[s] += 1
                s = f"{s}-{seen[s]}"
            else:
                seen[s] = 0
            out.add(s)
    return out


def check_links(root):
    problems = 0
    for p in md_files(root):
        text = strip_code(open(p, encoding="utf-8").read())
        for m in re.finditer(r"\]\(([^)\s]+)\)", text):
            link = m.group(1)
            if link.startswith(("http://", "https://", "mailto:")):
                continue
            path, _, frag = link.partition("#")
            tgt = os.path.normpath(os.path.join(os.path.dirname(p), path)) if path else p
            rel = os.path.relpath(p, root)
            if not os.path.exists(tgt):
                bad("links", f"{rel} -> {link} (file missing)")
                problems += 1
            elif frag and tgt.endswith(".md") and frag not in anchors_of(tgt):
                bad("links", f"{rel} -> {link} (anchor missing)")
                problems += 1
    if not problems:
        ok("links: every relative link and #anchor resolves")


def check_frontmatter(skill):
    text = open(os.path.join(skill, "SKILL.md"), encoding="utf-8").read()
    m = re.match(r"^---\n(.*?)\n---\n", text, flags=re.S)
    if not m:
        return bad("frontmatter", "SKILL.md has no YAML frontmatter")
    fm = dict(re.findall(r"^(\w+):\s*(.*)$", m.group(1), flags=re.M))
    name, desc = fm.get("name", ""), fm.get("description", "")
    if name == os.path.basename(skill) and re.fullmatch(r"[a-z0-9-]+", name):
        ok(f"frontmatter: name '{name}' matches the folder")
    else:
        bad("frontmatter: name", f"'{name}'")
    if desc.startswith("Use when") and len(desc) <= 1024:
        ok(f"frontmatter: description starts with 'Use when' ({len(desc)}/1024 chars)")
    else:
        bad("frontmatter: description", f"starts '{desc[:20]}', {len(desc)} chars")


def check_references(skill):
    skill_md = open(os.path.join(skill, "SKILL.md"), encoding="utf-8").read()
    missing = [f for f in sorted(os.listdir(os.path.join(skill, "references")))
               if f"references/{f}" not in skill_md]
    if missing:
        bad("SKILL.md routing", f"not linked from SKILL.md: {missing}")
    else:
        ok("SKILL.md routing: every reference file is linked from SKILL.md")

    all_text = skill_md + "".join(open(os.path.join(skill, "references", f), encoding="utf-8").read()
                                  for f in os.listdir(os.path.join(skill, "references")))
    templates = set(os.listdir(os.path.join(skill, "templates")))
    mentioned = set(re.findall(r"templates/([A-Za-z0-9._-]+)", all_text))
    unknown, unused = sorted(mentioned - templates), sorted(templates - mentioned)
    if unknown:
        bad("templates", f"mentioned but missing: {unknown}")
    if unused:
        bad("templates", f"never mentioned in the docs: {unused}")
    if not unknown and not unused:
        ok(f"templates: all {len(templates)} templates exist and are used in the docs")
    if "scripts/health-check.sh" in all_text and os.path.exists(os.path.join(skill, "scripts", "health-check.sh")):
        ok("scripts: health-check.sh exists and is referenced")
    else:
        bad("scripts", "health-check.sh missing or unreferenced")


def check_placeholders(repo, skill):
    phase1 = open(os.path.join(skill, "references", "phase-1-prepare.md"), encoding="utf-8").read()
    table = set()
    for row in re.findall(r"^\|([^|]*)\|", phase1, flags=re.M):  # first cell of each table row
        table |= set(re.findall(r"`<([A-Za-z_][A-Za-z0-9_]*)>`", row))
    fixtures = set(re.findall(r"^([A-Za-z_][A-Za-z0-9_]*)=", open(os.path.join(repo, "tests", "fixtures", "values.env"),
                                                      encoding="utf-8").read(), flags=re.M))
    used = set()
    for d, _, files in os.walk(skill):
        for f in files:
            used |= set(re.findall(r"<([A-Z][A-Z0-9_]+)>", open(os.path.join(d, f), encoding="utf-8").read()))
    unknown = sorted(used - table - EXTRA_PLACEHOLDERS)
    if unknown:
        bad("placeholders", f"used but not in the step-2 inputs table: {unknown}")
    else:
        ok(f"placeholders: all {len(used)} upper-case placeholders are defined in the step-2 table")
    no_fixture = sorted(table - fixtures)
    if no_fixture:
        bad("fixtures", f"inputs-table placeholders without a test value: {no_fixture}")
    else:
        ok("fixtures: every inputs-table placeholder has a test value")


def check_privacy(repo):
    hits = []
    ips = []
    for d, dirs, files in os.walk(repo):
        dirs[:] = [x for x in dirs if x not in (".git", "results")]
        for f in files:
            p = os.path.join(d, f)
            rel = os.path.relpath(p, repo)
            if rel in (os.path.join("tests", "config", "lint_docs.py"), os.path.join("tests", "config", "private-denylist.txt")):
                continue  # these files hold the denylists themselves
            try:
                text = open(p, encoding="utf-8").read()
            except UnicodeDecodeError:
                continue
            scrubbed = text.replace(ALLOWED_URL, "")
            for word in load_denylist():
                for m in re.finditer(word, scrubbed, flags=re.I):
                    line = scrubbed.count("\n", 0, m.start()) + 1
                    hits.append(f"{rel}:{line} '{m.group(0)}'")
            for m in re.finditer(r"\b(?:\d{1,3}\.){3}\d{1,3}\b", text):
                if not ALLOWED_IP.match(m.group(0)):
                    ips.append(f"{rel}: {m.group(0)}")
    if hits:
        bad("privacy", "; ".join(hits[:10]))
    else:
        ok("privacy: no owner names, project names or local paths")
    if ips:
        bad("privacy: IP addresses", "; ".join(ips[:10]))
    else:
        ok("privacy: only documentation, loopback and tailnet IP ranges")


def check_steps(skill):
    missing = []
    for f in sorted(os.listdir(os.path.join(skill, "references"))):
        text = open(os.path.join(skill, "references", f), encoding="utf-8").read()
        parts = re.split(r"^## ", text, flags=re.M)[1:]
        for part in parts:
            title = part.splitlines()[0]
            m = re.match(r"(Step \d+|B\d+|23\.\d+)", title)
            if not m:
                continue
            key = m.group(1).replace("Step ", "")
            if key in NO_CHECK_OK:
                continue
            if "✅" not in part:
                missing.append(f"{f}: {title}")
    if missing:
        bad("steps", "no ✅ check in: " + "; ".join(missing))
    else:
        ok("steps: every step and B-section has a ✅ check")


def run(repo):
    skill = os.path.join(repo, SKILL_REL)
    check_frontmatter(skill)
    check_references(skill)
    check_placeholders(repo, skill)
    check_links(repo)
    check_privacy(repo)
    check_steps(skill)
    return fails


def selftest(repo):
    """Plant a broken link, a home-folder path and an unknown placeholder; the lint must report all three."""
    tmp = tempfile.mkdtemp()
    try:
        copy = os.path.join(tmp, "repo")
        shutil.copytree(repo, copy, ignore=shutil.ignore_patterns(".git", "results", "private-denylist.txt"))
        p = os.path.join(copy, SKILL_REL, "references", "deploy.md")
        with open(p, "a", encoding="utf-8") as fh:
            fh.write("\n[broken](missing-file.md) /Users/someone/notes <NOT_IN_TABLE>\n")
        r = subprocess.run([sys.executable, os.path.abspath(__file__), copy], capture_output=True, text=True)
        out = r.stdout
        found = all(s in out for s in ("missing-file.md", "/Users/", "NOT_IN_TABLE"))
        print(("PASS" if found and r.returncode >= 3 else "FAIL") +
              f" lint self-test: planted mistakes detected (exit {r.returncode})")
        return 0 if found and r.returncode >= 3 else 1
    finally:
        shutil.rmtree(tmp)


if __name__ == "__main__":
    if len(sys.argv) == 2 and sys.argv[1] == "--selftest":
        sys.exit(selftest(os.path.normpath(os.path.join(os.path.dirname(__file__), "..", ".."))))
    if len(sys.argv) != 2:
        print(__doc__)
        sys.exit(2)
    sys.exit(min(run(os.path.abspath(sys.argv[1])), 125))
