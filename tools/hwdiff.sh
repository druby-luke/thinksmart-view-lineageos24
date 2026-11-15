#!/usr/bin/env bash
# Compare two hwtest reports: shows tests whose result differs (e.g. baseline vs new build).
# Usage: tools/hwdiff.sh tests/reports/<A>/report.md tests/reports/<B>/report.md
set -u
ext() { awk -F'|' 'NR>7 && NF>3 {gsub(/ /,"",$2); gsub(/ /,"",$3); print $2"\t"$3}' "$1" | sort; }
join -t $'\t' -a1 -a2 -e MISSING -o 0,1.2,2.2 <(ext "$1") <(ext "$2") |
  awk -F'\t' 'BEGIN{printf "%-22s %-8s %-8s\n","test","A","B"} $2!=$3 {flag=($3=="MISSING")?"  (not run)":($2=="PASS"&&$3!="PASS")?"  <-- REGRESSION":""; printf "%-22s %-8s %-8s%s\n",$1,$2,$3,flag}'
