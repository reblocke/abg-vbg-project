# Development point-estimate comparison for fully observed prognostic covariates.
# No variance formula or production estimator is inferred from similarity of point estimates.
args <- commandArgs(TRUE)
dest <- normalizePath(args[1]); source("tests/e2e/load_workbook.R");load_workbook()
d <- readRDS(path(dest,"sample-0.01.rds"));stopifnot(!anyNA(d[core]))
grid <- gas_grid(d); recipe <- make_recipe(d); fits <- vector("list",production$M)
means <- setNames(lapply(names(gas_vars),function(g) numeric(nrow(d))),names(gas_vars))
start <- stamp()
for (m in seq_len(production$M)) {
  chain <- impute_chain(recipe,m,production$iterations,production$seed)
  dd <- d; dd[ps_vars] <- complete_chain(recipe,chain)[ps_vars]
  weights <- setNames(lapply(names(gas_vars),function(g) sampling_weights(dd,g,"logistic")),names(gas_vars))
  for (g in names(weights)) means[[g]] <- means[[g]]+weights[[g]]$weight/production$M
  fits[[m]] <- fit_complete(dd,dd,grid,"logistic",names(outcomes),weights=weights)$estimates
}
within_time <- stamp()-start
weights <- lapply(means,function(w) list(weight=w,diagnostics=NULL))
start <- stamp()
one <- fit_complete(d,d,grid,"logistic",names(outcomes),weights=weights)$estimates
reference <- rowMeans(do.call(cbind,fits))
result <- tibble(key=names(one),averaged_weights=unname(one),conventional=unname(reference),
                 difference=averaged_weights-conventional)
write_record(result,path(dest,"averaged-weight-points.csv"))
write_record(tibble(M=production$M,iterations=production$iterations,reference_seconds=within_time,
                    final_single_fit_seconds=stamp()-start),path(dest,"averaged-weight-timing.csv"))
