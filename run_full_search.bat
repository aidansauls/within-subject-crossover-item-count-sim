@echo off
REM ============================================================
REM  run_full_search.bat
REM
REM  Runs the complete pipeline end-to-end:
REM    Step 1: Threshold search (all k-levels, full iter budgets)
REM    Step 2: Build authoritative threshold table
REM    Step 3: Generate figures and tables
REM
REM  Config: config/paper_main.yml
REM    - k = 5, 10, 15, ..., 50
REM    - tau = 0.30
REM    - Full iteration budgets (coarse=500, ..., final=5000)
REM
REM  WARNING: Step 1 is computationally intensive.
REM    Expected runtime: several hours depending on hardware.
REM    Results are written to outputs/threshold_search/paper_main/
REM
REM  Run from the repo root:
REM    run_full_search.bat
REM ============================================================

cd /d "%~dp0"

echo ============================================================
echo  Full pipeline: within-subject crossover item-count sim
echo ============================================================
echo  Config : config/paper_main.yml
echo  WARNING: Step 1 is computationally intensive (hours).
echo ============================================================
echo.

echo [Step 1/3] Threshold search (paper_main config)...
SET THRESHOLD_RUN_MODE=paper_main
Rscript src/pipeline/run_threshold_search.R
IF %ERRORLEVEL% NEQ 0 (
  echo ERROR: Threshold search failed. Check outputs/logs/ for details.
  exit /b 1
)
echo Step 1 complete.
echo.

echo [Step 2/3] Building authoritative threshold table...
Rscript src/pipeline/build_authoritative_thresholds.R
IF %ERRORLEVEL% NEQ 0 (
  echo ERROR: Authoritative table build failed.
  exit /b 1
)
echo Step 2 complete.
echo.

echo [Step 3/3] Generating figures and tables...
Rscript src/pipeline/make_item_count_outputs.R
IF %ERRORLEVEL% NEQ 0 (
  echo ERROR: Output generation failed.
  exit /b 1
)
echo Step 3 complete.
echo.

echo ============================================================
echo  Full pipeline complete.
echo  Results  : outputs/threshold_search/paper_main/
echo  Figures  : outputs/figures/
echo  Tables   : outputs/tables/
echo  Logs     : outputs/logs/
echo ============================================================
