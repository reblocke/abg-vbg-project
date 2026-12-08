# Exercise the definitions in the self-contained manuscript without executing its
# data-loading or render chunks. Run with testthat::test_dir("tests/testthat").
qmd <- readLines(testthat::test_path("..", "..", "Code Drafts", "ABG-VBG-analysis.qmd"), warn = FALSE)
fences <- grepl("^\x60\x60\x60", qmd)
r_code <- cumsum(ifelse(fences, ifelse(grepl("^\x60\x60\x60\\{r([ ,}]|$)", qmd), 1L, 0L), 0L))
starts <- which(fences & !duplicated(r_code) & r_code > 0L)
ends <- vapply(starts, function(i) which(fences & seq_along(qmd) > i)[1L], integer(1))
notebook <- new.env(parent = environment())
for (i in seq_along(starts)) {
  for (expr in parse(text = qmd[seq.int(starts[i] + 1L, ends[i] - 1L)])) {
    if (is.call(expr) && identical(expr[[1]], as.name("<-")) &&
        is.call(expr[[3]]) && identical(expr[[3]][[1]], as.name("function")) &&
        is.symbol(expr[[2]])) eval(expr, notebook)
  }
}
notebook$CO2_CAT_LEVELS <- c("Normal", "Low", "High")
notebook$adj_core <- "age"
notebook$cat3_outcomes <- "y"
notebook$baseline_relative_odds_probability_eps <- 1e-8
notebook$baseline_relative_odds_direction <- "VBG/ABG"
# Only the file-writing diagnostics wrapper is replaced in this synthetic run.
notebook$fit_with_diagnostics <- function(fit_fun, context) list(fit = fit_fun())

testthat::test_that("patient mapping follows opaque encounter keys across MICE and rejects ambiguous IDs", {
  set.seed(1234)
  n <- 90L
  index <- notebook$make_patient_index(sample(1000:9999, n), rep(seq_len(n / 2L), each = 2L))
  d <- data.frame(x = rnorm(n), z = rnorm(n), row.names = names(index))
  d$x[seq(2, n, by = 5)] <- NA
  imp <- mice::mice(d, m = 2L, maxit = 1L, seed = 1234, printFlag = FALSE)
  for (i in 1:2) {
    reordered <- mice::complete(imp, i)[n:1, , drop = FALSE]
    testthat::expect_identical(notebook$patient_index_for(reordered, index), unname(rev(index)))
  }
  testthat::expect_error(notebook$make_patient_index(c(1, 1), 1:2), "unique encounter")
  testthat::expect_error(notebook$make_patient_index(1:2, c(1, NA)), "complete patient")
  rownames(d) <- NULL
  testthat::expect_error(notebook$patient_index_for(d, index), "Encounter keys")
})

