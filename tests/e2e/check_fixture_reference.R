# Independently reconstruct fixture event mass, weighted scores and eligible-cohort risk predictions.
# Compares the selected production PDF's saved tables against individual glm()/predict() fits.
args <- commandArgs(TRUE);stopifnot(length(args)==3L)
run <- normalizePath(args[1]); raw_dir <- normalizePath(args[2]); cache_root <- normalizePath(args[3])
record <- jsonlite::read_json(file.path(run,"run.json"),simplifyVector=TRUE);stopifnot(record$synthetic,record$fraction==1)
source("tests/e2e/load_workbook.R");load_workbook()
d <- read_parent(raw_dir,"")$data
s <- readr::read_csv(path(raw_dir,"mortality_v3_fixture.csv"),show_col_types=FALSE)
s <- s[match(d$pat_enc_hash,s$pat_enc_hash),]
known <- s$mortality_v3_60d_state=="definite"; poss <- s$mortality_v3_60d_state=="possible"
u <- s$mortality_v3_60d_state=="unresolved"
p1 <- s$mortality_v3_60d_prior_prob_uniform; p2 <- s$mortality_v3_60d_reported_prob_uniform
terms <- (!is.na(p1))+(!is.na(p2))
q <- as.numeric(known)+.5*u
q[poss] <- (coalesce(p1,0)+coalesce(p2,0))[poss]/terms[poss]
stopifnot(identical(q,d$death60))
counts <- read.csv(path(run,"availability.csv"))
stopifnot(counts$discordant[counts$gas=="ABG"]==4L,all(counts$dual_measured==sum(d$has_abg==1 & d$has_vbg==1)))

# The first ten measured venous gases occur on day 62. All others occur on day zero.
vbg_rows <- which(d$has_vbg==1L)
vbg_days <- replace(numeric(length(vbg_rows)),seq_len(10L),62)
vbg_horizon <- read.csv(path(run,"chronology.csv")) |>
  filter(gas=="VBG",outcome=="death60")
horizon_counts <- setNames(vbg_horizon$n,vbg_horizon$relation)
stopifnot(length(horizon_counts)==2L,horizon_counts[["After day 60"]]==10L,
          horizon_counts[["Through day 60"]]==length(vbg_rows)-10L)

# Check a measured predictor against those known gas days using the stored encounter dates.
bmi_days <- d$curr_bmi_date
if (inherits(bmi_days,"Date")) bmi_days <- as.integer(bmi_days)-as.integer(d$encounter_date)
bmi_from_gas <- bmi_days[vbg_rows]-vbg_days
bmi_from_gas[is.na(d$curr_bmi[vbg_rows])] <- NA_real_
bmi_timing <- read.csv(path(run,"acute_timing.csv")) |> filter(gas=="VBG",variable=="curr_bmi")
stopifnot(nrow(bmi_timing)==1L,bmi_timing$unknown==0L,
          bmi_timing$before==sum(bmi_from_gas<0,na.rm=TRUE),
          bmi_timing$same_day==sum(bmi_from_gas==0,na.rm=TRUE),
          bmi_timing$later==sum(bmi_from_gas>0,na.rm=TRUE))
cat("PASS: calendar gas dates preserve day-60 and predictor timing counts.\n")

