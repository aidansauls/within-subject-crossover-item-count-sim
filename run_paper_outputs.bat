@echo off
REM ============================================================
REM  run_paper_outputs.bat
REM
REM  Generates all figures, tables, and summary outputs from
REM  the authoritative threshold results.
REM
REM  Prerequisites:
REM    - Pre-computed authoritative results are already committed
REM      at outputs/threshold_search/paper_main/final_thresholds_authoritative.csv
REM    - No simulation run is required to regenerate figures and tables.
REM    - To reproduce from scratch instead, run run_full_search.bat first.
REM
REM  Output parent folder (default: item_count_paper):
REM    By default, outputs go to outputs/item_count_paper/.
REM    To use a different parent folder, set OUTPUT_PARENT before running:
REM      SET OUTPUT_PARENT=my_custom_run
REM      run_paper_outputs.bat
REM    This writes to outputs/my_custom_run/ instead.
REM    The internal structure (figures/main/, tables/supplement/, etc.) is unchanged.
REM
REM  Run from the repo root:
REM    run_paper_outputs.bat
REM ============================================================

cd /d "%~dp0"

IF "%OUTPUT_PARENT%"=="" SET OUTPUT_PARENT=item_count_paper

echo ============================================================
echo  Generating paper outputs
echo  Output folder: outputs/%OUTPUT_PARENT%/
echo ============================================================
echo.

Rscript src/pipeline/make_item_count_outputs.R
IF %ERRORLEVEL% NEQ 0 (
  echo.
  echo ERROR: Output generation failed.
  echo Ensure final_thresholds_authoritative.csv exists in
  echo outputs/threshold_search/paper_main/
  echo If missing, run run_full_search.bat to regenerate it.
  exit /b 1
)

echo.
echo ============================================================
echo  Done. See outputs/%OUTPUT_PARENT%/figures/ and outputs/%OUTPUT_PARENT%/tables/
echo ============================================================
