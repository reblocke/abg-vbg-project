testthat::test_that("supplemental publication protects aliases, holds a crash-safe lock and preflights SHA-256", {
  root <- tempfile("supplement-render-test-")
  dir.create(root)
  on.exit(unlink(root,recursive=TRUE),add=TRUE)
  dirs <- c("repo/scripts","repo/Code Drafts/Results","protected","input","scratch","out","bin")
  for (d in dirs) dir.create(file.path(root,d),recursive=TRUE)
  real_renderer <- here::here("scripts","render_incremental_prognostic.sh")
  renderer <- file.path(root,"repo/scripts/render_incremental_prognostic.sh")
  stopifnot(file.copy(real_renderer,renderer,copy.mode=TRUE))
  stopifnot(file.symlink(file.path(root,"protected"),file.path(root,"repo/Results")))
  stem <- "ABG-VBG-incremental-prognostic-information"
  file.create(file.path(root,"input/full_db.dta"),file.path(root,"repo/Code Drafts",paste0(stem,".qmd")))
  bin <- file.path(root,"bin")
  for (tool in c("bash","basename","dirname","date","mkdir","mktemp","ln","perl","uname",
                 "cp","cmp","grep","tail","mv","rmdir","unlink","touch","sleep")) {
    stopifnot(file.symlink(Sys.which(tool),file.path(bin,tool)))
  }
  script <- function(name,cmd) {
    f <- file.path(bin,name)
    writeLines(c("#!/bin/bash","set -eu",cmd),f)
    Sys.chmod(f,"0700")
  }
  producer <- readLines(real_renderer)
  i <- grep("^for artifact in ",producer)
  j <- grep('do test -s "artifacts/',producer)
  required <- paste(producer[i:j],collapse=" ")
  required <- gsub("\\\\","",sub("; do test.*","",sub("^for artifact in ","",required)))
  required <- strsplit(trimws(required),"[[:space:]]+")[[1]]
  script("quarto",c(sprintf("printf pdf > %s.pdf",stem),
    sprintf("printf artifact > artifacts/%s",required)))
  script("pdftotext",'printf "Validation receipt\\n" > "$2"')
  script("Rscript",c('if [[ "$1" == --vanilla ]]; then',
    '  touch "$READY"',
    '  while [[ -e "$HOLD" ]]; do sleep .1; done',
    '  printf "fingerprint\\n" > "${!#}"',
    'fi'))
  checksum <- Sys.which("shasum")
  gnu <- Sys.which("sha256sum")
  if (nzchar(gnu)) {
    file.symlink(gnu,file.path(bin,"sha256sum"))
  } else {
    stopifnot(nzchar(checksum))
    script("sha256sum",sprintf("exec %s -a 256 \"$@\"",shQuote(checksum)))
  }
  env <- Sys.getenv()
  env[c("PATH","ABG_DATA_DIR","ABG_SCRATCH_DIR","ABG_OUTPUT_ROOT","READY","HOLD")] <-
    c(bin,file.path(root,c("input","scratch","out","ready","hold")))
  run <- function(config=env) processx::run("/bin/bash",c(renderer,"pilot","1"),env=config,
                                            error_on_status=FALSE,timeout=15000L)
  bad <- env
  bad["ABG_OUTPUT_ROOT"] <- file.path(root,"repo/Results/supplement")
  testthat::expect_match(run(bad)$stderr,"overlaps")
  testthat::expect_false(dir.exists(file.path(root,"protected/supplement")))
  if (dir.exists(file.path(root,"repo/results"))) {
    bad["ABG_OUTPUT_ROOT"] <- file.path(root,"repo/results/case-alias")
    testthat::expect_match(run(bad)$stderr,"overlaps")
  }
  file.create(env[["HOLD"]])
  writer <- processx::process$new("/bin/bash",c(renderer,"pilot","1"),env=env)
  on.exit(if(writer$is_alive()) writer$kill_tree(),add=TRUE)
  for(i in seq_len(100)) {
    if(file.exists(env[["READY"]])) break
    Sys.sleep(.05)
  }
  testthat::expect_true(file.exists(env[["READY"]]))
  testthat::expect_match(run()$stderr,"lock is held")
  writer$signal(9L)
  writer$wait(3000)
  testthat::expect_false(writer$is_alive())
  unlink(env[["HOLD"]])
  # The OS holds the descriptor until the writer's last child has also exited.
  for(i in seq_len(50)) {
    restarted <- run()
    if(!grepl("lock is held",restarted$stderr,fixed=TRUE)) break
    Sys.sleep(.1)
  }
  testthat::expect_equal(restarted$status,0L,info=restarted$stderr)
  if (restarted$status!=0L) return(invisible(NULL))
  published <- list.files(env[["ABG_OUTPUT_ROOT"]],pattern="^incremental-",full.names=TRUE)
  testthat::expect_length(published,1L)
  manifest <- file.path(published,"artifacts.sha256")
  path_backend <- file.path(bin,"sha256sum")
  check <- function() processx::run(path_backend,c("-c",basename(manifest)),wd=published,
                                     error_on_status=FALSE)$status
  testthat::expect_equal(check(),0L)
  writeLines("modified",file.path(published,"run_manifest.json"))
  testthat::expect_true(check()!=0L)
  unlink(path_backend)
  testthat::expect_match(run()$stderr,"checksum command is required")
  if (nzchar(checksum)) {
    file.symlink(checksum,file.path(bin,"shasum"))
    testthat::expect_equal(run()$status,0L)
  }
})
