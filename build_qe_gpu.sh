#!/usr/bin/env bash
# Build Quantum ESPRESSO 7.6 with GPU support (OpenACC + CUDA Fortran) using the NVIDIA HPC SDK.
#
# These are the commands that produced the working build on the reference machine
# (RTX PRO 4000 Blackwell, compute capability 12.0, see README.md). They were run as three
# separate scripts there; this file joins them, with personal paths replaced by variables.
#
# Set these before running (all paths are your choice):
#   WORK          folder for downloads, sources and build trees      (default: $PWD/qe-gpu-work)
#   NVHPC_ROOT    install folder of the NVIDIA HPC SDK               (default: $WORK/nvhpc)
#   BUILD_ENV     conda environment with cmake, ninja, cpp, OpenBLAS (default: $WORK/build-env)
#   QE_GPU_PREFIX install folder of QE                               (default: $WORK/qe-7.6-gpu)
#   GPU_ARCH      QE_GPU_ARCHS value; sm_120 = Blackwell RTX PRO     (default: sm_120)
#   MAMBA         mamba or conda executable                          (default: mamba)
#
# Change GPU_ARCH for other cards: e.g. sm_80 (A100), sm_90 (H100). Only sm_120 was built
# and tested here; other values are unverified.
set -euo pipefail

WORK="${WORK:-$PWD/qe-gpu-work}"
NVHPC_ROOT="${NVHPC_ROOT:-$WORK/nvhpc}"
BUILD_ENV="${BUILD_ENV:-$WORK/build-env}"
QE_GPU_PREFIX="${QE_GPU_PREFIX:-$WORK/qe-7.6-gpu}"
GPU_ARCH="${GPU_ARCH:-sm_120}"
MAMBA="${MAMBA:-mamba}"
NVHPC_VERSION=26.9
CUDA_VERSION=12.9     # the driver supports CUDA 13.2; 12.9 was chosen as it is the CUDA bundled
                      # with NVHPC 26.9 that also generates sm_120 code
NPROC="${NPROC:-$(nproc)}"
mkdir -p "$WORK/downloads" "$WORK/src"

# --- 0) Downloads -------------------------------------------------------------------------
cd "$WORK/downloads"
[ -f q-e-qe-7.6.tar.gz ] || curl -LO https://gitlab.com/QEF/q-e/-/archive/qe-7.6/q-e-qe-7.6.tar.gz
[ -f nvhpc_2026_269_Linux_x86_64_cuda_multi.tar.gz ] || \
  curl -LO https://developer.download.nvidia.com/hpc-sdk/26.9/nvhpc_2026_269_Linux_x86_64_cuda_multi.tar.gz
# sha256 of the QE tarball that was used:
echo "945c8f16ab330c8f0b30f4de1a9a088b85038476fcd819394e641f4d2d8b7d51  q-e-qe-7.6.tar.gz" | sha256sum -c -

# --- 1) Build tools (conda-forge) -----------------------------------------------------------
# The reference machine used one shared conda environment for several GPU builds; QE needs
# only cmake, ninja, a C preprocessor (cpp from gcc) and BLAS/LAPACK from it. The full
# package list that was installed is kept here unchanged. Versions that ended up in it:
# cmake 4.4.4, ninja 1.13.2, gcc/cpp 14.4.0, OpenBLAS 0.3.34 (libblas 3.11.0), OpenMPI 5.0.11.
[ -d "$BUILD_ENV/conda-meta" ] || \
"$MAMBA" create -y -q -p "$BUILD_ENV" -c conda-forge --override-channels \
  "cuda-version=12.9" cuda-nvcc cuda-cudart-dev cuda-libraries-dev cuda-nvtx-dev cuda-profiler-api \
  "gxx=14" "gfortran=14" "openmpi=5" cmake ninja make pkg-config \
  fftw hdf5 libaec "libblas=*=*openblas" liblapack python=3.11 cython numpy zlib curl

# --- 2) NVIDIA HPC SDK 26.9 (nvfortran, OpenACC, CUDA Fortran, HPC-X Open MPI) ---------------
if [ ! -x "$NVHPC_ROOT/Linux_x86_64/$NVHPC_VERSION/compilers/bin/nvfortran" ]; then
  cd "$WORK/src"
  tar -xzf "$WORK/downloads/nvhpc_2026_269_Linux_x86_64_cuda_multi.tar.gz"
  cd nvhpc_2026_269_Linux_x86_64_cuda_multi
  NVHPC_SILENT=true NVHPC_INSTALL_DIR="$NVHPC_ROOT" NVHPC_INSTALL_TYPE=single ./install
  cd .. && rm -rf nvhpc_2026_269_Linux_x86_64_cuda_multi
fi
NVC="$NVHPC_ROOT/Linux_x86_64/$NVHPC_VERSION"

# Environment for the QE build. PATH is set from scratch so that no other compiler or MPI is
# picked up. git must be on PATH: QE's cmake clones the wannier90 and mbd submodules with it
# (on the reference machine git 2.56 came from a separate tools folder; any recent git works).
GIT_DIR_ON_PATH="$(dirname "$(command -v git)")"
export PATH="$NVC/comm_libs/mpi/bin:$NVC/compilers/bin:$BUILD_ENV/bin:$GIT_DIR_ON_PATH:/usr/local/bin:/usr/bin:/bin"
export LD_LIBRARY_PATH="$NVC/comm_libs/mpi/lib:$NVC/compilers/lib:$NVC/math_libs/$CUDA_VERSION/lib64:$NVC/cuda/$CUDA_VERSION/lib64"
unset CC CXX FC CONDA_PREFIX

# --- 3) Quantum ESPRESSO 7.6 (GPU) ------------------------------------------------------------
QE_SRC="$WORK/src/q-e-qe-7.6"
[ -d "$QE_SRC" ] || tar -xzf "$WORK/downloads/q-e-qe-7.6.tar.gz" -C "$WORK/src"
rm -rf "$QE_SRC/build-gpu"; mkdir "$QE_SRC/build-gpu"; cd "$QE_SRC/build-gpu"
cmake .. -G Ninja \
  -D CMAKE_C_COMPILER=mpicc -D CMAKE_Fortran_COMPILER=mpif90 \
  -D "QE_GPU=openacc;cuda" -D QE_GPU_ARCHS="$GPU_ARCH" -D QE_ENABLE_MPI_GPU_AWARE=ON \
  -D NVFORTRAN_CUDA_VERSION=$CUDA_VERSION \
  -D QE_ENABLE_OPENMP=OFF -D QE_FFTW_VENDOR=Internal \
  -D CMAKE_INSTALL_PREFIX="$QE_GPU_PREFIX"
ninja -j "$NPROC"
ninja install

# Runtime environment read by launchers/pw-gpu.x
cat > "$QE_GPU_PREFIX/env.sh" <<ENV
export PATH="$NVC/comm_libs/mpi/bin:\$PATH"
export LD_LIBRARY_PATH="$NVC/comm_libs/mpi/lib:$NVC/compilers/lib:$NVC/math_libs/$CUDA_VERSION/lib64:$NVC/cuda/$CUDA_VERSION/lib64:\${LD_LIBRARY_PATH:-}"
ENV
echo "OK: QE GPU build installed in $QE_GPU_PREFIX"
