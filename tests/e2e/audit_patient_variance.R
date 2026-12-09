# Audit the executed 1% workbook from its checksummed completed-data fits.
# Read-only inputs: executed pilot directory and earlier qualification root.
args <- commandArgs(TRUE)
stopifnot(length(args) == 3L)
pilot <- normalizePath(args[1])
reference <- normalizePath(args[2])
dest <- normalizePath(args[3])
source("tests/e2e/load_workbook.R")
load_workbook()
record <- jsonlite::read_json(path(pilot, "run.json"), simplifyVector=TRUE)
cfg <- record$configuration
d <- readRDS(path(reference, "sample-0.01.rds"))
stopifnot(identical(file_hash(path(pilot,"ABG-VBG-analysis.qmd")),record$source),
          !record$synthetic, record$fraction == .01, cfg$M == 40L, cfg$groups == 24L,
          cfg$iterations == 5L, identical(hash(d$pat_enc_hash), record$sample), !anyNA(d[core]))

checkpoint <- function(key) {
  x <- readRDS(path(dirname(pilot), ".checkpoints", record$identity, paste0(key, ".rds")))
  stopifnot(identical(x$key, key), identical(hash(x$result), x$checksum))
  x$result
}
chain_keys <- vapply(seq_len(cfg$M), function(i)
  hash(list(record$identity, "mice", production$iterations, production$seed, i)), character(1))
fits <- lapply(chain_keys, function(k) checkpoint(hash(list(k, "logistic", production$groups))))
completed <- d
cells <- checkpoint(chain_keys[1])$cells
for (v in names(cells)) completed[[v]][is.na(completed[[v]])] <- cells[[v]]
stopifnot(!anyNA(completed[ps_vars]))
score_keys <- unlist(lapply(names(outcomes), function(y)
  paste(y, c("ABG/partial_pct","VBG/partial_pct","paired/difference"), sep="/")), use.names=FALSE)
gap_keys <- unlist(lapply(names(outcomes), function(y)
  paste(y, "paired", c("gap","gap_lower","gap_upper"), 50, sep="/")), use.names=FALSE)
keys <- c(score_keys, gap_keys)

# Null-space membership tests estimability independently of the workbook's pivoted QR.
supported_rows <- function(X, measured) {
  sv <- svd(X[measured,,drop=FALSE], nu=0L, nv=ncol(X))
  null <- sv$d < max(sv$d)*1e-9
  if (!any(null)) return(rep(TRUE, nrow(X)))
  apply(abs(X %*% sv$v[,null,drop=FALSE]), 1, max) < 1e-7
}
coordinates <- c(ABG=50, VBG=55)
reconstruct <- function(dat, deleted) {
  X <- model.matrix(reformulate(core), dat)
  rhs <- vapply(ps_vars, function(v) {
    x <- dat[[v]]
    if (is.numeric(x) && length(unique(x)) >= 10L) sprintf("rms::rcs(%s,4)",v) else v
  }, character(1))
  rhs <- rhs[vapply(dat[ps_vars], function(x) length(unique(x)) > 1L, logical(1))]
  masks <- lapply(flags, function(v) supported_rows(X, dat[[v]] == 1L))
  joint <- masks$ABG & masks$VBG
  points <- list()
  details <- list()
  for (gas in names(flags)) {
    measured <- dat[[flags[[gas]]]] == 1L
    recording <- glm(reformulate(rhs, flags[[gas]]), data=dat, family=binomial(),
                     control=glm.control(maxit=50L))
    e <- fitted(recording)[measured]
    floor <- unname(quantile(e, .01))
    weights <- 1/pmax(e, floor)
    weights <- weights/mean(weights)
    observed <- dat[[gas_vars[[gas]]]][measured]
    spline <- splines::ns(observed, df=4)
    target <- cbind(X, matrix(rep(predict(spline, coordinates[[gas]]), each=nrow(X)), nrow=nrow(X)))
    design <- X[measured,,drop=FALSE]
    eligible <- masks[[gas]]
    details[[gas]] <- tibble(deleted, gas, patients=n_distinct(dat$patient_id),
      encounters=nrow(dat), measured=sum(measured), supported=sum(eligible), joint=sum(joint),
      profiles=nrow(unique(dat[core])), floor, capped=sum(e < floor), max_weight=max(weights),
      knot1=attr(spline,"knots")[1], knot2=attr(spline,"knots")[2], knot3=attr(spline,"knots")[3])
    for (outcome in names(outcomes)) {
      y <- dat[[outcome]][measured]
      reduced <- glm.fit(design, y, weights=weights, family=quasibinomial())
      full <- glm.fit(cbind(design,spline), y, weights=weights, family=quasibinomial())
      stopifnot(recording$converged, reduced$converged, full$converged)
      loss <- function(fit) weighted.mean((y-fit$fitted.values)^2+y*(1-y), weights)
      beta <- full$coefficients
      beta[is.na(beta)] <- 0
      p <- plogis(drop(target %*% beta))
      points[[paste(outcome,gas)]] <- tibble(outcome, gas, score=100*(1-loss(full)/loss(reduced)),
        center=100*mean(p[joint]), lower=100*sum(p[eligible])/nrow(dat),
        upper=100*(sum(p[eligible])+sum(!eligible))/nrow(dat))
    }
  }
  components <- bind_rows(points)
  pairs <- tidyr::pivot_wider(components, names_from=gas, values_from=c(score,center,lower,upper))
  numeric_points <- unlist(lapply(seq_len(nrow(pairs)), function(i) {
    a <- pairs[i,]
    setNames(c(a$score_ABG, a$score_VBG, a$score_ABG-a$score_VBG, a$center_ABG-a$center_VBG,
      a$lower_ABG-a$upper_VBG, a$upper_ABG-a$lower_VBG),
      paste(a$outcome,c("ABG/partial_pct","VBG/partial_pct","paired/difference",
                        "paired/gap/50","paired/gap_lower/50","paired/gap_upper/50"),sep="/"))
  }))
  list(points=numeric_points[keys], detail=bind_rows(details), pairs=pairs)
}

