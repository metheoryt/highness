# How do tools show many coding agents at once, and let one person act on them? — the shape of a panel for highness

Asked in: https://github.com/metheoryt/highness/issues/777

## 2026-12-29

One queue ordered by attention, across repositories, rather than a kanban board. A question, a step
that cannot be undone, a thing ready for review and a thing done without the person stay visibly
different. The sources support the parts; no study was found that tests a panel of many agents as a
whole. Vendor docs say what a product does, not that it works; one issue or forum post is an anecdote.

- [Claude Code, agent view](https://code.claude.com/docs/en/agent-view) — vendor docs. A blocked row shows the
  question itself, with numbered answers, so the person can triage without opening it.
- [LangChain, Agent Inbox](https://github.com/langchain-ai/agent-inbox) — each item declares the replies it
  takes (accept, edit, respond, ignore), so no button is dead.
- [Cursor forum](https://forum.cursor.com/t/agents-window-sidebar-unusable-for-multi-repo-orchestration-no-recent-list-no-multi-chat-view-repo-groups-bury-active-work/166317) —
  one user's report: grouping by repository buries active work. [Another](https://forum.cursor.com/t/parallel-agents-plans-steal-focus-when-completing-disrupts-workflow-when-reviewing-multiple-plans/150407):
  finished plans stole the focus.
- [Orca, pull request 27509](https://github.com/stablyai/orca/pull/27509) — a cross-project "Needs you" section,
  proposed and not merged on this date. It would overlap with a panel of ours.
- [Raskin, "Never use a warning when you mean undo"](https://alistapart.com/article/neveruseawarning) — an essay:
  undo beats a confirmation, which becomes a habit.
- [NN/g, confirmation dialogs](https://www.nngroup.com/articles/confirmation-dialog/) — for what cannot be undone:
  name the target and the effect, put verbs on the buttons, preselect nothing.
- [Anthropic, Claude Code auto mode, March 2026](https://anthropic.com/engineering/claude-code-auto-mode) — people
  accept 93% of manual permission prompts, given as a sign of approval fatigue. The rate alone does not prove
  that the approvals are blind.
- [Buçinca et al., 2021](https://arxiv.org/abs/2102.09692) — a study: asking for the person's own judgement before
  showing the advice lowers overreliance; explanations alone did not clearly do so. People liked the most
  effective designs least. Showing advice on reversible questions and folding it on irreversible ones is our
  inference.
- [Iqbal and Bailey, 2008](https://experts.illinois.edu/en/publications/effects-of-intelligent-notification-management-on-users-and-their/) —
  a study: news held until a breakpoint in the work frustrates less than news at once.
- [Google Jules, plan review](https://jules.google/docs/review-plan/) — a plan is approved by itself when the person
  leaves the page. Silence as consent does not fit a step that cannot be undone (our inference).

Not found: a controlled comparison of lists, boards and timelines for many agents; error rates of batch approval or
of typing a word to confirm.
