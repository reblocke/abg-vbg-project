# Create a new incomplete copy of a verified synthetic cache. The baseline is read-only.
args <- commandArgs(TRUE);stopifnot(length(args)==3L)
run <- normalizePath(args[1],mustWork=TRUE)
record <- jsonlite::read_json(file.path(run,"run.json"))
stopifnot(isTRUE(record$synthetic),file.exists(file.path(run,"integrity.txt")),!file.exists(args[3]))
src <- normalizePath(file.path(args[2],record$identity),mustWork=TRUE)
destination <- file.path(args[3],record$identity)
dir.create(destination,recursive=TRUE,mode="0700")
files <- list.files(src,pattern="^[a-f0-9]{64}[.]rds$",full.names=TRUE)
kind <- vapply(files,function(f) {
  x <- readRDS(f)$result
  if (!is.null(x$estimates)) "model" else if(!is.null(x$cells)) "draw" else "other"
},character(1))
omit <- match(c("draw","model"),kind);stopifnot(!anyNA(omit))
stopifnot(all(file.copy(files[-omit],destination)))
# Only the new directory receives this deliberately unreadable entry.
writeBin(as.raw(c(0,1,2)),file.path(destination,basename(files[omit[2]])))
cat("New synthetic cache with one absent draw and one truncated model checkpoint.\n")
