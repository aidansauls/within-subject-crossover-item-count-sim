# Methods Overview

**Study:** Item-count simulation for within-subject crossover educational designs  
**τ = 0.30 | k = 5–50 | 20 planning criteria | 5,000 Monte Carlo iterations per n-value**

This document gives a plain-language overview of what the simulation does,
how the design works, and what the outputs mean. For the full computational
details, see the scripts and R modules directly.

---

## What question does this study address?

The study asks a single practical question:

> Given a balanced 2×2 within-subject crossover design, how does the number
> of items on each test form affect the minimum sample size a researcher needs?

Specifically, the simulation estimates, for each item count k ∈ {5, 10, …, 50}
and each of 20 planning criteria, the smallest integer sample size n at which
the criterion is met with sufficient stability.

---

## Study design

Each simulated participant completes **two test forms** — one under a treatment
condition, one under a control condition — in counterbalanced order across two
time periods.

```
                Period 1          Period 2
Sequence AB:    Form A (Trt)      Form B (Ctl)
Sequence BA:    Form B (Ctl)      Form A (Trt)
```

Participants are randomly assigned with balanced allocation across four sequence
arms. The treatment/control order is fully counterbalanced, which eliminates
simple period confounding from the treatment estimate.

---

## Item response model

Test scores are generated using **two-parameter logistic (2PL) IRT**. Each
form has k items with discrimination and difficulty parameters drawn from
distributions representative of real educational assessments. Participant
ability is sampled from a standard normal distribution. The treatment effect
τ = 0.30 represents the increase in mean logit ability attributable to the
treatment condition.

---

## Outcome and analysis

The primary outcome for each participant is the **within-person score
difference** between their two periods (treatment minus control). The
statistical analysis uses a **linear mixed-effects model** (fitted via `lme4`)
with a random intercept per participant. This model estimates the treatment
effect and its standard error from the within-person contrast, controlling
for period and sequence.

Four summary metrics are computed across 5,000 Monte Carlo replications at
each n-value:

| Metric | Meaning |
|---|---|
| `sig_rate` | Proportion of replications where the 95% CI excludes zero (statistical power) |
| `es_within_30pct` | Proportion where the estimated effect falls within ±30% of the true τ |
| `es_within_20pct` | Proportion where the estimated effect falls within ±20% of the true τ |
| `es_within_10pct` | Proportion where the estimated effect falls within ±10% of the true τ |

---

## Planning criteria

A **planning criterion** is a (metric, probability target) pair. For example:

- `pow_95` — the power rate reaches at least 95%
- `p30_80` — the ±30% precision rate reaches at least 80%
- `p10_99` — the ±10% precision rate reaches at least 99%

The study evaluates 20 criteria in total: five probability targets
(50%, 80%, 95%, 99%, 100%) crossed with the four metrics above.

---

## Threshold search algorithm

For each (k, criterion) combination, the pipeline finds the **minimum stable
sample size** using an adaptive four-stage search:

1. **Coarse scan** — simulate at a sparse grid of n values to locate the
   approximate crossing region where the criterion transitions from unmet to
   met.
2. **Bracket bisection** — narrow the crossing region to a window of a few
   n-values.
3. **High-iteration confirmation** — re-run at 5,000 Monte Carlo iterations
   with an independent random seed to confirm that the candidate n meets the
   criterion stably.
4. **Stability check** — verify that the criterion remains met at at least two
   successive n-values above the threshold, ruling out spurious crossings.

The resulting minimum n is recorded as `first_n` (first meeting) and `stab_n`
(stable confirmation) in the output file.

---

## Key parameters

| Parameter | Value | Notes |
|---|---|---|
| τ (treatment effect) | 0.30 | Fixed; moderate effect on the IRT logit scale |
| k (items per form) | 5, 10, 15, 20, 25, 30, 35, 40, 45, 50 | 10 levels |
| Monte Carlo iterations (final) | 5,000 | Per n-value at threshold confirmation |
| Minimum valid n | 4 | Two estimable pairs required for paired crossover |
| IRT model | 2PL | Discrimination + difficulty per item |
| Analysis model | `lme4` linear mixed model | Random intercept per participant |

---

## What the outputs mean

The primary result, `final_thresholds_authoritative.csv`, answers:

> For a study with k items per form and a target criterion q, what is the
> minimum sample size n a researcher needs?

For example, a row with k = 20, criterion = `pow_95`, stab_n = 84 means:
with 20 items per form, a researcher needs approximately 84 participants to
achieve at least 95% power with stable reliability.

Figures translate this table into visual planning curves, threshold ladders,
and diminishing-returns summaries. Tables provide the same information in
structured form for direct use in manuscripts and grant applications.

---

## Scope limitations

- τ = 0.30 only. Other effect sizes are not examined in this paper.
- Clean simulation conditions only. Failure-mode analyses (attrition,
  carryover, noncompliance, etc.) are not part of this release.
- Item parameters are drawn stochastically; results represent the average
  behavior across the item-parameter distribution, not a fixed item bank.
