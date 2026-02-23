#!/usr/bin/env zsh
for i in {2..$(cat objs.log|wc -l)}; do
 \dwdiff -3 --color <(sed -n "$((i-1))p" objs.log) <(sed -n "${i}p" objs.log); echo ~~
done | grep -v "======================================================================"
