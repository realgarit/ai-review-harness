#!/usr/bin/env bash
# Keep reports outside the read-only source mount in CI.
set -euo pipefail
umask 077
source_dir=$(cd "${SOURCE_DIR:-.}" && pwd)
files=()
add_file() {
  [[ "$1" != /* && "/$1/" != */../* ]] || return 2
  if [[ -f "$source_dir/$1" && ! -L "$source_dir/$1" ]]; then
    files+=("./$1")
  fi
}
if [[ -f changed-files.z ]]; then
  while IFS= read -r -d '' file; do add_file "$file"; done < changed-files.z
  [[ -z "$file" ]] || { echo "Incomplete path manifest." >&2; exit 1; }
else
  while IFS= read -r file; do add_file "$file"; done < changed-files.txt
fi
rm -f semgrep.json
report=$(mktemp)
trap 'rm -f "$report"' EXIT
if (( ${#files[@]} )); then
  docker run --rm -v "$source_dir:/src:ro" -w /src \
    semgrep/semgrep@sha256:6e1b04340e60e910fbb4ddbf3c857ab0918f064417ad5ac530014ccb3cf8c8f1 \
    semgrep scan --no-git-ignore --x-ignore-semgrepignore-files --disable-nosem \
    --disable-version-check --metrics=off --config=p/security-audit \
    --config=p/secrets --config=p/owasp-top-ten --json -- "${files[@]}" > "$report"
  python3 - "$report" <<'PY'
import json, sys
with open(sys.argv[1]) as stream:
    report = json.load(stream)
if not isinstance(report.get("results"), list) or report.get("errors"):
    sys.exit("Semgrep returned an incomplete scan.")
PY
else
  printf '{"results":[]}\n' > "$report"
fi
mv "$report" semgrep.json