G <- production$groups
ids <- sort(unique(d$patient_id))
set.seed(76123L+1009L)
assignment <- sample(rep(seq_len(G), length.out=length(ids)))
group <- assignment[match(d$patient_id,ids)]
stopifnot(diff(range(tabulate(assignment))) <= 1L, identical(group,patient_groups(d,G,76123L+1009L)))
replay <- lapply(0:G, function(g) reconstruct(completed[group != g,], g))
deletes <- vapply(replay[-1L], "[[", numeric(length(keys)), "points")
V <- cov(t(deletes))*(G-1)^2/G
first <- fits[[1]]
stopifnot(max(abs(first$estimates[keys]-replay[[1]]$points)) < 1e-7,
          max(abs(first$within[keys]-diag(V))) < 1e-6)
detail <- bind_rows(lapply(replay,"[[","detail"))
full_X <- model.matrix(reformulate(core),completed)
full_support <- lapply(flags,function(v) supported_rows(full_X,completed[[v]]==1L))
detail$newly_unsupported <- vapply(seq_len(nrow(detail)),function(i) {
  g <- detail$gas[i]; keep <- group!=detail$deleted[i]
  current_support <- supported_rows(full_X[keep,,drop=FALSE],completed[[flags[[g]]]][keep]==1L)
  sum(full_support[[g]][keep] & !current_support)
},integer(1))
write_record(detail,path(dest,"deletion-diagnostics.csv"))
covariance <- bind_rows(lapply(names(outcomes), function(y) {
  a <- paste(y,"ABG/partial_pct",sep="/"); v <- paste(y,"VBG/partial_pct",sep="/")
  gap <- vapply(replay[-1], function(r) {
    line <- r$pairs[r$pairs$outcome==y,]
    c(ABG=line$center_ABG,VBG=line$center_VBG)
  }, numeric(2))
  vg <- cov(t(gap))*(G-1)^2/G
  tibble(outcome=y, quantity=c("Brier gain difference","50/55 supported risk difference"),
         cov_pp2=c(V[a,v],vg[1,2]), independent_se=c(sqrt(V[a,a]+V[v,v]),sqrt(sum(diag(vg)))),
         paired_se=sqrt(c(V[a,a]+V[v,v]-2*V[a,v],sum(diag(vg))-2*vg[1,2])),
         saved_se=sqrt(first$within[paste(y,c("paired/difference","paired/gap/50"),sep="/")]))
}))
stopifnot(max(abs(covariance$paired_se-covariance$saved_se)) < 1e-6)
write_record(covariance,path(dest,"covariance-replay.csv"))
contribution <- (deletes-rowMeans(deletes))^2
write_record(tibble(key=keys, most_influential_group=max.col(contribution,ties.method="first"),
                    largest_variance_share=apply(contribution,1,max)/rowSums(contribution)),
             path(dest,"deletion-influence.csv"))

