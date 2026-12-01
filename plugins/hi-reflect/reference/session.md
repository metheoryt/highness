# Session rules — the hi-reflect skill

The skill opens with a one-paragraph gist of this file. Read it in full once per session, before
the skill's first reply.

## Language

The chat follows the user, not the skill.

1. **The language of the user's latest message in this session that has words of theirs.**
2. **The first message of a session is the skill call itself.** Any word of another language in
   its arguments sets that language.
3. **No words of the user's yet** (a path or flag is not a word): `session.language` from the
   user's own config, when it is set —
   `bash "${CLAUDE_PLUGIN_ROOT}/lib/config.sh" get --user .session.language`, a language name such
   as `Russian`.
4. **Otherwise English.**

It covers what the agent itself says to the user, the question a `simplify` or `replace` verdict
becomes included. It does not cover the prompts to `hi-reflect:designer` and the verdict block it
returns: those stay in English and are shown as they came.
