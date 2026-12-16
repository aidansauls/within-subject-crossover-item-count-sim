#include <Rcpp.h>
#include <array>
#include <cmath>

using namespace Rcpp;

namespace {

bool invert3(const std::array<double, 9>& a, std::array<double, 9>& inverse) {
  const double det =
    a[0] * (a[4] * a[8] - a[5] * a[7]) -
    a[1] * (a[3] * a[8] - a[5] * a[6]) +
    a[2] * (a[3] * a[7] - a[4] * a[6]);
  if (!R_finite(det) || std::abs(det) < 1e-14) return false;
  inverse = {{
    (a[4] * a[8] - a[5] * a[7]) / det,
    (a[2] * a[7] - a[1] * a[8]) / det,
    (a[1] * a[5] - a[2] * a[4]) / det,
    (a[5] * a[6] - a[3] * a[8]) / det,
    (a[0] * a[8] - a[2] * a[6]) / det,
    (a[2] * a[3] - a[0] * a[5]) / det,
    (a[3] * a[7] - a[4] * a[6]) / det,
    (a[1] * a[6] - a[0] * a[7]) / det,
    (a[0] * a[4] - a[1] * a[3]) / det
  }};
  return true;
}

inline double bernoulli_size_one_exact(const double probability) {
  if (probability <= 0.0) return 0.0;
  if (probability >= 1.0) return 1.0;
  const double uniform = unif_rand();
  // This is the n=1 inversion branch used by R's rbinom.  The complement
  // branch is essential: a naive uniform < p comparison changes responses.
  return probability <= 0.5 ?
    static_cast<double>(uniform >= 1.0 - probability) :
    static_cast<double>(uniform < probability);
}

inline double score_2pl_row(
    const double theta, const NumericVector& discrimination,
    const NumericVector& difficulty) {
  double score = 0.0;
  for (R_xlen_t item = 0; item < discrimination.size(); ++item) {
    const double eta = discrimination[item] * (theta - difficulty[item]);
    const double probability = R::plogis(eta, 0.0, 1.0, 1, 0);
    score += bernoulli_size_one_exact(probability);
  }
  return score;
}

// Welford's centered recurrence avoids the catastrophic cancellation in
// sum(x^2) - sum(x)^2/n while retaining one-pass O(1)-memory accumulation.
// It is shared by the score-level and fused paths so deterministic fixtures
// exercise the same numerical primitive used during scientific execution.
struct StableMoments {
  int count = 0;
  double mean = 0.0;
  double centered_sum_squares = 0.0;

  void add(const double value) {
    ++count;
    const double delta = value - mean;
    mean += delta / static_cast<double>(count);
    const double updated_delta = value - mean;
    centered_sum_squares += delta * updated_delta;
  }

  double sse() const {
    return std::max(0.0, centered_sum_squares);
  }

  double sample_variance() const {
    return count < 2 ? NA_REAL : sse() / (count - 1);
  }
};

}  // namespace

