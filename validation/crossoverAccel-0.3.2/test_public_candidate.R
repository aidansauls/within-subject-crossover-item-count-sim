# Run in separate vanilla processes; old and new packages share the package name.
args <- commandArgs(trailingOnly=TRUE)
stopifnot(length(args)==4L)
mode <- args[1]; lib <- normalizePath(args[2],winslash="/",mustWork=TRUE)
out <- normalizePath(args[3],winslash="/",mustWork=TRUE)
support <- normalizePath(args[4],winslash="/",mustWork=TRUE)
stopifnot(mode %in% c("baseline","candidate"))
source(file.path(support,"two_occasion_design.R"))
source(file.path(support,"paired_coupled_allocation.R"))
source(file.path(support,"reference_inference_v2.R"))
library(crossoverAccel,lib.loc=lib)
version <- as.character(packageVersion("crossoverAccel",lib.loc=lib))
stopifnot(identical(version,if(mode=="baseline") "0.3.1" else "0.3.2"))
dll <- normalizePath(getLoadedDLLs()[["crossoverAccel"]][["path"]],winslash="/",mustWork=TRUE)
stopifnot(startsWith(tolower(dll),paste0(tolower(lib),"/")))
if(!requireNamespace("digest",quietly=TRUE))stop("digest required (already used in prior calibration)")
dll_hash <- digest::digest(file=dll,algo="sha256",serialize=FALSE)
if(mode=="baseline")stopifnot(identical(dll_hash,"46874bb541763385baa8f9ccd374299b5f05fdc659a4cb05b92d2675701fcab2"))
cat("MODE=",mode," VERSION=",version," DLL_SHA256=",dll_hash,"\n",sep="")
writeLines(c(paste0("version=",version),paste0("dll_sha256=",dll_hash),R.version.string),file.path(out,paste0(mode,"_identity.txt")))
designs <- two_occasion_design_registry()
RNGkind("L'Ecuyer-CMRG","Inversion","Rejection")
set.seed(15122026L)
a <- data.frame(discrimination=rlnorm(40,.25,.30),difficulty=rnorm(40))
b <- data.frame(discrimination=rlnorm(40,.25,.30),difficulty=rnorm(40))
saved_path <- file.path(out,"baseline_private.rds")
if(mode=="candidate")baseline <- readRDS(saved_path)
rows <- list(); results <- list(); index <- 0L
same <- function(x,y,label,tol=1e-10) {
  if(!isTRUE(all.equal(x,y,tolerance=tol,check.attributes=TRUE)))stop("MISMATCH: ",label)
}
exercise_inference <- function(fit,reference,p,n) {
  v <- ad031_inference_v2(reference,p,n)
  stopifnot(identical(fit$inference_version,v$inference_version),
            identical(fit$inference_df,v$df),
            identical(fit$point_usable,v$point_usable),
            identical(fit$inference_usable,v$inference_usable),
            identical(fit$inference_invalid_reason,v$invalid_reason),
            identical(fit$power_success,v$power_success),
            identical(fit$two_sided_rejection,v$two_sided_rejection),
            identical(fit$power_success_all_generated,isTRUE(v$power_success)),
            identical(fit$two_sided_rejection_all_generated,isTRUE(v$two_sided_rejection)))
  for(pair in list(c("statistic","t_statistic"),c("p_value_two_sided","p_value_two_sided"),
                   c("ci_halfwidth","ci_halfwidth"),c("ci_lower","ci_lower"),c("ci_upper","ci_upper"))) {
    same(fit[[pair[1]]],v[[pair[2]]],pair[1])
  }
}
# All 144 cells; each has both fused and direct complete-pair estimators.
for(p in names(designs))for(n in c(4L,5L,7L,10L,17L,50L))for(k in c(5L,40L))for(tau in c(0,.2,.8)) {
  alloc <- assign_two_occasion_sequences(designs[[p]],n)
  aa <- a[seq_len(k),,drop=FALSE]
  bb <- if(p %in% c("B","D"))aa else b[seq_len(k),,drop=FALSE]
  fused <- if(p=="A")simulate_clean_two_period_cpp(alloc,aa,bb,tau,return_fixture=TRUE) else
    simulate_clean_two_occasion_profile_cpp(p,alloc,aa,bb,tau,theta_sd=1,return_fixture=TRUE)
  end <- .Random.seed
  coding <- expand_two_occasion_coding(designs[[p]],alloc)
  coding$score <- as.numeric(fused$fixture_scores)
  direct <- if(p=="A")estimate_two_period_cpp(coding) else estimate_two_occasion_profile_cpp(coding,p)
  stopifnot(identical(end,.Random.seed))
  index <- index+1L
  if(mode=="baseline") {
    results[[index]] <- list(fused=fused,direct=direct,seed=end)
  } else {
    old <- baseline[[index]]
    stopifnot(identical(end,old$seed),identical(fused$fixture_scores,old$fused$fixture_scores),
      identical(fused$fixture_theta,old$fused$fixture_theta))
    infer_fields <- c("statistic","p_value_two_sided","ci_halfwidth","ci_lower","ci_upper","power_success")
    for(which in c("fused","direct")) {
      fit <- if(which=="fused")fused else direct
      reference <- old[[which]]
      for(field in setdiff(names(reference),infer_fields)) same(fit[[field]],reference[[field]],paste(p,n,k,tau,which,field))
      exercise_inference(fit,reference,p,n)
    }
    rows[[index]] <- data.frame(profile=p,n=n,k=k,tau=tau,fixture=index,
                               fused_valid=fused$inference_usable,direct_valid=direct$inference_usable,pass=TRUE)
  }
  if(index%%24L==0L)cat("FIXTURES ",index,"/144\n",sep="")
}
stopifnot(index==144L)
if(mode=="baseline") {
  saveRDS(results,saved_path,compress="gzip")
} else {
  # Guaranteed zero-SE and unusable-fit cases, independently of random fixture draw.
  apply <- getFromNamespace(".apply_corrected_inference","crossoverAccel")
  for(p in names(designs))for(se in c(0,.25,NA_real_))for(ok in c(TRUE,FALSE)) {
    raw <- list(estimate=1,se=se,fit_success=ok,within_df=10L-AD031_INFERENCE_V2_RANK[[p]])
    x <- apply(raw,p)
    exercise_inference(x,raw,p,10L)
    stopifnot(identical(x$estimate,raw$estimate),identical(x$se,raw$se))
  }
  # Also exercise negative estimate: two-sided rejection is distinct from positive detection.
  raw <- list(estimate=-3,se=.25,fit_success=TRUE,within_df=9L)
  x <- apply(raw,"D")
  stopifnot(isTRUE(x$two_sided_rejection),identical(x$power_success,FALSE))
  # Block convenience API must inherit corrected result fields.
  block <- estimate_two_period_block_cpp(list(
    transform(expand_two_occasion_coding(designs$A,rep(1:4,each=2)), score=rep(c(1,2,2,4),4))))
  stopifnot(length(block)==1L,identical(block[[1]]$inference_version,"within_subject_student_t_v1"))
  reject <- function(expr) stopifnot(inherits(try(force(expr),silent=TRUE),"try-error"))
  invalid <- transform(expand_two_occasion_coding(designs$A,rep(1:4,each=2)),score=rep(c(1,2,2,4),4))
  bad <- invalid; bad$treatment <- factor(bad$treatment)
  reject(estimate_two_period_cpp(bad))
  bad <- invalid; bad$form[1] <- "X"
  reject(estimate_two_period_cpp(bad))
  reject(simulate_clean_two_period_cpp(c(1,2,3,4.5),a,b,.2))
  bad_items <- a; bad_items$discrimination[1] <- -1
  reject(simulate_clean_two_period_cpp(1:4,bad_items,b,.2))
  caps <- cpp_backend_capabilities()
  stopifnot(identical(caps$design_profile,names(designs)),
            all(caps$inference_version=="within_subject_student_t_v1"))
  write.csv(do.call(rbind,rows),file.path(out,"candidate_fixture_results.csv"),row.names=FALSE)
  cat("PUBLIC_CANDIDATE_FIXTURES=PASS; CASES=144; ESTIMATOR_CALLS=288; INVALID_SE_CONTRACT=PASS\n")
}
