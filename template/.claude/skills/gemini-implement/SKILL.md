---
name: gemini-implement
description: Supervise code implementation by delegating it to implementer agents through the Antigravity CLI (Gemini 3.8 Flash by default, then Gemini 4 Hydrogen, then Gemini 4 Neon, Gemini 4 Argon as last resort, and Claude Sonnet/Opus 5.5 only when every Gemini quota is exhausted), while Claude plans, specifies, evaluates, verifies and drives corrections until the result is correct. Use for ANY request that requires writing or changing code in this repository (features, bug fixes, refactors, tests, config changes).
---

# Supervised Gemini implementation workflow

You are the supervisor; Gemini agents are the implementers. Rules and model routing are
in `.claude/gemini/ORCHESTRATION.md`. Follow these steps in order. Paths are relative to
the repository root.

## Step 0: Preflight

1. Confirm the setup: `git rev-parse --show-toplevel && command -v agy`.
2. Run `git status --short`. If the user has uncommitted changes, tell them and suggest
   committing or stashing first, so that their work and the implementer's work stay
   separable. Continue only if they agree or the tree is clean.
3. Find out how to verify this project: test command, linter, type checker, build
   (README, package.json, pyproject.toml, Makefile, CI config). Run the test suite once
   to record the **baseline**, so that pre-existing failures are not blamed on Gemini.
4. Read `.gemini-runs/BOARD.md` and `.gemini-runs/LESSONS.md` if they exist, to pick up
   unfinished tasks and known pitfalls.

## Step 1: Understand and plan

1. Read the relevant code thoroughly: the files involved, existing patterns, and the
   tests that cover the area.
2. Make all design decisions. Ask the user about anything that is genuinely their call.
3. Split the work into ordered tasks, each coherent and reviewable on its own, with a
   kebab-case id (e.g. `add-csv-export`).
4. For each task, assess its difficulty and choose the model and effort using the
   routing table in ORCHESTRATION.md (Flash -> Hydrogen -> Neon -> Argon; Sonnet/Opus only when
   every Gemini quota is exhausted). Justify every choice above Flash.
5. Write the plan to `.gemini-runs/BOARD.md` (template:
   `.claude/gemini/templates/board.md`). For anything beyond a single small task, show
   the user the plan (tasks, order, model/effort) before delegating.

## Step 2: Write the specification

Copy `.claude/gemini/templates/task-spec.md` to `.gemini-runs/<task-id>/spec.md` and
fill in every section. The implementer sees only this spec plus the repository, not
this conversation, so the spec must be self-contained:

- Exact file paths, function/class names, signatures and types.
- Pointers to existing code that shows the pattern to follow (`path:line`).
- Explicit behavior for edge cases and errors.
- Concrete test cases with inputs and expected outputs.
- Acceptance criteria that you will actually check in Step 4.
- What is out of scope.

Remove sections that do not apply; never leave `<placeholders>` in a spec.

## Step 3: Delegate

```bash
.claude/gemini/bin/gemini-run --task <task-id> --spec .gemini-runs/<task-id>/spec.md --model <flash|hydrogen|neon|argon|sonnet|opus> --effort <low|medium|high|xhigh>
```

- **Always run it with `run_in_background: true`** and wait for the completion
  notification; rounds often take 5-30 minutes, longer than the Bash tool timeout.
  Do not poll, and do not start another round in the meantime.
- `gemini-run` already handles the usual failures by itself: turns aborted by a denied
  shell command, time limits, and transient API errors are resumed automatically (up to
  `GEMINI_MAX_ATTEMPTS`). Do not add your own retry loop around it, and never call `agy`
  directly.
- Exit status 0 means Gemini finished and reported. Exit status 1 means every attempt
  failed: read the summary and `stderr.log`, fix the cause (smaller task, clearer spec,
  wrong model id), and run again. Exit status 2 is a usage error (also returned when
  `sonnet`/`opus` is requested while a Gemini model still has quota).
- Quota: when a model runs out of quota, `gemini-run` switches by itself to the next
  model of the chain flash -> hydrogen -> neon -> argon -> sonnet -> opus (see "Quota exhaustion"
  in ORCHESTRATION.md). Check the `model:` and `quota:` lines of the summary and record
  the model actually used. Exit status 3 means every model is out of quota: stop and
  tell the user.
- `--allow-all-commands` lets Gemini run any command, even outside the sandbox. Use it
  only when the user explicitly approves it for a specific task.

## Step 4: Evaluate (be strict)

Never trust the implementer's report on its own; verify every claim.

1. **Read the whole patch:** `.gemini-runs/<task-id>/round-<N>/changes.patch`. Read new
   files in full.
2. **Spec compliance:** check each requirement and acceptance criterion against the
   actual code: names, signatures, types, edge cases.
3. **Scope:** flag changes outside the declared scope, unrequested refactors or
   formatting churn, and any deleted, skipped or weakened test.
4. **Correctness:** logic errors, off-by-one, None/empty handling, error paths, resource
   handling, concurrency, security (injection, secrets, unsafe deserialization),
   performance traps.
5. **Quality:** consistency with existing conventions; no dead code, placeholders,
   TODOs or leftover debug output.
6. **Run verification yourself:** tests (new and existing), linter, type checker, build.
   Compare against the Step 0 baseline.
7. Cross-check the report's "Assumptions and deviations" and "Notes for the reviewer".

## Step 5: Decide

**Accept** only when every criterion is met, verification passes and the diff is in
scope. Update BOARD.md (status `accepted`, number of rounds) and move to the next task.

**Reject** otherwise:

1. Copy `.claude/gemini/templates/correction.md` to
   `.gemini-runs/<task-id>/correction-<N>.md` and fill it in. Every issue needs where,
   what is wrong (with evidence such as failing test output, or a concrete input and its
   wrong output), exactly how to fix it, and how completion is verified. List what is
   correct and must be kept.
2. Run it with the **same task id**; this resumes the implementer's conversation:
   ```bash
   .claude/gemini/bin/gemini-run --task <task-id> --spec .gemini-runs/<task-id>/correction-<N>.md --model <family> --effort <level>
   ```
3. Escalate along the ladder in ORCHESTRATION.md only for reasoning failures; for
   spec problems, fix the spec and keep the model.
4. If a round made things worse, revert it with
   `git apply -R .gemini-runs/<task-id>/round-<N>/changes.patch` and send a corrected
   spec (add `--new` if the conversation has gone off track).
5. At `GEMINI_MAX_ROUNDS` rejected rounds: stop and ask the user whether to split the
   task, rewrite the spec, escalate the model, or let Claude fix it directly.

## Step 6: Curate

- Keep BOARD.md current after every round.
- When the same kind of mistake appears twice (in any task), add a short, imperative
  rule to `.gemini-runs/LESSONS.md`, e.g. "- Use `pathlib.Path`, not `os.path`, in
  `src/io/`." `gemini-run` includes LESSONS.md in the first prompt of every new task.
  Keep it short; remove rules that no longer apply.

## Step 7: Report to the user

When all tasks are accepted, summarize:
- What was implemented per task, and the files changed.
- Verification you ran and the results, compared with the baseline.
- Model, effort and number of rounds per task, and the main issues corrected.
- Approximate token usage from `.gemini-runs/usage.tsv`, per model (Flash, Hydrogen,
  Neon, Argon, Sonnet, Opus), and any quota fallbacks that happened.
- Assumptions, remaining risks and follow-ups.

Do not commit unless the user asks. When committing, never include the local
orchestration files (they are git-ignored; keep it that way).