testthat::test_that("separate primary cat3 and spline fits recover a joint four-equation survey sandwich", {
  set.seed(1234)
  n <- 480L
  patient <- rep(seq_len(n / 3L), each = 3L)
  age <- rnorm(n)
  u <- rnorm(max(patient))[patient]
  d <- data.frame(age = age, has_abg = rbinom(n, 1, .63), has_vbg = rbinom(n, 1, .55),
                  paco2 = rnorm(n, 42, 9), vbg_co2 = rnorm(n, 50, 11),
                  y = rbinom(n, 1, plogis(-.65 + 1.4 * u + .4 * age)))
  # Some source patients contribute to neither model. Observed baselines also
  # include tested encounters without a measured gas.
  d$has_abg[1:12] <- d$has_vbg[1:12] <- 0
  d$paco2[c(19, 35, 81)] <- NA
  d$vbg_co2[c(22, 42, 101)] <- NA
  d$y[88] <- NA
  wa <- ifelse(d$has_abg == 1, exp(.3 * age), NA_real_)
  wv <- ifelse(d$has_vbg == 1, exp(-.4 * age), NA_real_)
  base <- notebook$baseline_influences(d$y, wa, wv, patient)
  for (model_type in c("cat3", "spline")) {
    fit_arm <- function(gas, weight, tested, cut, label) {
      design <- notebook$primary_patient_design(d, weight, patient, gas, cut)
      if (model_type == "cat3") {
        output <- notebook$fit_cat3_imp(d, weight, "y", gas, tested, cut[1], cut[2],
                                        label, 1L, adj_vars = "age", patient_design = design)
      } else {
        output <- notebook$fit_spline_imp(d, weight, "y", gas, tested, adj_vars = "age",
                                          spline_df = 3L, spline_basis = "ns", patient_design = design)
      }
      eligible <- which(is.finite(weight) & !is.na(d[[gas]]) & !is.na(d$y))
      nd <- d[eligible, , drop = FALSE]
      nd$co2_cat <- notebook$make_co2_cat3(nd[[gas]], cut[1], cut[2])
      x <- notebook$compact_model_matrix(output$fit, nd, NULL)
      # Independent encounter reference includes the same source rows svyglm
      # sees before dropping missing outcomes in its categorical fit.
      enc_rows <- which(is.finite(weight) & !is.na(d[[gas]]) & (model_type == "cat3" | !is.na(d$y)))
      enc_data <- d[enc_rows, , drop = FALSE]
      enc_data$co2_cat <- notebook$make_co2_cat3(enc_data[[gas]], cut[1], cut[2])
      enc_data$w <- weight[enc_rows]
      form <- if (model_type == "cat3") y ~ co2_cat + age else
        stats::as.formula(paste("y ~ splines::ns(", gas, ", 3) + age"))
      independent <- survey::svyglm(form, design = survey::svydesign(~1, weights = ~w, data = enc_data),
                                    family = quasibinomial())
      testthat::expect_equal(unname(output$fit$coef), unname(coef(independent)), tolerance = 1e-8)
      testthat::expect_equal(unname(output$fit$encounter_vcov), unname(vcov(independent)), tolerance = 1e-7)
      list(model = output, x = x, rows = eligible)
    }
    a <- fit_arm("paco2", wa, "has_abg", c(35, 45), "ABG")
    v <- fit_arm("vbg_co2", wv, "has_vbg", c(40, 50), "VBG")
    obs_a <- which(is.finite(wa) & !is.na(d$y))
    obs_v <- which(is.finite(wv) & !is.na(d$y))
    ids <- c(a$rows, v$rows, obs_a, obs_v)
    x <- as.matrix(Matrix::bdiag(a$x, v$x, matrix(1, length(obs_a), 1), matrix(1, length(obs_v), 1)))
    colnames(x) <- paste0("b", seq_len(ncol(x)))
    stacked <- data.frame(x, y = d$y[ids], id = patient[ids],
                          w = c(wa[a$rows], wv[v$rows], wa[obs_a], wv[obs_v]), active = TRUE)
    # Include every source patient when the independent design is initialized.
    outside <- stacked[rep(1L, max(patient)), ]
    outside$id <- seq_len(max(patient))
    outside$active <- FALSE
    design <- survey::svydesign(~id, weights = ~w, data = rbind(stacked, outside))
    reference <- survey::svyglm(stats::reformulate(colnames(x), "y", intercept = FALSE),
                                design = subset(design, active), family = quasibinomial(),
                                control = glm.control(epsilon = 1e-12))
    vc <- unname(vcov(reference))
    ia <- seq_len(ncol(a$x))
    iv <- length(ia) + seq_len(ncol(v$x))
    ib <- tail(seq_len(ncol(x)), 2L)
    b <- plogis(coef(reference)[ib])
    db <- unname(b * (1 - b))
    block <- notebook$paired_model_covariance(a$model$patient_influence, v$model$patient_influence, base$patient)
    # The joint IRLS solve converges at a different iteration from each
    # production fit. Check the exact fitted sandwich separately, then allow
    # the small change in the final working weights in the joint reference.
    for (arm in list(a, v)) {
      h <- arm$model$patient_influence
      testthat::expect_equal(unname(notebook$patient_crosscov(h, h, nrow(base$patient))),
                             unname(arm$model$fit$vcov), tolerance = 1e-10)
    }
    testthat::expect_equal(unname(a$model$fit$vcov), vc[ia, ia], tolerance = 1e-4)
    testthat::expect_equal(unname(v$model$fit$vcov), vc[iv, iv], tolerance = 1e-4)
    testthat::expect_equal(unname(block$abg_vbg), vc[ia, iv], tolerance = 1e-5)
    testthat::expect_equal(unname(base$vcov), vc[ib, ib] * tcrossprod(db), tolerance = 2e-6)
    testthat::expect_equal(unname(block$abg_baseline), drop(vc[ia, ib] %*% db / 2), tolerance = 2e-6)
    testthat::expect_equal(unname(block$vbg_baseline), drop(vc[iv, ib] %*% db / 2), tolerance = 2e-6)
    predict <- function(fit, gas, value) {
      nd <- d["age"]
      nd[[gas]] <- value
      nd$co2_cat <- factor("High", levels = notebook$CO2_CAT_LEVELS)
      notebook$predict_marginal_prob_from_compact(fit, nd, NULL, chunk_rows = 53, keep_gradient = TRUE)
    }
    pa <- predict(a$model$fit, "paco2", 55)
    pv <- predict(v$model$fit, "vbg_co2", 60)
    covs <- notebook$paired_prediction_covariance(pa$gradient, pv$gradient, block)
    bmean <- mean(b)
    input <- cbind(covs, pa = pa$p_imp, pv = pv$p_imp, ua = pa$var_p_imp, uv = pv$var_p_imp,
                   target_baseline_risk = bmean, target_baseline_eta = qlogis(bmean),
                   target_baseline_var_eta = sum(base$vcov) / (4 * (bmean * (1 - bmean))^2))
    lr <- notebook$add_baseline_relative_odds_columns(input, "pa", "ua", "pv", "uv")
    ga <- c(pa$gradient[[1]], rep(0, length(iv) + 2L))
    gv <- c(rep(0, length(ia)), pv$gradient[[1]], 0, 0)
    gb <- c(rep(0, length(ia) + length(iv)), db / 2)
    reference_var <- function(g) drop(crossprod(g, vc %*% g))
    testthat::expect_equal(notebook$contrast_variance(pa$var_p_imp, pv$var_p_imp, covs$cov_abg_vbg),
                           reference_var(gv - ga), tolerance = 2e-6)
    ga <- ga / (input$pa * (1 - input$pa))
    gv <- gv / (input$pv * (1 - input$pv))
    gb <- gb / (bmean * (1 - bmean))
    testthat::expect_equal(lr$var_log_lr_abg, reference_var(ga - gb), tolerance = 2e-6)
    testthat::expect_equal(lr$var_log_lr_vbg, reference_var(gv - gb), tolerance = 2e-6)
    testthat::expect_equal(lr$var_log_lr_ratio, reference_var(gv - ga), tolerance = 2e-6)
  }
})

