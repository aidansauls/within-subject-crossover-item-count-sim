# Central scientific design registry for Paper 1 two-occasion binary outcomes.
# This module is pure: no simulation, model fitting, file I/O, or RNG calls.

.two_occ_or <- function(x, y) if (is.null(x)) y else x
.two_occ_error <- function(...) stop(..., call. = FALSE)
.two_occ_text <- function(x, label) {
  value <- as.character(x)
  if (length(value) != 1L || is.na(value) || !nzchar(trimws(value))) {
    .two_occ_error(label, " must be one nonempty string.")
  }
  trimws(value)
}

two_occasion_design_registry <- function() {
  list(
    A = list(
      design_profile = "A",
      profile_id = "two_occasion_crossover_parallel_v1",
      occasion_structure = "crossover_counterbalanced",
      form_mode = "parallel",
      parallel_form_order = "fully_counterbalanced",
      sequence_structure = c("C-A -> T-B", "C-B -> T-A", "T-A -> C-B", "T-B -> C-A"),
      analysis_formula = "score ~ treatment + period + form + (1 | id)",
      coefficient_of_interest = "treatment",
      estimand_type = "counterbalanced_within_person_treatment_effect",
      estimand_label = "counterbalanced within-person treatment effect",
      identifiable_effects = c("treatment", "period", "form"),
      nonidentifiable_effects = c("carryover", "practice", "item-specific retest effects"),
      identification_limitations = "Additive two-occasion model; interactions, carryover, practice, and item-specific retest effects are not identified.",
      allowed_backends = c("reference_r", "cpp_accelerated"),
      rng_namespace = "legacy_profile_a_v1",
      legacy_adapter = TRUE,
      expected_observation_rank = 4L,
      expected_within_person_rank = 3L
    ),
    B = list(
      design_profile = "B",
      profile_id = "two_occasion_crossover_same_v1",
      occasion_structure = "crossover_counterbalanced",
      form_mode = "same",
      parallel_form_order = "not_applicable",
      sequence_structure = c("C -> T", "T -> C"),
      analysis_formula = "score ~ treatment + period + (1 | id)",
      coefficient_of_interest = "treatment",
      estimand_type = "counterbalanced_within_person_treatment_effect",
      estimand_label = "counterbalanced within-person treatment effect",
      identifiable_effects = c("treatment", "period"),
      nonidentifiable_effects = c("form", "carryover", "practice", "item-specific retest effects"),
      identification_limitations = "The form is constant. Item-specific retest, memory, practice, response-shift, and carryover effects are not modeled.",
      allowed_backends = c("reference_r", "cpp_accelerated"),
      rng_namespace = "two_occasion_profile_b_v1",
      legacy_adapter = FALSE,
      expected_observation_rank = 3L,
      expected_within_person_rank = 2L
    ),
    C = list(
      design_profile = "C",
      profile_id = "two_occasion_fixed_prepost_parallel_v1",
      occasion_structure = "fixed_prepost",
      form_mode = "parallel",
      parallel_form_order = "counterbalanced",
      sequence_structure = c("PRE-A -> POST-B", "PRE-B -> POST-A"),
      analysis_formula = "score ~ post + form + (1 | id)",
      coefficient_of_interest = "post",
      estimand_type = "within_person_prepost_change",
      estimand_label = "within-person pre/post change",
      identifiable_effects = c("post", "form"),
      nonidentifiable_effects = c("intervention versus occasion", "history", "maturation"),
      identification_limitations = paste(
        "Treatment/intervention exposure and occasion are not separately identifiable",
        "in this fixed-order design. The reported estimand is within-person pre/post change."
      ),
      allowed_backends = c("reference_r", "cpp_accelerated"),
      rng_namespace = "two_occasion_profile_c_v1",
      legacy_adapter = FALSE,
      expected_observation_rank = 3L,
      expected_within_person_rank = 2L
    ),
    D = list(
      design_profile = "D",
      profile_id = "two_occasion_fixed_prepost_same_v1",
      occasion_structure = "fixed_prepost",
      form_mode = "same",
      parallel_form_order = "not_applicable",
      sequence_structure = "PRE -> POST",
      analysis_formula = "score ~ post + (1 | id)",
      coefficient_of_interest = "post",
      estimand_type = "within_person_prepost_change",
      estimand_label = "within-person pre/post change",
      identifiable_effects = "post",
      nonidentifiable_effects = c("intervention versus occasion", "history", "maturation", "form"),
      identification_limitations = paste(
        "Treatment/intervention exposure and occasion are not separately identifiable",
        "in this fixed-order design. The reported estimand is within-person pre/post change.",
        "Item-specific retest, memory, practice, response-shift, and carryover effects are not modeled."
      ),
      allowed_backends = c("reference_r", "cpp_accelerated"),
      rng_namespace = "two_occasion_profile_d_v1",
      legacy_adapter = FALSE,
      expected_observation_rank = 2L,
      expected_within_person_rank = 1L
    )
  )
}

