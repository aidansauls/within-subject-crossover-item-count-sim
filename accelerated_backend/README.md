# crossoverAccel 0.3.2 — public standalone estimator

Compiled C++17 scoring / complete-pair estimators with R orchestration. The numerical C++ source is byte-identical to the validated historical 0.3.1 source. Version 0.3.2 changes only the R inferential result layer to Student-t with n−r degrees of freedom (r = 3,2,2,1 for A–D). The Windows build and 144 paired fused/direct fixtures passed. See [validation and scope](../docs/CPP_BACKEND_VALIDATION.md) and the [installation instructions](../README.md).

## Supported contracts

- A: counterbalanced treatment order and alternate-form order; one treatment and one control observation, one A and B form per participant.
- B: counterbalanced treatment order, same form.
- C: pre/post with counterbalanced alternate-form order.
- D: pre/post with same form.
- Exactly two complete numeric scores per participant. Supply valid rank-identifiable allocations/coding, numeric 0/1 treatment or post, 1/2 period or occasion, A/B form strings as applicable; unique subject identifiers without missing values. Not a general mixed-model implementation.
- For clean DGP simulation supply finite item discrimination/difficulty columns; discrimination positive, no nuisance loading. Same-form profiles must receive identical bank objects.
- C/D estimate within-person change, not a separately identified causal treatment effect.

Public estimator entry points retain the raw compiled estimate, SE and diagnostic fields. `point_usable` and `inference_usable` are distinct. If inference is invalid, CI, statistic, p-value and decision fields are NA. Use `power_success_all_generated` for positive-lower-95%-CI detection rates across all generated fits; `two_sided_rejection_all_generated` is the separate two-sided rejection indicator. Both are FALSE when inference is invalid. Do not count invalid cases as usable inference; do not use the positive-only rate as the two-sided null rejection rate.

The rank-specific t reference is an empirically validated approximation for binary-score complete pairs, not a universal exact mixed-model test. See paper's calibration and scope. Historical four-profile production and V2 replay remain separate, frozen evidence.

## Important compatibility warning

Do not install this over a library used by historical 0.3.1 production. Do not use it to resume historical SEARCH/FINAL jobs. Existing orchestration, config version checks, checkpoint identities and audit logic have not been migrated to the new result schema. This is the standalone public estimator package, not a corrected drop-in adaptive threshold runner.
