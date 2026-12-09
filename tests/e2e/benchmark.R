# Development-only calibration. Accept a single nested patient sample; persist private inputs only under dest.
args <- commandArgs(TRUE)
stopifnot(length(args)>=2L)
stage <- args[1]
dest <- normalizePath(args[2],mustWork=TRUE)
source("tests/e2e/load_workbook.R")
load_workbook()
if (stage=="prepare") {
  parent <- read_parent(Sys.getenv("ABG_DATA_DIR"),Sys.getenv("ABGVBG_MORTALITY_V3_RELEASE_DIR"))
  stopifnot(!parent$fixture)
  write_record(tibble(read_seconds=parent$seconds,eligible_encounters=nrow(parent$data),
                      eligible_patients=n_distinct(parent$data$patient_id),source=parent$fingerprint,
                      mortality=parent$mortality_digest),path(dest,"parent.csv"))
  for (size in c(.0025,.005,.01)) {
    d <- sample_patients(parent,size)
    atomic_rds(d,path(dest,paste0("sample-",size,".rds")))
  }
} else if (stage=="profile") {
  for (size in c(.0025,.005,.01)) {
    d <- readRDS(path(dest,paste0("sample-",size,".rds")))
    t <- stamp()
    recipe <- make_recipe(d)
    chain <- impute_chain(recipe,1L,5L,production$seed)
    imputation_seconds <- stamp()-t
    dd <- d
    dd[ps_vars] <- complete_chain(recipe,chain)[ps_vars]
    grid <- gas_grid(dd)
    for (method in c("logistic","gbm")) {
      t <- stamp()
      weight_data <- if (method=="gbm") d else dd
      fit <- fit_complete(dd,weight_data,grid,method,if(method=="logistic") names(endpoints) else names(outcomes),TRUE)
      row <- tibble(size,encounters=nrow(d),patients=n_distinct(d$patient_id),method,imputation_seconds,
                    ps_seconds=fit$ps_seconds,outcome_seconds=fit$outcome_seconds,total_seconds=stamp()-t)
      write_record(row,path(dest,paste0("profile-",size,"-",method,".csv")))
      print(row)
    }
  }
} else stop("Unknown benchmark stage")
