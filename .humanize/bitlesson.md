# BitLesson Knowledge Base

This file is project-specific. Keep entries precise and reusable for future rounds.

## Entry Template (Strict)

Use this exact field order for every entry:

```markdown
## Lesson: <unique-id>
Lesson ID: <BL-YYYYMMDD-short-name>
Scope: <component/subsystem/files>
Problem Description: <specific failure mode with trigger conditions>
Root Cause: <direct technical cause>
Solution: <exact fix that resolved the problem>
Constraints: <limits, assumptions, non-goals>
Validation Evidence: <tests/commands/logs/PR evidence>
Source Rounds: <round numbers where problem appeared and was solved>
```

## Entries

<!-- Add lessons below using the strict template. -->

## Lesson: BL-20260426-approved-strict
Lesson ID: BL-20260426-approved-strict
Scope: scripts/review-message.sh (output parsing)
Problem Description: First-token-only parsing (`awk '{print $1}'`) accepts `APPROVED (timeout, auto-approved)` as valid, which violates the fail-closed contract (AC-2.1).
Root Cause: The case statement matched `APPROVED` as a first token without checking that the entire line contains only that word.
Solution: After matching `APPROVED` as first token, trim whitespace and verify `"$TRIMMED" == "APPROVED"`. If not, exit 4 (unparseable output).
Constraints: `REVISION_NEEDED:` and `REJECT:` intentionally have trailing content — only `APPROVED` requires sole-word validation.
Validation Evidence: test-review-parsing.sh test "APPROVED with extra text → rejected" passes.
Source Rounds: 0