.two_occasion_profile_key <- function(occasion_structure, form_mode,
                                      parallel_form_order) {
  keys <- c(
    "crossover_counterbalanced|parallel|fully_counterbalanced" = "A",
    "crossover_counterbalanced|same|not_applicable" = "B",
    "fixed_prepost|parallel|counterbalanced" = "C",
    "fixed_prepost|same|not_applicable" = "D"
  )
  key <- paste(occasion_structure, form_mode, parallel_form_order, sep = "|")
  value <- unname(keys[key])
  if (!length(value) || is.na(value)) NULL else value
}

normalize_two_occasion_design <- function(design = NULL, analysis = NULL,
                                          legacy_adapter = is.null(design),
                                          enforce_analysis = !is.null(design)) {
  registry <- two_occasion_design_registry()
  if (is.null(design)) {
    out <- registry$A
    out$schema_version <- "two_occasion_binary_design_v1"
    out$explicit_design <- FALSE
    out$legacy_adapter <- TRUE
    out$scientific_identity_mode <- "legacy_profile_a_passthrough"
    out$same_form_retest_assumption <- NA_character_
    class(out) <- c("two_occasion_design", "list")
    return(out)
  }
  if (!is.list(design) || is.null(names(design))) {
    .two_occ_error("design must be a named mapping.")
  }
  allowed <- c("schema_version", "occasion_structure", "form_mode",
               "parallel_form_order", "number_of_occasions", "outcome_family",
               "sequences")
  unknown <- setdiff(names(design), allowed)
  if (length(unknown)) {
    .two_occ_error("design contains unsupported field(s): ", paste(unknown, collapse = ", "), ".")
  }
  if (!is.null(design$sequences)) {
    .two_occ_error("Arbitrary sequence specification is unsupported; select one of the four registered Paper 1 profiles.")
  }
  schema <- .two_occ_text(
    .two_occ_or(design$schema_version, "two_occasion_binary_design_v1"),
    "design.schema_version"
  )
  if (!identical(schema, "two_occasion_binary_design_v1")) {
    .two_occ_error("design.schema_version must be 'two_occasion_binary_design_v1'.")
  }
  occasions <- as.integer(.two_occ_or(design$number_of_occasions, 2L))
  if (length(occasions) != 1L || is.na(occasions) || occasions != 2L) {
    .two_occ_error("Paper 1 supports exactly two occasions; designs with >2 occasions are unsupported.")
  }
  outcome <- .two_occ_text(
    .two_occ_or(design$outcome_family, "binary_items"), "design.outcome_family"
  )
  if (!identical(outcome, "binary_items")) {
    .two_occ_error("design.outcome_family must be 'binary_items'; other outcome families are unsupported.")
  }
  occasion <- .two_occ_text(
    .two_occ_or(design$occasion_structure, ""), "design.occasion_structure"
  )
  form <- .two_occ_text(.two_occ_or(design$form_mode, ""), "design.form_mode")
  if (!occasion %in% c("crossover_counterbalanced", "fixed_prepost")) {
    .two_occ_error("design.occasion_structure must be 'crossover_counterbalanced' or 'fixed_prepost'.")
  }
  if (!form %in% c("parallel", "same")) {
    .two_occ_error("design.form_mode must be 'parallel' or 'same'.")
  }
  implied_order <- if (form == "same") "not_applicable" else if (
    occasion == "crossover_counterbalanced"
  ) "fully_counterbalanced" else "counterbalanced"
  order <- .two_occ_text(
    .two_occ_or(design$parallel_form_order, implied_order),
    "design.parallel_form_order"
  )
  if (form == "same" && !identical(order, "not_applicable")) {
    .two_occ_error("same-form designs require parallel_form_order='not_applicable'; a form effect is meaningless because form does not vary.")
  }
  profile <- .two_occasion_profile_key(occasion, form, order)
  if (is.null(profile)) {
    if (occasion == "fixed_prepost" && form == "parallel") {
      .two_occ_error(paste(
        "fixed pre/post parallel forms require counterbalanced A/B form order;",
        "fixed PRE-A -> POST-B makes post and form confounded (rank 2/3)."
      ))
    }
    .two_occ_error("Unsupported two-occasion design combination: ",
                   paste(occasion, form, order, sep = " / "), ".")
  }
  out <- registry[[profile]]
  out$schema_version <- schema
  out$number_of_occasions <- 2L
  out$outcome_family <- outcome
  out$explicit_design <- TRUE
  out$legacy_adapter <- identical(profile, "A")
  out$scientific_identity_mode <- paste0("generalized_", tolower(out$profile_id))
  out$same_form_retest_assumption <- if (form == "same") paste(
    "Item-specific memory, practice, retest, response-shift, and carryover effects are not modeled.",
    "Same-form administration is appropriate only when repeated item exposure is not expected to materially alter responding;",
    "it is generally not recommended for educational testing when exact-question reuse can cause learning or memory effects."
  ) else NA_character_

  if (!is.null(analysis) && enforce_analysis) {
    supplied_formula <- analysis$formula
    supplied_estimand <- analysis$estimand
    if (!is.null(supplied_formula) &&
        !identical(trimws(as.character(supplied_formula)), out$analysis_formula)) {
      .two_occ_error("analysis.formula does not match design profile ", profile,
                     "; expected exactly: ", out$analysis_formula)
    }
    if (!is.null(supplied_estimand) &&
        !identical(trimws(as.character(supplied_estimand)), out$coefficient_of_interest)) {
      .two_occ_error("analysis.estimand does not match design profile ", profile,
                     "; expected exactly: ", out$coefficient_of_interest)
    }
  }
  class(out) <- c("two_occasion_design", "list")
  validate_two_occasion_identification(out)
  out
}

