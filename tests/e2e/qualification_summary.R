# Summarize predeclared screens without converting sampling error into estimated bias.
args <- commandArgs(TRUE);dest <- normalizePath(args[1]);run <- normalizePath(args[2])
source("tests/e2e/load_workbook.R");load_workbook()
read <- function(f) readr::read_csv(path(dest,f),show_col_types=FALSE)
scenarios <- c("regular","mar","stress","regular-large","mar-large","regular-selected","mar-selected")
all <- bind_rows(lapply(scenarios,function(s) {
  x <- read(paste0("simulation-",s,".csv"))
  x |> mutate(scenario=s,family=if_else(grepl("/risk/",key),"curve","score"),
           signal=if_else(startsWith(key,"null/"),"null","nonlinear"))
}))
sim <- all |> group_by(scenario,family,signal) |>
  summarise(replicates=min(n),max_abs_bias_pp=max(abs(bias_pp)),mean_abs_bias_pp=mean(abs(bias_pp)),
            average_mae_pp=mean(mae_pp),max_mcse_of_bias_pp=max(bias_mcse_pp),
            min_coverage=if(all(is.na(coverage))) NA_real_ else min(coverage),
            max_coverage=if(all(is.na(coverage))) NA_real_ else max(coverage),
            compatible_95=if(all(is.na(compatible_95))) NA else all(compatible_95),.groups="drop")
write_record(sim,path(dest,"statistical-summary.csv"))
b <- bind_rows(lapply(c("fixture","pilot"),function(s) read(paste0("bootstrap-",s,".csv")) |> mutate(sample=s)))
boot <- filter(b,grepl("paired/difference",key)) |>
  select(sample,key,estimate,se,bootstrap_se,se_ratio,requested,success,M,iterations,bootstrap_se_relative_mcse)
write_record(boot,path(dest,"paired-bootstrap-comparison.csv"))
x <- readr::read_csv(path(run,"curves.csv"),show_col_types=FALSE)
write_record(x |> group_by(analysis,gas) |> summarise(max_unidentified_pp=100*max(full_target_upper-full_target_lower),
       min_supported=min(target_supported),target_n=first(target_n),.groups="drop"),path(dest,"target-support.csv"))
check <- readr::read_csv(path(run,"validation.csv"),show_col_types=FALSE)
size <- read("run-benchmark.csv")
gates <- tibble(
  requirement=c("Completed canonical governed and synthetic E2E","Primary score simulation bias <= 0.25 pp in regular and MAR scenarios",
    "Pilot-sized curve mean absolute error <= 0.5 pp","Larger synthetic curve mean absolute error <= 0.5 pp",
    "Regular nonlinear-score coverage compatible with 95%","Null-score coverage compatible with 95%",
    "Primary MI Monte Carlo SE <= 10% of inference SE","Expected <= 48h and conservative < 72h"),
  pass=c(all(check$passed) && length(dir_ls(path(dest,"synthetic-final"),recurse=TRUE,regexp="postflight[.]txt$"))>0,
    all(sim$max_abs_bias_pp[sim$scenario %in% c("regular","mar") & sim$family=="score"]<=.25),
    all(sim$average_mae_pp[sim$scenario %in% c("regular","mar") & sim$family=="curve"]<=.5),
    all(sim$average_mae_pp[sim$scenario %in% c("regular-large","mar-large") & sim$family=="curve"]<=.5),
    all(sim$compatible_95[sim$scenario %in% c("regular-selected","mar-selected") & sim$family=="score" & sim$signal=="nonlinear"]),
    all(sim$compatible_95[sim$scenario %in% c("regular-selected","mar-selected") & sim$family=="score" & sim$signal=="null"]),
    size$max_primary_mc_ratio<=.10,size$expected_hours<=48 & size$conservative_hours<72))
write_record(gates,path(dest,"qualification-gates.csv"))
print(gates,n=Inf)
