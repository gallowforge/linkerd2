#!/usr/bin/env bash
# usage: cases.sh <linkerd binary> <output folder>
# Runs `linkerd install-cni` with a stdout that works and with several that do not,
# and prints the exit code and what was written. Run on a GitHub runner (uses sudo for a 4 KiB tmpfs).
set -u
L=$1
O=$2
mkdir -p "$O"

echo "## binary"
"$L" version --client --short
sha256sum "$L" | cut -c1-64

echo "## 1 control: stdout is a file on a disk with room"
"$L" install-cni > "$O/control.yaml" 2> "$O/control.err"; echo "exit=$?"
echo "bytes=$(wc -c < "$O/control.yaml") sha256=$(sha256sum "$O/control.yaml" | cut -c1-64)"
echo "kinds: $(grep -E '^kind:' "$O/control.yaml" | sort | uniq -c | tr -s ' ' | tr '\n' ';')"
echo "stderr bytes=$(wc -c < "$O/control.err")"

echo "## 2 stdout is /dev/full"
"$L" install-cni > /dev/full 2> "$O/devfull.err"; echo "exit=$?"
echo "stderr: $(wc -c < "$O/devfull.err") bytes, first line: $(head -n 1 "$O/devfull.err")"

echo "## 3 stdout is a file on a 4 KiB disk"
sudo mkdir -p /mnt/small
sudo mount -t tmpfs -o size=4k,mode=1777 tmpfs /mnt/small
"$L" install-cni > /mnt/small/cni.yaml 2> "$O/small.err"; echo "exit=$?"
echo "bytes=$(wc -c < /mnt/small/cni.yaml)"
echo "kinds: $(grep -E '^kind:' /mnt/small/cni.yaml | sort | uniq -c | tr -s ' ' | tr '\n' ';')"
echo "stderr: $(wc -c < "$O/small.err") bytes, first line: $(head -n 1 "$O/small.err")"
cp /mnt/small/cni.yaml "$O/small.yaml"
echo "lines '      volumes:' in the complete manifest: $(grep -c '^      volumes:' "$O/control.yaml"), in this file: $(grep -c '^      volumes:' "$O/small.yaml")"
echo "is this file the start of the complete manifest: $(cmp -s -n "$(wc -c < "$O/small.yaml")" "$O/control.yaml" "$O/small.yaml" && echo yes || echo no)"
python3 - "$O/small.yaml" <<'PY'
import sys
try:
    import yaml
except ImportError:
    print("yaml parse: PyYAML not present, not checked"); sys.exit(0)
try:
    docs = [d for d in yaml.safe_load_all(open(sys.argv[1])) if d]
    print("yaml parse: ok,", len(docs), "documents:", ", ".join(d.get("kind", "?") for d in docs))
except Exception as e:
    print("yaml parse: error:", str(e).splitlines()[0])
PY

echo "## 4 stdout is a second file on the same disk, now full"
"$L" install-cni > /mnt/small/cni2.yaml 2> "$O/full.err"; echo "exit=$?"
echo "bytes=$(wc -c < /mnt/small/cni2.yaml)"
echo "stderr: $(wc -c < "$O/full.err") bytes, first line: $(head -n 1 "$O/full.err")"
sudo umount /mnt/small

echo "## 5 stdout is closed"
"$L" install-cni >&- 2> "$O/closed.err"; echo "exit=$?"
echo "stderr: $(wc -c < "$O/closed.err") bytes, first line: $(head -n 1 "$O/closed.err")"

echo "## 6 stdout is a pipe whose reader has gone"
python3 - "$L" <<'PY'
import os, subprocess, sys
r, w = os.pipe()
os.close(r)
p = subprocess.run([sys.argv[1], "install-cni"], stdout=w, stderr=subprocess.PIPE)
print("returncode=%d (negative = killed by that signal)" % p.returncode)
print("stderr: %d bytes" % len(p.stderr))
PY

echo "## 7 sister commands with stdout /dev/full"
for c in "install --crds --ignore-cluster" "install --ignore-cluster" "viz install --ignore-cluster" "multicluster install --ignore-cluster"; do
  # shellcheck disable=SC2086
  "$L" $c > /dev/full 2> "$O/sister.err"; rc=$?
  echo "linkerd $c: exit=$rc stderr first line: $(head -n 1 "$O/sister.err")"
  # shellcheck disable=SC2086
  "$L" $c 2> /dev/null | wc -c | sed "s/^/linkerd $c: bytes on a working stdout=/"
done
