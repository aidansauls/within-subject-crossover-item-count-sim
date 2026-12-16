# crossoverAccel 0.3.2: validation and scope

## Verified release

The standalone package was built and tested on Windows with R 4.5.2 and GCC 14.3.0 on 16 December 2026. The separately built 0.3.2 DLL had SHA-256 `ca022c0b9f674b66d1a251f5266c487733c5accf96a0257b7392f52bf3a59df8`. This identifies the tested build; compiler/linker metadata can cause a new build to have a different byte hash.

The source release preserves the tested executable R and C++ files byte-for-byte. Only public-facing package metadata and documentation have been updated. The C++ kernels are the stable historical 0.3.1 implementation, with centered moments used to avoid raw-moment cancellation in variance/SSE calculations. The 0.3.2 R layer applies rank-dependent Student-t inference and explicit validity contracts.

## Fixture evidence

The reported test covered four profiles, six participant counts (4, 5, 7, 10, 17, 50), two item counts (5, 40), and three latent shifts (0, .20, .80). All 144 paired fixtures passed (288 fused/direct estimator calls). Each API had 141 usable and three invalid inferential fixtures; invalid cases were handled by the explicit validity contract, not forced into valid results. The tests checked baseline score/RNG equality, unchanged common point-estimation fields, agreement with the reference inferential method, zero-SE/invalid-fit cases, negative-effect decisions, block API inheritance, and malformed public inputs.

The [fixture results](../validation/crossoverAccel-0.3.2/candidate_fixture_results.csv) record all 144 cases. The [original fixture test](../validation/crossoverAccel-0.3.2/test_public_candidate.R) and its support code are included for traceability. They reproduce the exact baseline comparison only with the preserved historical 0.3.1 DLL (hash bound by the test), separate 0.3.2 library, and digest package; the historical binary is not redistributed. This is evidence of the reported Windows test, not an assertion that an arbitrary rebuilt binary or other OS has passed.

Normalized LF SHA-256 for the tested compiled sources:

| File | SHA-256 |
| --- | --- |
| src/two_period_estimator.cpp | fa2dbe0bce08b60be1b7566cc713287a928a96d313235236f58866237dfb882c |
| src/init.cpp | 07fa1b3b09e1214ce885acc9592781cbafa26eeb7d5f48c1249dff03cc3b90e8 |
| src/Makevars.win | d87f70dc01d9700989deaba00905543d709029fd93b574107fed9f96f7e3ccb4 |

## Scientific limitations

The inferential reference is t with n minus the within-person design rank (A=3, B=2, C=2, D=1). Separate empirical calibration supports its use under the specified clean binary-score scenarios; it does not make small-sample binary-score inference exact. Degenerate estimates or standard errors can make inference unavailable, particularly at very small n.

The positive-lower-95%-CI event is directional detection for positive effects. It is not the same as two-sided null rejection. Invalid fits must not be silently removed from the all-generated detection denominator. Relative point-estimate accuracy and valid interval-based inference require distinct usability policies.

The scope is four specific complete-pair models, not arbitrary repeated-measures or mixed-model analysis. The clean generator omits attrition, carryover, practice, guessing, nuisance loadings and other departures from the stated model. The historical selected sample-size grid was generated with the earlier estimator/inference layer; the newer inference correction does not establish the grid that a fresh corrected search would select.

The full four-profile adaptive production runner is not migrated in this release. Historical checkpoints, original producing revisions, retained production evidence, and the separate revised manuscript/analysis deposit must be protected. This release adds a standalone validated numerical component; it does not replace the original simulation or retrospectively relabel old outputs.
