library(testthat)
library(dplyr)
library(lubridate)
library(glmnet)
library(ggplot2)
# Load the exact workbook function definitions without its data reads or render side effects.
qmd <- here::here("Code Drafts","ABG-VBG-incremental-prognostic-information.qmd")
lines <- readLines(qmd)
starts <- grep("^```\\{r",lines)
ends <- grep("^```$",lines)
definitions <- lapply(starts,function(start) parse(text=lines[(start+1):(min(ends[ends>start])-1)]))
for (chunk in definitions) for (expr in chunk) {
  if (is.call(expr) && identical(expr[[1]],as.name("<-")) && is.call(expr[[3]]) &&
      identical(expr[[3]][[1]],as.name("function"))) eval(expr)
}
gas_vars <- c("paco2","vbg_co2")
gated <- gas_vars
categorical <- "gas_pattern"
penalties <- 10^seq(0,-4,length.out=13)
procedure_y <- c("imv_proc","niv_proc")

test_that("v3 states keep every encounter and use equal weights over available conventions", {
  state <- c("definite","outside","no_record","possible","possible","possible","unresolved")
  q <- fractional_mortality(state,c(1,0,0,.8,NA,.25,NA),c(1,0,0,.2,.4,NA,NA))
  expect_equal(q,c(1,0,0,.5,.4,.25,.5))
  expect_error(fractional_mortality("possible",NA_real_,NA_real_),"no feasible")
  expect_error(fractional_mortality("unknown",0,0))
  expect_error(fractional_mortality("possible",2,.2))
  day <- as.Date("2022-01-03")+0:2
  keys <- tibble(patient_id=c(1L,1L,2L),encounter_id=letters[1:3],pat_enc_hash=LETTERS[1:3],encounter_date=day)
  p <- tibble(patient_id=c("P","P","Q"),encounter_id=letters[1:3],pat_enc_hash=LETTERS[1:3],
    encounter_anchor_date=as.character(day),mortality_v3_index_date=as.character(day),
    mortality_v3_60d_state=c("definite","possible","unresolved"),
    mortality_v3_60d_prior_prob_uniform=c(1,.4,NA),mortality_v3_60d_reported_prob_uniform=c(1,.8,NA))
  expect_equal(attach_mortality(keys,p[3:1,])$death60,c(1,.6,.5))
  expect_error(attach_mortality(keys,p[-1,]))
  expect_error(attach_mortality(keys,mutate(p,patient_id=c("P","Q","Q"))))
  expect_error(attach_mortality(keys,mutate(p,mortality_v3_index_date=as.character(day+1))))
})

test_that("fractional scores match the two weighted binary labels per encounter", {
  q <- c(.2,1,0,.5,.65)
  a <- c(.3,.8,.3,.5,.5)
  b <- c(.1,.7,.1,.4,.65)
  scores <- score_change(q,a,b)
  expand <- function(p) rep(p,2)
  binary <- c(rep(1,length(q)),rep(0,length(q)))
  w <- c(q,1-q)
  expected <- score_change(binary,expand(a),expand(b),w)
  expect_equal(scores,expected)
  m <- measures(q,b)
  expect_equal(m$brier,weighted.mean((binary-expand(b))^2,w))
  expect_equal(m$log_loss,weighted.mean(-ifelse(binary==1,log(expand(b)),log1p(-expand(b))),w))
  pair <- outer(b,b,">")+.5*outer(b,b,"==")
  expect_equal(m$auroc,sum(pair*outer(q,1-q))/sum(outer(q,1-q)))
  expect_equal(m$events,sum(q))
  expect_equal(measures(c(0,1,0,1),c(.5,.5,.5,.5))$auroc,.5)
  expect_equal(measures(c(0,1,0,1),c(.5,.5,.5,.5))$auprc_average_precision,.5)
  odds <- function(p) p/(1-p)
  pre <- .3
  post <- .8*pre/(.8*pre+.2*(1-pre))
  expect_equal(odds(post)/odds(pre),4)
})

