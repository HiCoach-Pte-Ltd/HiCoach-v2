# go2.sh FROM TO: two processes in one slot, each on a database of this lane's own
. /tmp/claude-0/s/904877770551/scratchpad/lane.sh studentapp; export RAILS_ENV=test PARALLEL_WORKERS=1 STEP=2; B=$DATABASE_URL; HERE=/tmp/claude-0/s/904877770551/scratchpad/studentapp/money
cd /home/user/HiCoach-v2/.claude/worktrees/agent-ac3fa5fab2db35ac8/backend
two() { DATABASE_URL=${B}_test_0 N=0 SEEDS=$1..$2 bin/rails test $HERE/run.rb > $HERE/run0.log 2>&1 & DATABASE_URL=${B}_test_1 N=1 SEEDS=$(($1+1))..$2 bin/rails test $HERE/run.rb > $HERE/run1.log 2>&1; wait; }
heavy two $1 $2; tail -n 3 $HERE/run0.log $HERE/run1.log