testthat::test_that("identical arms cancel and disjoint patients contribute zero cross-covariance", {
  a <- matrix(c(-.3, .1, .2), dimnames = list(c("A", "B", "C"), "beta"))
  v <- a
  rownames(v) <- c("D", "E", "F")
  u <- drop(notebook$patient_crosscov(a, a, 6))
  testthat::expect_equal(drop(notebook$patient_crosscov(a, v, 6)), 0, tolerance = 1e-14)
  testthat::expect_equal(notebook$contrast_variance(u, u, u), 0)
  testthat::expect_error(notebook$contrast_variance(u, u, 2 * u), "Invalid paired")
})

testthat::test_that("three identical visits per patient recover the known design effect", {
  patient <- rep(1:60, each = 3L)
  y <- rep(rep(0:1, each = 30L), each = 3L)
  w <- rep(1, length(y))
  b <- notebook$baseline_influences(y, w, w, patient)
  observed_ratio <- sqrt(b$vcov[1, 1] / unname(b$encounter_var[1]))
  testthat::expect_equal(unname(observed_ratio), sqrt(179 / 59), tolerance = 1e-12)
  testthat::expect_equal(notebook$contrast_variance(b$vcov[1, 1], b$vcov[2, 2], b$vcov[1, 2]), 0)
  # Both intercept-only predictions equal the same observed baseline on every visit.
  u <- unname(b$vcov[1, 1])
  x <- data.frame(pa = .5, ua = u, pv = .5, uv = u, target_baseline_risk = .5,
                  target_baseline_eta = 0, target_baseline_var_eta = 16 * u,
                  cov_abg_baseline = u, cov_vbg_baseline = u, cov_abg_vbg = u)
  odds <- notebook$add_baseline_relative_odds_columns(x, "pa", "ua", "pv", "uv")
  testthat::expect_equal(unlist(odds[c("var_log_lr_abg", "var_log_lr_vbg", "var_log_lr_ratio")], use.names = FALSE),
                         rep(0, 3L), tolerance = 1e-12)
})

