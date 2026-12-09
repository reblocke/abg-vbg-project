# Known-risk repeated patient cohorts. The population oracle integrates the measurement process,
# event mass and case mix independently of the workbook's fitted-model and scoring functions.
args <- commandArgs(TRUE)
dest <- normalizePath(args[1],mustWork=TRUE)
workers <- as.integer(args[2]); scenario <- args[3]; reps <- as.integer(args[4])
purpose <- if(length(args)>=5) args[5] else "intervals"
stopifnot(purpose %in% c("intervals","precision","selected"),scenario %in% c("regular","mar","stress"),workers %in% 1:4,reps>=1L)
experiment <- switch(purpose,precision=paste0(scenario,"-large"),selected=paste0(scenario,"-selected"),intervals=scenario)
source("tests/e2e/load_workbook.R");load_workbook()
# Use a low-dimensional data-generating model for a bounded repeated experiment.
# The canonical fixture and governed pilot exercise the complete 28-variable design.
core <- c("severity","proxy"); ps_vars <- core
outcomes <- endpoints <- c(signal="Nonlinear association",null="Null association")
grid <- list(ABG=c(34,39,44,49,54),VBG=c(36,41,46,51,56))
record_probability <- function(c,p,gas) if (gas=="ABG") {
  plogis(-.15+if(scenario=="stress") 3.3*(c-.5)+.4*p else .8*(c-.5)+.4*p)
} else plogis(-.4-.6*(c-.5)+.25*p)
event <- function(c,p,z,endpoint) plogis(-1.5+.7*c+.4*p+
    if(endpoint=="signal") .7*z+.4*z^2 else 0)
values <- function(z,e,g) if (g=="ABG") 44+8*z else 46+7*z+5*e
one_oracle <- function(g,endpoint) {
  zgrid <- seq(-1.999,1.999,length.out=2000)
  cell <- expand.grid(c=0:1,p=0:1,z=zgrid,e=c(-1,1))
  mass <- with(cell,dbinom(c,1,.42)*dbinom(p,1,ifelse(c==1,.76,.22))/(2*length(zgrid)))
  e <- with(cell,record_probability(c,p,g))
  value <- with(cell,values(z,e=cell$e,g))
  q <- with(cell,event(c,p,z,endpoint))
  wq <- function(x,w,prob) {o <- order(x); x[o][which(cumsum(w[o])>=prob*sum(w))[1]]}
  floor <- wq(e,mass*e,.01)
  weight <- mass*e/pmax(e,floor)
  knots <- vapply(c(.25,.5,.75),function(k) wq(value,mass*e,k),numeric(1))
  ns <- splines::ns(value,knots=knots,Boundary.knots=range(value))
  X <- cbind(1,cell$c,cell$p)
  fit <- function(x) glm.fit(x,q,weights=weight*1e4,family=quasibinomial())
  f0 <- fit(X); f1 <- fit(cbind(X,ns))
  b <- function(p) sum(weight*(q*(1-2*p)+p*p))/sum(weight)
  ratio <- 100*(1-b(f1$fitted.values)/b(f0$fitted.values))
  eta <- drop(X %*% head(coef(f1),3))
  coord <- grid[[g]]
  shift <- drop(predict(ns,coord) %*% tail(coef(f1),4))
  curve <- vapply(shift,function(s) sum(mass*plogis(eta+s)),numeric(1))
  c(setNames(ratio,paste(endpoint,g,"partial_pct",sep="/")),
    setNames(curve,paste(endpoint,g,"risk",coord,sep="/")))
}
truth <- unlist(lapply(names(endpoints),function(y) {
  a <- one_oracle("ABG",y); v <- one_oracle("VBG",y)
  c(a,v,setNames(unname(a[1]-v[1]),paste(y,"paired","difference",sep="/")))
}))
generate <- function(i) {
  set.seed(18593L+137L*i)
  n <- if (purpose=="precision") 64000L else 3800L
  ids <- c(seq_len(n),sample.int(n,round(n*1100/3800)))
  c <- rbinom(n,1,.42)[ids]
  p <- rbinom(length(ids),1,ifelse(c==1,.76,.22))
  z <- runif(length(ids),-2,2); noise <- sample(c(-1,1),length(ids),TRUE)
  a <- rbinom(length(ids),1,record_probability(c,p,"ABG"))
  v <- rbinom(length(ids),1,record_probability(c,p,"VBG"))
  d <- tibble(patient_id=ids,severity=factor(c,levels=0:1),proxy=p,has_abg=a,has_vbg=v,
              paco2=ifelse(a==1,values(z,noise,"ABG"),NA),vbg_co2=ifelse(v==1,values(z,noise,"VBG"),NA))
  for (y in names(endpoints)) {
    u <- pnorm(.6*rnorm(n)[ids]+.8*rnorm(length(ids)))
    d[[y]] <- as.integer(u<event(c,p,z,y))
  }
  if (scenario!="regular") {
    missing <- runif(nrow(d))<plogis(-1.6+.6*d$signal+.4*d$has_abg+.3*p+if(scenario=="stress") 1.3*c else 0)
    d$severity[missing] <- NA
  }
  d
}
run_one <- function(i) {
  d <- generate(i)
  groups <- if (purpose=="selected") production$groups else 12L
  group <- patient_groups(d,groups)
  recipe <- make_recipe(d)
  M <- if (scenario=="regular") 1L else if (purpose=="precision") 5L else 2L
  sets <- lapply(seq_len(M),function(m) {
    chain <- impute_chain(recipe,m,5L,645702L+181*i)
    dd <- d; dd[ps_vars] <- complete_chain(recipe,chain)[ps_vars]
    if (purpose=="selected") group <- patient_groups(d,groups,76123L+1009L*m)
    if (purpose!="precision") joint_inference(dd,dd,grid,"logistic",names(endpoints),group) else
      fit_complete(dd,dd,grid,"logistic",names(endpoints))
  })
  pooled <- if (purpose!="precision") pool_results(sets,groups) else {
    points <- rowMeans(do.call(cbind,lapply(sets,"[[","estimates")))
    tibble(key=names(points),estimate=as.numeric(points),se=NA_real_,lo=NA_real_,hi=NA_real_)
  }
  pooled |> filter(key %in% names(truth)) |> transmute(key,replicate=i,truth=unname(truth[key]),
      point=estimate,se,lo,hi,covered=lo<=truth & hi>=truth,error=point-truth)
}
identity <- hash(list(experiment,body(run_one),body(generate),body(one_oracle),body(joint_inference),
                      body(weighted_pair),body(pool_results),R.version.string))
