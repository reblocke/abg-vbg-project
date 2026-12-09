# Run after the canonical PDF render. All checks read saved aggregate outputs.
args <- commandArgs(trailingOnly = TRUE)
stopifnot(length(args) == 1L)
root <- normalizePath(args[1L])
read <- function(name) read.csv(file.path(root, paste0(name, ".csv")))
b <- read("brier")
p <- read("contrasts")
cv <- read("curves")
gap <- read("risk_differences")
m <- read("mortality")
cohort <- read("cohort")
weight <- read("weights")
check <- function(condition, label) if (!isTRUE(condition)) stop(label, call. = FALSE)
check(nrow(b[b$analysis == "Primary", ]) == 8L, "Eight primary gas/outcome pairs required")
check(nrow(p[p$analysis == "Primary", ]) == 4L, "Four paired primary differences required")
check(!anyDuplicated(b[c("analysis","outcome","gas")]), "Duplicate score")
check(!anyDuplicated(cv[c("analysis","outcome","gas","co2")]), "Duplicate curve coordinate")
check(all(abs(b$gain - (b$reduced - b$full)) < 1e-10), "Raw Brier gain disagrees")
for (i in seq_len(nrow(p))) {
  pair <- b[b$analysis == p$analysis[i] & b$outcome == p$outcome[i], ]
  check(abs(p$difference[i] - diff(pair$partial_pct[match(c("VBG","ABG"), pair$gas)])) < 1e-9,
        "Paired ABG minus VBG point estimate disagrees")
}
check(all(is.finite(as.matrix(b[c("reduced","full","partial_pct","lo","hi")]))), "Incomplete scalar interval")
check(all(b$reduced > 0 & b$reduced <= 1 & b$full >= 0 & b$full <= 1), "Invalid Brier loss")
check(all(is.finite(as.matrix(cv[c("risk","lo","hi")])) & as.matrix(cv[c("risk","lo","hi")]) >= 0 &
            as.matrix(cv[c("risk","lo","hi")]) <= 1), "Invalid probability interval")
check(all(is.finite(p$lo) & is.finite(p$hi)), "Incomplete paired interval")
scores <- subset(b,analysis=="Primary")
paired <- subset(p,analysis=="Primary")
precision <- data.frame(result=c(paste(scores$outcome,scores$gas),paste(paired$outcome,"ABG minus VBG")),
                        ratio=c(scores$mc_ratio,paired$mc_ratio))
check(nrow(precision)==12L && all(is.finite(precision$ratio) & precision$ratio>=0),
      "Missing imputation precision for a primary score or paired difference")
worst <- which.max(precision$ratio)
cat(sprintf("Imputation precision for 12 primary Brier results: maximum %.2f%% of the inferential SE (%s).\n",
            100*precision$ratio[worst],precision$result[worst]))
if (any(precision$ratio>.10)) {
  cat("REVIEW before accepting these intervals: imputation Monte Carlo error exceeds 10% of the SE for",
      paste(precision$result[precision$ratio>.10],collapse=", "),"\n")
}
# Reconstruct each group's variance contribution from the exported estimates.
# This catches counting groups across imputations or treating incomplete fits as clear.
deletions <- read("ventilation_deletions")
influence <- read("ventilation_influence")
omission <- read("ventilation_patient_check")
pooled <- subset(read("uncertainty"),analysis=="Primary")
vent_keys <- unlist(lapply(c("imv_proc","niv_proc"), function(y)
  paste(y, c("ABG/partial_pct","VBG/partial_pct","paired/difference","paired/gap/50"), sep="/")))
check(setequal(influence$key,vent_keys) && !anyDuplicated(influence$key) &&
        setequal(deletions$key,vent_keys) && nrow(deletions)==length(vent_keys)*40L*24L,
      "Incomplete ventilation diagnostics")
check(!anyDuplicated(deletions[c("key","imputation","group")]) &&
        all(deletions$imputation %in% 1:40 & deletions$group %in% 1:24),
      "Invalid patient group or imputation in ventilation diagnostics")
for (key in vent_keys) {
  rows <- deletions[deletions$key==key,]
  if (key %in% pooled$key) {
    within <- tapply(rows$estimate_pp,rows$imputation,var)*23^2/24
    check(abs(mean(within)-pooled$within[match(key,pooled$key)])<1e-8,
          "Ventilation deletions do not reproduce the reported within-imputation variance")
  }
  maxima <- vapply(split(rows,rows$imputation),function(partition) {
    values <- partition$estimate_pp
    if (any(!is.finite(values))) {
      check(all(is.na(partition$variance_share)), "Partial ventilation partition counted")
      return(NA_real_)
    }
    squared <- (values-mean(values))^2
    share <- if (sum(squared)>0) squared/sum(squared) else numeric(24)
    check(max(abs(share-partition$variance_share))<1e-8, "Incorrect ventilation variance shares")
    max(share)
  }, numeric(1))
  row <- influence[influence$key==key,]
  hits <- sum(maxima>.5,na.rm=TRUE)
  state <- if (hits>=4L) "review" else if (anyNA(maxima)) "unavailable" else "clear"
  check(row$partitions==40L && row$evaluable==sum(is.finite(maxima)) &&
          row$partitions_above_half==hits && row$status==state, "Incorrect ventilation review decision")
  cases <- omission[omission$key==key,]
  check(row$recurrent_patients==nrow(cases) && (!nrow(cases) || state=="review"),
        "Omission follow-up disagrees with ventilation review")
  if (state!="clear") cat(sprintf("VENTILATION %s: %s, %d/40 above half, %d recurring patient%s.\n",
                                  toupper(state),key,hits,nrow(cases),if (nrow(cases)==1L) "" else "s"))
}
check(all(omission$key %in% vent_keys) && !anyDuplicated(omission[c("key","candidate")]) &&
        all(omission$top_partitions>20 & omission$top_partitions<=40 & omission$completed_refits %in% 0:40),
      "Invalid ventilation patient recurrence or refit count")
