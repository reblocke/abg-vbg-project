# Follow up the two ventilation outcomes flagged in the independent pilot replay.
# A recurring influential patient and different influential groups under rotation
# have different implications. Export only aggregate diagnostics.
args <- commandArgs(TRUE)
stopifnot(length(args)==3L)
pilot <- normalizePath(args[1]); reference <- normalizePath(args[2]); dest <- normalizePath(args[3])
source("tests/e2e/load_workbook.R")
load_workbook()
d <- readRDS(path(reference,"sample-0.01.rds"))
rec <- jsonlite::read_json(path(pilot,"run.json"),simplifyVector=TRUE)
stopifnot(rec$scope=="pilot",rec$fraction==.01,rec$sample==hash(d$pat_enc_hash))
saved <- function(key) {
  obj <- readRDS(path(dirname(pilot),".checkpoints",rec$identity,paste0(key,".rds")))
  stopifnot(identical(obj$key,key),identical(obj$checksum,hash(obj$result)))
  obj$result
}
ventilation <- c("imv_proc","niv_proc")
keys <- unlist(lapply(ventilation,function(y)
  paste(y,c("ABG/partial_pct","VBG/partial_pct","paired/difference","paired/gap/50"),sep="/")))
patients <- unique(d$patient_id)
patient_rows <- match(patients,d$patient_id)
in_top <- matrix(0L,length(patients),length(keys),dimnames=list(NULL,keys))
summary_rows <- vector("list",production$M)
for (m in seq_len(production$M)) {
  sk <- hash(list(rec$identity,"mice",production$iterations,production$seed,m))
  dd <- d
  cells <- saved(sk)$cells
  for (v in names(cells)) dd[[v]][is.na(dd[[v]])] <- cells[[v]]
  baseline <- saved(hash(list(sk,"logistic",production$groups)))
  group <- patient_groups(dd,production$groups,76123L+1009L*m)
  estimates <- vapply(seq_len(production$groups),function(g) {
    kept <- dd[group!=g,]
    fit_complete(kept,kept,list(ABG=50,VBG=55),"logistic",ventilation)$estimates[keys]
  },setNames(numeric(length(keys)),keys))
  contributions <- (estimates-rowMeans(estimates))^2
  total <- rowSums(contributions)
  stopifnot(max(abs(total*23/24-baseline$within[keys]))<1e-7)
  largest <- max.col(contributions,ties.method="first")
  in_top <- in_top + outer(group[patient_rows],largest,"==")
  summary_rows[[m]] <- tibble(m,key=keys,top_group=largest,top_share=apply(contributions,1,max)/total)
  if (m%%10L==0L) message("Verified ",m," of ",production$M," rotated partitions")
}
rows <- bind_rows(summary_rows)
summary <- rows |> summarise(min_share=min(top_share),median_share=median(top_share),
      max_share=max(top_share),partitions_above_half=sum(top_share>.5),.by=key) |>
  mutate(most_frequent_patient_in_top=unname(apply(in_top,2,max)[key]),total_partitions=production$M)
write_record(rows,path(dest,"ventilation-deletion-shares.csv"))
write_record(summary,path(dest,"ventilation-influence-summary.csv"))
print(summary,width=Inf)

# Membership of a high-influence group alone cannot attribute its effect to a
# patient. If the same patient recurs in a majority of top groups, omit just
# that patient's visits from each fixed completion and refit both modalities.
# This diagnostic only exports differences and counts. The manuscript keeps
# every eligible patient.
flagged <- which(apply(in_top,1,max)>production$M/2)
if (length(flagged)) {
  drop_rows <- lapply(seq_along(flagged),function(j) {
    patient <- patients[flagged[j]]
    bind_rows(lapply(seq_len(production$M),function(m) {
      sk <- hash(list(rec$identity,"mice",production$iterations,production$seed,m))
      dd <- d
      cells <- saved(sk)$cells
      for (v in names(cells)) dd[[v]][is.na(dd[[v]])] <- cells[[v]]
      keep <- dd[dd$patient_id!=patient,]
      baseline <- saved(hash(list(sk,"logistic",production$groups)))$estimates[keys]
      omitted <- fit_complete(keep,keep,list(ABG=50,VBG=55),"logistic",ventilation)$estimates[keys]
      tibble(candidate=j,key=keys,m,point=unname(baseline),omitted=unname(omitted))
    }))
  })
  loss <- bind_rows(drop_rows) |> summarise(point=mean(point),omitted=mean(omitted),.by=c(candidate,key)) |>
    mutate(shift_pp=omitted-point)
  write_record(loss,path(dest,"single-patient-influence.csv"))
}
