# Rscript tests/fixtures/make_incremental_fixture.R <new private input directory>
library(haven)
library(fs)
library(lubridate)
set.seed(1234)
dest <- commandArgs(TRUE)
stopifnot(length(dest)==1L, !dir_exists(dest))
dir_create(dest)
n <- 1600L
patient <- rep(1:1200,length.out=n)
risk <- rnorm(1200)[patient]
index <- as.Date("2022-01-01")+sample.int(330,n,replace=TRUE)
a <- rbinom(n,1,plogis(risk/2))
v <- rbinom(n,1,.47)
pa <- 44+9*rnorm(n)
pv <- 48+9*rnorm(n)
h <- 25+rnorm(n,0,4)
mortality <- rbinom(n,1,plogis(-2+.5*risk+.7*(pmax(pa-45,0)/10)^2*a+.24*(h-25)/4))
imv <- rbinom(n,1,plogis(-2+risk+.7*v))
niv <- rbinom(n,1,.15)
d <- data.frame(patient_id=patient,encounter_id=paste0("visit-",seq_len(n)),pat_enc_hash=paste0("fixture-",seq_len(n)),encounter_date=index,
  death_date=as.numeric(as.Date(floor_date(index+sample.int(105,n,replace=TRUE),"month"))-index),
  age_at_encounter=pmin(95,pmax(18,round(60+12*risk))),sex=rbinom(n,1,.5),
  race_ethnicity=sample(1:4,n,TRUE),location=sample(1:4,n,TRUE),encounter_type=sample(2:3,n,TRUE),
  paco2=ifelse(a==1,pa,NA),vbg_co2=ifelse(v==1,pv,NA),has_abg=a,has_vbg=v,
  paco2_date=ifelse(a==1,0,NA),paco2_date_1=ifelse(a==1,0,NA),paco2_date_2=NA_real_,
  paco2_date_3=NA_real_,vbg_co2_date=ifelse(v==1,0,NA),imv_proc=imv,niv_proc=niv,
  imv_proc_first_date=ifelse(imv==1,sample(0:3,n,TRUE),NA),
  niv_proc_first_date=ifelse(niv==1,sample(0:3,n,TRUE),NA),
  hypercap_resp_failure=rbinom(n,1,.22),serum_hco3=h)
d$death_date[mortality==0] <- NA_real_
for (field in c("ABG_rfs","VBG_rfs","OBESITY_rfs","PREDISPOSITION_rfs","RESPFAIL_rfs","VENTSUPPORT_rfs"))
  d[[field]] <- rbinom(n,1,.4)
for (field in c("copd","asthma","osa","chf","phtn","ckd","dm")) {
  d[[field]] <- rbinom(n,1,plogis(-1+.3*risk))
  d[[paste0(field,"_first_date")]] <- ifelse(d[[field]]==1,sample(-900:3,n,TRUE),NA)
}
for (field in c("curr_bmi","temp_new","sbp","dbp","hr","sodium","serum_cr","serum_cl","serum_k",
               "wbc","plt","serum_phos","serum_ca")) {
  d[[field]] <- risk+rnorm(n)
  d[[field]][runif(n)<.12] <- NA_real_
  day <- sample(-2:2,n,replace=TRUE)
  date_field <- if(field=="temp_new") "new_temp_date" else paste0(field,"_date")
  d[[date_field]] <- if(field %in% c("serum_phos","serum_ca")) as.character(index+day) else day
}
d$paco2_date_2[which(a==1)[1:12]] <- 1
d$vbg_co2_date[which(v==1)[1:20]] <- 1
d$vbg_co2_date[which(v==1)[21:30]] <- NA_real_
d$has_vbg[1:4] <- NA_integer_
d$has_abg[5:8] <- 1L-d$has_abg[5:8]
file <- path(dest,"full_db.dta")
write_dta(d,file,label="Synthetic prognostic validation")
state <- ifelse(mortality==1,"definite","no_record")
state[seq(1,n,11)] <- "possible"
state[seq(2,n,37)] <- "unresolved"
state[seq(3,n,31)] <- "outside"
possible <- state=="possible"
prior <- reported <- rep(NA_real_,n)
prior[possible] <- .9
reported[possible] <- .35
prior[which(possible)[seq(1,sum(possible),3)]] <- NA_real_
v3 <- data.frame(patient_id=paste0("person-",patient),encounter_id=d$encounter_id,pat_enc_hash=d$pat_enc_hash,
  encounter_anchor_date=index,mortality_v3_index_date=index,mortality_v3_60d_state=state,
  mortality_v3_60d_prior_prob_uniform=prior,mortality_v3_60d_reported_prob_uniform=reported)
write.csv(v3[sample.int(n),],path(dest,"mortality_v3_fixture.csv"),row.names=FALSE,na="")
verified <- data.frame(pat_enc_hash=d$pat_enc_hash,source_sha256=digest::digest(file=file,algo="sha256",serialize=FALSE),
                       loinc="2028-9",specimen="serum",unit="mmol/L",method="independent chemistry",
                       result_date=as.character(index),value=h)
write.csv(verified,path(dest,"verified_serum_chemistry.csv"),row.names=FALSE)