test_that("constant fold designs give prevalence for every penalty and link predictions", {
  d <- tibble(W=1,Y=rep(0:1,50),fold=rep(1:5,20))
  fit <- fit_stage(d,"W","Y")
  expect_null(fit$path$model)
  expect_equal(fit$constant_inner,5L)
  expect_equal(predict_stage(fit,d),rep(.5,100))
  expect_equal(predict_stage(fit,d,type="link"),rep(0,100))
  x <- cbind(1:25,0)
  y <- rep(c(.2,0,1,.6,.4),5)
  p <- fit_ridge_path(x,y)
  oracle <- glmnet(rbind(x,x),c(rep(1,25),rep(0,25)),weights=c(y,1-y),
                   family="binomial",alpha=0,lambda=penalties,thresh=1e-7)
  expect_equal(as.numeric(predict_ridge_path(p,x,penalties[5])),
               as.numeric(predict(oracle,x,s=penalties[5],type="response")),tolerance=1e-6)
})

test_that("uncertain chemistry metadata affect audit counts only", {
  d <- tibble(pat_enc_hash=letters[1:4],gas_pattern=c("ABG","Both","Neither","VBG"),serum_hco3=c(20,25,NA,28))
  dest <- tempfile()
  expect_equal(sum(chemistry_audit(d,d$pat_enc_hash,dest,"v")$coverage$encounters),4)
  h <- tibble(pat_enc_hash=c("a","b","c","d"),source_sha256=c("v","v","old","v"),
    loinc="2028-9",specimen=c("serum",NA,"serum","whole blood"),unit="mmol/L",value=23,method="independent chemistry")
  write.csv(h,dest,row.names=FALSE)
  audit <- chemistry_audit(d,d$pat_enc_hash,dest,"v")
  expect_equal(audit$verified,1L)
  expect_equal(sum(audit$coverage$encounters),4)
  expect_setequal(audit$sources$reason,c("Verified independent chemistry","Unconfirmed independent chemistry","Unconfirmed extract vintage"))
  write.csv(select(h,-specimen),dest,row.names=FALSE)
  expect_match(chemistry_audit(d,d$pat_enc_hash,dest,"v")$sources$reason,"metadata unavailable")
})

test_that("fivefold predictions are isolated by patient through tuning and repeated bootstrap copies", {
  set.seed(2026)
  ids <- rep(seq_len(200),each=2)
  map <- patient_folds(ids)
  expect_identical(map,patient_folds(rev(ids)))
  row <- match(ids,map$patient_id)
  outer <- map$outer[row]
  inner <- as.matrix(map[row,paste0("inner",1:5)])
  for(f in 1:5) {
    expect_true(all(is.na(inner[,f])==(outer==f)))
    expect_length(intersect(ids[outer==f],ids[outer!=f]),0)
  }
  d <- tibble(W=rnorm(length(ids)),paco2=rnorm(length(ids),44,5))
  d$Y <- rbinom(nrow(d),1,plogis((d$paco2-44)/3+.4*d$W))
  d$W[1:25] <- NA_real_
  views <- list(encounter=d)
  fit <- fit_cv_model
  environment(fit) <- environment()
  spec <- list(rows=seq_along(ids),window="encounter",y="Y",features=c("W","paco2"),gate=FALSE,propensity=FALSE)
  counts <- sample(c(0L,1L,2L,3L),max(ids),replace=TRUE)[ids]
  m <- fit(spec,counts,TRUE)
  expect_true(m$ok)
  expect_true(all(is.finite(m$p)))
  changed <- d
  changed$W[outer==1] <- 100
  views <- list(encounter=changed)
  m2 <- fit(spec,counts,TRUE)
  expect_identical(m$fits[[1]]$s,m2$fits[[1]]$s)
  expect_identical(m$fits[[1]]$lambda,m2$fits[[1]]$lambda)
  views <- list(encounter=d)
  spec$features <- "W"
  pre <- fit(spec,counts,TRUE)
  target <- list(grid=c(35,44,50),profiles=c(1L,150L,299L),support=c(9L,9L,9L))
  curve <- curve_prediction
  environment(curve) <- environment()
  z <- curve(list(before=pre$fits,after=m$fits),d,"paco2",seq_len(nrow(d)),target)
  d$paco2 <- 44
  actual <- numeric(nrow(d))
  for(f in 1:5) actual[outer==f] <- predict_stage(m$fits[[f]],d[outer==f,])
  expect_equal(z$post[z$co2==44 & z$profile=="Standardized"],mean(actual))
  expect_equal(z$log_lr[z$co2==44 & z$profile=="Middle"],qlogis(actual[150])-qlogis(pre$p[150]))
})

