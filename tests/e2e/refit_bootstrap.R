# Bounded qualification reference. Resample patients with all their visits, then refit MICE,
# both propensity models and floors, spline models and empirical target for each bootstrap draw.
args <- commandArgs(TRUE)
dest <- normalizePath(args[1]); sample <- args[2]; B <- as.integer(args[3]); workers <- as.integer(args[4])
M <- as.integer(args[5]); iterations <- as.integer(args[6])
stopifnot(sample %in% c("fixture","pilot"),workers %in% 1:4,B>=20,M>=2,iterations>=5)
source("tests/e2e/load_workbook.R");load_workbook()
d <- if(sample=="fixture") read_parent(Sys.getenv("ABG_FIXTURE_DIR"),"")$data else readRDS(path(dest,"sample-0.01.rds"))
grid <- gas_grid(d)
identity <- hash(list(d[ps_vars],d[names(endpoints)],d[names(d) %in% gas_vars],d$patient_id,grid,
                      body(impute_chain),body(weighted_pair),body(joint_inference),M,iterations,production$seed))
directory <- dir_create(path(dest,"patient-bootstrap",sample,identity))
run <- function(b) {
  out <- path(directory,paste0(b,".rds"))
  if (file_exists(out)) return(TRUE)
  res <- tryCatch({
    if (b==0L) dat <- d else {
      ids <- split(seq_len(nrow(d)),d$patient_id)
      set.seed(431L+7919L*b)
      drawn <- ids[sample.int(length(ids),length(ids),replace=TRUE)]
      dat <- d[unlist(drawn,use.names=FALSE),]
      dat$patient_id <- rep(seq_along(drawn),lengths(drawn))
    }
    recipe <- make_recipe(dat)
    group <- patient_groups(dat,12L)  # frozen single-partition comparison
    sets <- lapply(seq_len(M),function(m) {
      chain <- impute_chain(recipe,m,iterations,production$seed+257L*b)
      dd <- dat; dd[ps_vars] <- complete_chain(recipe,chain)[ps_vars]
      if (b==0L) joint_inference(dd,dd,grid,"logistic",names(outcomes),group) else
        fit_complete(dd,dd,grid,"logistic",names(outcomes))
    })
    if (b==0L) pool_results(sets,12L) else {
      q <- rowMeans(do.call(cbind,lapply(sets,"[[","estimates")))
      tibble(key=names(q),estimate=as.numeric(q))
    }
  },error=function(e) list(error=conditionMessage(e)))
  atomic_rds(res,out)
  TRUE
}
answer <- parallel::mclapply(0:B,run,mc.cores=workers,mc.preschedule=FALSE)
stopifnot(all(vapply(answer,identical,logical(1),TRUE)))
res <- lapply(0:B,function(i) readRDS(path(directory,paste0(i,".rds"))))
good <- vapply(res,is.data.frame,logical(1))
if (!all(good)) write_record(tibble(replicate=which(!good)-1L,failure=vapply(res[!good],"[[",character(1),"error")),
                                path(dest,paste0("bootstrap-failures-",sample,".csv")))
stopifnot(good[1],sum(good)>2)
ref <- res[[1]]
boot <- bind_rows(res[-1][good[-1]]) |> group_by(key) |>
  summarise(success=n(),bootstrap_se=sd(estimate),bootstrap_mean=mean(estimate),
            percentile_lower=quantile(estimate,.025),percentile_upper=quantile(estimate,.975),.groups="drop")
comparison <- left_join(ref,boot,by="key") |> mutate(requested=B,M,iterations,
    se_ratio=if_else(bootstrap_se>0,se/bootstrap_se,NA_real_),bootstrap_se_relative_mcse=1/sqrt(2*(success-1)))
write_record(comparison,path(dest,paste0("bootstrap-",sample,".csv")))
cat("Successful full resamples:",sum(good[-1]),"of",B,"\n")