// Compact exact REML solution for complete two-period production records.
extern "C" SEXP cpp_two_period_core(
    SEXP score_sexp, SEXP treatment_sexp, SEXP period_sexp, SEXP form_b_sexp) {
  BEGIN_RCPP
  NumericVector score(score_sexp);
  IntegerVector treatment(treatment_sexp);
  NumericVector period(period_sexp);
  IntegerVector form_b(form_b_sexp);
  const R_xlen_t rows = score.size();
  if (rows < 8 || rows % 2 != 0 || treatment.size() != rows ||
      period.size() != rows || form_b.size() != rows) {
    stop("Invalid two-period vectors.");
  }
  const int subjects = static_cast<int>(rows / 2);
  std::array<double, 9> ztz = {{0,0,0,0,0,0,0,0,0}};
  std::array<double, 3> zty = {{0,0,0}};
  std::vector<std::array<double, 3>> z(subjects);
  std::vector<double> difference(subjects);
  StableMoments mean_contrast_moments;
  double raw_mean_sum = 0.0;

  for (int i = 0; i < subjects; ++i) {
    const R_xlen_t a = 2 * i;
    const R_xlen_t b = a + 1;
    if (!R_finite(score[a]) || !R_finite(score[b])) stop("Non-finite score.");
    z[i] = {{
      static_cast<double>(treatment[b] - treatment[a]),
      period[b] - period[a],
      static_cast<double>(form_b[b] - form_b[a])
    }};
    if (std::abs((treatment[a] + treatment[b]) / 2.0 - .5) > 0 ||
        std::abs((period[a] + period[b]) / 2.0 - 1.5) > 0 ||
        std::abs((form_b[a] + form_b[b]) / 2.0 - .5) > 0) {
      stop("Fixed-effect means violate the production crossover contract.");
    }
    difference[i] = score[b] - score[a];
    mean_contrast_moments.add(
      (score[a] + score[b]) / std::sqrt(2.0)
    );
    raw_mean_sum += (score[a] + score[b]) / 2.0;
    for (int r = 0; r < 3; ++r) {
      zty[r] += z[i][r] * difference[i];
      for (int c = 0; c < 3; ++c) ztz[3*r+c] += z[i][r] * z[i][c];
    }
  }

  std::array<double, 9> inverse;
  if (!invert3(ztz, inverse)) stop("Rank-deficient within-subject design.");
  std::array<double, 3> beta = {{0,0,0}};
  for (int r = 0; r < 3; ++r)
    for (int c = 0; c < 3; ++c) beta[r] += inverse[3*r+c] * zty[c];

  double within_sse = 0.0;
  for (int i = 0; i < subjects; ++i) {
    double fitted = 0.0;
    for (int c = 0; c < 3; ++c) fitted += z[i][c] * beta[c];
    const double residual = difference[i] - fitted;
    within_sse += residual * residual / 2.0;
  }
  const double between_sse = mean_contrast_moments.sse();
  const int within_df = subjects - 3;
  const int between_df = subjects - 1;
  if (within_df <= 0) stop("Insufficient residual degrees of freedom.");
  const double within_unconstrained = within_sse / within_df;
  const double between_unconstrained = between_sse / between_df;
  const bool boundary = between_unconstrained <= within_unconstrained;
  const double residual_variance = boundary ?
    (within_sse + between_sse) / (within_df + between_df) :
    within_unconstrained;
  const double mean_eigenvalue = boundary ? residual_variance :
    between_unconstrained;
  if (!R_finite(residual_variance) || residual_variance < 0)
    stop("Invalid REML residual variance.");
  // With integer scores and this complete crossover design, the observed
  // within-person differences can lie exactly in the three-column fixed-
  // effect space. The REML limiting solution then has sigma^2=0. lmer returns
  // the same fixed effect with an optimizer-dependent tiny positive sigma^2
  // and a nonconvergence diagnostic. Preserve the exact boundary; do not
  // replace it by an arbitrary epsilon and do not abort the Monte Carlo block.
  const bool residual_boundary = residual_variance == 0.0;
  const double random_intercept_variance =
    std::max(0.0, (mean_eigenvalue - residual_variance) / 2.0);
  const double theta_ratio = residual_boundary ?
    (random_intercept_variance > 0.0 ? R_PosInf : NA_REAL) :
    std::sqrt(random_intercept_variance / residual_variance);

  NumericVector fixed_effects = NumericVector::create(
    _["(Intercept)"] = raw_mean_sum / subjects -
      (.5 * beta[0] + 1.5 * beta[1] + .5 * beta[2]),
    _["treatment"] = beta[0], _["period"] = beta[1], _["formB"] = beta[2]
  );
  NumericVector fixed_effect_ses = NumericVector::create(
    _["treatment"] = std::sqrt(2 * residual_variance * inverse[0]),
    _["period"] = std::sqrt(2 * residual_variance * inverse[4]),
    _["formB"] = std::sqrt(2 * residual_variance * inverse[8])
  );
  return List::create(
    _["fixed_effects"] = fixed_effects,
    _["fixed_effect_ses"] = fixed_effect_ses,
    _["residual_variance"] = residual_variance,
    _["random_intercept_variance"] = random_intercept_variance,
    _["mean_eigenvalue"] = mean_eigenvalue,
    _["difference_eigenvalue"] = residual_variance,
    _["theta_ratio"] = theta_ratio,
    _["reml_boundary"] = boundary,
    _["residual_boundary"] = residual_boundary,
    _["within_sse"] = within_sse,
    _["between_sse"] = between_sse,
    _["within_df"] = within_df,
    _["between_df"] = between_df
  );
  END_RCPP
}

