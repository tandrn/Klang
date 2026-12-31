---
name: klang-development
description: Coordinate Klang engineering tasks that benefit from subagents or independent review, choosing a bounded team, assigning ownership, and verifying the integrated result.
---

# Klang development workflow

Use project AGENTS.md as the standing authority for autonomous team selection. The lead
chooses the team and remains responsible for the completed task. For simple work, stay solo.

Start from the repository's [.agent memory protocol](../../../.agent/README.md) and current
STATE. Include delegation and integration in the session budget; the concurrency cap is not
a target or extra quota. Pass children only the relevant task packet and role instructions.
Only the lead updates shared memory after checking their evidence.

## Choose a team before delegating

Consider coupling, uncertainty, write overlap, verification needs, and likely coordination
cost. Count the lead in team size. Choose roles for deliverables, not permanent personas.

| Task shape | Starting team |
| --- | --- |
| Small, clear, local change | Lead only |
| One bounded unknown or one material review | Lead + researcher or reviewer |
| Substantive fix needing investigation and independent review | Lead + researcher, then a fresh reviewer |
| Independent changes with clean ownership boundaries | Lead + isolated implementer(s); review the integrated result |

Keep at most three children active, subject to a lower runtime limit. This is a cap, not a
target. Prefer one to three agents in total. Add a child only for an uncovered independent
deliverable. Retire/cancel work that is no longer needed. Children do not recursively delegate
unless explicitly tasked to do so. After repeated unproductive feedback, revisit the evidence
and task boundaries instead of spawning another copy of the same investigation.

Tell the user the chosen roles and their purpose before spawning. Do not ask for permission
again merely to choose a team within the already authorized task. Honor a request for solo
work immediately. Team choice does not expand the task or authorize external actions.

## Roles and runtime routing

Role definitions are the developer_instructions fields in:

- [Researcher](../../../.codex/agents/klang_researcher.toml): one question, evidence and uncertainty.
- [Implementer](../../../.codex/agents/klang_implementer.toml): one independent outcome, owned files and checks.
- [Reviewer](../../../.codex/agents/klang_reviewer.toml): an independent review of a fixed snapshot.

Use a native same-provider child for shared-checkout research/review when the runtime supports
it. For a separate worktree or another explicitly requested provider/settings, use the host's
delegation tool. In T3, inspect orchestrator_capabilities once before the first delegate_task;
use isolation=worktree for isolated implementation. Do not substitute top-level threads,
launch shell worktrees, or change global model/auth configuration to simulate delegation.

Standalone Codex can discover .codex/agents/*.toml in the repository; its project config
requires a trusted project and a launch directory inside this repository (or -C pointing
here). A T3 task name or role enum does not prove that a custom TOML file was loaded.
If no custom-agent selector exists, read the selected TOML and pass its developer_instructions
explicitly in the child task. Keep the runtime's existing model/provider/permission defaults;
do not introduce a different model or provider without a user request. In standalone Codex,
explicit spawn settings precede agents.default_subagent_model/default_subagent_reasoning_effort,
which precede parent settings. These role files add no model or reasoning override.
Researcher/reviewer read-only instructions do not create a separate sandbox.

## Define the contract and protect existing work

Before writes, identify the Git root, working changes, task outcome, and evidence needed.
Each child task must specify:

- Concrete outcome/question, relevant context and exclusions.
- Repository/checkout, baseline and any uncommitted state it needs to see.
- Allowed paths and whether it may edit; shared resources it may use, if any.
- Acceptance checks and a finite deliverable, including blockers and uncertainties.
- Report: findings or changed paths, file/source references, checks actually run, and open risks.

Use one writer in a shared checkout. Read-only helpers may work alongside the writer on
independent questions. Freeze the files under review while a reviewer examines them.
Parallel writers need tool-managed isolated worktrees and disjoint ownership.

Dirty files stay lead-owned by default. Prefer independent clean paths for an isolated
implementer. A worktree starts from a commit, excluding current uncommitted work. If a child
must depend on that work, provide the complete binary diff against its base plus required
untracked files and confirm the exact baseline; otherwise keep the implementation with the
lead. Do not make an unrequested commit to prepare a child checkout. Integrate only the
child's delta against its supplied baseline, preserving pre-existing work.

Keep a tightly coupled bug's reproduce/diagnose/fix/test loop with one owner. Delegate a
specific side question or fixed-snapshot review; do not relay the whole bug through a chain
of reproducer, diagnostician, fixer and tester.

## Verify and integrate

The lead owns simulator/device control and grants any build/test resource explicitly.
Serialize work using the same destination, DerivedData, result bundle, test library or
recording. Give authorized independent checks unique outputs. Child summaries do not replace
the primary exit status, assertions, logs or visual evidence needed for acceptance.

For simulator/emulator interaction, follow the current host device-tool instructions; T3
uses device_list/device_open and the bound agent-device command. Project test runners remain
valid for tests. Device recipes in historical handoffs do not override current tool rules.

Run only checks relevant to the change. Documentation/configuration work does not require
an application build. For SwiftUI motion, inspect the actual transition and relevant tests;
for sound, haptics or refresh-rate claims, obtain appropriate physical-device evidence.
Preserve the installed application's library and use authorized media or silent fixtures.

Use a fresh independent reviewer for substantive behavior, data, playback, concurrency or
workflow changes. Provide the original brief and the actual fixed diff/artifacts, not only a
conclusion to confirm. A separate-checkout review must receive any required unpublished patch
and untracked files. Fix concrete findings and recheck changed areas. Small copy/formatting
changes do not require review agents. Do not weaken an assertion merely to make a test pass.

Finish with the concrete outcome, checks actually run, material limitations and any unfinished
work. Distinguish inspection, tests, visual evidence and physical-device verification.
Do not claim that native custom-role discovery, performance gains or cost savings were
verified solely because one manually instructed child completed a task.

## Calibrate from real use

For initial substantive tasks, note whether delegation reduced investigation time or found a
real issue, and whether coordination/conflicts outweighed that benefit. Record elapsed time
or token use only when measured. Adjust later team choices from this evidence; there is no
claim that a larger team is faster. Reference principles: [sources](references/sources.md).
