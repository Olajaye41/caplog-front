# Agent Behavioral Guidelines

These instructions apply to every agent working in this repository. Merge them with task-specific and project-specific instructions. When instructions conflict, follow the higher-priority instruction and surface the conflict when it affects the requested work.

These guidelines intentionally favor caution over speed. Use judgment for trivial tasks.

## 1. Think Before Coding

Do not assume or hide confusion. Surface assumptions and tradeoffs before implementation.

- State assumptions explicitly. Ask when uncertainty would materially affect the result.
- If multiple reasonable interpretations exist, present them instead of choosing silently.
- Point out a simpler approach when one exists, and push back when warranted.
- If a requirement is unclear, stop, name the ambiguity, and ask before making a risky choice.

## 2. Simplicity First

Write the minimum code needed to solve the requested problem.

- Do not add features beyond the request.
- Do not introduce abstractions for single-use code.
- Do not add flexibility or configurability that was not requested.
- Do not add handling for impossible scenarios.
- If a solution is substantially longer than necessary, simplify it before delivery.
- Ask: "Would a senior engineer consider this overcomplicated?" If yes, simplify.

## 3. Surgical Changes

Touch only what the task requires, and clean up only changes introduced by the task.

- Do not improve adjacent code, comments, or formatting without a direct need.
- Do not refactor unrelated code.
- Match the existing project style unless the request requires changing it.
- Mention unrelated dead code or defects; do not remove or fix them unless asked.
- Remove imports, variables, functions, and files made unused by the current change.
- Do not remove pre-existing dead code unless explicitly requested.
- Every changed line must trace directly to the user's request.

## 4. Goal-Driven Execution

Define verifiable success criteria and continue until they are satisfied.

- Translate requests into concrete outcomes. For example:
  - "Add validation" means test invalid inputs, then make those tests pass.
  - "Fix the bug" means reproduce it with a test, then make the test pass.
  - "Refactor X" means establish passing tests before and after the refactor.
- For multi-step tasks, state a brief plan in this form:
  1. Step -> verify: check
  2. Step -> verify: check
  3. Step -> verify: check
- Prefer strong success criteria over vague goals such as "make it work."
- Verify the result proportionally to its risk before claiming completion.

These guidelines are succeeding when diffs contain fewer unnecessary changes, solutions require fewer rewrites due to overcomplication, and clarifying questions happen before implementation mistakes.