// The production clean DGP calls R's plogis/rbinom once per item, row by row.
// Using the same R math/RNG entry points and traversal order preserves both
// sampled scores and the post-call .Random.seed exactly.
extern "C" SEXP cpp_score_two_form_2pl(
    SEXP theta_sexp, SEXP form_b_sexp,
    SEXP a_discrimination_sexp, SEXP a_difficulty_sexp,
    SEXP b_discrimination_sexp, SEXP b_difficulty_sexp) {
  BEGIN_RCPP
  NumericVector theta(theta_sexp);
  IntegerVector form_b(form_b_sexp);
  NumericVector a_discrimination(a_discrimination_sexp);
  NumericVector a_difficulty(a_difficulty_sexp);
  NumericVector b_discrimination(b_discrimination_sexp);
  NumericVector b_difficulty(b_difficulty_sexp);
  if (form_b.size() != theta.size() ||
      a_discrimination.size() != a_difficulty.size() ||
      b_discrimination.size() != b_difficulty.size() ||
      a_discrimination.size() == 0 || b_discrimination.size() == 0) {
    stop("Invalid two-form scoring vectors.");
  }
  RNGScope rng_scope;
  NumericVector scores(theta.size());
  for (R_xlen_t row = 0; row < theta.size(); ++row) {
    if (!R_finite(theta[row])) stop("Non-finite theta_eff.");
    const bool use_b = form_b[row] != 0;
    const NumericVector& discrimination = use_b ? b_discrimination : a_discrimination;
    const NumericVector& difficulty = use_b ? b_difficulty : a_difficulty;
    double score = 0.0;
    for (R_xlen_t item = 0; item < discrimination.size(); ++item) {
      const double eta = discrimination[item] * (theta[row] - difficulty[item]);
      const double probability = R::plogis(eta, 0.0, 1.0, 1, 0);
      score += bernoulli_size_one_exact(probability);
    }
    scores[row] = score;
  }
  return scores;
  END_RCPP
}

// Diagnostic-only primitive used to separate probability work from Bernoulli
// RNG in bounded profiles. It does not draw or alter the RNG state.
extern "C" SEXP cpp_probability_two_form_2pl_checksum(
    SEXP theta_sexp, SEXP form_b_sexp,
    SEXP a_discrimination_sexp, SEXP a_difficulty_sexp,
    SEXP b_discrimination_sexp, SEXP b_difficulty_sexp) {
  BEGIN_RCPP
  NumericVector theta(theta_sexp);
  IntegerVector form_b(form_b_sexp);
  NumericVector a_discrimination(a_discrimination_sexp);
  NumericVector a_difficulty(a_difficulty_sexp);
  NumericVector b_discrimination(b_discrimination_sexp);
  NumericVector b_difficulty(b_difficulty_sexp);
  if (form_b.size() != theta.size() ||
      a_discrimination.size() != a_difficulty.size() ||
      b_discrimination.size() != b_difficulty.size()) {
    stop("Invalid probability-profile vectors.");
  }
  double checksum = 0.0;
  for (R_xlen_t row = 0; row < theta.size(); ++row) {
    const bool use_b = form_b[row] != 0;
    const NumericVector& discrimination = use_b ? b_discrimination : a_discrimination;
    const NumericVector& difficulty = use_b ? b_difficulty : a_difficulty;
    for (R_xlen_t item = 0; item < discrimination.size(); ++item) {
      checksum += R::plogis(
        discrimination[item] * (theta[row] - difficulty[item]),
        0.0, 1.0, 1, 0
      );
    }
  }
  return wrap(checksum);
  END_RCPP
}

// Diagnostic-only lower bound for raw score accumulation work.
extern "C" SEXP cpp_score_aggregation_checksum(
    SEXP form_b_sexp, SEXP a_items_sexp, SEXP b_items_sexp) {
  BEGIN_RCPP
  IntegerVector form_b(form_b_sexp);
  const int a_items = as<int>(a_items_sexp);
  const int b_items = as<int>(b_items_sexp);
  volatile double checksum = 0.0;
  for (R_xlen_t row = 0; row < form_b.size(); ++row) {
    const int items = form_b[row] != 0 ? b_items : a_items;
    for (int item = 0; item < items; ++item) checksum += (item & 1);
  }
  return wrap(static_cast<double>(checksum));
  END_RCPP
}