validate_two_occasion_backend <- function(design, backend) {
  if (!inherits(design, "two_occasion_design")) {
    .two_occ_error("A normalized two_occasion_design object is required for backend validation.")
  }
  backend <- as.character(backend)
  if (length(backend) != 1L || !backend %in% c("reference_r", "cpp_accelerated")) {
    .two_occ_error("engine.backend must be 'reference_r' or 'cpp_accelerated'.")
  }
  if (!backend %in% design$allowed_backends) {
    .two_occ_error(
      "Unsupported backend '", backend, "' for two-occasion Profile ",
      design$design_profile, " (", design$profile_id,
      "). No silent backend fallback is permitted."
    )
  }
  invisible(TRUE)
}

two_occasion_sequence_templates <- function(design) {
  profile <- design$design_profile
  rows <- switch(profile,
    A = data.frame(
      sequence_id = rep(1:4, each = 2L),
      sequence = rep(c("C-A -> T-B", "C-B -> T-A", "T-A -> C-B", "T-B -> C-A"), each = 2L),
      occasion = rep(1:2, 4L), period = rep(1:2, 4L),
      treatment = c(0,1, 0,1, 1,0, 1,0),
      form = c("A","B", "B","A", "A","B", "B","A"),
      stringsAsFactors = FALSE
    ),
    B = data.frame(
      sequence_id = rep(1:2, each = 2L), sequence = rep(c("C -> T", "T -> C"), each = 2L),
      occasion = rep(1:2, 2L), period = rep(1:2, 2L),
      treatment = c(0,1, 1,0), stringsAsFactors = FALSE
    ),
    C = data.frame(
      sequence_id = rep(1:2, each = 2L),
      sequence = rep(c("PRE-A -> POST-B", "PRE-B -> POST-A"), each = 2L),
      occasion = rep(1:2, 2L), post = rep(0:1, 2L),
      form = c("A","B", "B","A"), stringsAsFactors = FALSE
    ),
    D = data.frame(
      sequence_id = rep(1L, 2L), sequence = rep("PRE -> POST", 2L),
      occasion = 1:2, post = 0:1, stringsAsFactors = FALSE
    ),
    .two_occ_error("Unknown design profile: ", profile)
  )
  rows
}