directory <- dir_create(path(dest,"simulation",experiment,identity))
execute <- function(i) {
  file <- path(directory,paste0(i,".rds"))
  if (!file_exists(file)) {
    result <- tryCatch(run_one(i),error=function(e) list(error=conditionMessage(e)))
    atomic_rds(result,file)
  }
  TRUE
}
done <- parallel::mclapply(seq_len(reps),execute,mc.cores=workers,mc.preschedule=FALSE)
stopifnot(all(vapply(done,identical,logical(1),TRUE)))
all <- lapply(seq_len(reps),function(i) readRDS(path(directory,paste0(i,".rds"))))
success <- vapply(all,is.data.frame,logical(1))
write_record(tibble(scenario,requested=reps,completed=sum(success),failed=sum(!success)),path(dest,paste0("simulation-counts-",experiment,".csv")))
if (!all(success)) write_record(tibble(replicate=which(!success),reason=vapply(all[!success],"[[",character(1),"error")),
                                path(dest,paste0("simulation-failures-",experiment,".csv")))
stopifnot(any(success))
res <- bind_rows(all[success])
summary <- res |> mutate(curve=grepl("/risk/",key),units=if_else(curve,100,1)) |> group_by(key) |>
  summarise(n=n(),truth=first(truth),bias_pp=mean(error*units),bias_mcse_pp=sd(error*units)/sqrt(n),
      mae_pp=mean(abs(error)*units),empirical_se=sd(point),mean_se=mean(se),
      coverage=mean(covered),coverage_mcse=sqrt(coverage*(1-coverage)/n),
      compatible_95=if(all(is.na(covered))) NA else binom.test(sum(covered),n,p=.95)$p.value>=.05,.groups="drop")
write_record(summary,path(dest,paste0("simulation-",experiment,".csv")))
print(summarise(summary,keys=n(),maximum_abs_bias=max(abs(bias_pp)),min_coverage=min(coverage),max_coverage=max(coverage)))
