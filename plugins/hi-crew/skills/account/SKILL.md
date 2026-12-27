---
name: account
description: Move the live agent sessions on this machine (the coordinator, hi-crew workers, other work sessions) onto the Claude account Orca has selected, each resuming its own chat in its own Orca pane. Use after switching the Claude account in Orca (`orca account select` or the UI), when the user says "move my sessions to the new account", "switch the account for all agents", «перенеси сессии на новый аккаунт», «переключи агентов на другой аккаунт».
---

# /hi-crew:account

**Session rules** (`${CLAUDE_PLUGIN_ROOT}/reference/session.md`, read before the first reply): chat
in the user's language (no words of theirs yet: `session.language` in their config), Read one file
per call, 2–4 options per question.

Every shell call starts with `L="${CLAUDE_PLUGIN_ROOT}/lib"` (if that path does not exist:
`L="$("$HOME/.local/bin/highness" root)/lib"`). Orca only: without it, `account.sh` says so and
there is nothing to move.

After `orca account select`, a session already running stays on the old account. `account.sh
move` moves each one: it waits until the session is idle, types `/exit` into its Orca pane, then
`claude --resume <its session> <its own flags>`. Orca's pane shell starts `claude` on the
selected account. The pane keeps its terminal handle and the session its chat. An orchestration
worker's Dispatch does not survive the `/exit`, though: Orca fails it as soon as the worker's
Claude exits (measured on Orca 1.4.271, highness#110). For a hi-crew worker, the coordinator's
`crew.sh resume <KEY>` then gives the moved session a new Dispatch in the same pane; say so in
the report for each worker moved.

**Another organization.** When the selected account belongs to another organization than a session's,
or Orca does not name one of the two, moving would copy the session's whole history where that
organization can read it. So `move` does not:

- A hi-crew worker is stopped, and a new one starts in its workspace, on its branch and PR, told what
  is pushed, not pushed and not committed. Its chat stays behind, and what only the chat held is
  lost: say so in the report. It needs no `crew.sh resume` afterwards.
- For any other session the person decides, one by one (step 2). Never choose for them, and never
  answer the question Claude Code asks in a pane after a copy.

**Orca's own restart loses workers.** On a switch Orca can restart the sessions itself, but in a
new pane with a new terminal handle: the chat survives, a hi-crew worker's Dispatch does not
(orchestration reports it lost and fails it). Its setting "When you switch accounts while Claude
is running in terminals" decides: **Never restart** leaves every session for this skill; **Always
restart** restarts them on every switch; **Ask** shows a dialog only for a switch in the status
bar (untick the workers there) and restarts with no dialog for a switch made anywhere else,
`orca account select` included. `bash "$L/account.sh" restart-mode` reads it (`keep`, `restart`,
`ask`). Orca's restart also skipped some panes (measured: two started with `orca agent launch`
stayed on the old account), so run step 2 after any switch.

