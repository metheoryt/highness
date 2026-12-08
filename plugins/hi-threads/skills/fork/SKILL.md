---
name: fork
description: Split a side topic off the current conversation into a new tab — a new Claude Code session that carries this whole conversation, opened in a new Orca terminal of the same directory, on its own thread in the journal — so the main thread goes on here undisturbed and the side topic loses none of the context it grew from. Use when the user says "fork this", "take this to another tab", "open a side session for X", “вынеси в отдельную вкладку”, «обсудим это отдельно», «форкни», or invokes /hi-threads:fork. Also offer it yourself, in one line, when a second topic surfaces mid-conversation that the person wants to talk through but that would derail the current one and cannot go to a ticket worker yet; open it only on their yes. Args: the side topic.
---

# /hi-threads:fork

**Session rules** (`${CLAUDE_PLUGIN_ROOT}/reference/session.md`, read before the first reply): chat
in the user's language (no words of theirs yet: `session.language` in their config), Read one file
per call, 2–4 options per question.

```bash
TH="${CLAUDE_PLUGIN_ROOT}/lib/threads.sh"
```

`${CLAUDE_PLUGIN_ROOT}` is this plugin's directory; if it is empty, use the "Base directory for
this skill" printed above, two levels up.

## When to offer it

A side topic is one the person wants to discuss now, that is not the topic of this conversation,
and that is not ready to be a ticket for a worker. When one surfaces (they raise it, or your own
work turns it up), offer a fork in one line, naming the topic; do not start on the topic here.
Open one only on their yes. A side topic that is already a clear task goes to a ticket instead.

## Open it

The topic is a short title, 2–6 words, in the language of the conversation: it names the new tab
and the new thread. Run, from the session's own directory:

```bash
bash "$TH" fork "<topic>"
```

It copies this conversation into a new session (`claude --resume <this session> --fork-session`;
this session is left as it is), registers that session as its own thread with this session's
thread as its parent, and opens it in a new Orca terminal, titled after the topic, with an opening
that tells it to stay on the side topic. One line comes back:

- `opened <terminal> <session>`: say in one line that the side topic is open in the tab named
  after it, and go back to the main topic.
- `manual <line>`: no Orca here; give the person the line to run in a new terminal.

Nothing comes back into this session from the fork. Its thread is kept by the journal like any
other: `/hi-threads:where` and the agenda show where it stands and how it ended.
