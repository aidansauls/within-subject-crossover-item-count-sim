\name{crossoverAccel}
\alias{estimate_two_period_cpp}
\alias{estimate_two_period_block_cpp}
\alias{estimate_two_occasion_profile_cpp}
\alias{simulate_clean_two_period_cpp}
\alias{simulate_clean_two_occasion_profile_cpp}
\alias{score_two_form_2pl_cpp}
\alias{cpp_backend_capabilities}
\title{Complete-pair two-occasion compiled estimators}
\description{Specialized compiled estimators and clean binary-item simulations
for four registered complete-pair profiles. The public inferential layer uses
a Student-t reference with degrees of freedom equal to the subject count minus
the rank of the within-person design. Not a general mixed-model replacement.}
\usage{
estimate_two_period_cpp(data)
estimate_two_period_block_cpp(datasets)
estimate_two_occasion_profile_cpp(data, profile)
simulate_clean_two_period_cpp(allocation, items_form_a, items_form_b,
  treatment_effect, return_fixture = FALSE)
simulate_clean_two_occasion_profile_cpp(profile, allocation, items_form_a,
  items_form_b = items_form_a, latent_effect, theta_sd = 1,
  return_fixture = FALSE)
score_two_form_2pl_cpp(theta_eff, form, items_form_a, items_form_b)
cpp_backend_capabilities()
}
\arguments{
\item{data}{Complete two-row-per-participant data with id, finite numeric
score, effect (numeric 0/1 treatment or post), numeric period or occasion
1/2, and valid A/B form labels where required.}
\item{datasets}{List of Profile A data frames.}
\item{profile}{B, C or D; Profile A has dedicated entry points.}
\item{allocation}{Integer sequence indices within the selected design.}
\item{items_form_a, items_form_b}{Equal-length item-bank data frames with
positive discrimination and finite difficulty; same-form profiles require
identical objects.}
\item{treatment_effect, latent_effect}{Finite additive latent shift.}
\item{theta_sd}{Positive baseline latent standard deviation.}
\item{return_fixture}{Return generated scores and theta for validation.}
\item{theta_eff}{Finite numeric effective latent ability vector.}
\item{form}{Matching A/B form labels.}
}
\value{Estimator functions return a list of raw point estimates, REML standard
errors, diagnostics and corrected inferential fields. The block function
returns a list of estimator results. The scoring function returns binary-item
total scores. The capability function returns a data frame of contracts.}
\details{Use point_usable and inference_usable separately. Invalid interval,
p-value and decision fields are NA. The all-generated decision indicators
explicitly count invalid inference as FALSE. Positive-lower-limit detection
and two-sided rejection are distinct. The design-specific approximation
requires empirical calibration. Do not use this version to resume historical
0.3.1 checkpointed simulations.}