1. **Which account.** `bash "$L/account.sh" target` gives the selected account's config dir,
   email and organization. If the person wants another account and has not selected it yet, the
   switch is theirs to confirm (it changes which plan pays). Before you propose one,
   `bash "$L/account.sh" health` shows whether each of Orca's accounts can run: one row each,
   `*` on the selected one, then id, email, state and detail. `ok` (with the plan's figures),
   `limited` (a window spent, with its reset, or the usage limit reached), `dead` (why: payment
   past due, account disabled, not logged in), `unknown` (no figures, no verdict). Show the
   person each account's state; never propose a `dead` one. An account whose usage endpoint gives
   no figures costs one tiny `claude -p` to find out (`claude auth status` cannot tell: it says
   logged in for a past-due account). On their yes:
   `bash "$L/account.sh" select <id|email>` (the system sign-in by `system` or its email). It selects only when the setting is Never restart;
   otherwise it exits 4, selects nothing, and says why. Then give the person the choice: set Never
   restart in Orca's Settings → Accounts and you run `select` again, or they switch in the status
   bar and untick every worker in the dialog. Never write Orca's settings yourself. It also
   checks the account first: `dead` or `limited` exits 5 with the reason and selects nothing.
   Say why to the person; `select --force` only on their word, after they heard the reason.
2. **What would move.** `bash "$L/account.sh" move --dry-run` (add `--only <handle|session>` for
   some of them): `would-replace` (a worker), `left` (a worker that already reported) and `ask` rows are the
   sessions that change organization; `would-move` rows (handle, session, the relaunch line, any `lost
   connectors:`) and `self` for this session. `dialog` rows (step 3) can come first, and make it exit 1: a pane already waits on the
   person, and the rest can still move. It reads every agent pane's screen once, so it takes about
   10 seconds with 30 panes. Show the person the sessions as a short list: the workspace (from `account.sh
   sessions`, its cwd) and whether it is idle. Moving all of them is the default; ask only
   when they named some. For each `ask` row, ask the person (up to four sessions in one call) which it
   is, and what each costs:
   - **copy**: the chat goes on, and the new organization can read all of it. Pass `--copy <handle>`;
     Claude Code then asks once more in the pane, and only the person answers there.
   - **fresh from a summary**: a new session in the same pane starts from a summary the old session's own
     account writes. The summary is all that crosses; details it leaves out are lost. Pass
     `--fresh <handle>`.
   - **leave**: it stays on the old account. Pass nothing.
   This session can be one of them: when it coordinates workers it keeps its Run with either of the
   first two.
3. **Move.** `bash "$L/account.sh" move [--only …] [--copy …]… [--fresh …]… [--wait <seconds>]` (default wait 600). Each
   row:
   - `replaced`: the worker was stopped and a new one has the ticket, in the same workspace. When the
     row says Orca did not see it take its brief, look at its pane; never start it again.
   - `fresh`: a new session runs in that pane and reads the summary file the row names.
   - `ask`: the person has not decided on it, so nothing was done to it.
   - `left`: a worker that already reported; nothing to hand over. When its ticket needs more work:
     `bash "$L/crew.sh" resume <KEY> --replace`.
   - `moved`: running again on the new account. `lost connectors:` names the claude.ai
     connectors the new account does not have. The session has not been told: only the person
     learns it, from your report.
   - `busy`: still mid-turn when the wait ran out. Nothing was typed into it (that could answer
     a permission prompt). Offer to run the move again later.
   - `dialog`: the pane waits on a question only the person may answer, named in the row: the
     session belongs to another account, "Copy this session to …?", folder trust, external
     imports. Nothing was typed into it. Give the person the question and the pane; never answer
     it yourself. These rows also cover panes the move does not touch: a session already on the
     new account, or one that stopped before Claude Code listed it (session `-`). A hi-crew worker
     among them needs `crew.sh resume <KEY>` once the person has answered. When that refuses, since
     its Dispatch is still open, it only lost its brief to the question: the message that told of it
     has the command that gives it the brief. One on the account question
     whose chat is of another organization is replaced instead (above). The folder trust and
     the imports answer the person already gave move with each session; what nobody answered is
     asked here.
   - `skipped`: not in an Orca pane with Orca's claude wrapper, or its flags cannot be read back
     with certainty; the row says which: a flag highness does not know with a word after it (its value,
     or the prompt the session was started with), a value with a newline, or, on macOS, a value with a
     space, such as `--name "two words"`. The person restarts it by hand.
   - `failed` / `unconfirmed`: what the row says, with the pane to look at. Never retype into a
     pane without looking at it first.
   - `self`: this session. It moves in the background once this turn ends, so end the turn
     right after the report. Its log is the path the row names;
     the row also names the connectors it loses.
   Then `bash "$L/hold.sh" repoint <the selected account's config dir>`: workers the budget paused wait on that account
   now. A worker the watch placed on another account itself (`account` in its facts) is left where it is.
4. **Report.** Say how many moved, which are busy or need a hand, and the lost connectors, session by
   session; add that the sessions themselves do not know. When a session was copied to another organization, add one line: its first turn rereads its
   chat, so it is slower and costs more (Claude cannot reuse thinking written under another
   organization).

MCP servers configured in the repo or the user's settings (gortex and the like) do not change
with the account. Only the claude.ai connectors and the plan's usage do.
