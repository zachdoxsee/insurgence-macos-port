#!/bin/zsh
# run.sh [seconds] - launch the game under mkxp-z, capture stdout/stderr to
# port_tools/last_run.log, and kill it after N seconds (default 25).
cd "${0:A:h}/.." || exit 1
secs=${1:-25}
log=port_tools/last_run.log
./mkxp-z.aarch64.app/Contents/MacOS/bundle_mkxp-z >"$log" 2>&1 &
pid=$!
for i in $(seq 1 $secs); do
  sleep 1
  kill -0 $pid 2>/dev/null || break
done
if kill -0 $pid 2>/dev/null; then
  kill $pid; sleep 1; kill -9 $pid 2>/dev/null
  echo "[run.sh] still running after ${secs}s - killed" >>"$log"
else
  wait $pid; echo "[run.sh] exited with status $?" >>"$log"
fi
cat "$log"
