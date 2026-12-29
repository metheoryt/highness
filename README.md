<p align="center">
  <img src="docs/assets/highness.png" alt="Highness, under a royal crown" width="400">
</p>

<h3 align="center">You reign. Agents do the work.</h3>

<p align="center">
  <a href="https://code.claude.com/docs/en/plugins"><img src="https://img.shields.io/badge/Claude_Code-plugins-261608" alt="Claude Code plugins"></a>
  <a href="plugins/hi/.claude-plugin/plugin.json"><img src="https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fraw.githubusercontent.com%2Fmetheoryt%2Fhighness%2Fmain%2Fplugins%2Fhi%2F.claude-plugin%2Fplugin.json&query=%24.version&label=version&color=be8c2d" alt="version"></a>
  <a href="https://github.com/stablyai/orca"><img src="https://img.shields.io/badge/workers_on-Orca-261608" alt="Workers run on Orca"></a>
  <a href="docs/development.md#requirements"><img src="https://img.shields.io/badge/bash-3.2%2B-261608" alt="bash 3.2 or newer"></a>
  <a href="docs/development.md#requirements"><img src="https://img.shields.io/badge/runs_on-Linux_%7C_macOS-261608" alt="Runs on Linux and macOS"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-be8c2d" alt="MIT license"></a>
</p>

One agent is a helper. Ten agents are ten chats you have to babysit. **highness** is a set
of plugins for [Claude Code](https://code.claude.com) that turns them into a staff, with you at its head.
You say what you want and settle the plan. Workers carry it to pull requests. Only the decisions that are
yours come back to you.

## Install

In a terminal, with an up-to-date [Claude Code](https://code.claude.com):

```
claude plugin install highness --marketplace metheoryt/highness
```

Then open a new Claude Code session in your repo. This checks what is missing on your machine and offers to set it up:

```
/hi-crew:setup
```

You need git, bash and jq ([versions](docs/development.md#requirements)). Workers also need
[Orca](https://github.com/stablyai/orca), an open-source app that runs many agents side by side; without it,
everything but `hi-crew` still works. Each worker is a Claude Code session of its own and spends your plan
like one.

## How it goes

1. **You say what you want.** `/hi:design` researches first, then brings you numbered proposals. You answer
   a whole round in one line: `ok`, `3b`, `go`. What you agreed on becomes a ticket.
2. **You hand out the work.** `/hi-crew:start 42` gives ticket 42 to a worker, in its own branch and its own
   copy of the repo. Start several; they do not get in each other's way.
3. **You decide what is yours.** A worker looks for the answer itself before it asks. When it does ask, you
   get options, what each one costs, and a recommendation.
4. **You get a pull request.** The worker has run the tests and been through the review. Merging is your call,
   unless your settings give it to the worker.

Come back after lunch, or after a week, and ask `/hi-crew:pulse`: what is done, what is stuck, what waits
for you, most urgent first.

## Commands

| When you want to | Say |
|---|---|
| settle how to build something | `/hi:design` |
| check that an idea is worth building, against a design by an agent that never saw it | `/hi:reflect` |
| give a ticket to an agent | `/hi-crew:start <ticket>` |
| see where everything stands | `/hi-crew:pulse` |
| review a pull request: the two to four things only you can judge | `/hi:brief <PR>` |
| research how others solve it, with sources | `/hi:research` |
| write a document people will understand | `/hi:write-doc` |
| see the copies of the repo in use, and clean up | `/hi-space:worktrees` |

You rarely need to type them: say it in your own words, in your own language, and the agent picks the
command.

## The plugins

The install above brings `hi`, `hi-crew` and `hi-space`. To add another, or to take only some instead, install
them by name, such as `claude plugin install hi-threads --marketplace metheoryt/highness`.

| Plugin | Install it to |
|---|---|
| `hi` | think, design, research, write and review with an agent |
| `hi-crew` | hand tickets to workers and keep track of them |
| `hi-space` | give every piece of work its own copy of the repo |
| `hi-guard` | stop agents from running `sudo` and whatever else you forbid |
| `hi-threads` | remember what was left unfinished, across all your sessions (a model call after every turn) |

## The rules of the realm

- **You decide, agents do.** You can hand over one kind of decision at a time, such as merging, and take it
  back ([how](docs/configuration.md#authority)).
- **The irreversible waits for your yes.** Workers are told to stop and ask first, and silence is not a yes.
  This is an instruction, not a lock: keep the keys to production away from agents.
- **"Done" is proven.** By a merged pull request or a passing check, not by an agent saying so.
- **Off until you ask.** Workers that start by themselves and automatic clean-up run only once you switch
  them on.

## Read more

- [Working with highness](docs/working.md): workers, what waits for you, what can run by itself
- [The plugins](docs/plugins.md) in full
- [Configuration](docs/configuration.md): settings, ticket trackers (GitHub, Jira, YouTrack), who may decide what
- [For a team](docs/working.md#for-a-team): one setup for everybody
- [The model](docs/model.md): what highness is for and where it is going, on one page
- [The domain model](docs/domain.md): the ideas behind it and the rules the code holds to
- [Orca, requirements and tests](docs/development.md)

## License

[MIT](LICENSE): use it, change it, build on it, at work too; keep the copyright notice. It comes as it is,
with no promise of support. Ideas and bugs are welcome as
[issues](https://github.com/metheoryt/highness/issues); pull requests are open to collaborators only.

The crown is from H. G. Ströhl's *Heraldischer Atlas* (1899, public domain, via
[Wikimedia Commons](https://commons.wikimedia.org/wiki/File:Royal_crown_-_Heraldischer_Atlas_(147953875).jpg)); the lettering is
set in Manufacturing Consent (OFL).
