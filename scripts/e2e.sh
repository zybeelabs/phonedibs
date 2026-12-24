#!/bin/bash
# End-to-end checks with real processes and no phone. Usage: scripts/e2e.sh [CHECK ...]
cd "$(dirname "$0")/.." || exit 1
phonedibs="$PWD/.build/release/phonedibs"
all="overlap crash pause kick ghost coldstart idle memory"
if [ $# -ne 1 ]; then
  for c in ${*:-$all}; do "$0" "$c" & done
  bad=0; for job in $(jobs -p); do wait "$job" || bad=1; done
  exit $bad
fi
work=$(mktemp -d); cd "$work" || exit 1
export PHONEDIBS_HOME=h PHONEDIBS_IDLE_EXIT=20 PHONEDIBS_TOUCH=0
trap '"$phonedibs" stop >/dev/null 2>&1; rm -rf "$work"' EXIT
ok() { echo "ok    $check: $*"; exit 0; }
bad() { echo "FAIL  $check: $*"; exit 1; }
until_file() { for _ in $(seq 200); do [ -s "$1" ] && return; sleep 0.05; done; bad "$1 never appeared"; }
check=$1
case $check in
overlap)
  for a in 1 2 3 4 5 6 7 8 9 10; do (
    for _ in 1 2 3 4 5 6 7 8 9 10; do
      "$phonedibs" exec --as "$a" --wait 60 -- sh -c 'mkdir busy 2>/dev/null || echo x >>overlaps; echo x >>runs; sleep 0.01; rmdir busy' || echo x >>errors
      "$phonedibs" release --as "$a" >/dev/null
    done ) & done; wait
  [ "$(wc -l <runs)" -eq 100 ] && [ ! -e overlaps ] && [ ! -e errors ] && ok "100 runs by 10 agents, never two at once"
  bad "runs $(wc -l <runs), overlaps $(cat overlaps 2>/dev/null | wc -l), errors $(cat errors 2>/dev/null | wc -l)" ;;
crash)
  "$phonedibs" exec --as a -- sh -c 'echo x >started; sleep 3; echo done >a' & a=$!
  until_file started; kill -9 "$(lsof -t h/lock | head -1)"; sleep 0.3
  "$phonedibs" exec --as b --wait 0.5 -- touch b 2>/dev/null; b=$?
  wait $a; a=$?
  [ $a -eq 0 ] && [ -e a ] && [ $b -eq 75 ] && [ ! -e b ] && ok "service killed; the holder went on, the other still waited"
  bad "holder exit $a, other exit $b" ;;
pause)
  "$phonedibs" exec --as a -- sh -c 'for i in $(seq 60); do echo x >>ticks; sleep 0.05; done' & a=$!
  until_file ticks; "$phonedibs" pause >/dev/null; sleep 0.4; one=$(wc -l <ticks); sleep 0.8; two=$(wc -l <ticks)
  "$phonedibs" exec --as b --wait 0.3 -- touch b 2>/dev/null; b=$?
  "$phonedibs" resume >/dev/null; wait $a; three=$(wc -l <ticks)
  [ "$one" -gt 0 ] && [ "$one" -eq "$two" ] && [ "$three" -eq 60 ] && [ $b -eq 75 ] && ok "agent froze, then finished; nobody else got in"
  bad "ticks $one $two $three, other exit $b" ;;
kick)
  "$phonedibs" exec --as a -- sh -c 'echo $$ >pid; sleep 20' 2>/dev/null & a=$!
  until_file pid; "$phonedibs" kick >/dev/null; "$phonedibs" exec --as b --wait 3 -- true; b=$?; wait $a; a=$?
  kill -0 "$(cat pid)" 2>/dev/null && bad "the evicted command still runs"
  [ $a -eq 70 ] && [ $b -eq 0 ] && ok "evicted command stopped with 70, the next one ran"
  bad "exit $a, next $b" ;;
ghost)
  "$phonedibs" exec --as a -- sh -c 'echo x >started; sleep 2' & a=$!; until_file started
  "$phonedibs" exec --as b -- touch ghost & b=$!; sleep 0.3; kill -9 $b; wait $b 2>/dev/null; wait $a; sleep 1
  [ ! -e ghost ] && ok "a waiter killed by its shell never runs"; bad "ran after its client was gone" ;;
coldstart)
  for _ in $(seq 20); do "$phonedibs" status >>out 2>>err & done; wait
  n=$(lsof -t h/lock | sort -u | wc -l | tr -d ' ')
  [ "$n" -eq 1 ] && [ "$(grep -c free out)" -eq 20 ] && ok "20 clients at once, one service"
  bad "services $n, answers $(grep -c free out): $(head -1 err)" ;;
idle)
  export PHONEDIBS_IDLE=1
  "$phonedibs" acquire --as a >/dev/null; "$phonedibs" exec --as b --wait 5 -- true; b=$?
  [ $b -eq 0 ] && ok "a forgotten phone moves on by itself"; bad "exit $b" ;;
memory)
  for _ in $(seq 200); do "$phonedibs" status >/dev/null; done; sleep 1
  pid=$(lsof -t h/lock | head -1)
  if [ "$(uname)" = Linux ]; then kb=$(awk '/^(Private_Dirty|Swap):/{s+=$2} END{print s}' "/proc/$pid/smaps_rollup")  # the nearest to a footprint
  else kb=$(footprint -p "$pid" | awk '/Footprint:/{for(i=1;i<NF;i++) if($i=="Footprint:"){v=$(i+1); if($(i+2)=="MB") v*=1024; print int(v); exit}}'); fi
  [ -n "$kb" ] && [ "$kb" -le 15360 ] && ok "service uses $((kb / 1024)).$((kb % 1024 * 10 / 1024)) MB after 200 calls"; bad "service uses ${kb:-?} KB" ;;
*) bad "unknown check" ;;
esac
