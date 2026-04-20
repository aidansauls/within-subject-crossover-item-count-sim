# config/

This directory contains all runtime settings for the pipeline.
Settings are in YAML. Logic is in `src/`.

## Files

| File | Purpose |
|------|---------|
| `paper_main.yml` | Canonical paper run — all 10 k-values, full iteration budgets |
| `smoke_test.yml` | Fast validation run — k=10 only, reduced budgets, ~2–5 min |
| `templates/user_config_template.yml` | Starter template for custom runs |

## How the pipeline selects a config

The pipeline reads the config named by the `THRESHOLD_RUN_MODE` environment
variable. If not set, it defaults to `paper_main`.

```
SET THRESHOLD_RUN_MODE=paper_main   ← loads config/paper_main.yml
SET THRESHOLD_RUN_MODE=smoke_test   ← loads config/smoke_test.yml
SET THRESHOLD_RUN_MODE=my_config    ← loads config/my_config.yml
```

The launchers (`smoke_test.bat`, `run_full_search.bat`) set this automatically.

## Creating a custom config

Run `make_user_config.bat` to copy the template to `config/my_config.yml`,
then edit that file. Set `THRESHOLD_RUN_MODE=my_config` before running.

## What each setting controls

```yaml
mode:        # name used in log headers and output directory
k_levels:    # list of item counts (k) to search
tau:         # treatment effect (Cohen's d); fixed for this release
output_dir:  # where results are written (relative to repo root)
iterations:
  coarse:    # Monte Carlo reps for initial grid scan
  refine:    # reps for midpoint bisection (wide brackets)
  confirm:   # reps for midpoint bisection (narrow brackets)
  final:     # reps for integer confirmation and stability window
smoke_test:  # true = validation only, outputs are NOT for analysis
```

## Notes on tau

`tau` is configurable per run via the YAML. Multi-tau sweeps (running all
k-levels at several tau values automatically) are not implemented in this
release. To compare tau values, run the pipeline separately for each tau
and set distinct `output_dir` values.
