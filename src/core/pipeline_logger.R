# =============================================================================
# pipeline_logger.R
#   Lightweight dual-channel logger for the threshold-search pipeline.
#
# Channels:
#   log_info(...)    — console (always) + log file
#   log_debug(...)   — log file; console only if verbose = TRUE or LOG_DEBUG=1
#   log_detail(...)  — log file only  (per-simulation trace; never to console)
#   log_warn(...)    — console (prefixed WARNING:) + log file
#   log_error(...)   — console (prefixed ERROR:)   + log file
#
# Usage:
#   source(file.path(r_dir, "pipeline_logger.R"))
#   init_log(log_path, verbose = FALSE)
#   log_info("Starting run...")
#   log_debug("Stage 2: 5 new midpoints")
#   log_detail("  [coarse] k=10  n=20  pow=0.123  ...")
#   close_log()
#
# If init_log() has not been called:
#   log_info / log_warn / log_error: write to console only
#   log_debug / log_detail: silent
# This ensures the logger is safe to reference in engine code before the
# calling script has had a chance to initialise it.
# =============================================================================

.pipeline_log <- new.env(parent = emptyenv())
.pipeline_log$con     <- NULL
.pipeline_log$path    <- NULL
.pipeline_log$verbose <- isTRUE(nchar(Sys.getenv("LOG_DEBUG", unset = "")) > 0L)

# Open a timestamped log file.  Returns the log path invisibly.
init_log <- function(log_path, verbose = FALSE) {
  .pipeline_log$verbose <- verbose || isTRUE(nchar(Sys.getenv("LOG_DEBUG", unset = "")) > 0L)
  .pipeline_log$path    <- log_path
  dir.create(dirname(log_path), recursive = TRUE, showWarnings = FALSE)
  .pipeline_log$con <- file(log_path, open = "wt")
  ts <- format(Sys.time(), "%Y-%m-%dT%H:%M:%S")
  writeLines(sprintf("[%s] LOG OPENED: %s", ts, log_path), .pipeline_log$con)
  flush(.pipeline_log$con)
  invisible(log_path)
}

# Internal: write a prefixed line to the log file if open.
.log_write <- function(level, msg) {
  if (!is.null(.pipeline_log$con)) {
    ts <- format(Sys.time(), "%H:%M:%S")
    writeLines(sprintf("[%s] %-5s %s", ts, level, msg), .pipeline_log$con)
    flush(.pipeline_log$con)
  }
}

# Always goes to console AND log file.
log_info <- function(...) {
  msg <- paste0(...)
  cat(msg, "\n", sep = "")
  .log_write("INFO", msg)
  invisible(NULL)
}

# Log file always; console only if verbose = TRUE or LOG_DEBUG env var is set.
log_debug <- function(...) {
  msg <- paste0(...)
  if (.pipeline_log$verbose) cat(sprintf("[DEBUG] %s\n", msg))
  .log_write("DEBUG", msg)
  invisible(NULL)
}

# Log file only — per-simulation trace; never written to console.
log_detail <- function(...) {
  msg <- paste0(...)
  .log_write("TRACE", msg)
  invisible(NULL)
}

# Console (prefixed WARNING:) + log file.
log_warn <- function(...) {
  msg <- paste0(...)
  cat(sprintf("WARNING: %s\n", msg))
  .log_write("WARN", msg)
  invisible(NULL)
}

# Console (prefixed ERROR:) + log file.
log_error <- function(...) {
  msg <- paste0(...)
  cat(sprintf("ERROR: %s\n", msg))
  .log_write("ERROR", msg)
  invisible(NULL)
}

# Flush and close the log file connection.
close_log <- function() {
  if (!is.null(.pipeline_log$con)) {
    ts <- format(Sys.time(), "%Y-%m-%dT%H:%M:%S")
    writeLines(sprintf("[%s] LOG CLOSED", ts), .pipeline_log$con)
    flush(.pipeline_log$con)
    close(.pipeline_log$con)
    .pipeline_log$con <- NULL
  }
  invisible(NULL)
}
