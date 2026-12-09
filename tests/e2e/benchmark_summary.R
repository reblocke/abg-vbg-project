# Collect machine-readable measurements for the selected governed execution and its projection.
args <- commandArgs(TRUE)
dest <- normalizePath(args[1]); run <- normalizePath(args[2]); historical <- normalizePath(args[3])
source("tests/e2e/load_workbook.R");load_workbook()
read <- function(name) readr::read_csv(path(run,paste0(name,".csv")),show_col_types=FALSE)
record <- jsonlite::read_json(path(run,"run.json"),simplifyVector=TRUE)
stopifnot(!record$synthetic,record$scope=="pilot",record$fraction==.01)
N <- readr::read_csv(path(dest,"parent.csv"),show_col_types=FALSE)$eligible_encounters
timing <- read("runtime");cohort <- read("cohort"); scale <- N/tail(cohort$encounters,1)
samples <- lapply(c(.0025,.005,.01),function(f) readRDS(path(dest,paste0("sample-",f,".rds"))))
for (i in 1:2) {
  small <- samples[[i]]; large <- samples[[i+1]]
  shared <- large$patient_id %in% small$patient_id
  stopifnot(identical(as.character(small$pat_enc_hash),as.character(large$pat_enc_hash[shared])))
}
pilot <- samples[[3]]
stopifnot(identical(hash(pilot$pat_enc_hash),record$sample),nrow(pilot)==tail(cohort$encounters,1))
mortality <- read("mortality")
stopifnot(sum(pilot$death_lower)==sum(mortality$lower),sum(pilot$death_upper)==sum(mortality$upper),
          abs(sum(pilot$death60)-sum(mortality$expected))<1e-8)
M <- record$configuration$M; G <- record$configuration$groups; n <- tail(cohort$encounters,1)
resources <- read("resources"); log <- readLines(path(run,"render.log"))
mac <- grep("[0-9.]+ real +[0-9.]+ user",log,value=TRUE)
if (length(mac)) {
  tokens <- strsplit(trimws(tail(mac,1))," +")[[1]]
  clocks <- setNames(as.numeric(tokens[c(1,3,5)]),c("real","user","sys"))
} else {
  clocks <- vapply(c("real","user","sys"),function(unit) {
    line <- grep(paste0("^",unit," +[0-9.]"),log,value=TRUE)
    as.numeric(sub("^[a-z]+ +","",tail(line,1)))
  },numeric(1))
}
stopifnot(all(is.finite(clocks)))
render_wall <- unname(clocks["real"])
wall <- as.numeric(difftime(file_info(path(run,"integrity.txt"))$modification_time,
                           file_info(path(run,"command.txt"))$modification_time,units="secs"))
stopifnot(wall>=render_wall-1)
source <- tibble(component=c("Parent authentication and loading","MICE and cell handling","Propensity refits",
     "Outcome fits, standardization and scoring","Pool, render and remaining overhead"),
     seconds=c(record$read_seconds,sum(timing$mice_seconds),sum(timing$ps_seconds),sum(timing$outcome_seconds),
               wall-record$read_seconds-sum(timing$mice_seconds)-sum(timing$ps_seconds)-sum(timing$outcome_seconds)))
write_record(source,path(dest,"pilot-stages.csv"))
model_count <- tibble(method=c("logistic sampling","boosted sampling","logistic weighted outcomes incl. bounds",
                               "boosted weighted outcomes"),fits=c(2,2,24,16)*(G+1)*c(M,1,M,1))