observed <- read.csv(path(run,"brier.csv")) |> filter(analysis=="Primary")
curve <- read.csv(path(run,"curves.csv")) |> filter(analysis=="Primary")
coords <- tibble(gas=c("ABG","VBG"),co2=c(50,55))
reference <- list()
for (i in seq_len(record$configuration$M)) {
  k <- hash(list(record$identity,"mice",as.integer(record$configuration$iterations),as.integer(record$configuration$seed),as.integer(i)))
  cell <- readRDS(path(cache_root,record$identity,paste0(k,".rds")))
  stopifnot(identical(cell$key,k),identical(hash(cell$result),cell$checksum))
  dd <- d
  for(v in names(cell$result$cells)) dd[[v]][is.na(dd[[v]])] <- cell$result$cells[[v]]
  for (g in names(gas_vars)) {
    rhs <- vapply(ps_vars,function(v) if(is.numeric(dd[[v]]) && n_distinct(dd[[v]])>=10)
      sprintf("rms::rcs(%s, 4)",v) else v,character(1))
    sampling <- glm(reformulate(rhs,flags[[g]]),data=dd,family=binomial())
    ix <- dd[[flags[[g]]]]==1
    e <- fitted(sampling)[ix]
    w <- 1/pmax(e,unname(quantile(e,.01)))
    target <- dd; coord <- coords$co2[coords$gas==g];target[[gas_vars[[g]]]] <- coord
    for (outcome in names(outcomes)) {
      data <- dd[ix,,drop=FALSE];data$reference_weight <- w/mean(w)
      reduced <- glm(reformulate(core,outcome),data=data,weights=reference_weight,family=quasibinomial())
      full <- glm(reformulate(c(core,sprintf("splines::ns(%s, df=4)",gas_vars[[g]])),outcome),
                  data=data,weights=reference_weight,family=quasibinomial())
      score <- function(model) {
        probability <- fitted(model); event_mass <- data[[outcome]]
        sum(data$reference_weight*(event_mass-2*event_mass*probability+probability^2))/sum(data$reference_weight)
      }
      b0 <- score(reduced); b1 <- score(full)
      standardized <- mean(predict(full,newdata=target,type="response"))
      reference[[paste(i,g,outcome)]] <- tibble(outcome,gas=g,co2=coord,reduced=b0,full=b1,
         gain=b0-b1,partial_pct=100*(b0-b1)/b0,risk=standardized)
    }
  }
}
a <- bind_rows(reference) |> summarise(across(c(reduced,full,gain,partial_pct,risk),mean),.by=c(outcome,gas,co2))
b <- inner_join(observed,curve,by=c("analysis","gas","outcome")) |> inner_join(select(a,outcome,gas,co2),by=c("outcome","gas","co2"))
keys <- c("outcome","gas","co2");measures <- c("reduced","full","gain","partial_pct","risk")
cmp <- inner_join(a,select(b,all_of(c(keys,measures))),by=keys,suffix=c(".reference",".report"))
stopifnot(nrow(cmp)==8L)
errors <- vapply(measures,function(v) max(abs(cmp[[paste0(v,".reference")]]-cmp[[paste0(v,".report")]])),numeric(1))
print(errors,digits=5);stopifnot(all(errors<1e-7))
reported <- read.csv(path(run,"risk_differences.csv")) |> filter(abg_co2==50,vbg_co2==55)
direct <- a |> select(outcome,gas,risk) |> tidyr::pivot_wider(names_from=gas,values_from=risk) |>
  inner_join(reported,by="outcome")
stopifnot(nrow(direct)==4L,all(direct$joint_supported_n==nrow(d)),
          max(abs(direct$difference_pp-100*(direct$ABG-direct$VBG)))<1e-7)

