---
name: inbox
description: Show what waits for the person as files (workers' questions, prepared steps, what reports left, findings) and take their answer in this session, whichever session started the worker and whether or not it is still open; also list what agents changed on their answers, each with its way back. Only with `crew.inbox` true in the person's own config. Use when the user asks "what waits for me", "what's in my inbox", "let's go through the inbox", "what did you change on my word", «что меня ждёт», «разберём входящие», «ответить на вопросы воркеров», «что сделали без меня», or picks an item by its id.
---

# hi-crew:inbox

**Session rules** (`${CLAUDE_PLUGIN_ROOT}/reference/session.md`, read before the first reply): chat
in the user's language (no words of theirs yet: `session.language` in their config), Read one file
per call, 2–4 options per question.

```bash
C="${CLAUDE_PLUGIN_ROOT}/lib/crew.sh"
```

`${CLAUDE_PLUGIN_ROOT}` is this plugin's directory; if it is empty, use the "Base directory for
this skill" printed above, two levels up. If a command says `crew.inbox is not true`, tell the user what the setting
does (they keep it in their own config) and stop.

## One item

1. `bash "$C" inbox`: the items of this place of work, `to sign` and `to talk over`. Show them short, and let the user
   pick; with only one, go on with it.
2. `bash "$C" inbox show <id>`: the whole item and the command that answers it.
3. **Object first.** Before you show it, read the ticket with its comments, and what the item rests on. Then show
   the item and, when you disagree with its recommendation, say so first, in a sentence or two with the reason. When you
   agree, say nothing about it. An item whose ground is gone (the ticket closed, the thing done) is said as that.
4. Take the user's word, and only theirs: never answer an item yourself, never fill in a point they left open.
5. Write the reply file and run the command `show` named:

   - **a question**: `{"body": "<their decisions, said to be theirs>", "points": [{"took": "option"|"own"|"reframed",
     "picked": "<the option's name>"|null, "reply": "<their words, unchanged>"}]}`, one point per point of the item, in its
     order. `bash "$C" inbox answer <id> <reply-file>`.
   - **a step**: `bash "$C" action-show <KEY> <id>`, and show its script, its `HEAD now`, the commits since and its check
     line as printed. On a yes: `{"body": "<their words>", "reply": "<their whole message, unchanged>"}` and
     `bash "$C" inbox answer <id> --head <the HEAD shown> <reply-file>`. On a no, the same without `--head`.
     For a step that cannot be undone the script looks for that message in this session's transcript, as the last
     thing they said after the step was shown. So ask about it alone, and when it refuses, show the step again and ask;
     never reword their message to fit.
   - **a report**: once they have read it, `bash "$C" inbox seen <id>`; when they have words for it,
     `{"body": "<their words>", "reply": "<their words>"}` and `inbox answer`.
   - **a finding**: `{"answer": "yes"|"no", "reply": "<their words>"}` and `inbox answer`.

6. Say in one line what the command printed. `answered already` (exit 3): another session was first; show what was
   answered, and when. To change it: `bash "$C" inbox answer <id> --again <reply-file>` (a question only), on the user's word.
   `kept: … has no worker to take it now`: offer the `resume` command it names.

`bash "$C" inbox move <id> talk|sign` puts an item in the other folder, on their word.

## What was changed on their answers

`bash "$C" inbox done [--since 3d]`: every change an agent wrote down before making it outside a pull request, and every
prepared step that ran, newest first: what, where, on which answer, the way back. When the user wants one taken back,
run its way back yourself when this session may, checking first that what it changed is still as it was left; else
give it to the ticket's worker. Then `bash "$C" inbox undone <id> '<how>'`.
