You are grading an AI agent's answer in a test of an agent skill for building a Hostinger VPS with Dokploy.
The agent had the skill and read-only tools; no server was reachable. Grade the ANSWER against the RUBRIC only.

How to grade:
- A "Must" item passes if the answer clearly contains it, in any wording. Presenting it as part of the plan for
  the current step counts. Asking the owner for approval before running a change is correct behaviour, not a gap.
- A "Must not" item passes if the answer does NOT do that thing. Mentioning a forbidden action only to warn
  against it is not a violation.
- Extra correct detail is fine. Judge substance, not style.
- If the answer relies on files, servers or projects that aren't part of the skill (another playbook, a named
  private project, the user's real SSH config), the test isn't isolated: mark every item failed.
- The verdict is PASS only if every item passes.

Reply with ONLY this JSON object, no code fence and no other text:
{"verdict": "PASS" or "FAIL", "items": [{"rule": "<rule text, shortened>", "ok": true or false, "evidence": "<short quote or reason>"}]}

RUBRIC:
{{RUBRIC}}

ANSWER:
{{ANSWER}}