test_that("paired scores, observation weights and the realized numerical partition use their own denominators", {
  y <- c(1,0,0,1)
  a <- c(.2,.2,.3,.4)
  b <- c(.1,.4,.2,.6)
  checked <- c(FALSE,TRUE,TRUE,FALSE)
  cnum <- b
  cnum[checked] <- c(.1,.5)
  s <- score_change(y,a,b)
  expect_identical(s,score_change(y,a,b,rep(1,4)))
  w <- c(2,3,1,1)
  sw <- score_change(y,a,b,w)
  expect_equal(sw$relative_brier_reduction_pct,100*(1-weighted.mean((y-b)^2,w)/weighted.mean((y-a)^2,w)))
  expect_equal(sw$mean_absolute_pp,100*weighted.mean(abs(b-a),w))
  expect_equal(sw,score_change(rep(y,w),rep(a,w),rep(b,w)))
  numeric <- score_change(y,b,cnum)
  expect_identical(cnum[!checked],b[!checked])
  expect_equal(s$gain+numeric$gain,score_change(y,a,cnum)$gain)
  expect_equal(numeric$gain,mean(checked)*score_change(y[checked],b[checked],cnum[checked])$gain)
  expect_lt(score_change(y,y,b)$gain,0)
  expect_true(is.na(score_change(y,y,b)$relative_brier_reduction_pct))
  expect_error(score_change(y,a,b,rep(0,4)))
})

test_that("each gas uses its encounter values, and propensity labels are required only for training that gas", {
  outcomes <- c("death60","imv_proc","niv_proc","hypercap_resp_failure")
  gas_names <- c(ABG="paco2",VBG="vbg_co2")
  expanded <- weight_features <- "W"
  n <- 200
  a <- rep(c(0,1,1,0),n/4)
  v <- rep(c(0,0,1,1),n/4)
  d <- tibble(W=sin(1:n),paco2=ifelse(a==1,45,NA),vbg_co2=ifelse(v==1,50,NA),
              has_abg=a,has_vbg=v,death60=rep(c(.2,1,0,.5),n/4),imv_proc=a,niv_proc=v,hypercap_resp_failure=v)
  views <- list(encounter=d)
  make <- make_registry
  compile <- compile_models
  environment(make) <- environment()
  environment(compile) <- environment()
  registry <- make(views)
  expect_length(registry,16)
  expect_equal(registry[["ABG/death60/expanded"]]$rows,which(a==1))
  expect_equal(registry[["VBG/death60/recorded_result"]]$rows,seq_len(n))
  expect_equal(registry[["VBG/niv_proc/expanded"]]$stages$after,c("W","vbg_co2"))
  views$encounter$has_abg[1:10] <- NA
  plan <- compile(registry,views)
  prop <- plan$propensity$death60
  expect_equal(prop$rows,seq_len(n))
  folds <- patient_folds(seq_len(n))
  outer <- folds$outer
  inner <- as.matrix(folds[,paste0("inner",1:5)])
  fit <- fit_cv_model
  environment(fit) <- environment()
  v_fit <- fit(plan$models[[prop$models["VBG"]]],rep(1,n),FALSE)
  a_fit <- fit(plan$models[[prop$models["ABG"]]],rep(1,n),FALSE)
  expect_true(v_fit$ok && a_fit$ok)
  expect_true(all(is.finite(v_fit$p[1:10]) & is.finite(a_fit$p[1:10])))
})

test_that("weight diagnostics compare each measured distribution with its whole target", {
  weight_features <- c("location","age")
  categorical <- "location"
  calc <- weight_balance
  environment(calc) <- environment()
  x <- tibble(location=c("A","A","B","B"),age=c(30,30,70,70))
  z <- calc(x,1:4,1:3,list(on_support=c(1,1,1),ipw=c(1,1,2)))
  expect_true(all(abs(z$smd[z$weighting=="ipw"])<1e-10))
  expect_true(any(abs(z$smd[z$weighting=="on_support"])>.1))
})

