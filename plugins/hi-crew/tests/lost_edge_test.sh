#!/usr/bin/env bash
# crew.sh resume-lost (lib/lost.sh), the edges found in highness#613: a worker that died while the budget had
# it paused, a forge that is down, a long run of the runner, an outcome that is not known.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_lost.sh"

# --- it died while paused: once the account is back, nothing but a resume can reach it
paused() { mkdir -p "$T/state/held"; jq -cn --arg w "$WS" --arg d "$T/acct" '{workspace: $w, session: "s", config_dir: $d, key: "AB-1", since: "now", via: "crew"}' >"$T/state/held/1.json"; }
lose; paused; live 90 20; run; idle 'dead while paused, the account still over its line'
live 20 20; run
check 'dead while paused, the account is back: resumed' "$(state)" '1|0'
check 'and its pause is over' "$(ls "$T/state/held" | grep -c .)" 0
# The new worker is paused at its first call, before the runner has its answer: that pause stays.
lose; paused; live 20 20; FAKE_PAUSES="$T/state/held/new.json" run
check "the new worker's own pause stays" "$(ls "$T/state/held")" 'new.json'
rm -f "$T/state/held"/*
lose; paused; live 20 20; FAKE_FAIL=1 run
check 'the resume started nothing: its pause is there again' "$(ls "$T/state/held")" '1.json'
lose; paused; live 20 20; FAKE_NOSAY=1 run
check 'whether it started a worker is not known: the pause of the dead one stays gone' "$(ls "$T/state/held" | grep -c .)" 0
lose; paused; ORCA_TERMINAL_HANDLE=term_1 bash "$C" resume AB-1 >/dev/null 2>&1
check 'resumed by hand: the pause of the dead one is gone too' "$(starts) $(ls "$T/state/held" | grep -c .)" '1 0'
rm -f "$T/state/held"/*

# --- no PR recorded, and the forge does not answer: not the same as no PR
G() { git -C "$WS" "$@" >/dev/null 2>&1; }
G init; G checkout -b feat/ab-1; G remote add origin https://github.com/acme/app.git
forge() { jq -n --arg c "cat '$T/prstate'" --arg v "$1 # {{BRANCH}}" '{crew: {pr_state: $c}, forge: {commands: {pr_view: $v}}}' >"$HIGHNESS_CONFIG"; }
noted() { bash "$C" record AB-1 '{"pr": null}'; }
lose; noted; forge 'exit 1'; run; idle 'no PR recorded, the forge is down: not now'
HI_NOW=$(($(date +%s) + 4000)) run; check 'down for over an hour: resumed all the same' "$(starts)" 1
lose; noted; jq -n --arg c "cat '$T/prstate'" '{crew: {pr_state: $c}, forges: {"git.example": {kind: "forgejo"}}}' >"$HIGHNESS_CONFIG"; G remote set-url origin https://git.example/acme/app.git
run; idle 'no PR recorded, no login for its forge: not now'
# A second remote may be the fork's parent: gh is asked of both, and says nothing.
G remote add upstream https://github.com/up/app.git; mkdir -p "$T/ghbin"; WAS=$PATH; PATH="$T/ghbin:$PATH"
printf '#!/bin/sh\necho asked >>"%s/gh.asked"\nexit 4\n' "$T" >"$T/ghbin/gh"; chmod +x "$T/ghbin/gh"
lose; noted; forge "echo '{\"state\":\"unknown\"}'"; G remote remove upstream; run; idle "the team's own command cannot tell: not now"
G remote add upstream https://github.com/up/app.git
lose; noted; forge "echo '{\"state\":\"none\"}'"; run; idle 'none in its own repo, and the parent is not known: not now'
check 'and gh was asked' "$(grep -c . "$T/gh.asked")" 1
G remote set-url upstream git@work:up/app.git; run; idle 'a parent behind an ssh alias, no login: not now'
printf '#!/bin/sh\necho "none of the git remotes configured for this repository point to a known GitHub host." >&2; exit 1\n' >"$T/ghbin/gh"
lose; noted; run; check 'no remote gh knows: its silence is not waited for' "$(starts)" 1
PATH=$WAS; G remote remove upstream
jq -n --arg c "cat '$T/prstate'" '{crew: {pr_state: $c}}' >"$HIGHNESS_CONFIG"
G remote set-url origin "$T/bare.git"; lose; noted; run; check 'an origin on no forge: nothing to wait for' "$(starts)" 1
G remote set-url origin git@host:project.git; lose; noted; run; check 'an origin that names no owner and repo: the same' "$(starts)" 1
lose; noted; forge 'exit 1'; run; idle "the same, but the person's own command was asked and failed: not now"
G remote remove origin; lose; noted; run; check 'no remote at all: the same' "$(starts)" 1
G remote add up https://github.com/acme/app.git; lose; noted; run; idle 'one remote, under another name: whether it has one is not known'
G remote remove up
G remote add origin https://github.com/acme/app.git
lose; noted; forge "echo '{\"state\":\"none\"}'"; run; check 'the forge says there is none: resumed' "$(starts)" 1
lose; noted; forge "echo '{\"state\":\"closed\",\"url\":\"https://forge/pr/1\",\"number\":1}'"; echo '{"state":"closed"}' >"$T/prstate"
run; idle 'its unrecorded PR was closed'

# --- another runner at work for more than half an hour
lose
# Each ticket's first question to the forge notes how old the lock is, then makes it old for the next one.
jq -n --arg c "grep -qs {{PR}} '$T/age' || { find '$W/lost.lock' -maxdepth 0 -mmin +30 | grep . >/dev/null && echo {{PR}} old >>'$T/age' || echo {{PR}} fresh >>'$T/age'; }; touch -t 202001010000 '$W/lost.lock'; cat '$T/prstate'" '{crew: {pr_state: $c}}' >"$HIGHNESS_CONFIG"
bash "$C" record AB-2 "$(jq -nc --arg ws "$WS" --arg root "$T/root" '{title: "Second", workspace: $ws, run: "run_aaa111", dispatch: "ctx_old", task: "task_t", agent: "claude", model: "opus", root: $root, pr: "https://forge/pr/2"}')"
rm -f "$T/age"; FAKE_FAIL=1 run
check 'the runner keeps its lock fresh from ticket to ticket' "$(cut -d' ' -f2 "$T/age" | tr '\n' ' ')" 'fresh fresh '

# --- Orca did not see it take the brief: how to give it is said with it
lose; FAKE_RSTATE=outcome_unknown FAKE_NSTAGE=input_typed HI_LOST_TAKEN=0 run
check 'the brief not seen taken: told, with the command that gives it' "$(state) $(cut -f5 "$W/events" | grep -c "this gives it: .*orchestration send --to 'dispatch:ctx_new1' --from 'term_1'")" '1|1 1'

# --- whether the resume made a worker is not known
lose; FAKE_NOSAY=1 run
check 'the outcome is not known: not told as a failure' "$(state)" '1|0'
exit "$fail"
