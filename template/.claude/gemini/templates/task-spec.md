# Task: <short imperative title>

## Goal
<1-3 sentences: what must exist or behave differently when this task is done, and why.>

## Context
Read these files before editing:
- `path/to/file.ext`: <why it matters: pattern to follow, function to call, type to reuse>
- `path/to/other.ext:120-180`: <specific region and why>

Existing conventions to follow:
- <error handling, logging, naming, typing, test framework, etc., with an example location>

## Scope
### Files to modify
- `path/to/file.ext`: <what changes here>

### Files to create
- `path/to/new_file.ext`: <purpose>

### Out of scope (do NOT change)
- <files, modules, behaviors or public APIs that must stay untouched>

## Detailed requirements
1. <Precise requirement: exact names, signatures, types, return values, side effects.>
2. <Behavior for normal input.>
3. <Edge cases: empty input, None/null, limits, duplicates, unicode, concurrency, etc.>
4. <Error handling: which exception/error type, message, and when.>

## Interfaces and contracts
```<language>
# Exact signatures / schemas / API shapes the implementation must match.
```

## Tests
- File: `path/to/test_file.ext`
- Add tests for:
  - <case 1: input -> expected output>
  - <case 2: edge case -> expected behavior>
  - <case 3: error case -> expected error>
- Existing tests that must keep passing: <suite or files>

## Acceptance criteria
The reviewer will verify each item. All must be true.
- [ ] <observable, verifiable criterion>
- [ ] <observable, verifiable criterion>
- [ ] All new and existing tests in <suite> pass.
- [ ] No changes outside the declared scope.

## Constraints
- Do not add new dependencies<, except: ...>.
- <Performance, compatibility, style or security constraints.>
