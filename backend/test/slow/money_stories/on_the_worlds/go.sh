#!/bin/bash
# go.sh DB WORLD SEED [VAR=..]: one world with the reader, in the lane's own database
S=/tmp/claude-0/s/904877770551/scratchpad; . $S/lane.sh studentapp
cd /tmp/claude-0/s/904877770551/scratchpad/studentapp/app6/backend
db=$1 w=$2 s=$3; shift 3
export DATABASE_URL=postgres://postgres:postgres@localhost/hicoach_sim_studentapp_$db APP=$PWD OUT=$S/studentapp/w-out FAULTS=0 FR=0
mkdir -p $OUT; [ $# -gt 0 ] && export "$@"
ruby $S/studentapp/worlds4/run.rb $w $s > $OUT/run-$w-$s.txt 2>&1
