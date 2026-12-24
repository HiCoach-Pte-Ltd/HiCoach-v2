#!/bin/bash
W=$(dirname $0)
bash $W/go.sh 0 $1 & bash $W/go.sh 1 $2 & wait
