# highness's domain model: its own form

This repo's model (`docs/domain.md`) follows the default form (`lib/domain-model-form.md`) in
everything; this file only adds two lines a term may carry, after its `Code:` line:

```markdown
Makes up for: <the weakness of a model or of a person this term makes up for>.
Leans on: <the product it relies on: Orca, Claude Code, git, the forge, the tracker>.
```

- **Makes up for:** says which weakness the term exists against. A part against a person's
  weakness lasts; a part against a model's is checked again with every new model; a part that only
  leans on a product goes when a handier one comes. The weaknesses and their evidence are in
  `docs/research/questions/`.
- **Leans on:** only when the term relies on a product beyond bash and jq.
- Both are an agent's inference until the owner confirms one, so they stay unmarked.
