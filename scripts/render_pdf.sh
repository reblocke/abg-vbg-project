#!/usr/bin/env bash
# Run-specific private outputs. Prior runs are never moved or overwritten.
set -euo pipefail
umask 077
root=$(cd "$(dirname "$0")/.." && pwd -P)
dest=${ABG_OUTPUT_ROOT:-"$root/Results/streamlined"}
data=$(cd "${ABG_DATA_DIR:-$root/data}" && pwd -P)
checkpoint_root=${ABG_CHECKPOINT_ROOT:-"$dest/.checkpoints"}
release=${ABGVBG_MORTALITY_V3_RELEASE_DIR:-}
if [[ -n "$release" ]]; then
  release=$(cd -- "$release" && pwd -P)
  export ABGVBG_MORTALITY_V3_RELEASE_DIR="$release"
fi
# Resolve directories, including existing symlink components, before writing.
resolve_path() { Rscript --vanilla -e 'cat(normalizePath(commandArgs(TRUE)[1],mustWork=TRUE))' "$1"; }
safe_output() {
  local candidate="$1" ancestor
  ancestor="$candidate"
  while [[ ! -e "$ancestor" ]]; do ancestor=$(dirname "$ancestor"); done
  ancestor=$(resolve_path "$ancestor")
  case "$ancestor/" in "$data/"*) echo "Output must be outside the input tree" >&2; return 2;; esac
  if [[ -n "$release" ]]; then
    case "$ancestor/" in "$release/"*) echo "Output must be outside the mortality release" >&2; return 2;; esac
  fi
}
safe_output "$dest"
safe_output "$checkpoint_root"
mkdir -p -- "$dest" "$checkpoint_root"
dest=$(cd "$dest" && pwd -P)
checkpoint_root=$(cd -- "$checkpoint_root" && pwd -P)
run=$(mktemp -d "$dest/analysis-$(date -u +%Y%m%dT%H%M%SZ)-XXXXXXXX")
export ABG_DATA_DIR="$data" ABG_RUN_DIR="$run" RENV_PROJECT="$root"
export ABG_CHECKPOINT_ROOT="$checkpoint_root"
export R_PROFILE_USER=${R_PROFILE_USER:-"$root/.Rprofile"}
export VECLIB_MAXIMUM_THREADS=1 OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1
cp "$root/Code Drafts/ABG-VBG-analysis.qmd" "$run/ABG-VBG-analysis.qmd"
printf '%q ' "$0" "$@" > "$run/command.txt"
printf '\n' >> "$run/command.txt"
echo "Run directory $run"
cd "$run"
timer=(-p)
if [[ $(uname -s) == Darwin ]]; then timer=(-l); fi
/usr/bin/time "${timer[@]}" quarto render ABG-VBG-analysis.qmd --to pdf --output manuscript.pdf "$@" > render.log 2>&1 &
job=$!
monitor() {
  echo 'unix_time,processes,rss_kib'
  while kill -0 "$job" 2>/dev/null; do
    ps -axo pid=,ppid=,rss= | awk -v root="$job" -v now="$(date +%s)" '
      {parent[$1]=$2; rss[$1]=$3}
      END {for (p in rss) {v=p; while(v!=root && v>1 && (v in parent)) v=parent[v];
        if(v==root){n++; sum+=rss[p]}} print now "," n+0 "," sum+0}'
    sleep 2
  done
}
monitor > resources.csv &
monitor_pid=$!
trap 'kill "$monitor_pid" 2>/dev/null || true' EXIT
if ! wait "$job"; then
  tail -24 render.log >&2
  exit 1
fi
wait "$monitor_pid" || true
pdftotext -layout manuscript.pdf manuscript.txt
pdfinfo manuscript.pdf > pdfinfo.txt
Rscript --vanilla "$root/tests/e2e/check_report.R" "$run" > postflight.txt
shasum -a 256 ./*.csv ./*.pdf ./run.json ./ABG-VBG-analysis.qmd ./postflight.txt ./command.txt ./render.log ./pdfinfo.txt ./manuscript.txt > artifacts.sha256
shasum -a 256 -c artifacts.sha256 > integrity.txt
echo "Verified $run/manuscript.pdf"
