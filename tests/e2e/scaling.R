# Machine-scale probe on generated data only. No clinical rows enter this experiment.
args <- commandArgs(TRUE)
dest <- normalizePath(args[1]);fixture <- normalizePath(args[2]); workloads <- as.integer(args[-(1:2)])
source("tests/e2e/load_workbook.R");load_workbook()
parent <- read_parent(fixture,"");stopifnot(parent$fixture)
recipe <- make_recipe(parent$data)
base <- parent$data
base[ps_vars] <- complete_chain(recipe,impute_chain(recipe,1L,5L,production$seed))[ps_vars]
for (n in workloads) {
  stopifnot(n>=1000L)
  set.seed(56439L+n)
  d <- base[sample.int(nrow(base),n,replace=TRUE),]
  for (v in measures) d[[v]] <- d[[v]]+rnorm(n,sd=.01)
  grid <- gas_grid(d)
  for (g in c("logistic",if(n<=65000L) "gbm")) {
    fit <- fit_complete(d,d,grid,g,if(g=="logistic") names(endpoints) else names(outcomes),detail=FALSE)
    write_record(tibble(encounters=n,method=g,ps_seconds=fit$ps_seconds,outcome_seconds=fit$outcome_seconds,
                        source="generated"),path(dest,paste0("synthetic-scale-",n,"-",g,".csv")))
    invisible(gc())
  }
}