// Clean production DGP + compact sufficient-statistic estimator. Allocation
// remains in R. This function draws every theta first, then traverses the same
// period/item order as the reference DGP, so canonical RNG identity is kept.
extern "C" SEXP cpp_simulate_clean_two_period(
    SEXP allocation_sexp, SEXP a_discrimination_sexp,
    SEXP a_difficulty_sexp, SEXP b_discrimination_sexp,
    SEXP b_difficulty_sexp, SEXP treatment_effect_sexp,
    SEXP return_fixture_sexp) {
  BEGIN_RCPP
  IntegerVector allocation(allocation_sexp);
  NumericVector a_discrimination(a_discrimination_sexp);
  NumericVector a_difficulty(a_difficulty_sexp);
  NumericVector b_discrimination(b_discrimination_sexp);
  NumericVector b_difficulty(b_difficulty_sexp);
  const double treatment_effect = as<double>(treatment_effect_sexp);
  const bool return_fixture = as<bool>(return_fixture_sexp);
  const int subjects = allocation.size();
  if (subjects < 4 || !R_finite(treatment_effect) ||
      a_discrimination.size() != a_difficulty.size() ||
      b_discrimination.size() != b_difficulty.size() ||
      a_discrimination.size() == 0 || b_discrimination.size() == 0) {
    stop("Invalid clean two-period simulation inputs.");
  }

  RNGScope rng_scope;
  std::vector<double> theta(subjects);
  std::vector<double> difference(subjects);
  NumericVector fixture_scores(return_fixture ? 2 * subjects : 0);
  for (int i = 0; i < subjects; ++i) theta[i] = R::rnorm(0.0, 1.0);

  std::array<double, 9> ztz = {{0,0,0,0,0,0,0,0,0}};
  std::array<double, 3> zty = {{0,0,0}};
  StableMoments mean_contrast_moments;
  double raw_mean_sum = 0.0;
  double signed_sum = 0.0;
  StableMoments signed_moments;
  StableMoments treatment_moments;
  StableMoments control_moments;

  for (int i = 0; i < subjects; ++i) {
    const int sequence = allocation[i];
    if (sequence < 1 || sequence > 4) stop("Allocation must contain sequences 1-4.");
    const bool treatment_first = sequence >= 3;
    const bool form_b_first = sequence == 2 || sequence == 4;
    const double score_first = score_2pl_row(
      theta[i] + (treatment_first ? treatment_effect : 0.0),
      form_b_first ? b_discrimination : a_discrimination,
      form_b_first ? b_difficulty : a_difficulty
    );
    const double score_second = score_2pl_row(
      theta[i] + (treatment_first ? 0.0 : treatment_effect),
      form_b_first ? a_discrimination : b_discrimination,
      form_b_first ? a_difficulty : b_difficulty
    );
    if (return_fixture) {
      fixture_scores[2 * i] = score_first;
      fixture_scores[2 * i + 1] = score_second;
    }
    const std::array<double, 3> z = {{
      treatment_first ? -1.0 : 1.0,
      1.0,
      form_b_first ? -1.0 : 1.0
    }};
    difference[i] = score_second - score_first;
    const double mean_contrast = (score_first + score_second) / std::sqrt(2.0);
    mean_contrast_moments.add(mean_contrast);
    raw_mean_sum += (score_first + score_second) / 2.0;
    for (int r = 0; r < 3; ++r) {
      zty[r] += z[r] * difference[i];
      for (int c = 0; c < 3; ++c) ztz[3*r+c] += z[r] * z[c];
    }

    const double signed_difference = z[0] * difference[i];
    const double treatment_score = treatment_first ? score_first : score_second;
    const double control_score = treatment_first ? score_second : score_first;
    signed_sum += signed_difference;
    signed_moments.add(signed_difference);
    treatment_moments.add(treatment_score);
    control_moments.add(control_score);
  }

  std::array<double, 9> inverse;
  if (!invert3(ztz, inverse)) stop("Rank-deficient within-subject design.");
  std::array<double, 3> beta = {{0,0,0}};
  for (int r = 0; r < 3; ++r)
    for (int c = 0; c < 3; ++c) beta[r] += inverse[3*r+c] * zty[c];

  double within_sse = 0.0;
  for (int i = 0; i < subjects; ++i) {
    const int sequence = allocation[i];
    const std::array<double, 3> z = {{
      sequence >= 3 ? -1.0 : 1.0,
      1.0,
      sequence == 2 || sequence == 4 ? -1.0 : 1.0
    }};
    const double fitted = z[0] * beta[0] + z[1] * beta[1] + z[2] * beta[2];
    const double residual = difference[i] - fitted;
    within_sse += residual * residual / 2.0;
  }
  const double between_sse = mean_contrast_moments.sse();
  const int within_df = subjects - 3;
  const int between_df = subjects - 1;
  if (within_df <= 0) stop("Insufficient residual degrees of freedom.");
  const double within_unconstrained = within_sse / within_df;
  const double between_unconstrained = between_sse / between_df;
  const bool boundary = between_unconstrained <= within_unconstrained;
  const double residual_variance = boundary ?
    (within_sse + between_sse) / (within_df + between_df) :
    within_unconstrained;
  const double mean_eigenvalue = boundary ? residual_variance :
    between_unconstrained;
  if (!R_finite(residual_variance) || residual_variance < 0)
    stop("Invalid REML residual variance.");
  const bool residual_boundary = residual_variance == 0.0;
  const double random_intercept_variance =
    std::max(0.0, (mean_eigenvalue - residual_variance) / 2.0);
  const double theta_ratio = residual_boundary ?
    (random_intercept_variance > 0.0 ? R_PosInf : NA_REAL) :
    std::sqrt(random_intercept_variance / residual_variance);

  const double signed_mean = signed_sum / subjects;
  const double signed_sd = std::sqrt(signed_moments.sample_variance());
  const double treatment_variance = treatment_moments.sample_variance();
  const double control_variance = control_moments.sample_variance();
  const double av_standardizer = std::sqrt(
    (treatment_variance + control_variance) / 2.0
  );
  const double d_z = signed_sd > 0.0 ? signed_mean / signed_sd : NA_REAL;
  const double paired_t = signed_sd > 0.0 ?
    signed_mean / (signed_sd / std::sqrt(static_cast<double>(subjects))) :
    NA_REAL;
  const double paired_t_d_z = R_finite(paired_t) ?
    paired_t / std::sqrt(static_cast<double>(subjects)) : NA_REAL;
  const double d_av = av_standardizer > 0.0 ? beta[0] / av_standardizer : NA_REAL;
  SEXP fixture_theta_output = return_fixture ? wrap(theta) : R_NilValue;
  SEXP fixture_scores_output = return_fixture ?
    static_cast<SEXP>(fixture_scores) : R_NilValue;

  NumericVector fixed_effects = NumericVector::create(
    _["(Intercept)"] = raw_mean_sum / subjects -
      (.5 * beta[0] + 1.5 * beta[1] + .5 * beta[2]),
    _["treatment"] = beta[0], _["period"] = beta[1], _["formB"] = beta[2]
  );
  NumericVector fixed_effect_ses = NumericVector::create(
    _["treatment"] = std::sqrt(2 * residual_variance * inverse[0]),
    _["period"] = std::sqrt(2 * residual_variance * inverse[4]),
    _["formB"] = std::sqrt(2 * residual_variance * inverse[8])
  );
  return List::create(
    _["fixed_effects"] = fixed_effects,
    _["fixed_effect_ses"] = fixed_effect_ses,
    _["residual_variance"] = residual_variance,
    _["random_intercept_variance"] = random_intercept_variance,
    _["mean_eigenvalue"] = mean_eigenvalue,
    _["difference_eigenvalue"] = residual_variance,
    _["theta_ratio"] = theta_ratio,
    _["reml_boundary"] = boundary,
    _["residual_boundary"] = residual_boundary,
    _["within_sse"] = within_sse,
    _["between_sse"] = between_sse,
    _["within_df"] = within_df,
    _["between_df"] = between_df,
    _["d_z"] = d_z,
    _["d_av"] = d_av,
    _["d_av_standardizer"] = av_standardizer,
    _["paired_t"] = paired_t,
    _["paired_t_d_z"] = paired_t_d_z,
    _["dz_validation_error"] = d_z - paired_t_d_z,
    _["fixture_theta"] = fixture_theta_output,
    _["fixture_scores"] = fixture_scores_output
  );
  END_RCPP
}