testthat::test_that("the GBM reference represents every encounter when adjustment covariates need completion", {
  observed <- data.frame(age = c(40, 40, NA_real_, 70))
  completions <- lapply(c(50, 70), function(imputed_age) {
    data.frame(age = replace(observed$age, 3L, imputed_age))
  })
  profiles <- lapply(seq_along(completions), function(i) notebook$build_common_std_source_df(completions[[i]], i))

  testthat::expect_identical(notebook$gbm_reference_profiles(completions[[1]], list()), profiles[[1]])
  reference <- notebook$gbm_reference_profiles(observed, profiles)
  risk <- function(age) stats::plogis(-3 + age / 15)
  direct <- mean(vapply(completions, function(d) mean(risk(d$age)), numeric(1)))
  testthat::expect_equal(sum(reference$.frequency), nrow(observed))
  testthat::expect_equal(stats::weighted.mean(risk(reference$age), reference$.frequency), direct)
  testthat::expect_error(notebook$build_common_std_source_df(observed, 1L), "completed adjustment")
  profiles[[2]] <- notebook$build_common_std_source_df(completions[[2]][-1L, , drop = FALSE], 2L)
  testthat::expect_error(notebook$gbm_reference_profiles(observed, profiles), "every eligible encounter")
})

testthat::test_that("exact source predictions, integrated priors and paired spline contrasts agree with direct calculation", {
  set.seed(1234)
  n <- 360L
  id <- rep(seq_len(n / 3L), each = 3L)
  d <- data.frame(age = sample(c(20.25, 31.75, 61, 78), n, TRUE),
                  paco2 = sample(23:72, n, TRUE), vbg_co2 = sample(30:85, n, TRUE),
                  has_abg = 1L, has_vbg = 1L)
  d$y <- stats::rbinom(n, 1, stats::plogis(-2 + d$age / 80 + (d$paco2 - 40) / 22))
  a_weight <- exp(d$age / 120)
  v_weight <- exp(-d$age / 140)
  profiles <- notebook$build_common_std_source_df(d, 1L)
  testthat::expect_equal(nrow(profiles), 4L)
  testthat::expect_equal(sum(profiles$.frequency), n)
  for (category in c(FALSE, TRUE)) {
    arm <- function(variable, weight, cut, group) {
      tested <- if (group == "ABG") "has_abg" else "has_vbg"
      des <- notebook$primary_patient_design(d, weight, id, variable, cut)
      if (category) {
        model <- notebook$fit_cat3_imp(d, weight, "y", variable, tested, cut[1], cut[2], group, 1L, patient_design = des)
        gas <- des$variables$co2_cat
        exposure <- "co2_cat"
      } else {
        model <- notebook$fit_spline_imp(d, weight, "y", variable, tested, spline_df = 3L, spline_basis = "ns", patient_design = des)
        gas <- d[[variable]]
        exposure <- variable
      }
      support <- sort(unique(gas))
      projected <- notebook$standardized_gas_grid(model$fit, profiles, exposure, support, NULL, TRUE)
      by_row <- lapply(seq_along(support), function(i) {
        nd <- d
        nd[[exposure]] <- support[i]
        notebook$predict_marginal_prob_from_compact(model$fit, nd, NULL, chunk_rows = 150L, keep_gradient = TRUE)
      })
      direct <- dplyr::bind_rows(by_row)
      testthat::expect_equal(projected$p_imp, direct$p_imp, tolerance = 1e-12)
      testthat::expect_equal(projected$var_p_imp, direct$var_p_imp, tolerance = 1e-12)
      testthat::expect_equal(projected$gradient, direct$gradient, tolerance = 1e-12)
      index <- match(gas, support)
      risk <- weighted.mean(direct$p_imp[index], weight)
      derivative <- colSums(weight * do.call(rbind, direct$gradient)[index, , drop = FALSE]) / sum(weight)
      empirical <- weight * (direct$p_imp[index] - risk) / sum(weight)
      reference <- notebook$integrated_gas_reference(model, profiles, exposure, gas, weight, id)
      testthat::expect_equal(reference$risk, risk, tolerance = 1e-12)
      testthat::expect_equal(unname(reference$patient), unname(rowsum(empirical, id)) +
        unname(model$patient_influence %*% derivative), tolerance = 1e-12)
      list(model = model, risk = risk, patient = reference$patient, gas = gas, name = exposure)
    }
    a <- arm("paco2", a_weight, c(35,45), "ABG")
    v <- arm("vbg_co2", v_weight, c(40,50), "VBG")
    ref <- list(abg_name = a$name, vbg_name = v$name, abg_gas = a$gas, vbg_gas = v$gas,
                abg_weight = a_weight, vbg_weight = v_weight)
    joint <- notebook$joint_modality_reference(a$model, v$model, ref, profiles, id)
    base <- (a$risk + v$risk) / 2
    testthat::expect_equal(mean(joint$risk), base, tolerance = 1e-12)
    # Bayes identity on the fitted joint law and its modality-conditional factorization.
    x <- sort(unique(a$gas))
    r <- notebook$standardized_gas_grid(a$model$fit, profiles, a$name, x, NULL)$p_imp
    h <- as.numeric(rowsum(a_weight, match(a$gas, x))) / sum(a_weight)
    odds <- function(p) p / (1 - p)
    density_ratio <- (0.5 * h * r / base) / (0.5 * h * (1 - r) / (1 - base))
    testthat::expect_equal(density_ratio, odds(r) / odds(base), tolerance = 1e-12)
    testthat::expect_equal(density_ratio, odds(a$risk) / odds(base) * odds(r) / odds(a$risk), tolerance = 1e-12)
    testthat::expect_equal(sum(joint$baseline) / 4, nrow(a$patient) * var(drop((a$patient + v$patient)/2)), tolerance = 1e-12)
    if (!category) {
      notebook$ABG_CO2_REF <- 40
      notebook$VBG_CO2_REF <- 45
      rows <- data.frame(age = 31.75, gas_type = rep(c("ABG","VBG"), each = 2), pco2_centered = c(0, 7, 0, 7))
      comp <- notebook$primary_spline_components(list(abg = a$model$fit, vbg = v$model$fit, cross = joint$abg_vbg), rows)
      delta <- comp$model_matrix[4, ] - comp$model_matrix[3, ] - comp$model_matrix[2, ] + comp$model_matrix[1, ]
      xa <- notebook$compact_model_matrix(a$model$fit, data.frame(age = 31.75, paco2 = c(40,47)), NULL)
      xv <- notebook$compact_model_matrix(v$model$fit, data.frame(age = 31.75, vbg_co2 = c(45,52)), NULL)
      da <- xa[2, ] - xa[1, ]; dv <- xv[2, ] - xv[1, ]
      testthat::expect_equal(sum(delta * comp$beta), sum(dv * v$model$fit$coef) - sum(da * a$model$fit$coef))
      paired <- drop(v$model$patient_influence %*% dv - a$model$patient_influence %*% da)
      testthat::expect_equal(drop(delta %*% comp$vcov %*% delta), length(paired) * var(paired), tolerance = 1e-9)
    }
  }
})