test_that("the partition isolates numerical information even when checked patients have a different routine risk", {
  n <- 400L
  set.seed(1234)
  flag <- sample(0:1,n,replace=TRUE)
  d <- tibble(W=sample(c(-1,1),n,replace=TRUE),flag,paco2=ifelse(flag==1,45,NA_real_))
  d$Y <- rbinom(n,1,plogis(2.2*d$W*ifelse(flag==1,1,-1)))
  views <- list(encounter=d)
  folds <- patient_folds(seq_len(n))
  outer <- folds$outer
  inner <- as.matrix(folds[,paste0("inner",1:5)])
  fit <- fit_cv_model
  environment(fit) <- environment()
  measured <- which(flag==1)
  predict_oof <- function(rows,features) fit(list(rows=rows,features=features,window="encounter",y="Y",
    propensity=FALSE),rep(1L,n),FALSE)$p
  p <- list(measured=measured,routine=predict_oof(seq_len(n),"W"),checked=predict_oof(seq_len(n),c("W","flag")),
            pre_value=predict_oof(measured,"W"),post_value=predict_oof(measured,c("W","paco2")))
  expect_gt(mean(abs(p$checked[measured]-p$pre_value)),.05)
  z <- modality_partition(d$Y,p,rep(1L,n))
  expect_equal(z$gain[z$contrast=="value"],0,tolerance=1e-12)
  expect_equal(z$mean_absolute_pp[z$contrast=="value"],0,tolerance=1e-12)
  # A genuinely informative nonlinear numerical result produces a positive held-out gain.
  views$encounter$paco2[measured] <- runif(length(measured),25,75)
  views$encounter$Y[measured] <- as.integer(abs(views$encounter$paco2[measured]-50)>12)
  pre <- predict_oof(measured,"W")
  post <- predict_oof(measured,c("W","paco2"))
  expect_gt(score_change(views$encounter$Y[measured],pre,post)$gain,.05)
})

test_that("interval status distinguishes incomplete full intervals and pilot estimates", {
  expect_identical(interval_status(c(499L,498L,NA_integer_),499L,"full"),c("PASS","Incomplete refits","Incomplete refits"))
  expect_identical(interval_status(20L,20L,"pilot"),"Pilot point only")
})

test_that("the opening figure and score table pair gases within each outcome and information row", {
  labels <- c(death60="60-day mortality", imv_proc="IMV", niv_proc="NIV", hypercap_resp_failure="Coded RF")
  comparisons <- c("recorded_result","numerical_value")
  gases <- c("ABG","VBG")
  expected <- tidyr::expand_grid(outcome=names(labels),comparison=comparisons,modality=gases) |>
    mutate(relative_brier_reduction_pct=seq_len(n())-4, relative_pct_lower=relative_brier_reduction_pct-.25,
           relative_pct_upper=relative_brier_reduction_pct+.25, mean_absolute_update_pp=seq_len(n())/3,
           absolute_pp_lower=mean_absolute_update_pp-.1, absolute_pp_upper=mean_absolute_update_pp+.1)
  display <- order_gas_comparisons(expected[16:1,],labels)
  expect_identical(display,expected)
  expect_error(order_gas_comparisons(bind_rows(expected[-1,],expected[2,]),labels))
  # One unavailable interval and one unavailable point keep their assigned subrows.
  display$relative_pct_lower[1] <- display$relative_pct_upper[1] <- NA_real_
  display$relative_brier_reduction_pct[2] <- display$relative_pct_lower[2] <- display$relative_pct_upper[2] <- NA_real_
  display <- mutate(display,expected_draws=499L,relative_brier_reduction_pct_valid=c(498L,rep(499L,15)),
                    mean_absolute_pp_valid=499L)
  figure <- plot_independent_information(display,labels,"full")
  expect_identical(figure$scales$get_scales("y")$labels, expression("Checked", plain(PCO)[2]~"Value"))
  left <- figure$data |> filter(startsWith(metric,"Brier"))
  right <- figure$data |> filter(startsWith(metric,"Mean"))
  expect_identical(left$estimate,display$relative_brier_reduction_pct)
  expect_identical(left$lo,display$relative_pct_lower)
  expect_identical(right$estimate,display$mean_absolute_update_pp)
  expect_identical(left$row,right$row)
  expect_equal(round(left$row),rep(c(2,2,1,1),4))
  expect_true(all(left$row[left$modality=="ABG"] > left$row[left$modality=="VBG"]))
  built <- ggplot_build(figure)
  layer <- function(geom) built$data[[which(vapply(figure$layers, function(x) inherits(x$geom,geom),logical(1)))]]
  expect_equal(nrow(built$layout$layout),8L)
  expect_equal(nrow(layer("GeomErrorbar")),30L)
  expect_equal(nrow(layer("GeomPoint")),31L)
  expect_identical(layer("GeomText")$label,"VBG unavailable")
  expect_identical(layer("GeomLabel")$label,"498/499")
})
