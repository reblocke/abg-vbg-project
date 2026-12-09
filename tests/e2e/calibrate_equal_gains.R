# One development scenario. The two numerical measurements have exchangeable
# errors and recording mechanisms, giving a true zero difference at positive gains.
# Run the first five and then extend the same numbered cohorts through 200.
args <- commandArgs(TRUE)
stopifnot(length(args)==3L)
dest <- normalizePath(args[1])
n_reps <- as.integer(args[2])
workers <- as.integer(args[3])
stopifnot(n_reps %in% c(5L,200L), workers %in% 1:8)
source("tests/e2e/load_workbook.R")
load_workbook()
core <- c("severity","proxy")
ps_vars <- c(core,"lab")
outcomes <- endpoints <- c(event="Recorded event")
grid <- list(ABG=50, VBG=55)
metrics <- c("event/ABG/partial_pct","event/VBG/partial_pct","event/paired/difference","event/paired/gap/50")

generate <- function(seed) {
  set.seed(seed)
  n <- 3800L
  patient <- c(seq_len(n),sample.int(n,1100L))
  severity <- rbinom(n,1,.42)[patient]
  proxy <- rbinom(length(patient),1,ifelse(severity==1,.76,.22))
  lab <- rbinom(length(patient),1,plogis(-1+.7*severity+.6*proxy))
  z <- runif(length(patient),-2,2)
  event_risk <- plogis(-1.65+.55*severity+.35*proxy+.48*z+.13*(z^2-4/3))
  uniform <- pnorm(.6*rnorm(n)[patient]+.8*rnorm(length(patient)))
  event <- as.integer(uniform < event_risk)
  propensity <- plogis(-.80+.65*severity+.30*proxy+.50*lab)
  abg <- rbinom(length(patient),1,propensity)
  vbg <- rbinom(length(patient),1,propensity)
  # Independent measurement errors, including in encounters with both gases.
  arterial <- 50+8*z+4*sample(c(-1,1),length(z),replace=TRUE)
  venous <- 55+8*z+4*sample(c(-1,1),length(z),replace=TRUE)
  missing <- runif(length(z)) < plogis(-1.7+.6*event+.3*(abg+vbg)+.3*proxy)
  lab[missing] <- NA_integer_
  tibble(patient_id=patient,severity=factor(severity,levels=0:1),proxy,
         lab=factor(lab,levels=0:1),event,has_abg=abg,has_vbg=vbg,
         paco2=ifelse(abg==1,arterial,NA_real_),vbg_co2=ifelse(vbg==1,venous,NA_real_))
}

# Refit the two training models for independent scoring. All fitted coefficients,
# the empirical propensity floor, and spline knots travel from training to test.
# Each test cohort has its own independently completed missing sampling covariate.
score_independent <- function(train,test,gas) {
  recorded <- flags[[gas]]
  sampling <- glm(reformulate(ps_vars,recorded),data=train,family=binomial())
  training_rows <- train[[recorded]]==1L
  train <- train[training_rows,]
  test <- test[test[[recorded]]==1L,]
  floor <- quantile(fitted(sampling)[training_rows],.01,names=FALSE)
  wt <- 1/pmax(fitted(sampling)[training_rows],floor)
  wt <- wt/mean(wt)
  we <- 1/pmax(predict(sampling,newdata=test,type="response"),floor)
  values <- gas_vars[[gas]]
  basis <- splines::ns(train[[values]],df=4)
  x <- model.matrix(reformulate(core),train)
  new_x <- model.matrix(reformulate(core),test)
  reduced <- glm.fit(x,train$event,weights=wt,family=quasibinomial())
  full <- glm.fit(cbind(x,basis),train$event,weights=wt,family=quasibinomial())
  stopifnot(sampling$converged,reduced$converged,full$converged)
  p0 <- plogis(drop(new_x %*% coef(reduced)))
  p1 <- plogis(drop(cbind(new_x,predict(basis,test[[values]])) %*% coef(full)))
  gain <- function(y,p0,p1,w) 100*(1-weighted.mean((y-p1)^2,w)/weighted.mean((y-p0)^2,w))
  c(training=gain(train$event,reduced$fitted.values,full$fitted.values,wt),
    independent=gain(test$event,p0,p1,we))
}
run_one <- function(i) {
  started <- proc.time()[["elapsed"]]
  train <- generate(210001L+151L*i)
  test <- generate(420001L+151L*i)
  imp_train <- make_recipe(train); imp_test <- make_recipe(test)
  # Only this synthetic scenario uses the smaller predictor set. Use the same
  # workbook estimator, per-deletion refits, imputation and interval calculation.
  sets <- vector("list",production$M)
  held <- matrix(NA_real_,nrow=2L,ncol=production$M,dimnames=list(names(flags),NULL))
  for (m in seq_len(production$M)) {
    chain <- impute_chain(imp_train,m,production$iterations,610003L+233L*i)
    test_chain <- impute_chain(imp_test,m,production$iterations,1210003L+233L*i)
    dd <- train; dd[ps_vars] <- complete_chain(imp_train,chain)[ps_vars]
    ee <- test; ee[ps_vars] <- complete_chain(imp_test,test_chain)[ps_vars]
    group <- patient_groups(dd,production$groups,76123L+1009L*m)
    fit <- joint_inference(dd,dd,grid,"logistic",names(outcomes),group)
    sets[[m]] <- list(estimates=fit$estimates[metrics],within=fit$within[metrics])
    independent <- vapply(names(flags),function(g) score_independent(dd,ee,g),numeric(2))
    stopifnot(max(abs(independent["training",]-fit$estimates[metrics[1:2]])) < 1e-8)
    held[,m] <- independent["independent",]
  }
  rows <- pool_results(sets,production$groups)
  test_scores <- rowMeans(held)
  rows$test <- unname(c(test_scores,test_scores["ABG"]-test_scores["VBG"],NA_real_))
  rows$replicate <- i
  rows$seconds <- proc.time()[["elapsed"]]-started
  rows
}
signature <- hash(list(file_hash("tests/e2e/calibrate_equal_gains.R"), production,
  lapply(c("impute_chain","make_recipe","complete_chain","patient_groups","joint_inference","fit_complete",
           "sampling_weights","weighted_pair","model_inputs","shifted_risk_difference","pool_results"),function(n) body(get(n))),
  R.version.string,as.character(packageVersion("mice"))))
