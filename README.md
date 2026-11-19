# Claude supervisor + Gemini implementers

A drop-in, local-only setup that turns Claude Code into the **supervisor** of a small team
of implementer agents running through the Antigravity CLI (`agy`):

- **Claude** plans, makes the design decisions, writes the specifications, evaluates every
  round, runs the verification, writes the correction requests and curates the task board.
  It does not write implementation code.
- **Gemini 3.8 Flash** is the default implementer (cheap, fast).
- **Gemini 4 Hydrogen** is the next step, for tasks Flash cannot do reliably.
- **Gemini 4 Neon** comes after Hydrogen.
- **Gemini 4 Argon** is the last resort among the Gemini models.
- **Claude Sonnet 5.5 / Opus 5.5**, also through `agy`, are used only when every Gemini
  quota is exhausted. `gemini-run` switches models automatically when a quota runs out.

Nothing it installs is ever committed: every file is git-ignored in the target repository.

```
User request
   │
   ▼
Claude (supervisor): explore → design → split into tasks → pick model/effort → write spec
   │
   ▼
gemini-run ──► agy ──► Flash (default) → Hydrogen → Neon → Argon (last resort) edits files
   │            ▲        └─ out of quota on all Gemini models → Sonnet 5.5 / Opus 5.5
   │            └── automatic resume on aborted turns, time limits, API and quota errors
   ▼
Claude: read full patch → check criteria → run tests/lint/types → update BOARD.md
   │
   ├── accepted ──► next task ──► final report
   └── rejected ──► correction request (same conversation) ──► gemini-run ...
                    escalation: flash → hydrogen → neon (medium/high/xhigh) → argon → ask user
```

## Requirements

- Claude Code
- Antigravity CLI `agy`, signed in; `agy models` must list the `gemini-3.8-flash-*`,
  `gemini-4-hydrogen-*`, `gemini-4-neon-*`, `gemini-4-argon-*`, `claude-sonnet-5-5-*` and `claude-opus-5-5-*`
  models (edit `config.env` if your model ids differ)
- `git`, `jq`, `bash`, GNU coreutils (`timeout`, `realpath`)
- The target project must be a git repository

## Install into a repository

```bash
git clone <this-repo> ~/tools/claude-gemini
~/tools/claude-gemini/install.sh /path/to/your/repo
```

Optional: make it available everywhere with an alias in `~/.bashrc`:

```bash
alias claude-gemini-install="$HOME/tools/claude-gemini/install.sh"
```

Options:

| Command | Effect |
|---------|--------|
| `install.sh <repo>` | Install, or update an existing install (also migrates the old v1 layout). |
| `install.sh --git-exclude <repo>` | Put the ignore rules in `.git/info/exclude` instead of `.gitignore`, so not even `.gitignore` changes. |
| `install.sh --no-agy-setup <repo>` | Do not touch the Antigravity CLI global settings. |
| `install.sh --uninstall <repo>` | Remove everything except the run history in `.gemini-runs/`. |
| `install.sh --uninstall --purge <repo>` | Remove everything, including `.gemini-runs/` and the ignore rules. |

### What gets installed (all git-ignored)

| Path | Purpose | On update |
|------|---------|-----------|
| `CLAUDE.local.md` | Loads the orchestration rules into Claude Code (personal, auto-loaded). | block replaced |
| `.claude/settings.local.json` | Permissions so the wrapper and git inspection do not prompt. | merged |
| `.claude/gemini/ORCHESTRATION.md` | Supervisor duties, hard rules, model and effort routing. | overwritten |
| `.claude/skills/gemini-implement/SKILL.md` | Step-by-step workflow: preflight, plan, spec, delegate, evaluate, correct, curate, report. | overwritten |
| `.claude/gemini/IMPLEMENTER.md` | Rules and report format for Gemini. | overwritten |
| `.claude/gemini/agy-allow.txt` | Read-only shell commands Gemini may run. | overwritten |
| `.claude/gemini/templates/` | Task spec, correction request and task board templates. | overwritten |
| `.claude/gemini/bin/gemini-run` | The wrapper around `agy`. | overwritten |
| `.claude/gemini/config.env` | Models, quota fallback chain, default effort, timeouts, attempts, round limit, Argon on/off. | **kept** |
| `.claude/gemini/PROJECT.md` | Your project-specific conventions for Gemini. | **kept** |
| `.gemini-runs/` | Run history, BOARD.md, LESSONS.md, usage.tsv. | untouched |

