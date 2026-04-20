@echo off
REM ============================================================
REM  setup.bat
REM
REM  One-time environment setup. Run before anything else.
REM
REM  Checks:
REM    - R / Rscript is installed and on PATH
REM    - Required R packages are installed (installs if missing)
REM    - YAML config loader works
REM    - Pipeline config reads correctly
REM
REM  Run from the repo root:
REM    setup.bat
REM ============================================================

cd /d "%~dp0"

echo ============================================================
echo  Setup: within-subject crossover item-count pipeline
echo ============================================================
echo.

echo [1/3] Checking R installation...
Rscript --version
IF %ERRORLEVEL% NEQ 0 (
  echo.
  echo ERROR: Rscript not found on PATH.
  echo Install R from https://cran.r-project.org/ and ensure Rscript.exe
  echo is on your system PATH.
  exit /b 1
)
echo R found.
echo.

echo [2/3] Installing / checking required packages...
Rscript -e "pkgs <- c('lme4','lmerTest','ggplot2','dplyr','tidyr','purrr','readr','gt','knitr','gridExtra','parallel','yaml'); missing <- pkgs[!pkgs %%in%% installed.packages()[,'Package']]; if(length(missing)>0){ cat('Installing:',paste(missing,collapse=', '),'\n'); install.packages(missing, repos='https://cloud.r-project.org') } else { cat('All required packages are installed.\n') }"
IF %ERRORLEVEL% NEQ 0 (
  echo ERROR: Package installation failed.
  exit /b 1
)
echo.

echo [3/3] Verifying config loader...
Rscript -e "source('src/utils/load_config.R'); load_pipeline_config('config/paper_main.yml'); cat('Config loader OK\n')"
IF %ERRORLEVEL% NEQ 0 (
  echo ERROR: Config loader did not run successfully.
  echo Check that config/paper_main.yml exists and the yaml package is installed.
  exit /b 1
)
echo.

echo ============================================================
echo  Setup complete.
echo  Next: run smoke_test.bat to verify the pipeline end-to-end.
echo ============================================================
