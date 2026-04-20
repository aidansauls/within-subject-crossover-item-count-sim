@echo off
REM ============================================================
REM  smoke_test.bat
REM
REM  Fast end-to-end pipeline validation (~2-5 minutes).
REM  Run this after setup.bat to verify everything works.
REM
REM  Uses: config/smoke_test.yml
REM    - k=10 only, reduced iteration budgets
REM    - Outputs go to outputs/threshold_search/smoke_test/ (gitignored)
REM
REM  WARNING: smoke-test outputs are for validation only.
REM           DO NOT use them for any analysis.
REM
REM  Run from the repo root:
REM    smoke_test.bat
REM ============================================================

cd /d "%~dp0"

echo ============================================================
echo  Smoke test: within-subject crossover item-count pipeline
echo ============================================================
echo  Config : config/smoke_test.yml
echo  Mode   : smoke_test  (5 criteria, reduced iter budgets)
echo  K      : 10 only
echo  Output : outputs/threshold_search/smoke_test/  [gitignored]
echo  WARNING: NOT for scientific use.
echo ============================================================
echo.

SET THRESHOLD_RUN_MODE=smoke_test
Rscript examples/run_smoke_test.R
IF %ERRORLEVEL% NEQ 0 (
  echo.
  echo ERROR: Smoke test failed.
  echo Check the output above for details.
  exit /b 1
)

echo.
echo ============================================================
echo  Smoke test passed.
echo  See outputs/threshold_search/smoke_test/ for results.
echo  These outputs are for validation only.
echo ============================================================