testthat::test_that("checkpoint identity, matched draws, fixed scan support and plotting gaps are enforced", {
  x <- data.frame(a = c(1, NA, 3), row.names = letters[1:3])
  sig <- notebook$make_mi_signature(x, list(seed = 2L))
  for (alternative in list(x[3:1,,drop=FALSE], transform(x, a = c(1,NA,4)), transform(x, a = c(NA,1,3)))) {
    testthat::expect_false(identical(sig, notebook$make_mi_signature(alternative, list(seed = 2L))))
  }
  testthat::expect_false(identical(sig, notebook$make_mi_signature(x, list(seed = 3L))))
  checkpoint <- structure(list(m = 20L, iteration = 5L, data = x), class = "mids")
  testthat::expect_false(notebook$compatible_mids(checkpoint, x, sig, 20L, 5L))
  attr(checkpoint, "input_signature") <- sig
  testthat::expect_true(notebook$compatible_mids(checkpoint, x, sig, 20L, 5L))
  testthat::expect_error(notebook$validated_test_flag(c(1, 0.7), c(TRUE, TRUE), "ABG"), "binary")
  ids <- data.frame(imp = 1:20, a = 1, v = 1)
  ids$v[5] <- NA
  testthat::expect_error(notebook$matched_imputations(ids,"imp","a","v",20), "5")
  m <- notebook$matched_imputations(ids,"imp","a","v",20,.9)
  testthat::expect_equal(m$imp, setdiff(1:20,5))
  testthat::expect_equal(unique(m$excluded_imputations), "5")
  notebook$ABG_CO2_REF <- 40
  notebook$VBG_CO2_REF <- 45
  a <- rep(25:65, 2); v <- setdiff(29:76, 50)
  data <- data.frame(gas_type = rep(c("ABG","VBG"), c(length(a),length(v))), pco2_value = c(a,v))
  grid <- notebook$make_stacked_offset_scan_grid(data)
  draws <- tidyr::crossing(grid, imp = seq_len(20)) |>
    dplyr::mutate(outcome = "IMV", log_ratio = 0)
  draws$log_ratio[1] <- NA_real_
  matched <- notebook$matched_offset_scan(draws, "imp", "log_ratio", grid, 20)
  testthat::expect_equal(unique(matched$excluded_imputations), as.character(draws$imp[1]))
  testthat::expect_true(all(table(matched$offset_mmHg) == nrow(grid) / 11 * 19))
  slice <- split(grid, grid$offset_mmHg)
  testthat::expect_true(all(vapply(slice, function(g) identical(g$abg_bin, slice[[1]]$abg_bin), logical(1))))
  testthat::expect_true(all(grid$support_weight == 2L & grid$vbg_bin != 50))
  grid <- data.frame(group = "ABG", outcome = "IMV", co2 = 1:5)
  curve <- transform(grid[-3,], p = c(.2,.3,.5,.7), lo = .1, hi = .8)
  audit <- notebook$figure_curve_coverage(curve, grid, c("p","lo","hi"), c(0,.75), grid[FALSE,], TRUE)
  testthat::expect_equal(audit$coordinate_status[3], "missing")
  testthat::expect_true(audit$segment[2] != audit$segment[4])
  testthat::expect_equal(sum(audit$upper_clipped), 4)
})

