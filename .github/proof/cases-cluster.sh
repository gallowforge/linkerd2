#!/usr/bin/env bash
# usage: cases-cluster.sh <linkerd binary> <scratch folder>
# Runs `linkerd multicluster link-gen` and `linkerd multicluster link` against the current
# cluster with a stdout that works and with several that do not. Run on a GitHub runner
# (uses sudo for a 4 KiB tmpfs). The manifests hold a service account token of the
# throwaway cluster, so only their size, hash and kinds are printed; the scratch folder
# is not uploaded.
set -u
L=$1
O=$2
mkdir -p "$O"

echo "## binary"
"$L" version --client --short

errline() { echo "stderr: $(wc -c < "$1") bytes, first Error line: $(grep -m 1 '^Error' "$1")"; }

one() {
  name=$1; shift
  echo "## $name 1 control: stdout is a file on a disk with room"
  "$L" "$@" > "$O/$name.yaml" 2> "$O/$name.control.err"; echo "exit=$?"
  echo "bytes=$(wc -c < "$O/$name.yaml") sha256=$(sha256sum "$O/$name.yaml" | cut -c1-64)"
  echo "kinds: $(grep -E '^kind:' "$O/$name.yaml" | sort | uniq -c | tr -s ' ' | tr '\n' ';')"
  errline "$O/$name.control.err"

  echo "## $name 2 stdout is /dev/full"
  "$L" "$@" > /dev/full 2> "$O/$name.devfull.err"; echo "exit=$?"
  errline "$O/$name.devfull.err"

  echo "## $name 3 stdout is a file on a 4 KiB disk"
  sudo mkdir -p /mnt/small
  sudo mount -t tmpfs -o size=4k,mode=1777 tmpfs /mnt/small
  "$L" "$@" > /mnt/small/out.yaml 2> "$O/$name.small.err"; echo "exit=$?"
  echo "bytes=$(wc -c < /mnt/small/out.yaml)"
  echo "kinds: $(grep -E '^kind:' /mnt/small/out.yaml | sort | uniq -c | tr -s ' ' | tr '\n' ';')"
  echo "is this file the start of the complete manifest: $(cmp -s -n "$(wc -c < /mnt/small/out.yaml)" "$O/$name.yaml" /mnt/small/out.yaml && echo yes || echo no)"
  errline "$O/$name.small.err"

  echo "## $name 4 stdout is a second file on the same disk, now full"
  "$L" "$@" > /mnt/small/out2.yaml 2> "$O/$name.full.err"; echo "exit=$?"
  echo "bytes=$(wc -c < /mnt/small/out2.yaml)"
  errline "$O/$name.full.err"
  sudo umount /mnt/small
}

one link-gen multicluster link-gen --cluster-name east --gateway=false
one link-gen-json multicluster link-gen --cluster-name east --gateway=false -o json
one link multicluster link --cluster-name east --gateway=false