# The unmodified fixture has complete joint support. Exercise a completed
# cohort where each gas lacks a different race category. Independent formula
# fits predict encounter by encounter and retain the cross-gas delete-group covariance.
challenge <- dd
race <- levels(challenge$race_ethnicity)
challenge$paco2[challenge$race_ethnicity==race[1]] <- NA_real_
challenge$vbg_co2[challenge$race_ethnicity==race[2]] <- NA_real_
challenge$has_abg <- as.integer(is.finite(challenge$paco2))
challenge$has_vbg <- as.integer(is.finite(challenge$vbg_co2))
reference_gap <- function(dat) {
  both <- !dat$race_ethnicity %in% race[1:2]
  predictions <- lapply(seq_along(gas_vars),function(j) {
    g <- names(gas_vars)[j]
    measured <- dat[[flags[[g]]]]==1L
    supported <- dat$race_ethnicity!=race[j]
    propensity <- glm(reformulate(rhs,flags[[g]]),data=dat,family=binomial(),
                      control=glm.control(maxit=50))
    ep <- fitted(propensity)[measured]
    frame <- droplevels(dat[measured,])
    frame$w <- 1/pmax(ep,quantile(ep,.01))
    frame$w <- frame$w/mean(frame$w)
    form <- reformulate(c(core,sprintf("splines::ns(%s,df=4)",gas_vars[[g]])),"imv_proc")
    fit <- glm(form,data=frame,weights=w,family=quasibinomial(),control=glm.control(maxit=60))
    target <- dat[supported,]
    target[[gas_vars[[g]]]] <- coords$co2[j]
    p <- predict(fit,newdata=target,type="response")
    c(common=mean(p[both[supported]]),lower=sum(p)/nrow(dat),
      upper=(sum(p)+sum(!supported))/nrow(dat))
  })
  a <- predictions[[1]]; v <- predictions[[2]]
  100*c(arterial=unname(a[1]),venous=unname(v[1]),gap=unname(a[1]-v[1]),
        lower=unname(a[2]-v[3]),upper=unname(a[3]-v[2]))
}
groups <- patient_groups(challenge,record$configuration$groups)
joint <- joint_inference(challenge,challenge,list(ABG=50,VBG=55),"logistic","imv_proc",groups)
independent <- reference_gap(challenge)
deletes <- t(vapply(sort(unique(groups)),function(g) reference_gap(challenge[groups!=g,]),independent))
G <- nrow(deletes)
V <- cov(deletes)*(G-1)^2/G
keys <- paste("imv_proc/paired",c("gap","gap_lower","gap_upper"),50,sep="/")
expected_variance <- c(V[1,1]+V[2,2]-2*V[1,2],V["lower","lower"],V["upper","upper"])
stopifnot(joint$gap_support[["imv_proc"]]==sum(!challenge$race_ethnicity %in% race[1:2]),
          max(abs(joint$estimates[keys]-independent[3:5]))<1e-6,
          max(abs(joint$within[keys]-expected_variance))<1e-6,abs(V[1,2])>1e-6)
cat(sprintf("PASS: shifted risk gap on joint support, full-target bounds, and patient covariance; joint SE %.6f pp, independence SE %.6f pp.\n",
            sqrt(expected_variance[1]),sqrt(V[1,1]+V[2,2])))
cat("PASS: expected v3 mass, flag disagreement, eight sets of pooled scores and direct full-cohort probabilities.\n")

# The clinical replay has seven exceedances. It cannot distinguish a rule requiring
# four from one requiring five, or exercise exact ties, zero variance or an absent gap.
boundary_fits <- lapply(1:40,function(i) {
  values <- matrix(0,length(ventilation_keys),24,dimnames=list(ventilation_keys,as.character(1:24)))
  values["imv_proc/paired/gap/50",] <- NA_real_
  if (i<=4L) values["imv_proc/ABG/partial_pct",i] <- 1
  if (i<=3L) values["imv_proc/VBG/partial_pct",i] <- 1
  if (i==4L) values["imv_proc/VBG/partial_pct",1:2] <- c(1,-1)
  list(ventilation_deletions=values)
})
boundary <- ventilation_review(boundary_fits,tibble(patient_id=1:48),
                              function(...) stop("Unexpected patient omission"))
decision <- boundary$ventilation_influence
hits <- setNames(decision$partitions_above_half,decision$key)
status <- setNames(decision$status,decision$key)
stopifnot(hits[["imv_proc/ABG/partial_pct"]]==4L, status[["imv_proc/ABG/partial_pct"]]=="review",
          hits[["imv_proc/VBG/partial_pct"]]==3L, status[["imv_proc/VBG/partial_pct"]]=="clear",
          hits[["imv_proc/paired/difference"]]==0L, status[["imv_proc/paired/difference"]]=="clear",
          status[["imv_proc/paired/gap/50"]]=="unavailable", nrow(boundary$ventilation_patient_check)==0L)
cat("PASS: ventilation review distinguishes four from three, exact half, zero variance and unavailable support.\n")
