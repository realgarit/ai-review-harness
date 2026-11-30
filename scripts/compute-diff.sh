#!/usr/bin/env bash
# Run in the output directory. SOURCE_DIR defaults to the current checkout.
set -euo pipefail
umask 077
source_dir=${SOURCE_DIR:-.}
base=${BASE_SHA:-origin/${BASE_REF:?BASE_REF or BASE_SHA required}}
base=$(git -C "$source_dir" rev-parse --verify --end-of-options "$base^{commit}")
git -C "$source_dir" diff --no-ext-diff --no-textconv "$base"...HEAD -- > pr.diff
git -C "$source_dir" diff --name-only -z "$base"...HEAD -- > changed-files.z
git -C "$source_dir" diff --name-only "$base"...HEAD -- > changed-files.txt
