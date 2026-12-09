# Audit the single active workbook, fixture and development verification drivers.
# --vanilla skips .Rprofile. Prefer the restored library for this version and platform.
project_lib <- Sys.glob(file.path("renv","library","*",paste0("R-",getRversion()$major,".",strsplit(R.version$minor,".",fixed=TRUE)[[1]][1L]),R.version$platform))
if (length(project_lib)) .libPaths(c(project_lib,.libPaths()))
files <- c(file.path("Code Drafts","ABG-VBG-analysis.qmd"),"scripts/check_env.R",
           list.files("tests/e2e",pattern="[.]R$",full.names=TRUE),
           "tests/fixtures/make_streamlined_fixture.R")
stopifnot(all(file.exists(files)))
source_text <- unlist(lapply(files,readLines,warn=FALSE),use.names=FALSE)
matches <- function(pattern) unlist(regmatches(source_text,gregexpr(pattern,source_text,perl=TRUE)))
used <- unique(c(sub("::$","",matches("[A-Za-z][A-Za-z0-9.]*::")),
                 sub("^library\\(","",matches("library\\([A-Za-z][A-Za-z0-9.]*")),
                 sub('^requireNamespace\\("','',matches('requireNamespace\\("[A-Za-z][A-Za-z0-9.]*'))))
base <- rownames(installed.packages(priority="base"))
used <- setdiff(used,c(base,"splines","parallel","tools","utils","stats"))
dcf <- read.dcf("DESCRIPTION")
declared <- trimws(strsplit(dcf[1,"Imports"],",",fixed=TRUE)[[1]])
difference <- setdiff(union(used,declared),intersect(used,declared))
if (length(difference)) stop("Audit dependency discrepancy: ",paste(difference,collapse=", "))
missing <- declared[!vapply(declared,requireNamespace,logical(1),quietly=TRUE)]
if (length(missing)) stop("Missing from active R library: ",paste(missing,collapse=", "))
cat("PASS:",length(declared),"direct dependencies and one canonical workbook.\n")
