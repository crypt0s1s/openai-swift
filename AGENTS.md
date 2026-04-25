# Agent Workflow

This project is developed through a coordinator-led multi-agent workflow.

## Coordinator Role

The main agent acts as coordinator. The coordinator should not make production
code changes directly unless the user explicitly overrides this rule. The
coordinator owns sequencing, context gathering, review routing, test verification,
and commits.

## Stage Workflow

For each implementation stage:

1. Spawn a planning sub-agent to create a concrete implementation plan.
2. Spawn a separate reviewer sub-agent to review and amend that plan.
3. Spawn a worker sub-agent to implement the approved plan.
4. Spawn a reviewer sub-agent to review the implementation patch.
5. If review finds issues, spawn a worker sub-agent to fix only those issues.
6. Run or confirm the relevant tests after the patch is clean.
7. Commit the completed, reviewed, passing slice.

Do not skip the plan-review or implementation-review steps for new stages.

## Scope Control

Keep each stage narrow and aligned with Go SDK parity unless the user explicitly
asks for broader behavior. Prefer small, reviewable endpoint or transport slices
over large multi-surface rewrites.

When a stage depends on shared foundations, implement the foundation first. For
example, multipart upload, binary downloads, and cursor pagination should land
before endpoint families that rely on them.

## Review Expectations

Plan reviewers should check API shape, Go parity, Swift package conventions, test
coverage, and deferred scope.

Implementation reviewers should prioritize correctness, behavioral regressions,
missing tests, and mismatches with the approved plan. Findings should include
file and line references where possible.

## Validation

Run `swift test` before committing any implementation slice. If tests cannot be
run, record the reason and do not present the slice as fully verified.

## Commits

Commit only after:

- the implementation has passed review,
- required fixes have landed,
- tests pass,
- the worktree contains only the intended slice.

Use concise commit messages that describe the completed parity slice.