# Rubin pooling, using the fraction of total variance from missing data and the
# harmonic combination of Rubin's large-sample df and observed-data df.
Q <- vapply(fits, "[[", first$estimates, "estimates")
U <- vapply(fits, "[[", first$within, "within")
pool_independently <- function(q,u) {
  m <- ncol(q); w <- rowMeans(u); b <- apply(q,1,var)
  total <- w+(1+1/m)*b
  fraction <- ifelse(total>0,(1+1/m)*b/total,0)
  obs <- (G-1)*G/(G+2)*(1-fraction)
  df <- 1/(fraction^2/(m-1)+1/pmax(.01,obs))
  point <- rowMeans(q); se <- sqrt(total)
  tibble(key=rownames(q), estimate=point, within=w, between=b, se, df,
         lo=point-qt(.975,df)*se, hi=point+qt(.975,df)*se,
         mcse=sqrt(b/m), mc_ratio=ifelse(se>0,sqrt(b/m)/se,0), missing_variance_share=fraction)
}
forty <- pool_independently(Q,U)
five <- pool_independently(Q[,1:5],U[,1:5])
reported <- read.csv(path(pilot,"uncertainty.csv")) |> filter(analysis!="GBM")
align <- match(reported$key,forty$key)
stopifnot(!anyNA(align), !anyDuplicated(reported$key))
cols <- c("estimate","within","between","se","df","lo","hi","mcse","mc_ratio")
error <- vapply(cols,function(n) max(abs(reported[[n]]-forty[[n]][align])), numeric(1))
exhibits <- list(scores=read.csv(path(pilot,"brier.csv")),differences=read.csv(path(pilot,"contrasts.csv")),
                 curves=read.csv(path(pilot,"curves.csv")))
exhibits <- lapply(exhibits,function(x) x[x$analysis!="GBM",])
exhibit_error <- function(tab,key,field,measure,probability=FALSE) {
  idx <- match(key,forty$key)
  stopifnot(!anyNA(idx))
  expected <- forty[[measure]][idx]
  if (probability) expected <- pmin(1,pmax(0,expected))
  max(abs(tab[[field]]-expected))
}
for (name in c("scores","differences")) {
  tab <- exhibits[[name]]
  k <- if (name=="scores") paste(tab$outcome,tab$gas,"partial_pct",sep="/") else
    paste(tab$outcome,"paired/difference",sep="/")
  point_field <- if (name=="scores") "partial_pct" else "difference"
  for (field in c(point_field,"se","lo","hi","mc_ratio")) {
    measure <- if (field==point_field) "estimate" else field
    error[paste(name,field,sep="/")] <- exhibit_error(tab,k,field,measure)
  }
}
tab <- exhibits$curves
curve_fields <- c("risk","supported_lo","supported_hi","full_target_lower","full_target_upper","lo","hi")
curve_metrics <- c("risk","risk","risk","risk_lower","risk_upper","risk_lower","risk_upper")
curve_values <- c("estimate","lo","hi","estimate","estimate","lo","hi")
for (i in seq_along(curve_fields)) {
  k <- paste(tab$outcome,tab$gas,curve_metrics[i],tab$co2,sep="/")
  error[paste("curves",curve_fields[i],sep="/")] <- exhibit_error(tab,k,curve_fields[i],curve_values[i],TRUE)
}
gaps <- read.csv(path(pilot,"risk_differences.csv"))
gap_error <- function(metric,column,quantity,bound=NULL) {
  idx <- match(paste(gaps$outcome,"paired",metric,gaps$abg_co2,sep="/"),forty$key)
  expected <- forty[[quantity]][idx]
  if (identical(bound,"lo")) expected <- pmax(-100,expected)
  if (identical(bound,"hi")) expected <- pmin(100,expected)
  stopifnot(!anyNA(idx))
  max(abs(gaps[[column]]-expected))
}
gap_cols <- c(difference_pp="gap",supported_se_pp="gap",supported_ci_lower_pp="gap",supported_ci_upper_pp="gap",
  full_target_lower_pp="gap_lower",full_target_upper_pp="gap_upper",lower_bound_se_pp="gap_lower",
  upper_bound_se_pp="gap_upper",ci_lower_pp="gap_lower",ci_upper_pp="gap_upper")