// Profile-aware complete-pair REML implementation for the three generalized
// two-occasion designs.  Profile A deliberately remains on
// cpp_two_period_core/cpp_simulate_clean_two_period above so its validated
// arithmetic, RNG traversal, and classification path are byte-for-byte
// isolated from this extension.
namespace {

struct GeneralizedProfileContract {
  std::string profile;
  std::string formula;
  std::string estimand;
  int slope_count;
  std::vector<std::string> slope_names;
  std::vector<double> slope_means;
};

GeneralizedProfileContract generalized_profile_contract(const std::string& profile) {
  if (profile == "B") return {
    "B", "score ~ treatment + period + (1 | id)", "treatment", 2,
    {"treatment", "period"}, {0.5, 1.5}
  };
  if (profile == "C") return {
    "C", "score ~ post + form + (1 | id)", "post", 2,
    {"post", "formB"}, {0.5, 0.5}
  };
  if (profile == "D") return {
    "D", "score ~ post + (1 | id)", "post", 1,
    {"post"}, {0.5}
  };
  stop("Generalized kernel accepts Profiles B, C, or D only; Profile A uses its protected legacy kernel.");
}

bool invert_small_matrix(const std::vector<double>& input, const int size,
                         std::vector<double>& inverse) {
  std::vector<double> augmented(size * 2 * size, 0.0);
  const int width = 2 * size;
  for (int row = 0; row < size; ++row) {
    for (int col = 0; col < size; ++col)
      augmented[row * width + col] = input[row * size + col];
    augmented[row * width + size + row] = 1.0;
  }
  for (int pivot = 0; pivot < size; ++pivot) {
    int best = pivot;
    for (int row = pivot + 1; row < size; ++row)
      if (std::abs(augmented[row * width + pivot]) >
          std::abs(augmented[best * width + pivot])) best = row;
    const double scale = augmented[best * width + pivot];
    if (!R_finite(scale) || std::abs(scale) < 1e-14) return false;
    if (best != pivot) for (int col = 0; col < width; ++col)
      std::swap(augmented[pivot * width + col], augmented[best * width + col]);
    const double pivot_value = augmented[pivot * width + pivot];
    for (int col = 0; col < width; ++col)
      augmented[pivot * width + col] /= pivot_value;
    for (int row = 0; row < size; ++row) if (row != pivot) {
      const double factor = augmented[row * width + pivot];
      for (int col = 0; col < width; ++col)
        augmented[row * width + col] -= factor * augmented[pivot * width + col];
    }
  }
  inverse.assign(size * size, 0.0);
  for (int row = 0; row < size; ++row)
    for (int col = 0; col < size; ++col)
      inverse[row * size + col] = augmented[row * width + size + col];
  return true;
}

std::vector<double> profile_difference_row(
    const GeneralizedProfileContract& contract,
    const int effect_first, const int effect_second,
    const double period_first, const double period_second,
    const int form_first, const int form_second) {
  if (contract.profile == "B") return {
    static_cast<double>(effect_second - effect_first),
    period_second - period_first
  };
  if (contract.profile == "C") return {
    static_cast<double>(effect_second - effect_first),
    static_cast<double>(form_second - form_first)
  };
  return {static_cast<double>(effect_second - effect_first)};
}

List generalized_complete_pair_core(
    const NumericVector& score, const IntegerVector& effect,
    const NumericVector& period, const IntegerVector& form_b,
    const GeneralizedProfileContract& contract) {
  const R_xlen_t rows = score.size();
  if (rows < 4 || rows % 2 != 0 || effect.size() != rows ||
      period.size() != rows || form_b.size() != rows)
    stop("Invalid generalized two-occasion vectors.");
  const int subjects = static_cast<int>(rows / 2);
  const int p = contract.slope_count;
  std::vector<double> ztz(p * p, 0.0), zty(p, 0.0), difference(subjects);
  std::vector<std::vector<double>> z(subjects, std::vector<double>(p));
  StableMoments mean_contrast_moments;
  double raw_mean_sum = 0.0;
  double signed_sum = 0.0;
  StableMoments signed_moments;
  StableMoments after_moments;
  StableMoments before_moments;

  for (int i = 0; i < subjects; ++i) {
    const R_xlen_t first = 2 * i, second = first + 1;
    if (!R_finite(score[first]) || !R_finite(score[second]))
      stop("Non-finite score.");
    z[i] = profile_difference_row(
      contract, effect[first], effect[second], period[first], period[second],
      form_b[first], form_b[second]
    );
    difference[i] = score[second] - score[first];
    const double mean_contrast = (score[first] + score[second]) / std::sqrt(2.0);
    mean_contrast_moments.add(mean_contrast);
    raw_mean_sum += (score[first] + score[second]) / 2.0;
    for (int row = 0; row < p; ++row) {
      zty[row] += z[i][row] * difference[i];
      for (int col = 0; col < p; ++col)
        ztz[row * p + col] += z[i][row] * z[i][col];
    }
    const bool after_is_second = effect[second] == 1;
    const double after = after_is_second ? score[second] : score[first];
    const double before = after_is_second ? score[first] : score[second];
    const double signed_difference = after - before;
    signed_sum += signed_difference;
    signed_moments.add(signed_difference);
    after_moments.add(after);
    before_moments.add(before);
  }

  std::vector<double> inverse;
  if (!invert_small_matrix(ztz, p, inverse))
    stop("Rank-deficient within-person design.");
  std::vector<double> beta(p, 0.0);
  for (int row = 0; row < p; ++row)
    for (int col = 0; col < p; ++col)
      beta[row] += inverse[row * p + col] * zty[col];
  double within_sse = 0.0;
  for (int i = 0; i < subjects; ++i) {
    double fitted = 0.0;
    for (int col = 0; col < p; ++col) fitted += z[i][col] * beta[col];
    const double residual = difference[i] - fitted;
    within_sse += residual * residual / 2.0;
  }
  const double between_sse = mean_contrast_moments.sse();
  const int within_df = subjects - p;
  const int between_df = subjects - 1;
  if (within_df <= 0) stop("Insufficient residual degrees of freedom.");
  const double within_unconstrained = within_sse / within_df;
  const double between_unconstrained = between_sse / between_df;
  const bool boundary = between_unconstrained <= within_unconstrained;
  const double residual_variance = boundary ?
    (within_sse + between_sse) / (within_df + between_df) :
    within_unconstrained;
  const double mean_eigenvalue = boundary ? residual_variance : between_unconstrained;
  if (!R_finite(residual_variance) || residual_variance < 0)
    stop("Invalid REML residual variance.");
  const bool residual_boundary = residual_variance == 0.0;
  const double random_intercept_variance =
    std::max(0.0, (mean_eigenvalue - residual_variance) / 2.0);
  const double theta_ratio = residual_boundary ?
    (random_intercept_variance > 0.0 ? R_PosInf : NA_REAL) :
    std::sqrt(random_intercept_variance / residual_variance);

  CharacterVector coefficient_names(p + 1);
  coefficient_names[0] = "(Intercept)";
  NumericVector fixed_effects(p + 1);
  fixed_effects.attr("names") = coefficient_names;
  double intercept = raw_mean_sum / subjects;
  for (int col = 0; col < p; ++col)
    intercept -= contract.slope_means[col] * beta[col];
  fixed_effects[0] = intercept;
  for (int col = 0; col < p; ++col) {
    coefficient_names[col + 1] = contract.slope_names[col];
    fixed_effects[col + 1] = beta[col];
  }
  fixed_effects.attr("names") = coefficient_names;

  NumericMatrix covariance(p + 1, p + 1);
  CharacterVector covariance_names(p + 1);
  covariance_names[0] = "(Intercept)";
  for (int col = 0; col < p; ++col) covariance_names[col + 1] = contract.slope_names[col];
  double intercept_variance = mean_eigenvalue / (2.0 * subjects);
  for (int row = 0; row < p; ++row) for (int col = 0; col < p; ++col) {
    const double value = 2.0 * residual_variance * inverse[row * p + col];
    covariance(row + 1, col + 1) = value;
    intercept_variance += contract.slope_means[row] * value * contract.slope_means[col];
  }
  covariance(0, 0) = intercept_variance;
  for (int col = 0; col < p; ++col) {
    double value = 0.0;
    for (int row = 0; row < p; ++row)
      value -= contract.slope_means[row] * covariance(row + 1, col + 1);
    covariance(0, col + 1) = value;
    covariance(col + 1, 0) = value;
  }
  covariance.attr("dimnames") = List::create(covariance_names, covariance_names);
  NumericVector complete_fixed_effect_ses(p + 1);
  complete_fixed_effect_ses.attr("names") = covariance_names;
  for (int col = 0; col < p + 1; ++col)
    complete_fixed_effect_ses[col] = std::sqrt(covariance(col, col));

  const double signed_mean = signed_sum / subjects;
  const double signed_sd = std::sqrt(signed_moments.sample_variance());
  const double after_variance = after_moments.sample_variance();
  const double before_variance = before_moments.sample_variance();
  const double av_standardizer = std::sqrt((after_variance + before_variance) / 2.0);
  const double d_z = signed_sd > 0.0 ? signed_mean / signed_sd : NA_REAL;
  const double paired_t = signed_sd > 0.0 ?
    signed_mean / (signed_sd / std::sqrt(static_cast<double>(subjects))) : NA_REAL;
  const double d_av = av_standardizer > 0.0 ? beta[0] / av_standardizer : NA_REAL;

  return List::create(
    _["design_profile"] = contract.profile,
    _["analysis_formula"] = contract.formula,
    _["estimand"] = contract.estimand,
    _["fixed_effects"] = fixed_effects,
    _["fixed_effect_ses"] = complete_fixed_effect_ses,
    _["fixed_effect_covariance"] = covariance,
    _["residual_variance"] = residual_variance,
    _["random_intercept_variance"] = random_intercept_variance,
    _["mean_eigenvalue"] = mean_eigenvalue,
    _["difference_eigenvalue"] = residual_variance,
    _["theta_ratio"] = theta_ratio,
    _["reml_boundary"] = boundary,
    _["residual_boundary"] = residual_boundary,
    _["within_sse"] = within_sse,
    _["between_sse"] = between_sse,
    _["within_df"] = within_df,
    _["between_df"] = between_df,
    _["d_z"] = d_z,
    _["d_av"] = d_av,
    _["d_av_standardizer"] = av_standardizer,
    _["paired_t"] = paired_t,
    _["paired_t_d_z"] = R_finite(paired_t) ? paired_t / std::sqrt(static_cast<double>(subjects)) : NA_REAL,
    _["dz_validation_error"] = R_finite(d_z) && R_finite(paired_t) ?
      d_z - paired_t / std::sqrt(static_cast<double>(subjects)) : NA_REAL
  );
}

}  // namespace

