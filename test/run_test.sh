#!/usr/bin/env bash
# Run the test inputs with a CPU and a GPU pw.x and compare the results.
#
# Required:
#   ESPRESSO_PSEUDO   folder with Au_ONCV_PBE-1.0.oncvpsp.upf and Hg.us.z_12.uspp.gbrv.v1.upf
# Optional (defaults shown):
#   PW_CPU="mpirun -np 4 pw.x"    command that runs a CPU build of pw.x
#   PW_GPU="mpirun -np 1 pw.x"    command that runs the GPU build of pw.x
#   OUT=./out                     where the outputs go
#
# Example:
#   ESPRESSO_PSEUDO=$HOME/pseudo \
#   PW_CPU="mpirun -np 4 $QE_CPU_PREFIX/bin/pw.x" \
#   PW_GPU="mpirun -np 1 $QE_GPU_PREFIX/bin/pw.x" \
#   ./run_test.sh
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
: "${ESPRESSO_PSEUDO:?set ESPRESSO_PSEUDO to the folder with the pseudopotentials (see test/README.md)}"
PW_CPU="${PW_CPU:-mpirun -np 4 pw.x}"
PW_GPU="${PW_GPU:-mpirun -np 1 pw.x}"
OUT="${OUT:-$PWD/out}"
export ESPRESSO_PSEUDO OMP_NUM_THREADS=1
mkdir -p "$OUT"

for f in "$HERE"/inputs/*.in; do
  name="$(basename "$f" .in)"
  for engine in cpu gpu; do
    cmd="PW_${engine^^}"
    o="$OUT/${name}.${engine}.out"
    export ESPRESSO_TMPDIR="$OUT/tmp_${name}_${engine}"
    echo "running $name on $engine: ${!cmd} -in $f > $o"
    # shellcheck disable=SC2086
    ${!cmd} -in "$f" > "$o" 2>&1 || echo "  pw.x exited with an error, see $o"
    rm -rf "$ESPRESSO_TMPDIR"
  done
done

python3 "$HERE/compare.py" "$OUT"
