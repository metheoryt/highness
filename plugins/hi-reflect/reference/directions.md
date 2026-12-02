# Directions — data for another attempt

`/hi-reflect:reflect` pastes this whole file into the design prompt of every attempt after the
first. The designer picks one direction from the person's reason, or takes the one they named, and
names it in its reply. A direction is a way of thinking, not a mode: the skill and the designer run
the same way whichever is picked. To add one, add a `## name` heading and a short paragraph; nothing
else changes.

## Root

The default when the person gives no reason. Question the need itself: why is it there, and what
causes it? Remove the cause instead of treating the effect. Take "what if we do nothing" as the
baseline and say what it would cost.

## Subtract

What can be removed so that the need disappears or shrinks: a step, a file, a setting, a case,
a feature nobody uses. People systematically overlook solutions that take something away (Adams et
al., Nature 2021); look for one first.

## One mechanism

One general rule that covers the special cases. When the rejected designs handle cases one by one,
find the mechanism of which they are instances.

## Pre-mortem

Six months on, the design failed. Why? Name the likeliest failure, then design against it from the
start.

## Outside view

How others and neighbouring systems solve this problem, before designing: other tools, other
fields, the well-known patterns. When the person names this direction, the skill researches the
problem first (with `/hi-docs:research`, when installed) and passes the findings as `RESEARCH`;
design from them and from what the repo already holds, or from what you know when there are none.

## Move a constraint

Drop one constraint (bolder: break compatibility for a simpler whole) or tighten one ("one file
only", "no new state"), and design inside the new bounds. Say which constraint moved.

## Reversibility

The design that is cheapest to undo. Build the part that is needed now and defer the complex part
until there is data to decide it.

## Other eyes

Design for whoever meets it next: a newcomer reading the code, the on-call person at night, the one
who extends it in a year.
