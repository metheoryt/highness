# A person who lacks the field's knowledge trusts the model: what is known, and what works? — the weakness highness meets most often, since its users decide on work they cannot fully judge

Asked in: https://github.com/metheoryt/highness/issues/438

## 2026-12-20

What is known: people over-rely on automation, and training or instructions do not prevent it.
Explanations and longer answers raise acceptance whether or not the answer is right. People
working with an AI judge their own performance worse, and those who know more about AI are more
confident and less accurate. What works, in part: making the person think before or while they
accept (cognitive forcing), making the answer cheap to verify, the model stating its own
uncertainty in the first person, and the person engaging with "why" questions. None of these
removes overreliance, and the most effective designs are the least liked.

What is known:

- [Parasuraman and Manzey, Human Factors 52(3), 2010](https://pubmed.ncbi.nlm.nih.gov/21077562/) —
  review. Automation bias is not prevented by training or instructions, affects teams as well as
  individuals, and complacency grows when other tasks compete for attention.
- [Lee and See, "Trust in Automation: Designing for Appropriate Reliance", Human Factors 46(1), 2004](https://pubmed.ncbi.nlm.nih.gov/15151155/) —
  trust guides reliance precisely when the system is too complex to understand fully. The aim is
  trust calibrated to the system's real reliability, not more or less trust.
- [Bansal et al., "Does the Whole Exceed its Parts?", CHI 2021](https://arxiv.org/abs/2006.14779) —
  when human and AI accuracy are comparable, explanations did not improve team performance and
  made people follow the AI more, including when it was wrong. Showing the AI's confidence did as
  well as explanations.
- [Steyvers et al., "What Large Language Models Know and What People Think They Know", 2024–2025](https://arxiv.org/abs/2401.13835) —
  people overestimate the accuracy of LLM answers (a calibration gap), and longer explanations
  raised their confidence without raising accuracy. Explanations that carry the model's own
  confidence narrowed the gap.
- [Dell'Acqua et al., "Navigating the Jagged Technological Frontier", 758 BCG consultants, 2023 (Organization Science 2026)](https://mitsloan.mit.edu/sites/default/files/2023-10/SSRN-id4573321.pdf) —
  on a task inside the AI's competence, quality rose about 40%. On a task outside it,
  consultants using AI were 19 percentage points less likely to reach the correct answer than
  those without.
- [Fernandes et al., "AI Makes You Smarter, But None The Wiser", 2024](https://arxiv.org/abs/2409.16708) —
  two studies (the second N=452) on reasoning problems. With an LLM, performance rose but people
  overestimated it; the usual Dunning–Kruger pattern vanished (everyone overestimated), and
  higher AI literacy went with more confidence and less accurate self-assessment.
- [Perry et al., "Do Users Write More Insecure Code with AI Assistants?", CCS 2023](https://arxiv.org/abs/2211.03622) —
  participants with an assistant wrote insecure code more often on four of five tasks, and were
  more likely to believe their code was secure. Those who trusted the AI less produced fewer flaws.
- [Lee et al., "The Impact of Generative AI on Critical Thinking", CHI 2025](https://advait.org/files/lee_2025_ai_critical_thinking_survey.pdf) —
  survey of 319 knowledge workers, 936 examples. Higher confidence in the AI went with less
  critical thinking; higher self-confidence went with more.
- [Shen and Tamkin (Anthropic), "How AI assistance impacts the formation of coding skills", 2026](https://www.anthropic.com/research/AI-assistance-coding-skills) —
  randomized trial, 52 mostly junior engineers learning an unfamiliar library. The AI group scored
  about 50% on the follow-up quiz against 67% without AI (d=0.74), with the largest gap on
  debugging. Those who asked follow-up and conceptual questions scored well; those who delegated
  code generation scored under 40%. The speed gain was not significant.

What works:

- [Buçinca et al., "To Trust or to Think", CSCW 2021](https://arxiv.org/abs/2102.09692) —
  199 participants. Cognitive forcing (deciding before seeing the AI's answer, waiting, asking for
  it on demand) cut overreliance more than explanations did, but did not remove it. People rated
  the most effective designs least favourably, and the benefit went mostly to people with a high
  need for cognition.
- [Vasconcelos et al., "Explanations Can Reduce Overreliance on AI Systems During Decision-Making", CSCW 2023](https://arxiv.org/abs/2212.06823) —
  five studies, N=731. People weigh the cost of checking against the cost of simply relying.
  Explanations reduce overreliance when the task is hard and the explanation makes checking
  cheap; making checking costly brings overreliance back.
- [Kim et al., "I'm Not Sure, But...", FAccT 2024](https://arxiv.org/abs/2405.00623) —
  404 participants. First-person uncertainty ("I'm not sure, but...") lowered agreement with the
  system and raised accuracy, by reducing (not removing) reliance on wrong answers. The impersonal
  form ("It's not clear...") had weaker, non-significant effects.
- Shen and Tamkin 2026, above: the way of using the AI mattered more than using it. Asking
  conceptual questions kept learning; delegating removed it.

**What this changes for us:** a person who cannot judge the options will accept the
recommendation, and asking them for consent checks nothing (Parasuraman and Manzey, Bansal). What
helps is a check that does not depend on their judgement, a decision put so that checking it is
cheap (Vasconcelos), the model's uncertainty said plainly in the first person (Kim), and short
answers rather than long ones (Steyvers). A person's own sense of where they are strong is
unreliable while working with an AI (Fernandes, Perry), so it cannot alone decide how much the
agent takes on.
