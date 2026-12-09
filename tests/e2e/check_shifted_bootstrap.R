# Cross-check the new full-target endpoint SEs using the saved patient resamples.
# Every subtraction uses the two modalities from the same bootstrap draw.
args <- commandArgs(TRUE)
stopifnot(length(args)==3L)
pilot <- normalizePath(args[1])
draws <- normalizePath(args[2])
record <- jsonlite::read_json(file.path(pilot,"run.json"),simplifyVector=TRUE)
stopifnot(!record$synthetic,record$scope=="pilot",record$fraction==.01)
reference_root <- dirname(dirname(dirname(draws)))
sample_keys <- readRDS(file.path(reference_root,"sample-0.01.rds"))$pat_enc_hash
reference <- subset(read.csv(file.path(reference_root,"paired-bootstrap-comparison.csv")),sample=="pilot")
baseline <- readRDS(file.path(draws,"0.rds"))
stopifnot(identical(record$sample,digest::digest(sample_keys,algo="sha256")),
          nrow(reference)==4L,all(reference$success==80L & reference$M==5L & reference$iterations==5L),
          max(abs(reference$estimate-baseline$estimate[match(reference$key,baseline$key)]))<1e-9)
gaps <- read.csv(file.path(pilot,"risk_differences.csv"))
stopifnot(nrow(gaps)>0L,all(gaps$vbg_co2==gaps$abg_co2+5L),
          !anyDuplicated(gaps[c("outcome","abg_co2")]))
files <- file.path(draws,paste0(seq_len(80L),".rds"))
stopifnot(all(file.exists(files)))
read_bounds <- function(file) {
  draw <- readRDS(file)
  stopifnot(is.data.frame(draw),!anyDuplicated(draw$key))
  value <- function(gas,metric,coordinate) {
    idx <- match(paste(gaps$outcome,gas,metric,coordinate,sep="/"),draw$key)
    stopifnot(!anyNA(idx),all(is.finite(draw$estimate[idx])))
    draw$estimate[idx]
  }
  c(100*(value("ABG","risk_lower",gaps$abg_co2)-value("VBG","risk_upper",gaps$vbg_co2)),
    100*(value("ABG","risk_upper",gaps$abg_co2)-value("VBG","risk_lower",gaps$vbg_co2)))
}
spread <- apply(vapply(files,read_bounds,numeric(2*nrow(gaps))),1L,sd)
n <- nrow(gaps)
out <- gaps[c("outcome","abg_co2","vbg_co2","lower_bound_se_pp","upper_bound_se_pp")]
out$bootstrap_lower_se_pp <- head(spread,n)
out$bootstrap_upper_se_pp <- tail(spread,n)
out$lower_se_ratio <- ifelse(out$bootstrap_lower_se_pp>0,out$lower_bound_se_pp/out$bootstrap_lower_se_pp,NA_real_)
out$upper_se_ratio <- ifelse(out$bootstrap_upper_se_pp>0,out$upper_bound_se_pp/out$bootstrap_upper_se_pp,NA_real_)
out$bootstrap_draws <- length(files)
out$bootstrap_imputations <- 5L
out$pilot_imputations <- record$configuration$M
readr::write_csv(out,args[3])
print(subset(out,abg_co2==50),row.names=FALSE,digits=4)
cat("Compared both identification endpoints at",n,"outcome-coordinate pairs using 80 complete patient resamples.\n")
