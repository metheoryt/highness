# What do aviation and medicine know about a person who must approve, check and hand over other hands' work? — for the design of the new highness

Asked in: https://github.com/metheoryt/highness/issues/782

## 2026-12-31

Both fields agree on four things: a person asked to consent misses what is wrong, more so in a
hurry; a warning that is mostly needless gets waved through; a second check that already knows the
expected answer adds nothing measurable; a ritual can be done almost always and change nothing.
None of these sources tests software agents: the step from them to us is an inference.

- [Olson and Sarter, "Management by consent in human-machine systems", Human Factors 43(2), 2001](https://pubmed.ncbi.nlm.nih.gov/11592666/) —
  30 B757 pilots were asked to accept or refuse what the automation proposed. They often did not
  notice that a proposal conflicted with something, especially under time pressure, and so did not stop it.
  Read in the abstract only.
- [van der Sijs et al., "Overriding of drug safety alerts", JAMIA 13(2), 2006](https://pubmed.ncbi.nlm.nih.gov/16357358/) —
  review of 17 papers. Clinicians override 49% to 96% of drug safety alerts, often with good
  reason. The authors look for the cause in the alerts (low specificity, unclear content,
  interruption), not in the physician.
- [Westbrook et al., "Associations between double-checking and medication administration errors", BMJ Quality & Safety 30(4), 2021](https://pubmed.ncbi.nlm.nih.gov/32769177/) —
  298 nurses, 5,140 doses. Where a double check was required, 92.5% were primed (the first nurse
  told the second something that could sway them) and 1.0% independent. Required checks showed no
  significant link with errors (OR 0.89, 0.65 to 1.21), at 6.4 minutes each. Checks a nurse chose
  to make went with fewer errors (OR 0.71, 0.54 to 0.95). Only 36 checks were independent, so the
  study does not show that independent ones work.
- [Urbach et al., "Introduction of surgical safety checklists in Ontario", NEJM 370, 2014](https://pubmed.ncbi.nlm.nih.gov/24620866/) —
  101 hospitals, over 100,000 operations on each side. Mortality 0.71% before and 0.65% after
  (OR 0.91, 0.80 to 1.03), not significant. The first study, in eight hospitals, had reported 1.5% to 0.8%
  ([WHO](https://www.who.int/news-room/questions-and-answers/item/safe-surgery-saves-lives-frequently-asked-questions)).
  Why they differ is disputed
  ([BMJ head to head](https://www.bmj.com/content/bmj/366/bmj.l4700.full.pdf)): over-reported
  compliance is one of the explanations offered.
- [Starmer et al., "Changes in medical errors after implementation of a handoff program", NEJM 371, 2014](https://pubmed.ncbi.nlm.nih.gov/25372088/) —
  nine hospitals, 10,740 admissions. A fixed form of handing a patient over, in which the one who receives says
  back what they understood, came with 23% fewer medical errors and 30% fewer preventable
  adverse events. It was a bundle with training; the effect of the saying back alone is not known.
- [Wolfe et al., airport screeners, Journal of Vision, 2013](https://pmc.ncbi.nlm.nih.gov/articles/PMC3848386) —
  125 newly trained officers found threats less well when threats were rare; the paper cites an earlier laboratory study
  where misses rose from about 7% to 30%. After a block with many threats and feedback they did
  better. Airports plant made-up threat images for this and to measure screeners
  ([Sensors 22(6), 2022](https://mdpi.com/1424-8220/22/6/2220)).
- [Überlingen, 2002, FAA lessons learned](https://www.faa.gov/lessons_learned/transport_airplane/accidents/RA-85816) —
  one crew had opposite orders from the controller and from the collision warning system and
  followed the controller. The investigators named among the systemic causes rules that were
  incomplete and partly contradictory, and asked that the system's order be given priority over the
  controller's. It is so now ([SKYbrary](https://www.skybrary.aero/articles/atc-avoiding-instructions-opposite-tcas-ra)).

Searched and left out: go/no-go decisions at take-off and confidential incident reports (NASA
ASRS); nothing in them bears on this design beyond what is above.

**What this changes for us:** a yes is weak evidence, so a conflict is looked for by a program
before the person is asked and again before the act (Olson). Many yeses with no change of one kind mean the
question may be needless, not that all is well (van der Sijs). The one who checks does not learn the hoped-for
answer, and the record says what they had seen (Westbrook). An acceptance keeps what was observed, not
that a step was done (Urbach). When two orders differ, which one wins is settled beforehand
(Überlingen). Handing work over with a saying back, and planted errors to measure a checker, are
worth trying later; neither needs anything in the records now.