assign_two_occasion_sequences <- function(design, n, seed = NULL) {
  n <- as.integer(n)
  if (length(n) != 1L || is.na(n) || n < 0L) .two_occ_error("n must be one nonnegative integer.")
  if (identical(design$design_profile, "A")) {
    if (!exists("assign_paired_coupled", mode = "function", inherits = TRUE)) {
      .two_occ_error("Profile A requires the protected assign_paired_coupled() implementation.")
    }
    return(assign_paired_coupled(n, seed = seed))
  }
  sequence_count <- nrow(unique(two_occasion_sequence_templates(design)["sequence_id"]))
  if (sequence_count == 1L) return(rep.int(1L, n))
  if (!is.null(seed)) set.seed(seed)
  q <- n %/% sequence_count
  remainder <- n %% sequence_count
  allocation <- rep(seq_len(sequence_count), each = q)
  if (remainder) allocation <- c(allocation, sample(seq_len(sequence_count), remainder))
  if (length(allocation)) sample(allocation) else integer(0)
}

expand_two_occasion_coding <- function(design, allocation) {
  allocation <- as.integer(allocation)
  templates <- two_occasion_sequence_templates(design)
  if (any(!allocation %in% unique(templates$sequence_id))) {
    .two_occ_error("allocation contains a sequence not supported by Profile ", design$design_profile, ".")
  }
  if (!length(allocation)) {
    out <- templates[FALSE, , drop = FALSE]
    out$id <- integer(0)
    return(out[c("id", setdiff(names(out), "id"))])
  }
  rows <- lapply(seq_along(allocation), function(id) {
    x <- templates[templates$sequence_id == allocation[[id]], , drop = FALSE]
    x$id <- as.integer(id)
    x
  })
  out <- do.call(rbind, rows)
  row.names(out) <- NULL
  out <- out[c("id", setdiff(names(out), "id"))]
  if (design$form_mode == "same" && "form" %in% names(out)) out$form <- NULL
  out
}

.two_occasion_fixed_formula <- function(design) {
  switch(design$design_profile,
    A = ~ treatment + period + form,
    B = ~ treatment + period,
    C = ~ post + form,
    D = ~ post,
    .two_occ_error("Unknown design profile: ", design$design_profile)
  )
}

two_occasion_design_rank <- function(design) {
  templates <- two_occasion_sequence_templates(design)
  templates$id <- templates$sequence_id
  matrix <- stats::model.matrix(.two_occasion_fixed_formula(design), data = templates)
  slope <- matrix[, colnames(matrix) != "(Intercept)", drop = FALSE]
  deltas <- do.call(rbind, lapply(split(seq_len(nrow(matrix)), templates$id), function(index) {
    slope[index[[2L]], , drop = FALSE] - slope[index[[1L]], , drop = FALSE]
  }))
  list(
    observation_rank = as.integer(qr(matrix)$rank),
    observation_columns = as.integer(ncol(matrix)),
    within_person_rank = as.integer(qr(deltas)$rank),
    within_person_columns = as.integer(ncol(deltas)),
    observation_matrix = matrix,
    within_person_matrix = deltas
  )
}

validate_two_occasion_identification <- function(design) {
  ranks <- two_occasion_design_rank(design)
  if (ranks$observation_rank != ranks$observation_columns ||
      ranks$within_person_rank != ranks$within_person_columns ||
      ranks$observation_rank != design$expected_observation_rank ||
      ranks$within_person_rank != design$expected_within_person_rank) {
    .two_occ_error("Design Profile ", design$design_profile,
                   " is rank deficient or differs from its registered identification contract.")
  }
  invisible(ranks)
}