if (nrow(omission)) {
  central <- gap[gap$abg_co2==50 & gap$vbg_co2==55,]
  reported <- c(setNames(scores$partial_pct,paste(scores$outcome,scores$gas,"partial_pct",sep="/")),
                setNames(paired$difference,paste(paired$outcome,"paired/difference",sep="/")),
                setNames(central$difference_pp,paste(central$outcome,"paired/gap/50",sep="/")))
  baseline <- unname(reported[omission$key])
  check(all(is.na(baseline)==is.na(omission$estimate_pp)) &&
          all(abs(baseline-omission$estimate_pp)<1e-8,na.rm=TRUE),
        "Ventilation follow-up baseline differs from the reported all-patient estimate")
  complete <- omission$completed_refits==40L & is.finite(omission$estimate_pp)
  check(all(is.finite(omission$shift_pp[complete])) &&
          all(abs(omission$shift_pp[complete]-(omission$omitted_pp-omission$estimate_pp)[complete])<1e-8) &&
          all(is.na(omission$shift_pp[!complete])), "Incomplete or inconsistent patient omission shift")
  for (i in seq_len(nrow(omission))) {
    cat(sprintf("  %s: candidate %d in %d/40 largest groups, omission shift %.3f percentage points (%d/40 refits estimable).\n",
                omission$key[i],omission$candidate[i],omission$top_partitions[i],omission$shift_pp[i],omission$completed_refits[i]))
  }
}
check(sum(m$n) == tail(cohort$encounters,1) && all(m$lower <= m$expected & m$expected <= m$upper),
      "Incorrect mortality denominator or mass")
m90 <- read("mortality90")
check(sum(m90$n)==sum(m$n) && sum(m90$lower)>=sum(m$lower) && sum(m90$upper)>=sum(m$upper),
      "Descriptive 90-day mortality lost rows or recorded events")
check(all(weight$ess > 0 & weight$ess <= weight$measured + 1e-7), "Invalid effective sample size")
check(all(cv$target_n == tail(cohort$encounters,1)), "Target population changed across curves")
share <- cv$target_supported/cv$target_n
check(all(cv$full_target_lower<=cv$risk+1e-9 & cv$risk<=cv$full_target_upper+1e-9 &
          abs(cv$full_target_upper-cv$full_target_lower-(1-share))<1e-7),
      "Unidentified full-target mass does not agree with support")
# The score contrast and the two separate risk ribbons cannot verify direction,
# unsupported case mix or covariance of a shifted risk difference.
primary <- subset(cv,analysis=="Primary")
a <- subset(primary,gas=="ABG")
v <- subset(primary,gas=="VBG")
expected <- merge(a,transform(v,co2=co2-5),by=c("outcome","co2"),suffixes=c("_a","_v"))
g <- merge(gap,expected,by.x=c("outcome","abg_co2"),by.y=c("outcome","co2"))
check(!anyDuplicated(gap[c("outcome","abg_co2")]) && nrow(g)==nrow(expected) && nrow(g)==nrow(gap),
      "Shifted gap grid must contain exactly the supported ABG(x) and VBG(x+5) coordinates")
check(all(g$vbg_co2==g$abg_co2+5 & g$target_n==g$target_n_a &
          g$joint_supported_n<=pmin(g$target_supported_a,g$target_supported_v) & g$joint_supported_n>=0),
      "Incorrect shifted coordinates or supported case mix")
check(all(abs(g$full_target_lower_pp-100*(g$full_target_lower_a-g$full_target_upper_v))<1e-8 &
          abs(g$full_target_upper_pp-100*(g$full_target_upper_a-g$full_target_lower_v))<1e-8 &
          g$ci_lower_pp<=g$full_target_lower_pp+1e-8 & g$ci_upper_pp>=g$full_target_upper_pp-1e-8 &
          g$ci_lower_pp>=-100 & g$ci_upper_pp<=100), "Incorrect full-target gap bounds or confidence limits")
complete <- g$joint_supported_n==g$target_n
check(all(abs(g$difference_pp[complete]-100*(g$risk_a[complete]-g$risk_v[complete]))<1e-8),
      "Complete-support risk subtraction disagrees with individual curves")
check(all(is.finite(g$lower_bound_se_pp) & is.finite(g$upper_bound_se_pp)) &&
        all(is.na(g$difference_pp) | (g$difference_pp>=-100 & g$difference_pp<=100)),
      "Missing full-target sampling uncertainty or invalid gap")
check(all(file.exists(file.path(root,c("manuscript.pdf","cohort.pdf","risk.pdf","risk_difference.pdf","partial.pdf","runtime.csv","validation.csv","run.json")))),
      "Missing required report artifact")
check(all(read("validation")$passed), "Workbook verification failed")
pdf <- paste(readLines(file.path(root,"manuscript.txt"),warn=FALSE),collapse=" ")
for (phrase in c(paste("Figure",1:6), "Cohort and sampling","Standardized outcome probabilities","Risk difference at a 5 mmHg offset",
                  "Incremental explained variation","Sensitivity and measurement evidence","Diagnostics",
                  "Largest absolute standardized difference")) {
  check(grepl(phrase,pdf,fixed=TRUE),paste("Missing PDF exhibit or section:",phrase))
}
cat("PASS: four outcomes, Brier gains, standardized risks, shifted risk differences, target bounds, mortality, weights and PDF exhibits.\n")
