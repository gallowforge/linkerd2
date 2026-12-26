#!/usr/bin/env bash
# usage: sweep.sh <complete manifest> <result.tsv>
# For every length N from 0 to the size of the manifest: the first N bytes go to
# `kubectl apply --dry-run=server`. One line per N: N, exit code, objects accepted,
# their kinds, first other line of the output.
set -u
M=$1
OUT=$2
size=$(wc -c < "$M")
W=$(mktemp -d)
export M W

one() {
  n=$1
  head -c "$n" "$M" > "$W/p$n.yaml"
  out=$(kubectl apply --dry-run=server -f "$W/p$n.yaml" 2>&1); rc=$?
  ok=$(printf '%s\n' "$out" | grep -c '(server dry run)')
  kinds=$(printf '%s\n' "$out" | grep '(server dry run)' | sed -E 's#^([a-z.0-9]+)/.*#\1#' | sort | tr '\n' ',')
  err=$(printf '%s\n' "$out" | grep -v '(server dry run)' | head -n 1 | sed "s#$W/##g" | cut -c1-140 | tr '\t' ' ')
  printf '%s\t%s\t%s\t%s\t%s\n' "$n" "$rc" "$ok" "$kinds" "$err"
}
export -f one

seq 0 "$size" | xargs -P 8 -I{} bash -c 'one {}' > "$OUT.unsorted"
sort -n "$OUT.unsorted" > "$OUT"
echo "cut points tested: $(wc -l < "$OUT") (0 to $size bytes)"
echo "by exit code of kubectl and number of objects it accepted:"
awk -F'\t' '{k="exit " $2 ", " $3 " objects"; c[k]++} END {for (k in c) print c[k] "\t" k}' "$OUT" | sort -t, -k1,1 -k2,2n
echo "exit 0 with fewer than 6 objects: $(awk -F'\t' '$2==0 && $3<6' "$OUT" | wc -l)"
echo "exit 0 with 6 objects but not the complete file: $(awk -F'\t' -v s="$size" '$2==0 && $3==6 && $1<s' "$OUT" | wc -l)"
echo "exit 0 without a daemonset among the accepted objects: $(awk -F'\t' '$2==0 && $4 !~ /daemonset/' "$OUT" | wc -l)"