extern "C" SEXP cpp_two_occasion_profile_core(
    SEXP score_sexp, SEXP effect_sexp, SEXP period_sexp,
    SEXP form_b_sexp, SEXP profile_sexp) {
  BEGIN_RCPP
  const std::string profile = as<std::string>(profile_sexp);
  return generalized_complete_pair_core(
    NumericVector(score_sexp), IntegerVector(effect_sexp),
    NumericVector(period_sexp), IntegerVector(form_b_sexp),
    generalized_profile_contract(profile)
  );
  END_RCPP
}

extern "C" SEXP cpp_simulate_clean_two_occasion_profile(
    SEXP allocation_sexp, SEXP a_discrimination_sexp,
    SEXP a_difficulty_sexp, SEXP b_discrimination_sexp,
    SEXP b_difficulty_sexp, SEXP effect_sexp, SEXP theta_sd_sexp,
    SEXP profile_sexp, SEXP return_fixture_sexp) {
  BEGIN_RCPP
  IntegerVector allocation(allocation_sexp);
  NumericVector a_discrimination(a_discrimination_sexp);
  NumericVector a_difficulty(a_difficulty_sexp);
  NumericVector b_discrimination(b_discrimination_sexp);
  NumericVector b_difficulty(b_difficulty_sexp);
  const double latent_effect = as<double>(effect_sexp);
  const double theta_sd = as<double>(theta_sd_sexp);
  const std::string profile = as<std::string>(profile_sexp);
  const bool return_fixture = as<bool>(return_fixture_sexp);
  const GeneralizedProfileContract contract = generalized_profile_contract(profile);
  const int subjects = allocation.size();
  if (subjects < 2 || !R_finite(latent_effect) || !R_finite(theta_sd) || theta_sd <= 0 ||
      a_discrimination.size() != a_difficulty.size() ||
      b_discrimination.size() != b_difficulty.size() ||
      a_discrimination.size() == 0 || b_discrimination.size() == 0)
    stop("Invalid generalized two-occasion simulation inputs.");

  const int maximum_sequence = profile == "D" ? 1 : 2;
  RNGScope rng_scope;
  NumericVector theta(subjects), scores(2 * subjects);
  IntegerVector effect_indicator(2 * subjects), form_b(2 * subjects);
  NumericVector period(2 * subjects);
  for (int i = 0; i < subjects; ++i) theta[i] = R::rnorm(0.0, theta_sd);
  for (int i = 0; i < subjects; ++i) {
    const int sequence = allocation[i];
    if (sequence < 1 || sequence > maximum_sequence)
      stop("Allocation contains a sequence outside the selected profile.");
    bool effect_first = false, form_first_b = false, form_second_b = false;
    if (profile == "B") effect_first = sequence == 2;
    if (profile == "C") {
      effect_first = false;
      form_first_b = sequence == 2;
      form_second_b = !form_first_b;
    }
    const bool effect_second = !effect_first;
    const R_xlen_t first = 2 * i, second = first + 1;
    effect_indicator[first] = effect_first ? 1 : 0;
    effect_indicator[second] = effect_second ? 1 : 0;
    period[first] = 1.0; period[second] = 2.0;
    form_b[first] = form_first_b ? 1 : 0;
    form_b[second] = form_second_b ? 1 : 0;
    scores[first] = score_2pl_row(
      theta[i] + (effect_first ? latent_effect : 0.0),
      form_first_b ? b_discrimination : a_discrimination,
      form_first_b ? b_difficulty : a_difficulty
    );
    scores[second] = score_2pl_row(
      theta[i] + (effect_second ? latent_effect : 0.0),
      form_second_b ? b_discrimination : a_discrimination,
      form_second_b ? b_difficulty : a_difficulty
    );
  }
  List result = generalized_complete_pair_core(
    scores, effect_indicator, period, form_b, contract
  );
  result["fixture_theta"] = return_fixture ? static_cast<SEXP>(theta) : R_NilValue;
  result["fixture_scores"] = return_fixture ? static_cast<SEXP>(scores) : R_NilValue;
  result["fixture_effect"] = return_fixture ? static_cast<SEXP>(effect_indicator) : R_NilValue;
  result["fixture_form_b"] = return_fixture ? static_cast<SEXP>(form_b) : R_NilValue;
  return result;
  END_RCPP
}