The ignore rules go into `.gitignore` (created if missing) inside a marked block that
explains why the files are ignored. Use `--git-exclude` to keep them out of `.gitignore`
entirely. The installer verifies with `git check-ignore` that every installed file is
ignored, and warns if any of them is already tracked.

### Antigravity CLI global settings

In headless mode `agy` cannot ask for permission, so any shell command that is not on the
allowlist is denied **and terminates Gemini's turn with no output**. The installer merges the
read-only commands from `agy-allow.txt` (`ls`, `cat`, `grep`, `git diff`, ...) into
`~/.gemini/antigravity-cli/settings.json` as `command(...)` rules, after making a backup
(`settings.json.bak-claude-gemini`). This is the only change outside the repository.
`agy` checks every segment of pipes and `&&` chains, so a listed command cannot be used to
smuggle an unlisted one.

## Usage

Open Claude Code in the repository and ask for what you want, e.g. "Add CSV export to the
report endpoint". Claude loads the `gemini-implement` skill and runs the workflow. You can
also invoke it explicitly with `/gemini-implement <request>`.

During and after a session, look at:

- `.gemini-runs/BOARD.md`: tasks, model/effort, rounds, status, and why a model above Flash was used.
- `.gemini-runs/<task>/round-<N>/`: `prompt.md`, `response.md`, `changes.patch`, and one
  `attempt-<K>/` directory per automatic attempt.
- `.gemini-runs/usage.tsv`: tokens and time per attempt and model.
- `.gemini-runs/.quota/`: families currently marked as out of quota, with the reset time
  (delete a file to try that family again earlier).
- `.gemini-runs/LESSONS.md`: recurring implementer mistakes, fed into every new task.

Manual use of the wrapper:

```bash
.claude/gemini/bin/gemini-run --task my-task --spec spec.md                          # flash, medium
.claude/gemini/bin/gemini-run --task my-task --spec fix.md --effort high             # resumes the conversation
.claude/gemini/bin/gemini-run --task my-task --spec fix.md --model hydrogen --effort xhigh
.claude/gemini/bin/gemini-run --task my-task --spec fix.md --model neon --effort high
.claude/gemini/bin/gemini-run --task my-task --spec fix.md --model argon --effort medium
.claude/gemini/bin/gemini-run --task my-task --spec spec.md --new                    # fresh conversation
git apply -R .gemini-runs/my-task/round-2/changes.patch                              # revert one round
```

## How `gemini-run` handles failures

| Situation | Handling |
|-----------|----------|
| Gemini ran a non-allowed command (turn aborted, empty output) | Resumes the same conversation and tells Gemini to continue without that command. |
| Soft time limit (`GEMINI_TIMEOUT`) reached | Resumes and asks Gemini to finish the remaining work. |
| `agy` hangs | Killed at `GEMINI_HARD_TIMEOUT`, then resumed. |
| API error, invalid output, non-`SUCCESS` status | Retries with backoff (15 s, 30 s, ...). |
| Model out of quota | Marks the family as exhausted until the reset time `agy` reports ("Resets in 152h2m0s"; `GEMINI_QUOTA_COOLDOWN_MIN` if none) and continues the round with the next of `flash → hydrogen → neon → argon → sonnet → opus`. Exit status 3 when none is left. |
| `sonnet`/`opus` requested while Gemini has quota | Refused (exit status 2). |
| Wrong model id | Fails fast with the list from `agy models` (cached for a day). |
| Two rounds at the same time | Refused (a lock prevents mixed diffs). |

Up to `GEMINI_MAX_ATTEMPTS` attempts per round (default 3). Each round's diff is computed
from snapshots of the whole working tree, so it contains exactly what Gemini changed,
including new files, without touching your git index.

## Customization

- **Models, quota fallback chain, effort, limits, Argon on/off:** `.claude/gemini/config.env` in each repository.
- **Project conventions for Gemini:** `.claude/gemini/PROJECT.md` in each repository.
- **Commands Gemini may run:** edit `agy-allow.txt` here and reinstall, or add `command(...)`
  rules to `~/.gemini/antigravity-cli/settings.json`. Keep it read-only; verification is
  the supervisor's job.
- **Rules for everyone:** edit the files under `template/` here and run `install.sh` again
  in each repository to update.

## Repository layout

```
install.sh                    installer / updater / uninstaller
template/
  CLAUDE.local.md             block appended to the target's CLAUDE.local.md
  .claude/settings.local.json permissions merged into the target
  .claude/gemini/             rules, wrapper, config, templates
  .claude/skills/gemini-implement/SKILL.md
```