testthat::test_that("selection fitting retries on the same basis and floor diagnostics use tested encounters", {
  set.seed(1234)
  data <- data.frame(age = rnorm(380))
  data$tested <- rbinom(nrow(data), 1, plogis(.45 * data$age))
  local <- new.env(parent = notebook)
  local$capture_warnings <- function(expr, context) list(value = suppressWarnings(expr), warnings = NULL)
  local$append_warnings <- function(w) invisible(NULL)
  fit <- notebook$fit_mi_ps_glm
  environment(fit) <- local
  retried <- fit(data, "tested", "age", maxit = 1L, context = list(imputation = 1L))
  direct <- fit(data, "tested", "age", maxit = 100L, context = list(imputation = 1L))
  testthat::expect_equal(retried$attempts, 2L)
  testthat::expect_identical(retried$formula, direct$formula)
  testthat::expect_equal(retried$ps, direct$ps)
  local$capture_warnings <- function(expr, context) {
    model <- suppressWarnings(expr)
    model$fitted.values[1] <- NA_real_
    list(value = model, warnings = NULL)
  }
  testthat::expect_error(fit(data, "tested", "age", context = list(imputation = 2L)), "after retry")
  w <- notebook$compute_ipow_weights(list(ps = c(.01,.2,.6,.7,.8)), c(1,1,1,0,0), ps_floor_quantile = .5)
  testthat::expect_equal(w$winsorization$n_tested, 3)
  testthat::expect_equal(w$winsorization$trunc_rate, 1/3)
  testthat::expect_equal(w$winsorization$mass_removed, 95)
  testthat::expect_equal(w$winsorization$fraction_mass_removed, 95 / sum(1 / c(.01,.2,.6)))
})

