# Basis for the Klang workflow

Reviewed 2026-12-31. These sources inform the workflow; current runtime tools and project
instructions determine what is actually available. Do not interpret a course outline as a
completed lab or a benchmark as a measured result for Klang.

- OpenAI, [Subagents](https://learn.chatgpt.com/docs/agent-configuration/subagents.md):
  project-scoped roles, inherited settings, bounded tasks, context isolation, and caution
  with parallel writes. Source of the standalone TOML schema and the native thread limit.
- Anthropic, [Building effective agents](https://www.anthropic.com/engineering/building-effective-agents):
  start with a simple workflow; use orchestration/parallelism when task structure justifies it.
- Anthropic Academy, [Introduction to subagents](https://academy.claude.com/courses/introduction-to-subagents):
  bounded delegation, focused reports, and keeping tightly coupled debugging with one owner.
- MIT, [Agentic Coding](https://missing.csail.mit.edu/2026/agentic-coding/):
  primary feedback, context management, and isolation of parallel code changes.

The one-writer rule, device ownership, handling of the dirty working tree and visual evidence
requirements are project-specific choices for Klang. Team sizes are initial limits, not a
laboratory-certified optimum. Change them only when runtime capacity and actual outcomes
justify it.
