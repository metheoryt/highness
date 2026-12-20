# What do people do badly in software development? — each term of highness's model names the weakness it makes up for

Asked in: https://github.com/metheoryt/highness/issues/438

## 2026-12-20

People hold a handful of things in mind at once, forget the code they wrote, lose most of their
context when interrupted, estimate too optimistically, reason through dozens of documented biases,
and judge their own competence and speed badly. These limits are old findings about human
cognition, so they do not change with the next model.

- [Cowan, "The magical number 4 in short-term memory", Behavioral and Brain Sciences 24(1), 2001](https://pubmed.ncbi.nlm.nih.gov/11515286/) —
  the limit of what a person holds in the focus of attention is about 3 to 5 chunks, not Miller's 7.
  The mechanism behind "cannot hold every detail of a large project".
- [Krüger et al., "Do You Remember This Source Code?", ICSE 2018](https://jacobkrueger.github.io/assets/papers/Krueger2018Remember.pdf) —
  60 open-source developers. Their familiarity with their own code fades over time; how much they
  remember depends on how often they edited it and how much of it they own. What is not written
  down is lost to its own author.
- [Parnin and Rugaber, "Resumption strategies for interrupted programming tasks", Software Quality Journal, 2011](https://sites.cc.gatech.edu/reverse/repository/resumptionstrategies.pdf) —
  about 10,000 recorded sessions. Only about 10% of sessions resumed coding within a minute after
  an interruption. A [follow-up](https://arxiv.org/pdf/1805.05508.pdf) reports 15 to 30 minutes to
  rebuild working context.
- [Jørgensen, "A review of studies on expert estimation of software development effort", 2004](https://web-backend.simula.no/sites/default/files/publications/SE.4.Joergensen.2004.c.pdf)
  and [Jørgensen 2007](https://web-backend.simula.no/sites/default/files/publications/Jorgensen.2007.2.pdf) —
  expert estimates are biased towards overoptimism. In one cited study, stated 90% intervals
  contained the actual effort only 60 to 70% of the time. Estimation accuracy showed no clear
  improvement over the years.
- [Mohanani et al., "Cognitive Biases in Software Engineering: A Systematic Mapping Study", IEEE TSE 46(12), 2020](https://arxiv.org/abs/1707.03869) —
  65 studies on 37 cognitive biases in software work, among them anchoring, confirmation bias in
  testing, and optimism in estimation. Research on how to counter them is scarce.
- [Chattopadhyay et al., "A Tale from the Trenches: Cognitive Biases and Software Development", ICSE 2020](https://doi.org/10.1145/3377811.3380330) —
  field observation: 953 of 2,084 developer actions (45.7%) involved at least one of 28 biases,
  as summarised in [arXiv 2504.18449](https://arxiv.org/pdf/2504.18449).
- [Kruger and Dunning, "Unskilled and unaware of it", Journal of Personality and Social Psychology 77(6), 1999](https://pubmed.ncbi.nlm.nih.gov/10626367/) —
  people least skilled in a domain overestimate their own performance most. Whether this is
  partly a statistical artefact is debated (see the caveat in [Koch 2026](https://arxiv.org/html/2603.29681)).
- [METR, "Measuring the Impact of Early-2025 AI on Experienced Open-Source Developer Productivity", 2025](https://metr.org/blog/2025-07-10-early-2025-ai-experienced-os-dev-study/) —
  randomized trial with 16 experienced developers on 246 tasks in their own repositories. With AI
  they took 19% longer. They expected a 24% speed-up, and afterwards still believed they had been
  20% faster. People misjudge their own speed with a tool.
- [Cisco code review study, as reported by SmartBear](https://smartbear.com/resources/white-papers/11-best-practices-for-peer-code-review/) —
  2,500 reviews of 3.2 million lines. Defects found per line fall sharply once a review exceeds
  200 to 400 lines. A vendor's reading of one company's data: weak evidence, but the only number
  found on review size.
- [Parasuraman and Manzey, "Complacency and Bias in Human Use of Automation", Human Factors 52(3), 2010](https://pubmed.ncbi.nlm.nih.gov/21077562/) —
  complacency occurs in experts as well as novices, and training or instructions do not prevent
  automation bias. A person's trust in a tool is a weakness of its own; the next file covers it.

**What this changes for us:** highness's person-side parts rest on lasting findings: write down
what a person would otherwise have to remember (Cowan, Krüger), keep each step resumable after an
interruption (Parnin), show reviewers small diffs (Cisco), and never let a person's sense of
their own speed or competence stand in for a measurement (METR, Kruger and Dunning).