testthat::test_that("mortality v3 retains repeated encounters and averages both bounds on the same rows", {
  states <- c("definite", "possible", "unresolved", "outside", "no_record")
  source_rows <- tibble::tibble(
    patient_id = c(20, 20, 2, 3, 4), encounter_id = paste0("00", 1:5),
    pat_enc_hash = letters[1:5], encounter_date = as.Date("2022-02-01") + 0:4
  )
  accepted <- source_rows
  accepted$patient_id <- c("0007", "0007", "9", "20", "07")
  accepted$encounter_anchor_date <- accepted$mortality_v3_index_date <- source_rows$encounter_date
  accepted$mortality_v3_60d_state <- states
  accepted$mortality_v3_60d_lower <- c(1L, 0L, 0L, 0L, 0L)
  accepted$mortality_v3_60d_upper <- c(1L, 1L, 1L, 0L, 0L)
  accepted$mortality_v3_90d_state <- c("definite", "definite", "unresolved", "possible", "no_record")
  accepted$mortality_v3_90d_lower <- c(1L, 1L, 0L, 0L, 0L)
  accepted$mortality_v3_90d_upper <- c(1L, 1L, 1L, 1L, 0L)
  joined <- notebook$attach_mortality_v3(source_rows, accepted[c(5, 2, 4, 1, 3), ])
  summary <- notebook$summarize_mortality_v3(joined, "Study")
  testthat::expect_identical(joined$pat_enc_hash, source_rows$pat_enc_hash)
  testthat::expect_identical(joined$accepted_patient_id, accepted$patient_id)
  testthat::expect_identical(joined$mortality_v3_60d_state, states)
  testthat::expect_equal(summary$encounters, c(5, 5))
  testthat::expect_equal(summary$patients, c(4, 4))
  testthat::expect_equal(summary$lower_risk, c(1 / 5, 2 / 5))
  testthat::expect_equal(summary$upper_risk, c(3 / 5, 4 / 5))
  testthat::expect_equal(summary$possible, c(1, 1))
  testthat::expect_equal(summary$unresolved, c(1, 1))
  testthat::expect_error(notebook$attach_mortality_v3(source_rows[-1, ], accepted), "complete keys")
  testthat::expect_error(notebook$attach_mortality_v3(source_rows, accepted[c(1, 1, 3, 4, 5), ]), "exactly one")
  wrong <- accepted
  wrong$encounter_id[1] <- "1"
  testthat::expect_error(notebook$attach_mortality_v3(source_rows, wrong), "IDs or index dates")
  wrong <- accepted
  wrong$patient_id[2] <- "distinct"
  testthat::expect_error(notebook$attach_mortality_v3(source_rows, wrong), "one to one")
  wrong <- accepted
  wrong$mortality_v3_60d_lower[2] <- 1L
  testthat::expect_error(notebook$attach_mortality_v3(source_rows, wrong), "bounds at 60")
})