# Earlier runs predate the ventilation check. In a triggered run the two recording
# models are shared by all of a candidate's affected outcomes within an imputation.
if (file_exists(path(run,"ventilation_patient_check.csv"))) {
  affected <- read("ventilation_patient_check") |>
    transmute(candidate,outcome=sub("/.*","",key)) |> distinct()
  model_count <- bind_rows(model_count,tibble(
    method=c("ventilation omission sampling","ventilation omission weighted outcomes"),
    fits=M*c(2L*n_distinct(affected$candidate),4L*nrow(affected))))
}
write_record(model_count,path(dest,"model-counts.csv"))
history <- read.csv(historical)
prior_mice_s <- sum(history$seconds[history$stage=="mice_returned"])
configuration <- record$configuration
profile <- bind_rows(lapply(dir_ls(dest,glob="*profile-*.csv"),function(f) readr::read_csv(f,show_col_types=FALSE)))
syn <- bind_rows(lapply(dir_ls(dest,glob="*synthetic-scale-*.csv"),function(f) readr::read_csv(f,show_col_types=FALSE)))
expected <- conservative <- numeric(4)
for (method in c("logistic","gbm")) {
  a <- filter(syn,.data$method==.env$method) |> arrange(encounters)
  stopifnot(nrow(a)>=2)
  repetitions <- if(method=="logistic") M else 1
  # One full fit and G fits using approximately (G-1)/G of the patients.
  # For the conservative case use all G+1 fits at the full cohort size.
  for (component in c("ps_seconds","outcome_seconds")) {
    ix <- match(paste(method,component),c("logistic ps_seconds","logistic outcome_seconds","gbm ps_seconds","gbm outcome_seconds"))
    times <- a[[component]]; k <- nrow(a)
    slope <- max(1,log(times[k]/times[k-1])/log(a$encounters[k]/a$encounters[k-1]))
    measured <- max(profile[[component]][profile$size==.01 & profile$method==method],
                    sum(timing[[component]][timing$method==method])/((G+1)*repetitions))
    # End-to-end pilot includes fixed per-fit overhead; scaling its entire cost linearly is a cross-check.
    synthetic_s <- times[k]*(N/a$encounters[k])^slope
    expected[ix] <- max(synthetic_s,measured*scale)*G*repetitions
    conservative[ix] <- max(synthetic_s*1.5*(N/a$encounters[k])^.15,
                            measured*scale^1.12)*(G+1)*repetitions
  }
}
mi_base <- max(prior_mice_s*(M/80)*(configuration$iterations/20),sum(timing$mice_seconds)*scale)
expected <- c(expected,mi_base,record$read_seconds+max(900,tail(source$seconds,1)))
conservative <- c(conservative,mi_base*2,record$read_seconds*2+3600)
forecast <- tibble(stage=c("Primary propensity","Primary outcomes and curves","GBM propensity","GBM outcomes and curves",
       "MICE","Fixed input, report and reserve"),expected_hours=expected/3600,conservative_hours=conservative/3600)
write_record(forecast,path(dest,"projection.csv"))
checkpoint <- path(dest,"pilot",".checkpoints",record$identity)
bytes <- sum(as.double(file_info(dir_ls(checkpoint,recurse=TRUE,type="file"))$size))
coverage <- read("uncertainty") |> filter(analysis=="Primary",metric %in% c("partial_pct","difference","risk"))
run_summary <- tibble(identity=record$identity,source=record$source,encounters=n,patients=tail(cohort$patients,1),M,
     iterations=configuration$iterations,groups=G,propensity_sensitivity=configuration$gbm,
     model_fits=sum(model_count$fits),wall_seconds=wall,quarto_seconds=render_wall,user_cpu_seconds=unname(clocks["user"]),
     system_cpu_seconds=unname(clocks["sys"]),process_tree_peak_gib=max(resources$rss_kib)/1024^2,
     checkpoint_mib=bytes/1024^2,forecast_checkpoint_gib=bytes*scale/1024^3,max_primary_mc_ratio=max(coverage$mc_ratio),
     expected_hours=sum(forecast$expected_hours),conservative_hours=sum(forecast$conservative_hours))
write_record(run_summary,path(dest,"run-benchmark.csv"))
print(run_summary,width=Inf)
