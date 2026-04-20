@echo off
REM ============================================================
REM  make_user_config.bat
REM
REM  Creates a personal copy of the config template so you can
REM  customise the pipeline (k-levels, tau, iteration budgets)
REM  without modifying the canonical paper_main.yml.
REM
REM  Creates: config/my_config.yml
REM    (template from config/templates/user_config_template.yml)
REM
REM  After editing config/my_config.yml, run with:
REM    SET THRESHOLD_RUN_MODE=my_config
REM    Rscript src/pipeline/run_threshold_search.R
REM
REM  See config/README.md for all available settings.
REM
REM  Run from the repo root:
REM    make_user_config.bat
REM ============================================================

cd /d "%~dp0"

IF EXIST "config\my_config.yml" (
  echo config\my_config.yml already exists.
  echo Delete it first if you want a fresh copy.
  exit /b 0
)

copy "config\templates\user_config_template.yml" "config\my_config.yml"
IF %ERRORLEVEL% NEQ 0 (
  echo ERROR: Could not create config\my_config.yml
  exit /b 1
)

echo.
echo ============================================================
echo  Created: config\my_config.yml
echo.
echo  Next steps:
echo    1. Open config\my_config.yml and adjust settings
echo       (k_levels, tau, iterations, output_dir, mode name)
echo    2. Set the run mode and run the pipeline:
echo         SET THRESHOLD_RUN_MODE=my_config
echo         Rscript src/pipeline/run_threshold_search.R
echo.
echo  See config\README.md for documentation of all settings.
echo ============================================================