cache <- dir_create(path(dest,"equal-gain",signature))
time_start <- Sys.time()
execute <- function(i) {
  file <- path(cache,sprintf("cohort-%03d.rds",i))
  if (file_exists(file)) {
    saved <- readRDS(file)
    stopifnot(identical(saved$id,i), identical(hash(saved$data),saved$checksum))
    return(TRUE)
  }
  value <- run_one(i)
  stopifnot(all(is.finite(value$estimate)),all(is.finite(value$se)),all(value$se>0),all(value$replicate==i))
  atomic_rds(list(id=i,data=value,checksum=hash(value)),file)
  if (i <= 5L || i %% 10L == 0L) {
    message(sprintf("Cohort %d complete in %.1f s at %s",i,value$seconds[1],format(Sys.time(),tz="UTC",usetz=TRUE)))
  }
  TRUE
}
pending <- seq_len(n_reps)
results <- parallel::mclapply(pending, execute, mc.cores=workers, mc.preschedule=FALSE)
stopifnot(all(vapply(results,identical,logical(1),TRUE)))
elapsed <- as.numeric(difftime(Sys.time(),time_start,units="secs"))
rows <- bind_rows(lapply(pending,function(i) readRDS(path(cache,sprintf("cohort-%03d.rds",i)))$data))
write_record(tibble(cohorts=n_reps,workers,elapsed_seconds=elapsed,mean_worker_seconds=mean(rows$seconds),
                    identity=signature),path(dest,paste0("equal-gain-timing-",n_reps,".csv")))
if (n_reps==200L) {
  save <- rows |> select(replicate,key,estimate,se,lo,hi,mc_ratio,test,seconds)
  write_record(save,path(dest,"equal-gain-replicates.csv"))
  scores <- rows |> filter(is.finite(test)) |>
    summarise(n=n(),apparent_pp=mean(estimate),independent_pp=mean(test),
              optimism_pp=mean(estimate-test),optimism_mcse_pp=sd(estimate-test)/sqrt(n()),.by=key)
  write_record(scores,path(dest,"equal-gain-optimism.csv"))
  calibration <- rows |> filter(key %in% metrics[3:4]) |>
    summarise(n=n(),bias_pp=mean(estimate),bias_mcse_pp=sd(estimate)/sqrt(n()),
      empirical_se_pp=sd(estimate),root_mean_variance_pp=sqrt(mean(se^2)),
      covered=sum(lo<=0 & hi>=0),.by=key) |>
    rowwise() |> mutate(coverage=covered/n,lower=binom.test(covered,n)$conf.int[1],
      upper=binom.test(covered,n)$conf.int[2],lower_one_sided=binom.test(covered,n,alternative="greater")$conf.int[1],
      passes_target=abs(bias_pp)<=.25 && lower<=.95 && upper>=.95 && lower_one_sided>=.90) |> ungroup()
  stopifnot(all(calibration$n==200L),all(scores$independent_pp[match(metrics[1:2],scores$key)]>0))
  write_record(calibration,path(dest,"equal-gain-coverage.csv"))
  print(calibration,width=Inf)
}