measure <- c("estimate","se","lo","hi","estimate","estimate","se","se","lo","hi")
gap_errors <- vapply(seq_along(measure),function(j) gap_error(gap_cols[[j]],names(gap_cols)[j],measure[j],measure[j]),numeric(1))
stopifnot(max(c(error,gap_errors)) < 1e-8)
write_record(tibble(field=c(names(error),names(gap_cols)),max_abs_error=c(error,gap_errors)),
             path(dest,"pooling-parity.csv"))
cat("PASS: independent 24-deletion reconstruction, cross-gas covariance and all published pooled intervals.\n")

# Keep the clinical bootstrap independent of any calibration simulated below.
# In each original refit the five core predictors are observed, so the support
# masks and their frequencies are identical across its five completions.
boot_root <- list.dirs(path(reference,"patient-bootstrap","pilot"),recursive=FALSE)
stopifnot(length(boot_root)==1L)
base <- readRDS(path(boot_root,"0.rds"))
stopifnot(max(abs(base$estimate[match(score_keys,base$key)]-five$estimate[match(score_keys,five$key)]))<1e-8)
visits <- split(seq_len(nrow(d)),d$patient_id)
design <- model.matrix(reformulate(core),d)
read_boot <- function(b) {
  draw <- readRDS(path(boot_root,paste0(b,".rds")))
  stopifnot(is.data.frame(draw), !anyDuplicated(draw$key))
  estimates <- setNames(draw$estimate,draw$key)
  set.seed(431L+7919L*b)
  rows <- unlist(visits[sample.int(length(visits),length(visits),replace=TRUE)],use.names=FALSE)
  masks <- lapply(flags,function(f) supported_rows(design[rows,,drop=FALSE],d[[f]][rows]==1L))
  joint <- mean(masks$ABG & masks$VBG)
  stopifnot(joint>0)
  ranges <- lapply(names(outcomes),function(y) {
    get <- function(g,k) unname(estimates[paste(y,g,k,coordinates[[g]],sep="/")])
    al <- get("ABG","risk_lower"); au <- get("ABG","risk_upper")
    vl <- get("VBG","risk_lower"); vu <- get("VBG","risk_upper")
    stopifnot(abs(au-al-mean(!masks$ABG)) < 1e-8, abs(vu-vl-mean(!masks$VBG)) < 1e-8)
    low <- 100*(al-vu); high <- 100*(au-vl)
    # Setting both risks equal outside joint support is an admissible completion.
    tibble(b,outcome=y,joint,low,high,center_min=pmax(-100,low/joint),center_max=pmin(100,high/joint))
  })
  scores <- estimates[score_keys]
  stopifnot(all(is.finite(scores)))
  list(scores=scores,ranges=bind_rows(ranges))
}
boot <- lapply(1:80,read_boot)
ranges <- bind_rows(lapply(boot,"[[","ranges"))
# Recreate one archived draw of each support type from its original patient
# sample and MICE seeds. Check the bracket against direct shared-profile
# predictions, including the case where the center is exactly recoverable.
draw_examples <- unique(c(head(ranges$b[ranges$joint<1],1),head(ranges$b[ranges$joint==1],1)))
example_refits <- lapply(draw_examples,function(b) {
  set.seed(431L+7919L*b)
  drawn <- visits[sample.int(length(visits),length(visits),replace=TRUE)]
  dat <- d[unlist(drawn,use.names=FALSE),]
  dat$patient_id <- rep(seq_along(drawn),lengths(drawn))
  recipe <- make_recipe(dat)
  refits <- lapply(1:5,function(m) {
    chain <- impute_chain(recipe,m,5L,production$seed+257L*b)
    dd <- dat; dd[ps_vars] <- complete_chain(recipe,chain)[ps_vars]
    events <- chain$model$loggedEvents
    if (NROW(events)) events <- mutate(as_tibble(events),draw=b,completion=m)
    list(points=reconstruct(dd,0L)$points[gap_keys],events=events)
  })
  replayed <- vapply(refits,"[[",setNames(numeric(length(gap_keys)),gap_keys),"points")
  point <- rowMeans(replayed)
  value <- function(y,k) unname(point[paste(y,"paired",k,50,sep="/")])
  selected <- ranges[ranges$b==b,]
  ranges_checked <- selected |> mutate(direct_center=value(outcome,"gap"),direct_low=value(outcome,"gap_lower"),
                                      direct_high=value(outcome,"gap_upper"))
  list(ranges=ranges_checked,events=bind_rows(lapply(refits,"[[","events")))
})
envelope_check <- bind_rows(lapply(example_refits,"[[","ranges"))
events <- bind_rows(lapply(example_refits,"[[","events"))
if (nrow(events)) {
  write_record(count(events,draw,completion,dep,meth,out,name="updates"),
               path(dest,"bootstrap-replay-imputation-events.csv"))
}
stopifnot(max(abs(envelope_check$direct_low-envelope_check$low))<1e-6,
          max(abs(envelope_check$direct_high-envelope_check$high))<1e-6,
          all(envelope_check$direct_center>=envelope_check$center_min-1e-6 &
              envelope_check$direct_center<=envelope_check$center_max+1e-6))
