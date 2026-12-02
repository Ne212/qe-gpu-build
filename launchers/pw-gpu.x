#!/usr/bin/env bash
# pw-gpu.x: run the GPU build of pw.x (QE 7.6, NVHPC 26.9, CUDA 12.9).
# Cleaned copy of the launcher used on the reference machine. The original sources a shared
# helper file and the env.sh written by build_qe_gpu.sh; the helper logic is inlined here.
#
#   NP=<n> pw-gpu.x -in scf.in > scf.out     n MPI ranks, one rank per GPU (default: 1, no mpirun)
#
# Needs QE_GPU_PREFIX (the install folder given to build_qe_gpu.sh).
: "${QE_GPU_PREFIX:?set QE_GPU_PREFIX to the QE GPU install folder}"
. "$QE_GPU_PREFIX/env.sh"          # NVHPC MPI on PATH, NVHPC/CUDA 12.9 libraries on LD_LIBRARY_PATH
if [ -n "${NP:-}" ] && [ "$NP" -gt 1 ] 2>/dev/null && command -v mpirun >/dev/null; then
  export OMP_NUM_THREADS="${OMP_NUM_THREADS:-1}"
  exec mpirun -np "$NP" "$QE_GPU_PREFIX/bin/pw.x" "$@"
fi
exec "$QE_GPU_PREFIX/bin/pw.x" "$@"
