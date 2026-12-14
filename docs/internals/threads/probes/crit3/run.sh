#!/bin/bash
# usage: run.sh : builds and runs the round-3 critic's two models, each as the design has it and with the fix
here="$(cd "$(dirname "$0")" && pwd)"
cd "$here"
for v in joinpark joinpark_counts pairjoin pairjoin_by_id; do
    ./build.sh "$v.mlx" > /dev/null
    timeout 120 "./$v" 2> "$v.txt"
    echo "$v: exits $?"
done
