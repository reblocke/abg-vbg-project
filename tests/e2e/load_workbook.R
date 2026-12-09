# Development drivers use exact canonical functions without executing a report.
load_workbook <- function(root = ".") {
  s <- readLines(file.path(root,"Code Drafts","ABG-VBG-analysis.qmd"))
  starts <- which(startsWith(s,"```{r"))
  ends <- which(s=="```")
  for (i in starts) {
    end <- min(ends[ends>i])
    expressions <- parse(text=s[(i+1):(end-1)])
    label <- sub("^#\\| label: ","",s[i+1])
    if (label %in% c("specifications","accepted-source","imputation","weighted-models","joint-inference","prepare-exhibits"))
      for (expression in expressions) eval(expression,envir=parent.frame())
  }
}