testthat::test_that("both 60-day indicators reach the primary models and manuscript labels", {
  scope <- new.env(parent = environment())
  wanted <- c("CO2_RATE_OUTCOME_LABELS", "CO2_RATE_OUTCOMES", "req_outcomes", "cat3_outcomes",
              "cat3_labels", "KEY_RESULTS_OUTCOME_MAP", "KEY_RESULTS_OUTCOME_LEVELS")
  for (i in seq_along(starts)) {
    for (expr in parse(text = qmd[seq.int(starts[i] + 1L, ends[i] - 1L)])) {
      if (is.call(expr) && identical(expr[[1]], as.name("<-")) && is.symbol(expr[[2]]) &&
          as.character(expr[[2]]) %in% wanted) eval(expr, scope)
    }
  }
  columns <- paste0("mortality_v3_60d_", c("lower", "upper"))
  testthat::expect_identical(scope$req_outcomes, scope$cat3_outcomes)
  testthat::expect_setequal(scope$cat3_outcomes, c("imv_proc", "niv_proc", "hypercap_resp_failure", columns))
  testthat::expect_identical(unname(scope$cat3_labels[columns]), c("Death60dLower", "Death60dUpper"))
  testthat::expect_identical(unname(scope$KEY_RESULTS_OUTCOME_MAP[columns]), c("60d death (lower)", "60d death (upper)"))
  testthat::expect_true(all(scope$KEY_RESULTS_OUTCOME_MAP[columns] %in% scope$KEY_RESULTS_OUTCOME_LEVELS))
})

testthat::test_that("compact Monte Carlo diagnostics reproduce the full-model Rubin summary", {
  set.seed(1234)
  n <- 160L
  d <- data.frame(x = stats::rnorm(n), group = factor(rep(letters[1:2], length.out = n)))
  d$y <- stats::rbinom(n, 1, stats::plogis(0.4 * d$x + 0.2 * (d$group == "b")))
  d$x[seq(3L, n, by = 6L)] <- NA_real_
  imp <- mice::mice(d, m = 4L, maxit = 2L, seed = 1234, printFlag = FALSE)
  fits <- with(imp, stats::glm(y ~ x + group, family = stats::binomial(),
                               x = FALSE, y = FALSE, model = FALSE))
  original <- summary(mice::pool(fits), conf.int = TRUE)
  compact <- notebook$summarize_mi_mc_error(imp, y ~ x + group)
  testthat::expect_identical(as.character(compact$term), as.character(original$term))
  for (column in c("estimate", "std.error", "conf.low", "conf.high")) {
    testthat::expect_equal(compact[[column]], original[[column]], tolerance = 1e-12)
  }
  coefficients <- vapply(fits$analyses, stats::coef, numeric(nrow(original)))
  expected_error <- sqrt(apply(coefficients, 1L, stats::var) / imp$m)
  testthat::expect_equal(compact$mc_error, unname(expected_error), tolerance = 1e-12)
  testthat::expect_equal(compact$mc_err_over_se, unname(expected_error) / original$std.error,
                         tolerance = 1e-12)
})

testthat::test_that("startup cleanup preserves the MICE checkpoint until the final cleanup", {
  root <- withr::local_tempdir()
  scope <- new.env(parent = notebook)
  scope$results_dir <- root
  scope$fig_dir <- file.path(root, "figs")
  dir.create(scope$fig_dir)
  scope$results_path <- function(...) file.path(root, ...)
  for (name in c("cleanup_diagnostics_outputs", "cleanup_mi_transient_outputs")) {
    fun <- notebook[[name]]
    environment(fun) <- scope
    scope[[name]] <- fun
  }
  actions <- parse(text = grep("^cleanup_(mi_transient|diagnostics)_outputs\\(", qmd, value = TRUE))
  testthat::expect_length(actions, 3L)
  mids_path <- file.path(root, "mi_abg_vbg_mids.rds")
  saveRDS("checkpoint", mids_path)
  old_scratch <- file.path(root, "subset_data_pre_mi.rds")
  saveRDS("stale inputs", old_scratch)
  eval(actions[[1L]], scope)
  eval(actions[[2L]], scope)
  testthat::expect_identical(readRDS(mids_path), "checkpoint")
  testthat::expect_false(file.exists(old_scratch))
  eval(actions[[3L]], scope)
  testthat::expect_false(file.exists(mids_path))
})
