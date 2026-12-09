# Compare independently rendered runs. Timing, process telemetry, rendering timestamps and PDF
# metadata vary. Every saved scientific table must be byte-identical.
args <- commandArgs(TRUE);stopifnot(length(args)==2L)
dirs <- normalizePath(args,mustWork=TRUE)
read <- function(root) {
  csv <- list.files(root,pattern="[.]csv$",full.names=TRUE)
  csv <- csv[!basename(csv) %in% c("runtime.csv","resources.csv")]
  hashes <- vapply(csv,function(f) digest::digest(file=f,algo="sha256",serialize=FALSE),character(1))
  setNames(hashes,basename(csv))
}
a <- read(dirs[1]); b <- read(dirs[2])
ids <- lapply(dirs,function(d) jsonlite::read_json(file.path(d,"run.json"))$identity)
stopifnot(identical(a,b),identical(ids[[1]],ids[[2]]))
cat("PASS:",length(a),"byte-identical scientific tables; matching source, data, configuration and runtime identity.\n")
