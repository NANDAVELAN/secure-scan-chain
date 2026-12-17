#!/usr/bin/env bash
# Runs every self-checking testbench in sim/ against the RTL in rtl/.
# A testbench passes when it prints "TESTBENCH: ALL TESTS PASSED" (or ALL CHECKS)
# and no FAIL or TIMEOUT line.
#
# Usage:  scripts/run_regression.sh              # Icarus Verilog (default)
#         SIM=xsim scripts/run_regression.sh     # Vivado simulator
#         scripts/run_regression.sh tb_scan_lock tb_zeroize   # only these
#
# Icarus runs with default flags on purpose: tb_scan_attack.v uses `matches`
# as an identifier, which is reserved under -g2012.
set -u
cd "$(dirname "$0")/.."
SIM=${SIM:-iverilog}
LOGS=build/logs
mkdir -p "$LOGS"
RTL=$(ls rtl/*.v)

# tb_attack_probe only prints what an attacker can see; it is not pass/fail.
if [ $# -gt 0 ]; then TBS="$*"; else
  TBS=$(grep -l -E "TESTBENCH: (ALL TESTS|ALL CHECKS) PASSED" sim/tb_*.v | xargs -n1 basename | sed 's/\.v$//')
fi

run_xsim_tool() {  # xvlog/xelab/xsim are .bat files on Windows
  local tool=$1; shift
  if command -v "$tool" >/dev/null 2>&1; then "$tool" "$@"; else "$tool.bat" "$@"; fi
}

pass=0; fail=0
for tb in $TBS; do
  log=$LOGS/$tb.log
  if [ "$SIM" = xsim ]; then
    dir=build/xsim/$tb; mkdir -p "$dir"
    ( cd "$dir" &&
      run_xsim_tool xvlog -i ../../../rtl $(printf '../../../%s ' $RTL) ../../../sim/$tb.v > compile.log 2>&1 &&
      run_xsim_tool xelab -debug off -s snap $tb >> compile.log 2>&1 ) || { echo "COMPILE-FAIL  $tb  (see $dir/compile.log)"; fail=$((fail+1)); continue; }
    ( cd "$dir" && timeout 900 bash -c 'run() { if command -v xsim >/dev/null 2>&1; then xsim "$@"; else xsim.bat "$@"; fi; }; run snap -R' ) > "$log" 2>&1
  else
    if ! iverilog -I rtl -o build/$tb.vvp -s $tb $RTL sim/$tb.v > "$LOGS/$tb.compile" 2>&1; then
      echo "COMPILE-FAIL  $tb  (see $LOGS/$tb.compile)"; fail=$((fail+1)); continue
    fi
    timeout 900 vvp build/$tb.vvp > "$log" 2>&1
  fi
  if grep -Eq "TESTBENCH: (ALL TESTS|ALL CHECKS) PASSED" "$log" &&
     ! grep -Eq "GLOBAL TIMEOUT|^FAIL|RESULT: FAIL|TEST\(S\) FAILED" "$log"; then
    echo "PASS          $tb"; pass=$((pass+1))
  else
    echo "FAIL          $tb  (see $log)"; fail=$((fail+1))
  fi
done
echo "----"
echo "passed=$pass failed=$fail"
[ $fail -eq 0 ]
