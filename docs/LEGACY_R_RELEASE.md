# Historical R-only release (April 2026)

The original public study remains intact. Its source, configuration, figures and 200-row threshold table were preserved without modifications when the standalone compiled backend was added.

- [Original README and complete reproduction instructions](https://github.com/aidansauls/within-subject-crossover-item-count-sim/blob/f705f0d494f261273a8267b7a76cbdc0d59083ae/README.md)
- [Frozen source tree](https://github.com/aidansauls/within-subject-crossover-item-count-sim/tree/f705f0d494f261273a8267b7a76cbdc0d59083ae)
- [Download only the original R workflow](https://github.com/aidansauls/within-subject-crossover-item-count-sim/archive/f705f0d494f261273a8267b7a76cbdc0d59083ae.zip)

The historical release addresses the original counterbalanced crossover scenario at its original item count, effect and planning criteria. It is not the later four-profile adaptive study. Its original thresholds and inference conventions are retained for historical reproducibility, not presented as revised sample-size advice. Subsequent four-profile work identified small-sample miscalibration of normal critical values and adopted a design-specific Student-t reference. The old runner has not itself been migrated or revalidated to implement that correction.

Use the [current compiled estimator](../accelerated_backend/) for new supported complete-pair estimator work. You do not need to install both.

For exact reproduction, use the frozen revision above. The same historical files also remain available in the current repository:

- [Quickstart](QUICKSTART.md)
- [Reproducibility guide](REPRODUCIBILITY.md)
- [Methods overview](METHODS_OVERVIEW.md)
- [Historical threshold table](../outputs/threshold_search/paper_main/final_thresholds_authoritative.csv)
- [Historical output map](OUTPUT_MAP.md)
