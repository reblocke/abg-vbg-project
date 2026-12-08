#!/usr/bin/env bash
# Run from any directory. Data and large scratch can be placed on local secure storage.
set -euo pipefail
umask 077
root=$(cd "$(dirname "$0")/.." && pwd -P)
stem=ABG-VBG-incremental-prognostic-information
source_qmd=${ABG_RESUME_QMD:-"$root/Code Drafts/$stem.qmd"}
out=${ABG_OUTPUT_ROOT:-"$root/Results-incremental-prognostic-information"}
mode=${1:-pilot}
fraction=${2:-0.01}
[[ $# -le 2 && ( "$mode" == pilot || "$mode" == full ) ]] || { echo "Usage: $0 pilot|full fraction" >&2; exit 2; }
data=$(cd "${ABG_DATA_DIR:-$root/data}" && pwd -P)
: "${ABG_SCRATCH_DIR:?Set ABG_SCRATCH_DIR to an existing private scratch location with adequate free space}"
scratch=$(cd "$ABG_SCRATCH_DIR" && pwd -P)
# Compare filesystem identities along the actual ancestry, including case aliases on macOS.
within() {
  local child="$1" ancestor="$2"
  while :; do
    if [[ "$child" == "$ancestor" || "$child" -ef "$ancestor" ]]; then return 0; fi
    [[ "$child" != / ]] || return 1
    child=$(dirname "$child")
  done
}
for protected in "$root" "$data" "$root/Results" "$root/Code Drafts/Results"; do
  if within "$scratch" "$protected"; then echo "Scratch overlaps a protected tree" >&2; exit 1; fi
done
[[ -r "$data/full_db.dta" && ! -L "$out" ]] || { echo "Check input and output paths" >&2; exit 1; }
# Check physical locations before creating a new output directory, including through data symlinks.
if [[ -d "$out" ]]; then
  out=$(cd "$out" && pwd -P)
else
  out_parent=$(cd "$(dirname "$out")" && pwd -P)
  out="${out_parent%/}/$(basename "$out")"
fi
check_output() {
  local protected
  for protected in "$data" "$scratch" "$root/Results" "$root/Code Drafts/Results"; do
    if [[ -d "$protected" ]]; then protected=$(cd "$protected" && pwd -P); fi
    if within "$out" "$protected" || within "$protected" "$out"; then
      echo "Output overlaps data, scratch or manuscript results" >&2; return 1
    fi
  done
}
check_output
if command -v shasum >/dev/null 2>&1; then checksum=(shasum -a 256)
elif command -v sha256sum >/dev/null 2>&1; then checksum=(sha256sum)
else echo "A SHA-256 checksum command is required" >&2; exit 1; fi
mkdir -p "$out"
[[ "$(cd "$out" && pwd -P)" == "$out" ]] || exit 1
[[ ! -d "$out/.render-lock" ]] || { echo "A legacy renderer has a directory lock in $out" >&2; exit 1; }
# The shell and renderer inherit the locked open file description. The OS releases it
# after the last writer exits, including after a crash. Keep the inode between runs.
exec 9>>"$out/.renderer.lock"
perl -MFcntl=:flock -e 'open(my $lock, ">&=9") or die $!; flock($lock, LOCK_EX | LOCK_NB) or die "Supplemental render lock is held: $!\n"'
run=$(mktemp -d "$scratch/incremental-$(date -u +%Y%m%dT%H%M%SZ)-XXXXXXXX")
id=$(basename "$run")
mkdir "$run/artifacts" "$run/tmp"
short_tmp=$(mktemp -d /tmp/abg-prognostic.XXXXXXXX)
ln -s "$run/tmp" "$short_tmp/tmp"
trap 'unlink "$short_tmp/tmp"; rmdir "$short_tmp"' EXIT
export ABG_DATA_DIR="$data" ABG_RUN_DIR="$run/artifacts" ABG_RUN_ID="$id"
export ABG_CHECKPOINT_ROOT="$scratch/.cv-checkpoints"
export TMPDIR="$short_tmp/tmp" RENV_PROJECT="$root" R_PROFILE_USER="$root/.Rprofile"
export OPENBLAS_NUM_THREADS=1 VECLIB_MAXIMUM_THREADS=1 OMP_NUM_THREADS=1
cp "$source_qmd" "$run/$stem.qmd"
# Compare every protected file, including archived outputs. Receipts live in scratch.
fingerprint() {
  (cd "$root" && Rscript --vanilla -e '
    roots <- c("Results","Code Drafts/Results")
    files <- c("Code Drafts/ABG-VBG-analysis.qmd","scripts/render_pdf.sh","PROVENANCE.md",
      sort(unlist(lapply(roots, list.files, full.names=TRUE, recursive=TRUE, all.files=TRUE))))
    saveRDS(tools::md5sum(files),commandArgs(TRUE)[1],compress=FALSE)
  ' "$1")
}
fingerprint "$run/before.rds"
printf 'Run %s\nPrivate log: %s/render.log\n' "$id" "$run"
cd "$run"
timing=(-p)
if [[ $(uname -s) == Darwin ]]; then timing=(-l); elif [[ -x /usr/bin/time ]]; then timing=(-v); fi
if ! /usr/bin/time "${timing[@]}" quarto render "$stem.qmd" --to pdf -P "run_mode:$mode" -P "pilot_frac:$fraction" >"$run/render.log" 2>&1; then
  echo "Render failed. Inspect the private log." >&2
  exit 1
fi
fingerprint "$run/after.rds"
cmp "$run/before.rds" "$run/after.rds"
test -s "$stem.pdf"
for artifact in run_manifest.json validation_status.csv model_performance.csv information_decomposition.csv four_outcome_summary.csv availability_audit.csv \
                independent_gas_information.csv independent_gas_information.pdf inclusion_flow.csv inclusion_flow.pdf \
                cohort_flow.csv outcome_manifest.csv feature_manifest.csv measurement_timing.csv \
                bicarbonate_availability.csv death_ascertainment.csv patient_folds.csv \
                ipw_value.csv ipw_diagnostics.csv ipw_balance.csv modality_stage_gains.csv bootstrap_refit_timing.csv \
                bootstrap_validation.csv; do test -s "artifacts/$artifact"; done
# A restart from a pinned workbook must satisfy the artifact contract it wrote.
Rscript -e 'a <- commandArgs(TRUE)
  manifest <- jsonlite::read_json(a[1])
  stopifnot(identical(manifest$workbook_sha256, digest::digest(file=a[2], algo="sha256", serialize=FALSE)))
  required <- if (is.null(manifest$mortality_endpoint)) "index_gas_timing.csv" else
    c("interval_status.csv","bicarbonate_provenance.csv")
  sizes <- file.info(file.path(dirname(a[1]),required))$size
  stopifnot("Required workbook artifacts are missing or empty" = !anyNA(sizes) && all(sizes>0))' \
  "artifacts/run_manifest.json" "$stem.qmd"
pdftotext "$stem.pdf" "$run/report.txt"
grep -Fq 'Validation receipt' "$run/report.txt"
check_output
perl -e 'open(my $lock, ">&=9") or die $!; my @held=stat($lock); my @out=stat($ARGV[0]);
  die "Output directory changed during rendering\n" unless @out && $held[0]==$out[0] && $held[1]==$out[1]' "$out/.renderer.lock"
stage=$(mktemp -d "$out/.publish-XXXXXXXX")
cp artifacts/* "$stage/"
cp "$stem.pdf" "$stage/"
printf 'Protected manuscript and output fingerprints match.\n' > "$stage/isolation-check.txt"
# Timings only. Private render logs and source-stage files stay in scratch.
tail -30 render.log | grep -E 'real |maximum resident set size|Maximum resident set size|Elapsed \(wall clock\)' > "$stage/resources.txt" || true
(cd "$stage" && "${checksum[@]}" ./* > artifacts.sha256 && "${checksum[@]}" -c artifacts.sha256 >/dev/null)
test ! -e "$out/$id"
mv "$stage" "$out/$id"
printf 'Published %s\n' "$out/$id"
