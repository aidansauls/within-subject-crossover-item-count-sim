# Adaptive031 inference_v2 (post-estimation, observationally versioned).
# Does not mutate crossoverAccel, the frozen production method, or its outputs.
# The compiled estimator remains responsible for estimates and variance components.
AD031_INFERENCE_V2_ID <- 'within_subject_student_t_v1'
AD031_INFERENCE_V2_RANK <- c(A=3L, B=2L, C=2L, D=1L)

ad031_inference_v2 <- function(result, profile, n, alpha=0.05) {
  if (!is.list(result) || length(profile) != 1L || is.na(profile) ||
      !is.character(profile) || !(profile %in% names(AD031_INFERENCE_V2_RANK))) {
    stop('inference_v2: invalid result/profile', call.=FALSE)
  }
  if (length(n) != 1L || !is.numeric(n) || !is.finite(n) ||
      n != as.integer(n)) stop('inference_v2: n must be an integer',call.=FALSE)
  if (length(alpha) != 1L || !is.numeric(alpha) || !is.finite(alpha) ||
      alpha <= 0 || alpha >= 1) stop('inference_v2: invalid alpha',call.=FALSE)
  n <- as.integer(n)
  df <- n - AD031_INFERENCE_V2_RANK[[profile]]
  if (df <= 0L) stop('inference_v2: non-positive within residual df',call.=FALSE)
  if (length(result$within_df) != 1L || !is.finite(result$within_df) ||
      result$within_df != df) {
    stop(sprintf('inference_v2: compiled df mismatch for profile %s: expected %d',
                 profile,df),call.=FALSE)
  }
  estimate <- result$estimate
  se <- result$se
  # Compiled estimates are plain numeric scalars. R reference models may
  # return named length-one coefficient vectors (e.g., c(effect = 0.4)).
  # Strip incidental names/dimensions so the public inference API emits
  # identical scalar results for equivalent numeric inputs. Rejecting or
  # accepting fits must not depend on attributes of the caller's vector.
  if (length(estimate) == 1L && is.numeric(estimate))
    estimate <- unname(as.numeric(estimate))
  if (length(se) == 1L && is.numeric(se))
    se <- unname(as.numeric(se))
  point_usable <- isTRUE(result$fit_success) &&
    length(estimate)==1L && is.numeric(estimate) && is.finite(estimate)
  inference_usable <- point_usable && length(se)==1L &&
    is.numeric(se) && is.finite(se) && se > 0
  reason <- if (!point_usable) 'invalid_point_estimate' else if (!inference_usable) {
    if (length(se)==1L && is.numeric(se) && is.finite(se) && se==0)
      'zero_standard_error' else 'invalid_standard_error'
  } else 'ok'
  critical <- stats::qt(1 - alpha/2,df=df)
  statistic <- if (inference_usable) estimate/se else NA_real_
  half <- if (inference_usable) critical*se else NA_real_
  lower <- if (inference_usable) estimate-half else NA_real_
  upper <- if (inference_usable) estimate+half else NA_real_
  p <- if (inference_usable) 2*stats::pt(-abs(statistic),df=df) else NA_real_
  list(
    inference_version=AD031_INFERENCE_V2_ID, profile=profile, n=n,
    df=df, alpha=alpha, critical_value=critical,
    estimate=if (point_usable) estimate else NA_real_,
    se=if (inference_usable) se else NA_real_,
    point_usable=point_usable, inference_usable=inference_usable,
    invalid_reason=reason, t_statistic=statistic,
    p_value_two_sided=p, ci_halfwidth=half, ci_lower=lower, ci_upper=upper,
    # NA is intentional: invalid inference may not be classified as failure or success.
    power_success=if (inference_usable) lower > 0 else NA,
    two_sided_rejection=if (inference_usable) p < alpha else NA
  )
}

# Vectorized replay of the EXACT saved compiled estimates/SEs. Only the
# inferential layer changes; raw effect estimates and original records survive.
ad031_replay_inference_v2 <- function(d) {
  required <- c('profile','n','usable','estimate','se','truth','lower','upper')
  if (!is.data.frame(d) || length(setdiff(required,names(d))))
    stop('inference_v2: missing columns in calibration data',call.=FALSE)
  if (!all(d$profile %in% names(AD031_INFERENCE_V2_RANK)) ||
      anyNA(d$n) || any(d$n != as.integer(d$n)))
    stop('inference_v2: invalid profile or sample size in calibration data',call.=FALSE)
  df <- as.integer(d$n - unname(AD031_INFERENCE_V2_RANK[as.character(d$profile)]))
  if (any(df<=0L)) stop('inference_v2: invalid df in replay',call.=FALSE)
  fit <- as.logical(d$usable)
  if (anyNA(fit)) stop('inference_v2: missing saved usability',call.=FALSE)
  point <- fit & is.finite(d$estimate)
  infer <- point & is.finite(d$se) & (d$se>0)
  critical <- stats::qt(.975,df=df)
  statistic <- d$estimate/d$se
  statistic[!infer] <- NA_real_
  half <- critical*d$se
  half[!infer] <- NA_real_
  low <- d$estimate-half; high <- d$estimate+half
  low[!infer] <- NA_real_;high[!infer] <- NA_real_
  pval <- 2*stats::pt(-abs(statistic),df=df)
  zero_se <- point & is.finite(d$se) & d$se==0
  invalid <- ifelse(!point,'invalid_point_estimate',
                    ifelse(zero_se,'zero_standard_error',
                           ifelse(!infer,'invalid_standard_error','ok')))
  d$v2_method <- AD031_INFERENCE_V2_ID
  d$v2_df <- df
  d$v2_t_critical <- critical
  d$v2_point_usable <- point
  d$v2_inference_usable <- infer
  d$v2_invalid_reason <- invalid
  d$v2_ci_lower <- low
  d$v2_ci_upper <- high
  d$v2_p_value_two_sided <- pval
  d$v2_two_sided_rejection <- ifelse(infer,pval<.05,NA)
  d$v2_positive_lower_bound <- ifelse(infer,low>0,NA)
  d$v2_ci_covers_truth <- ifelse(infer,low<=d$truth & high>=d$truth,NA)
  d$v2_invalid_as_nonsuccess <- !infer
  d
}
