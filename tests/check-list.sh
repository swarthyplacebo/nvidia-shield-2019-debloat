#!/usr/bin/env bash
# Lints packages.tsv: valid tiers, no duplicates, nothing both protected and removable, every group described.
set -u
F="${1:-$(dirname "$0")/../packages.tsv}"
awk -F'|' '
  function bad(m) { print "LIST ERROR line " NR ": " m; err = 1 }
  /^[ \t]*(#|$)/ { next }
  /^@/ {
    t = substr($1, 2); if (t !~ /^(recommended|optional|advanced|updates)$/) bad("bad group tier " t)
    if ($2 == "" || $3 == "") bad("group needs name and description")
    gd[t "/" $2] = 1; next
  }
  {
    if (NF < 3) { bad("need tier|group|package"); next }
    if ($1 !~ /^(recommended|optional|advanced|updates|protected)$/) bad("bad tier " $1)
    if ($3 !~ /^[A-Za-z0-9_.]+$/) bad("bad package name " $3)
    if ($3 in seen) bad("duplicate package " $3); seen[$3] = $1
    if ($1 != "protected") used[$1 "/" $2] = 1
  }
  END {
    for (k in used) if (!(k in gd)) { print "LIST ERROR: group " k " has packages but no @description"; err = 1 }
    for (k in gd) if (!(k in used)) { print "LIST ERROR: group " k " is described but empty"; err = 1 }
    exit err
  }' "$F"