write_record(envelope_check,path(dest,"center-envelope-check.csv"))
center <- ranges |> summarise(exact_draws=sum(abs(center_max-center_min)<1e-9),
  mid_se=sd((center_min+center_max)/2),
  radius=sqrt(sum(((center_max-center_min)/2)^2)/(n()-1)),.by=outcome) |>
  mutate(bootstrap_se_min=pmax(0,mid_se-radius),bootstrap_se_max=mid_se+radius,
         key=paste(outcome,"paired/gap/50",sep="/"),
         jk_se_M5=five$se[match(key,five$key)],jk_se_M40=forty$se[match(key,forty$key)])
write_record(center,path(dest,"supported-center-bootstrap-envelope.csv"))
bmat <- vapply(boot,"[[",setNames(numeric(length(score_keys)),score_keys),"scores")
for (y in names(outcomes)) {
  one <- subset(ranges,outcome==y)
  extras <- t(as.matrix(one[c("low","high")]))
  rownames(extras) <- paste(y,"paired",c("gap_lower","gap_upper"),50,sep="/")
  bmat <- rbind(bmat,extras)
}
set.seed(84532L)
boot_se <- apply(bmat,1,sd)
boot_se_repeats <- replicate(2000L,apply(bmat[,sample.int(80L,80L,TRUE),drop=FALSE],1,sd))
compare <- tibble(key=rownames(bmat),bootstrap_se=boot_se,
  bootstrap_se_cv=apply(boot_se_repeats,1,sd)/boot_se, jk_se_M5=five$se[match(key,five$key)],
  ratio_M5=jk_se_M5/boot_se, ratio_ref_mc_low=jk_se_M5/apply(boot_se_repeats,1,quantile,.975),
  ratio_ref_mc_high=jk_se_M5/apply(boot_se_repeats,1,quantile,.025),jk_se_M40=forty$se[match(key,forty$key)])
write_record(compare,path(dest,"matched-bootstrap.csv"))

# Vary iterations at fixed M and vary independent sets of draws at fixed iterations.
refdir <- list.dirs(path(reference,"reference"),recursive=FALSE)
stopifnot(length(refdir)==1L)
chains <- lapply(1:80,function(i) readRDS(path(refdir,sprintf("chain-%03d.rds",i))))
q_at <- function(k) do.call(cbind,lapply(chains,function(x) x$by_length[[as.character(k)]]$q[score_keys]))
q5 <- q_at(5); q10 <- q_at(10); q20 <- q_at(20)
stopifnot(max(abs(q5[,1:40]-Q[score_keys,]))<1e-7)
delta <- function(x, label) tibble(key=score_keys,comparison=label,shift_pp=rowMeans(x),
                                  paired_mcse_pp=apply(x,1,sd)/sqrt(ncol(x)))