validate_fixed_prepost_parallel_identification <- function(data) {
  required <- c("post", "form")
  missing <- setdiff(required, names(data))
  if (length(missing)) .two_occ_error("Identification fixture is missing: ", paste(missing, collapse = ", "), ".")
  matrix <- stats::model.matrix(~ post + form, data = data)
  rank <- as.integer(qr(matrix)$rank)
  if (rank < ncol(matrix)) {
    .two_occ_error(
      "Rank deficiency: fixed PRE-A -> POST-B makes post and form confounded ",
      "(post == form; rank ", rank, "/", ncol(matrix), "). Counterbalance A/B form order."
    )
  }
  invisible(list(rank = rank, columns = ncol(matrix)))
}

two_occasion_identity_fields <- function(design, backend) {
  validate_two_occasion_backend(design, backend)
  list(
    design_schema = design$schema_version,
    design_profile = design$design_profile,
    analysis_profile_id = design$profile_id,
    occasion_structure = design$occasion_structure,
    form_mode = design$form_mode,
    parallel_form_order = design$parallel_form_order,
    estimand = design$coefficient_of_interest,
    analysis_formula = design$analysis_formula,
    backend = as.character(backend),
    rng_namespace = design$rng_namespace
  )
}

two_occasion_scientific_identity <- function(design, backend,
                                             existing_fields = list()) {
  fields <- c(two_occasion_identity_fields(design, backend), existing_fields)
  values <- vapply(names(fields), function(name) {
    paste0(name, "=", paste(as.character(fields[[name]]), collapse = ","))
  }, character(1L))
  canonical <- paste(c("two-occasion-scientific-identity-v1", values), collapse = "|")
  hash <- if (requireNamespace("digest", quietly = TRUE)) {
    digest::digest(charToRaw(canonical), algo = "sha256", serialize = FALSE)
  } else canonical
  list(canonical = canonical, sha256 = hash, fields = fields)
}

two_occasion_result_namespace <- function(base_namespace, design, backend,
                                          existing_fields = list()) {
  identity <- two_occasion_scientific_identity(design, backend, existing_fields)
  paste0(gsub("[^A-Za-z0-9_.-]", "_", base_namespace), "__profile_",
         tolower(design$design_profile), "__", substr(identity$sha256, 1L, 12L))
}

assert_two_occasion_identity_compatible <- function(expected, observed,
                                                     context = "scientific identity") {
  expected_key <- if (is.list(expected)) expected$canonical else as.character(expected)
  observed_key <- if (is.list(observed)) observed$canonical else as.character(observed)
  if (!identical(expected_key, observed_key)) {
    .two_occ_error("Cross-profile ", context,
                   " mismatch: evidence/checkpoints/resume state are scientifically incompatible.")
  }
  invisible(TRUE)
}

new_two_occasion_checkpoint_identity <- function(design, backend,
                                                 existing_fields = list()) {
  list(
    schema = "two_occasion_checkpoint_identity_v1",
    scientific_identity = two_occasion_scientific_identity(
      design, backend, existing_fields
    )
  )
}

validate_two_occasion_checkpoint_identity <- function(checkpoint_identity,
                                                       design, backend,
                                                       existing_fields = list()) {
  if (!is.list(checkpoint_identity) ||
      !identical(checkpoint_identity$schema, "two_occasion_checkpoint_identity_v1")) {
    .two_occ_error("Checkpoint lacks a valid two-occasion scientific identity.")
  }
  expected <- two_occasion_scientific_identity(design, backend, existing_fields)
  assert_two_occasion_identity_compatible(
    expected, checkpoint_identity$scientific_identity, "checkpoint identity"
  )
}

validate_two_occasion_resume_identity <- function(saved_identity, design, backend,
                                                   existing_fields = list()) {
  expected <- two_occasion_scientific_identity(design, backend, existing_fields)
  assert_two_occasion_identity_compatible(expected, saved_identity, "resume identity")
}
