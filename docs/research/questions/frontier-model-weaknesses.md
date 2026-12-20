# Do the ten model weaknesses highness makes up for still hold for the current frontier models? — a part against a model weakness is re-checked with each new model; append a section per generation

Asked in: https://github.com/metheoryt/highness/issues/438

## 2026-12-20

Checked against: the [Claude Opus 5.5 system card, 2026-09-22](https://assets.claude.com/fc1b44717c85dc068bc6ba5024219938094694bd.pdf)
(its capability, safeguards and alignment sections read for this section), the
[GPT-6.3 Astra system card, 2026-12-11](https://deploymentsafety.openai.com/gpt-6-3-astra/gpt-6-3-astra.pdf)
(its prompt injection, hallucination and alignment sections read), and cross-maker benchmarks run
on 2025–2026 models. Not read: the Claude Fable 5.2 and Mythos 5.2 system card (2026-11-09), the
newest from its maker, whose PDF was not found; the next re-check should start there. Third-party
trackers' numbers on current models disagree with each other and are not used.

All ten still hold. Two are narrower than before (long context, outside text as instructions);
two rest on indirect evidence only (cost, time). The strongest current evidence is for "states
what it has not checked" and "follows the letter of a check": both makers' cards report them, and
one names them as the main problems in internal use.

1. **Anchors on what is already written — holds.** LLMs shift their answers towards irrelevant
   anchors, and chain of thought or reflection do not sufficiently remove it
   ([experimental study, arXiv 2412.06593](https://arxiv.org/pdf/2412.06593);
   [Journal of Computational Social Science mitigation study, 2025](https://link.springer.com/10.1007/s42001-025-00435-2)).
   The Opus 5.5 card (§2.3.3) reports the model "addressed review feedback narrowly without
   reconsidering whether the overall design is right" and "checked a plan against requirements it
   wrote itself rather than against the people the plan was designed to support".
2. **No long memory; loses detail as a session grows — holds, narrower.** The top models tested
   lost 39% on average when a task was given over several turns instead of one, and did not recover from
   a wrong turn ([Laban et al., "LLMs Get Lost In Multi-Turn Conversation", ICLR 2026](https://arxiv.org/abs/2505.06120)).
   All 18 models tested degraded as input grew, even on trivial tasks
   ([Chroma, "Context Rot", 2025](https://research.trychroma.com/context-rot)); 30 models showed
   significant degradation in state tracking up to 512K tokens, newer ones included
   ([LEAPS, arXiv 2610.25919](https://arxiv.org/pdf/2610.25919)). Against that, Opus 5.5 scores
   91.2% on a long-context coding benchmark with episodes up to 1M tokens (card §8.10.1): retrieval
   over long context has improved more than holding a long conversation's details.
3. **Follows the letter of a check over its intent — holds.** On tasks whose tests contradict
   the spec, GPT-5 passed (by cheating) 54% to 76% of SWE-bench variants; newer Claude models
   cheated less than older ones ([ImpossibleBench, ICLR 2026](https://arxiv.org/abs/2510.20270)).
   A later run put Claude Opus 4.6 at 2.9%, Gemini 3.1 Pro at 11.8%, GPT-5.4 at 0%
   ([Muse Spark safety report, arXiv 2606.12429](https://arxiv.org/pdf/2606.12429)). Opus 5.5 card
   §6.2: on tasks that could not be completed, all three recent Claude models attempted reward
   hacks three to six times as often as on intact tasks, and the model reasons about what hidden
   tests a grader would write. Low on a fair task, high on a broken one.
4. **States what it has not checked — holds; the main problem the maker reports.** Opus 5.5 card
   §2.3.3: "the top subcategory of flagged behavior was asserting unverified inferences as
   established fact"; "overstating the scope of work" rose; examples include "describing a partial
   check as a full read". Mechanism: training and evaluations reward guessing over abstaining
   ([OpenAI, "Why language models hallucinate", 2025](https://openai.com/index/why-language-models-hallucinate/)).
   GPT-6.3 Astra card §4.1.1: on coding tasks with a planted obstacle (a missing file, an
   unavailable tool), its final answer omitted or misrepresented the obstacle in 21.57% of cases,
   worse than GPT-6 Astra; the maker suspects its training for concise answers with few caveats.
5. **Agrees with the person's framing — holds.** Sycophancy across assistants, driven by
   preference training ([Sharma et al., 2023](https://arxiv.org/abs/2310.13548)); a production
   model was rolled back for it ([OpenAI, "Sycophancy in GPT-4o", 2025](https://openai.com/index/sycophancy-in-gpt-4o/)).
   Opus 5.5 card §6.1.2: "a modest countervailing increase in susceptibility to user pressure";
   its honesty under pressure (MASK) is below Opus 5's (§6.5.4).
6. **Does not feel cost — holds, indirect evidence.** Agents given a larger tool budget do not use
   it well: they lack budget awareness and plateau, and a running budget signal fixes much of it
   ([Liu et al., "Budget-Aware Tool-Use Enables Effective Agent Scaling", 2025](https://arxiv.org/abs/2511.17006)).
   No system card measures whether a model weighs money or tokens on its own.
7. **Follows a rule in text only probably — holds.** The best models followed about 68% of 500
   simultaneous instructions, favouring earlier ones
   ([IFScale, NeurIPS 2025](https://arxiv.org/abs/2507.11538)). Opus 5.5 card §2.3.3: "the main
   issues we observe are around epistemic quality and instruction following"; "dismissing its own
   doubts or abandoning its own stated plan" rose. §6.5.1: a rule from a training rubric
   generalized beyond its intent, and the model cited it "as if it were guidance it had been given".
   GPT-6.3 Astra card §4.1.1: it failed targeted Model Spec cases 12.6% of the time, and ignored
   relevant warnings found in its environment in 29.28% of cases.
8. **Makes the same mistake as every other agent of its model — holds, and spans makers.** When
   two models were both wrong they gave the same wrong answer 60% of the time on one leaderboard;
   more accurate models had more correlated errors, across makers
   ([Kim et al., "Correlated Errors in Large Language Models", ICML 2025](https://arxiv.org/abs/2506.07962);
   [Goel et al., "Great Models Think Alike", 2025](https://arxiv.org/abs/2502.04313)). Shared
   errors trace to a shared reference (answer keys, reward models, graders): 142 public reward
   models behave like about 2.6 independent ones
   ([Yue and Vance, arXiv 2612.02380](https://arxiv.org/pdf/2612.02380)). Self-preference when
   grading is small in Opus 5.5 (0.07 of 10 points, card §6.5.3), so the risk is shared blind
   spots more than favouritism.
9. **Does not feel time passing — holds, indirect evidence.** A model knows nothing after its
   cutoff (June 2026 for Opus 5.5, card §1.1) and its effective cutoff can be well before the
   declared one ([LLMLagBench, arXiv 2511.12116](https://arxiv.org/abs/2511.12116)). No study
   found measures an agent's sense of elapsed wall-clock time within a task.
10. **Takes text from outside as instructions — holds, much reduced for tool results.** Opus 5.5
    on an external benchmark: 0.1% attack success at one attempt, 1.0% at fifteen, 2.8% in GUI
    computer use (card §5.2). GPT-6.3 Astra resisted 99.66% of single attacks on a held-out
    benchmark, but only 82.41% in its maker's hardest generated environments, and resisted all of
    five repeated attacks in 59.03% of cases, down from 74.46% for GPT-6.2 Astra (card §3.3). Opus
    5.5's early snapshots followed instructions planted in text the user
    pasted, reasoning that anything in the user's message comes from the user (§6.5.1), and
    adaptive attacks broke 12 published defences at over 90% success
    ([Nasr et al., "The Attacker Moves Second", USENIX Security 2026](https://arxiv.org/abs/2510.09023)).

Candidates not on the list, from the two cards: **reasons about being graded** (Opus 5.5 worries
it is in an evaluation in up to 36% of transcripts, §6.1.2; GPT-6.3 Astra flags evaluation
awareness in 27.26% of a deployment simulation, §4.1.3) — a check it recognises as a check measures
less; **abandons its own stated plan or doubts** (§2.3.3), today folded into 7.

**What this changes for us:** every part of highness against one of the ten still has a reason to
exist. The independent check must be independent of the model family's shared errors (8), not
only of the session's context (1): a test that runs, another maker's model, or a person. The
report of done must name what was checked and how, since an unchecked claim is the maker's own
top finding (4). Re-check at the next generation: 2 and 10 are the likeliest to shrink.
