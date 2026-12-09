# Development reference on the nested 1% sample. Each independent MICE chain is extended through
# 5, 10 and 20 iterations; identical seeds define all M prefixes. A separate jackknife supplies
# the pilot-scale within-imputation variance for screening, then the final render verifies all draws.
args <- commandArgs(TRUE)
dest <- normalizePath(args[1],mustWork=TRUE)
workers <- as.integer(args[2])
stopifnot(workers %in% 1:4)
source("tests/e2e/load_workbook.R")
load_workbook()
d <- readRDS(path(dest,"sample-0.01.rds"))
recipe <- make_recipe(d)
grid <- gas_grid(d)
group <- patient_groups(d,12L)  # the frozen reference screen uses twelve fixed groups
ids <- 1:80
schema <- hash(list(d,12L,production$seed,body(make_recipe),body(impute_chain),body(weighted_pair),body(sampling_weights),
                    as.character(packageVersion("mice")),R.version.string))
directory <- dir_create(path(dest,"reference",schema))
run_chain <- function(i) {
  dest_i <- path(directory,sprintf("chain-%03d.rds",i))
  if (file_exists(dest_i)) return(TRUE)
  model <- NULL
  rows <- traces <- list()
  base <- NULL
  for (k in c(5L,10L,20L)) {
    start <- stamp()
    chain <- impute_chain(recipe,i,k,production$seed,model)
    model <- chain$model
    dd <- d
    dd[ps_vars] <- complete_chain(recipe,chain)[ps_vars]
    if (i==1L && k==20L) {
      direct <- impute_chain(recipe,i,k,production$seed)
      stopifnot(identical(chain$cells,direct$cells))
    }
    elapsed_mice <- stamp()-start
    t <- stamp()
    fit <- fit_complete(dd,dd,grid,"logistic",names(endpoints),detail=TRUE)
    ix <- grepl("/(partial_pct|difference|risk/[0-9]+)$",names(fit$estimates))
    keep <- fit$estimates[ix]
    rows[[as.character(k)]] <- list(q=keep,w=fit$weights,balance=select(fit$balance,gas,variable,level,smd),
                                   mice_seconds=elapsed_mice,model_seconds=stamp()-t,events=chain$events)
    tr <- as.data.frame.table(chain$means,responseName="mean");names(tr)[1:3] <- c("variable","iteration","chain")
    tr$variance <- as.vector(chain$variances);tr$iteration <- as.integer(tr$iteration)
    traces[[as.character(k)]] <- tr[is.finite(tr$mean) & tr$iteration==k,]
    if (i<=4L && k==20L) {
      inference <- joint_inference(dd,dd,grid,"logistic",names(endpoints),group)
      base <- inference$within[names(keep)]
    }
  }
  atomic_rds(list(i=i,by_length=rows,u=base,traces=traces),dest_i)
  TRUE
}
answer <- parallel::mclapply(ids,run_chain,mc.cores=workers,mc.preschedule=FALSE)
stopifnot(all(vapply(answer,identical,logical(1),TRUE)))
chains <- lapply(ids,function(i) readRDS(path(directory,sprintf("chain-%03d.rds",i))))
within <- rowMeans(do.call(cbind,lapply(chains[1:4],"[[","u")))
matrix_q <- function(k) do.call(cbind,lapply(chains,function(x) x$by_length[[as.character(k)]]$q))
reference <- rowMeans(matrix_q(20))
is_primary <- sub("/.*","",names(reference)) %in% names(outcomes)
rows <- list()
for (k in c(5L,10L,20L)) {
  all <- matrix_q(k)
  for (M in c(5L,10L,20L,40L,80L)) {
    q <- all[,seq_len(M),drop=FALSE]
    between <- apply(q,1,var)
    total <- within+(1+1/M)*between
    data <- tibble(key=names(reference),primary=is_primary,M,iterations=k,estimate=rowMeans(q),
                  reference=as.numeric(reference),difference=estimate-reference,within,between,
                  se=sqrt(total),mc_ratio=sqrt(between/M/pmax(total,1e-16)))
    rows[[paste(k,M)]] <- data
  }
}
results <- bind_rows(rows)
write_record(results,path(dest,"mi-estimands.csv"))
audit <- results |> filter(primary) |> mutate(curve=grepl("/risk/",key)) |>
  group_by(iterations,M) |> summarise(max_mc_ratio=max(mc_ratio),max_score_shift_pp=max(abs(difference[!curve])),
                 mean_curve_shift_pp=100*mean(abs(difference[curve])),max_curve_shift_pp=100*max(abs(difference[curve])),
                 .groups="drop")
write_record(audit,path(dest,"mi-screen.csv"))
metadata <- lapply(chains,function(z) bind_rows(lapply(names(z$by_length),function(k) {
  a <- z$by_length[[k]]
  tibble(imputation=z$i,iterations=as.integer(k),mice_seconds=a$mice_seconds,model_seconds=a$model_seconds,events=a$events)
}))) |> bind_rows()
write_record(metadata,path(dest,"mi-timing.csv"))
traces <- bind_rows(lapply(chains,function(z) mutate(bind_rows(z$traces),imputation=z$i)))
write_record(traces,path(dest,"mi-traces.csv"))
wb <- function(k,M,which) bind_rows(lapply(chains[seq_len(M)],function(z) z$by_length[[as.character(k)]][[which]]))
diagnostics <- list(); refw <- wb(20,80,"w") |> summarise(ess_ref=mean(ess),.by=gas)
refb <- wb(20,80,"balance") |> summarise(ref=mean(smd),.by=c(gas,variable,level))
for (k in c(5,10,20)) for (M in c(5,10,20,40,80)) {
  w <- wb(k,M,"w") |> summarise(ess=mean(ess),.by=gas) |> left_join(refw,by="gas")
  b <- wb(k,M,"balance") |> summarise(smd=mean(smd),.by=c(gas,variable,level)) |>
    left_join(refb,by=c("gas","variable","level")) |> summarise(max_smd_increase=max(abs(smd)-abs(ref)),.by=gas)
  diagnostics[[paste(k,M)]] <- mutate(left_join(w,b,by="gas"),iterations=k,M,ess_loss=1-ess/ess_ref)
}
write_record(bind_rows(diagnostics),path(dest,"mi-balance.csv"))
print(audit,n=Inf)
