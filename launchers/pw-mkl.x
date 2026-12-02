#!/usr/bin/env bash
# pw-mkl.x: run the CPU build of pw.x (QE 7.6, gfortran 13, Intel MKL, OpenMPI 5) used as the
# CPU reference in test/. Cleaned copy of the launcher used on the reference machine; the shared
# helper file it sources is inlined here.
#
#   NP=<n> pw-mkl.x -in scf.in > scf.out     n MPI ranks (default: 1, no mpirun)
#
# Needs:
#   QE_CPU_PREFIX   install folder of the CPU build (contains bin/pw.x)
#   QE_CPU_ENV      conda environment it was built in (gfortran 13, openmpi, mkl-devel);
#                   its mpirun is used, and its activate.d scripts are sourced like `conda activate`
# How that build was configured: see README.md, "CPU reference build".
: "${QE_CPU_PREFIX:?set QE_CPU_PREFIX}" "${QE_CPU_ENV:?set QE_CPU_ENV}"
export CONDA_PREFIX="$QE_CPU_ENV" PATH="$QE_CPU_ENV/bin:$PATH"
for f in "$QE_CPU_ENV"/etc/conda/activate.d/*.sh; do
  [ -r "$f" ] && . "$f" >/dev/null 2>&1
done
export MKL_NUM_THREADS=1
if [ -n "${NP:-}" ] && [ "$NP" -gt 1 ] 2>/dev/null && command -v mpirun >/dev/null; then
  export OMP_NUM_THREADS="${OMP_NUM_THREADS:-1}"
  exec mpirun -np "$NP" "$QE_CPU_PREFIX/bin/pw.x" "$@"
fi
exec "$QE_CPU_PREFIX/bin/pw.x" "$@"
