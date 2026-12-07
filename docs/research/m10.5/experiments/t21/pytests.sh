#!/bin/bash
# pytests.sh <copy> <log dir> [shard...]: the procgen Python tests of one copy, in scripts/python_shards.py's shards, three at a time.
C=$1; P=$2; mkdir -p "$P"; cd "$C" || exit 1
PY=/media/bonnet/Code/space-combat-sim/.venv/bin/python3
run() {
  mapfile -t mods < <(python3 scripts/python_shards.py modules "$1")
  $PY -m unittest "${mods[@]}" > "$P/py$1.log" 2>&1; echo "python shard $1 exit $?: $(tail -1 "$P/py$1.log")"
}
shards="${*:3}"; [[ -z "$shards" ]] && shards=$(python3 scripts/python_shards.py matrix | tr -d "[],")
n=0; for k in $shards; do run "$k" & n=$((n+1)); (( n % 3 == 0 )) && wait; done; wait
