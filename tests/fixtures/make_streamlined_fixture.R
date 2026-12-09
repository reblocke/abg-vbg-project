# Extend the frozen synthetic design with all sampling covariates and v3 bounds.
# Usage: Rscript tests/fixtures/make_streamlined_fixture.R <new directory>
library(haven)
library(fs)
set.seed(1234)
dest <- commandArgs(TRUE)
stopifnot(length(dest)==1L,!dir_exists(dest))
dir_create(dest)
n <- 1600L
patient <- rep(seq_len(1200L),length.out=n)
risk <- rnorm(1200L)[patient]
index <- as.Date("2022-01-01")+sample.int(330,n,replace=TRUE)
a <- rbinom(n,1,plogis(risk/2))
v <- rbinom(n,1,plogis(-.25-.3*risk))
pa <- 44+9*rnorm(n)
pv <- 47+7*rnorm(n)+.3*(pa-44)
y <- rbinom(n,1,plogis(-1.5+.5*risk+.7*(pmax(pa-45,0)/10)^2))
imv <- rbinom(n,1,plogis(-1.8+risk+.6*(pa-44)/9))
niv <- rbinom(n,1,.15)
d <- data.frame(patient_id=patient,encounter_id=paste0("visit-",seq_len(n)),
  pat_enc_hash=paste0("fixture-",seq_len(n)),encounter_date=index,
  age_at_encounter=pmin(95,pmax(18,round(60+12*risk))),sex=rbinom(n,1,.5),
  race_ethnicity=sample(1:4,n,TRUE),location=sample(1:4,n,TRUE),encounter_type=sample(2:3,n,TRUE),
  paco2=ifelse(a==1,pa,NA),vbg_co2=ifelse(v==1,pv,NA),has_abg=a,has_vbg=v,
  paco2_date_1=ifelse(a==1,0,NA),paco2_date_2=NA_real_,paco2_date_3=NA_real_,
  vbg_co2_date=ifelse(v==1,0,NA),imv_proc=imv,niv_proc=niv,
  imv_proc_first_date=ifelse(imv==1,sample(-1:3,n,TRUE),NA),
  niv_proc_first_date=ifelse(niv==1,sample(-1:3,n,TRUE),NA),
  hypercap_resp_failure=rbinom(n,1,plogis(-1+.8*(pv-47)/7)))
for (field in c("copd","asthma","osa","chf","acute_nmd","phtn","ckd","dm"))
  d[[field]] <- rbinom(n,1,plogis(-1+.3*risk))
for (field in c("curr_bmi","temp_new","sbp","dbp","hr","sodium","serum_cr","serum_cl","serum_lac","serum_hco3",
                "serum_k","wbc","plt","serum_phos","serum_ca")) {
  d[[field]] <- risk+rnorm(n)
  d[[field]][runif(n)<plogis(-2+.3*risk+.4*y)] <- NA_real_
  day <- sample(-2:2,n,replace=TRUE)
  d[[if(field=="temp_new") "new_temp_date" else paste0(field,"_date")]] <- day
}
d$paco2_date_2[which(a==1)[1:12]] <- 1
d$vbg_co2_date[which(v==1)[1:10]] <- 62
# Exercise calendar, ISO text and numeric encounter-day fields in one extract.
d$paco2_date_1 <- index + d$paco2_date_1
d$paco2_date_2 <- format(index + d$paco2_date_2, "%Y-%m-%d")
d$vbg_co2_date <- index + d$vbg_co2_date
d$imv_proc_first_date <- index + d$imv_proc_first_date
d$curr_bmi_date <- index + d$curr_bmi_date
d$location[seq(1L,n,79L)] <- NA_integer_
d$has_abg[3:6] <- 1L-d$has_abg[3:6]
write_dta(d,path(dest,"full_db.dta"),label="Synthetic prognostic validation")
state <- ifelse(y==1,"definite","no_record")
state[seq(1,n,11)] <- "possible"
state[seq(2,n,37)] <- "unresolved"
state[seq(3,n,31)] <- "outside"
sel <- which(state=="possible")
prior <- reported <- rep(NA_real_,n)
prior[sel] <- .9
reported[sel] <- .35
prior[sel[seq(1,length(sel),3)]] <- NA_real_
v3 <- data.frame(patient_id=paste0("person-",patient),encounter_id=d$encounter_id,pat_enc_hash=d$pat_enc_hash,
  encounter_anchor_date=index,mortality_v3_index_date=index,mortality_v3_60d_state=state,
  mortality_v3_60d_lower=as.integer(state=="definite"),
  mortality_v3_60d_upper=as.integer(state %in% c("definite","possible","unresolved")),
  mortality_v3_60d_prior_prob_uniform=prior,mortality_v3_60d_reported_prob_uniform=reported)
v3$mortality_v3_90d_state <- state
v3$mortality_v3_90d_lower <- v3$mortality_v3_60d_lower
v3$mortality_v3_90d_upper <- v3$mortality_v3_60d_upper
write.csv(v3[sample.int(n),],path(dest,"mortality_v3_fixture.csv"),row.names=FALSE,na="")
