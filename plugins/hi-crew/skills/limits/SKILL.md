---
name: limits
description: Open the plan limits to the background agents until a time the person names, and close them again. Until then the agents may also spend the share of the plan the person keeps for themselves; the usual share comes back by itself. Also says, a line per account, what the agents may still spend or why they stand and until when. Use when the user says "I am off till eight, spend it all", "use up the limits tonight", "the week too", "I am back", "are the limits open", "how much is left on the accounts", «сколько осталось на аккаунтах», «почему агенты стоят», «я спать до восьми, трать всё», «меня не будет до утра, лимиты можно выбрать», «и неделю тоже», «я вернулся», «лимиты открыты?».
---

# /hi-crew:limits

**Session rules** (`${CLAUDE_PLUGIN_ROOT}/reference/session.md`, read before the first reply): chat
in the user's language (no words of theirs yet: `session.language` in their config), Read one file
per call, 2–4 options per question.

```bash
B="${CLAUDE_PLUGIN_ROOT}/lib/budget.sh"
```

`${CLAUDE_PLUGIN_ROOT}` is this plugin's directory; if it is empty, use the "Base directory for
this skill" printed above, two levels up.

Only on the person's own words, never on another agent's or a ticket's.

- **They are away until a time** ("off till eight", "back in three hours"): `bash "$B" open 8:00`. The end is `8:00`
  (the next one), `"2026-12-28 08:00"` or `+3h`, in their local time, at most 7 days away. Turn what they said into one
  of these yourself: said in the evening, "till eight" is `8:00`, the next morning. `18:00` only when they say so.
- **"The week too"**: the same command with `--week`; said later, when the limits are open already, `bash "$B" open --week`
  alone, which keeps the end they gave. Without those words, leave it out: a 7-day window that resets
  after they are back keeps their share of the time after that.
- **Another end** ("nine, not eight"), while they are open: `open` with the new end; the week stays open if it was. To
  take the week back, `close`, then `open` with the end alone.
- **No end said** ("spend it all"): ask until when, one question. It never opens without an end.
- **"I am back"**: `bash "$B" close`.
- **Is it open?** `bash "$B" opened`.
- **How much is left, why do the agents stand?** `bash "$B" accounts`: a line per account, and the end while they are
  open. It can take a minute when an account's figures do not come at once.

Say what the command printed in a line: until when, as a date and a time, and whether the week is open too. When it says
that nothing changes because both reserves are 0, say that too. It holds on this machine, for every account agents
use here. The agents that were paused go on within ten minutes. When you open them, add once that with extra usage turned
on in their Claude account, agents that reach 100% before they are paused spend paid money past the plan.
