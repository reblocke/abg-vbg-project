# Inspect numerical variability of the delete-group variance against the pre-existing 80 full refits.
# Independent patient partitions across imputations still use the same partition for both gases in each completion.
args <- commandArgs(TRUE);dest <- normalizePath(args[1]);fixture <- normalizePath(args[2])
source("tests/e2e/load_workbook.R");load_workbook()
config <- expand.grid(sample=c("fixture","pilot"),groups=c(12L,24L,36L),stringsAsFactors=FALSE)
run <- function(i) {
  sample <- config$sample[i]; G <- config$groups[i]; M <- 5L
  d <- if(sample=="pilot") readRDS(path(dest,"sample-0.01.rds")) else read_parent(fixture,"")$data
  grid <- gas_grid(d);recipe <- make_recipe(d)
  base <- readr::read_csv(path(dest,paste0("bootstrap-",sample,".csv")),show_col_types=FALSE)
  sets <- lapply(seq_len(M),function(m) {
    patients <- sort(unique(d$patient_id))
    set.seed(76123L+1009L*m)
    group <- sample.int(length(patients))
    group <- rep(seq_len(G),length.out=length(patients))[group][match(d$patient_id,patients)]
    chain <- impute_chain(recipe,m,5L,production$seed)
    dd <- d; dd[ps_vars] <- complete_chain(recipe,chain)[ps_vars]
    joint_inference(dd,dd,grid,"logistic",names(outcomes),group)
  })
  result <- pool_results(sets,G) |> filter(grepl("paired/difference",key)) |>
    left_join(select(base,key,bootstrap_se,original_se=se),by="key") |>
    transmute(sample,G,key,original_ratio=original_se/bootstrap_se,ratio=se/bootstrap_se,se,bootstrap_se)
  write_record(result,path(dest,paste0("group-",sample,"-",G,".csv")))
  TRUE
}
ok <- parallel::mclapply(seq_len(nrow(config)),run,mc.cores=2,mc.preschedule=FALSE)
stopifnot(all(vapply(ok,identical,logical(1),TRUE)))
