#include <Rcpp.h>
#include <R_ext/Rdynload.h>

extern "C" SEXP cpp_two_period_core(SEXP, SEXP, SEXP, SEXP);
extern "C" SEXP cpp_score_two_form_2pl(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern "C" SEXP cpp_probability_two_form_2pl_checksum(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern "C" SEXP cpp_score_aggregation_checksum(SEXP, SEXP, SEXP);
extern "C" SEXP cpp_simulate_clean_two_period(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern "C" SEXP cpp_two_occasion_profile_core(SEXP, SEXP, SEXP, SEXP, SEXP);
extern "C" SEXP cpp_simulate_clean_two_occasion_profile(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);

static const R_CallMethodDef CallEntries[] = {
  {"_crossoverAccel_cpp_two_period_core", (DL_FUNC) &cpp_two_period_core, 4},
  {"_crossoverAccel_cpp_score_two_form_2pl", (DL_FUNC) &cpp_score_two_form_2pl, 6},
  {"_crossoverAccel_cpp_probability_two_form_2pl_checksum", (DL_FUNC) &cpp_probability_two_form_2pl_checksum, 6},
  {"_crossoverAccel_cpp_score_aggregation_checksum", (DL_FUNC) &cpp_score_aggregation_checksum, 3},
  {"_crossoverAccel_cpp_simulate_clean_two_period", (DL_FUNC) &cpp_simulate_clean_two_period, 7},
  {"_crossoverAccel_cpp_two_occasion_profile_core", (DL_FUNC) &cpp_two_occasion_profile_core, 5},
  {"_crossoverAccel_cpp_simulate_clean_two_occasion_profile", (DL_FUNC) &cpp_simulate_clean_two_occasion_profile, 9},
  {NULL, NULL, 0}
};

extern "C" void R_init_crossoverAccel(DllInfo *dll) {
  R_registerRoutines(dll, NULL, CallEntries, NULL, NULL);
  R_useDynamicSymbols(dll, FALSE);
}