shift <- bind_rows(delta((q10-q5)[,1:40],"10 minus 5 cycles"),
                   delta((q20-q5)[,1:40],"20 minus 5 cycles"),
                   delta((q20-q10)[,1:40],"20 minus 10 cycles"),
                   delta(q5[,41:80]-q5[,1:40],"independent sets of 40 at 5 cycles"))
write_record(shift,path(dest,"matched-imputation-shifts.csv"))
confirmation <- bind_rows(delta((q10-q5)[,41:80],"10 minus 5 cycles"),
                         delta((q20-q10)[,41:80],"20 minus 10 cycles"),
                         delta((q20-q5)[,41:80],"20 minus 5 cycles"))
write_record(confirmation,path(dest,"imputation-shifts-second-40.csv"))
archived_traces <- read.csv(path(reference,"mi-traces.csv")) |> filter(imputation<=40)
traces <- archived_traces |>
  summarise(mean=mean(mean), sd=sqrt(mean(variance)),.by=c(variable,iteration)) |>
  tidyr::pivot_wider(names_from=iteration,values_from=c(mean,sd)) |>
  mutate(mean_shift_sd=(mean_20-mean_5)/sd_5, sd_ratio=sd_20/sd_5)
missingness <- read.csv(path(pilot,"missingness.csv"))
write_record(left_join(traces,missingness,by="variable"),path(dest,"matched-chain-traces.csv"))
initial <- read.csv(path(pilot,"imputation_traces.csv")) |>
  transmute(variable,imputation,iteration,mean=chain_mean,variance=chain_variance,events=logged_events)
tick5 <- inner_join(filter(initial,iteration==5),filter(archived_traces,iteration==5),
                    by=c("variable","imputation","iteration"),suffix=c("_pilot","_reference"))
stopifnot(nrow(tick5)==nrow(traces)*40L, max(abs(tick5$mean_pilot-tick5$mean_reference))<1e-8,
          max(abs(tick5$variance_pilot-tick5$variance_reference))<1e-7, all(initial$events==0))
most_missing <- missingness$variable[head(order(-missingness$missing),4L)]
display_names <- c(curr_bmi="Body mass index", serum_lac="Serum lactate",
                   serum_phos="Serum phosphate", temp_new="Temperature")
trajectory <- bind_rows(select(initial,-events),select(filter(archived_traces,iteration>5),-chain)) |>
  filter(variable %in% most_missing) |> left_join(select(traces,variable,mean_5,sd_5),by="variable") |>
  mutate(variable=coalesce(unname(display_names[variable]),variable),
         `Mean shift in SD units`=(mean-mean_5)/sd_5,`SD relative to cycle 5`=sqrt(variance)/sd_5) |>
  tidyr::pivot_longer(c(`Mean shift in SD units`,`SD relative to cycle 5`),names_to="statistic",values_to="value")
stopifnot(nrow(trajectory)==4L*40L*7L*2L,all(is.finite(trajectory$value)))
average <- trajectory |> summarise(value=mean(value),.by=c(variable,iteration,statistic))
traces_plot <- ggplot(trajectory,aes(iteration,value))+
  geom_line(aes(group=imputation),colour="grey55",alpha=.36,linewidth=.30)+
  geom_line(data=average,colour="#125779",linewidth=.85)+
  facet_wrap(vars(variable,statistic),ncol=2,scales="free_y")+
  scale_x_continuous(breaks=c(1,5,10,20))+
  labs(x="MICE updating cycle",y=NULL,caption="Grey lines show 40 individual chains and blue their mean. Saved cycles are 1 through 5, 10 and 20.")+
  theme_minimal(base_size=9)+theme(panel.grid.minor=element_blank())
ggsave(path(dest,"imputation-traces.pdf"),plot=traces_plot,width=8,height=7.5,units="in",dpi=300)
set.seed(222145L)
qs <- Q[keys,]; us <- U[keys,]
se_repeat <- replicate(2000L,{
  idx <- sample.int(40L,40L,TRUE)
  sqrt(rowMeans(us[,idx])+1.025*apply(qs[,idx],1,var))
})
precision <- forty[match(keys,forty$key),] |>
  mutate(se_cv_over_draws=apply(se_repeat,1,sd)/se)
write_record(precision,path(dest,"imputation-precision.csv"))
stopifnot(all(precision$mc_ratio <= .10))
cat("PASS: matched 80 refits, shared-support bounds, matched chain lengths and imputation precision.\n")
