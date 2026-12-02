# Quantum ESPRESSO 7.6 GPU build (NVHPC + CUDA) on a Blackwell workstation

How Quantum ESPRESSO 7.6 was built with GPU support (OpenACC + CUDA Fortran, NVIDIA HPC SDK) on one
workstation, how it is run, and a small test that compares it with a CPU build. Written so the build can be
repeated on other machines, such as HybriLIT nodes.

Every version and option below was read from the build machine: CMake cache, build log, `ldd`/`readelf` of
the installed `pw.x`, `nvfortran --version`, `nvidia-smi` and `mpirun --version`. Steps that were not checked
are marked **unverified**.

## Reference machine

| | |
|---|---|
| CPU | Intel Xeon w5-2445 (10 cores / 20 threads), 125 GB RAM |
| GPU | 2 × NVIDIA RTX PRO 4000 Blackwell, 24 GB each, compute capability 12.0 (`sm_120`) |
| OS | Ubuntu 24.04.5 LTS, Linux 7.0.0-44-generic |
| NVIDIA driver | 595.99.02 (`nvidia-smi` reports CUDA 13.2) |
| NVIDIA HPC SDK | 26.9 (`nvfortran 26.9-0`), installed from `nvhpc_2026_269_Linux_x86_64_cuda_multi.tar.gz` |
| CUDA used by QE | 12.9, the copy bundled with NVHPC 26.9 (cuBLAS, cuFFT, cuSOLVER from `math_libs/12.9`) |
| MPI (compile, `mpirun`) | HPC-X Open MPI 5.0.10rc2 bundled with NVHPC (`comm_libs/hpcx`, hpcx-2.50); see [Known issues](#known-issues) for the MPI library loaded at run time |
| Quantum ESPRESSO | 7.6, GitLab tarball `q-e-qe-7.6.tar.gz` (sha256 `945c8f16ab330c8f0b30f4de1a9a088b85038476fcd819394e641f4d2d8b7d51`) |
| Build tools | CMake 4.4.4, Ninja 1.13.2, C preprocessor from conda-forge gcc 14.4.0 |
| CPU BLAS/LAPACK | OpenBLAS 0.3.34 (conda-forge `libblas 3.11.0 openblas`) |
| FFT | QE internal FFT on the CPU (`QE_FFTW_VENDOR=Internal`), cuFFT on the GPU |

### CMake configuration (from `CMakeCache.txt`)

| Option | Value |
|---|---|
| `CMAKE_BUILD_TYPE` | `Release` (set by QE because none was given) |
| `CMAKE_C_COMPILER` / `CMAKE_Fortran_COMPILER` | `mpicc` / `mpif90` of NVHPC HPC-X (wrapping `nvc` / `nvfortran`) |
| `QE_GPU` | `openacc;cuda` |
| `QE_GPU_ARCHS` | `sm_120` (`CMAKE_CUDA_ARCHITECTURES=120`) |
| `NVFORTRAN_CUDA_VERSION` | `12.9`; resulting nvfortran options: `-cuda -gpu=cuda12.9 -gpu=cc120` |
| `QE_ENABLE_MPI` / `QE_ENABLE_MPI_GPU_AWARE` / `QE_ENABLE_MPI_MODULE` | `ON` / `ON` / `ON` |
| `QE_ENABLE_OPENMP` | `OFF` |
| `QE_ENABLE_SCALAPACK` / `QE_ENABLE_ELPA` / `QE_ENABLE_LIBXC` | `OFF` / `OFF` / `OFF` |
| `QE_FFTW_VENDOR` | `Internal` |
| `QE_LAPACK_INTERNAL` | `OFF` (BLAS/LAPACK = OpenBLAS, found as `libblas.so` in the build-tools environment) |
| `QE_DEVICEXLIB_INTERNAL` / `QE_MBD_INTERNAL` | `ON` / `ON` |
| Compiler flags | C: `-fast -O3 -DNDEBUG`; Fortran: `-Mcache_align -Mlarge_arrays -Mbackslash -fast -O3` |

## Build

[`build_qe_gpu.sh`](build_qe_gpu.sh) holds the commands that produced the build. On the reference machine they
were run as three separate scripts (build tools, NVHPC + QE, launchers); the file joins them and replaces
personal paths with variables. The commands themselves produced the working build. The build log on the
reference machine shows all 4217 Ninja steps and `ninja install` finishing without errors. What has not been
run as one file is only the joining: the download step, the variable names and the `env.sh` name.

```bash
export WORK=$HOME/qe-gpu-work            # downloads, sources, build trees
export NVHPC_ROOT=$WORK/nvhpc            # NVIDIA HPC SDK install folder
export BUILD_ENV=$WORK/build-env         # conda env with cmake, ninja, cpp, OpenBLAS
export QE_GPU_PREFIX=$WORK/qe-7.6-gpu    # QE install folder
export GPU_ARCH=sm_120                   # sm_80 for A100, sm_90 for H100 (unverified)
./build_qe_gpu.sh
```

What the script does:

1. Downloads the QE 7.6 tarball from GitLab and NVHPC 26.9 from NVIDIA, and checks the QE tarball's sha256.
2. Creates a conda-forge environment with the build tools. Only cmake, ninja, `cpp` and OpenBLAS from it are used
   by QE. The full package list is the one installed on the reference machine, where the environment also served
   other GPU builds.
3. Installs NVHPC 26.9 (`NVHPC_INSTALL_TYPE=single`).
4. Sets `PATH` from scratch (NVHPC MPI wrappers, NVHPC compilers, build tools, `git`), so that no other compiler
   or MPI is picked up. QE's CMake needs `git` to clone the wannier90 and mbd submodules.
5. Runs the QE configuration and build:

   ```bash
   cmake .. -G Ninja \
     -D CMAKE_C_COMPILER=mpicc -D CMAKE_Fortran_COMPILER=mpif90 \
     -D "QE_GPU=openacc;cuda" -D QE_GPU_ARCHS=sm_120 -D QE_ENABLE_MPI_GPU_AWARE=ON \
     -D NVFORTRAN_CUDA_VERSION=12.9 \
     -D QE_ENABLE_OPENMP=OFF -D QE_FFTW_VENDOR=Internal \
     -D CMAKE_INSTALL_PREFIX="$QE_GPU_PREFIX"
   ninja -j "$(nproc)"
   ninja install
   ```

6. Writes `$QE_GPU_PREFIX/env.sh`, which the launcher reads.

On the reference machine the build had 4217 Ninja steps and finished without errors.

### HybriLIT and other clusters

**Unverified:** nothing here was tried on HybriLIT. If the cluster provides NVHPC and CUDA as environment modules,
load them instead of steps 1–4 and run step 5 with that module's `mpicc`/`mpif90`. Set `QE_GPU_ARCHS` to the cluster
GPUs, for example `sm_70` for V100, `sm_80` for A100 or `sm_90` for H100. Module names and versions were not checked.

## Running

[`launchers/pw-gpu.x`](launchers/pw-gpu.x) and [`launchers/pw-mkl.x`](launchers/pw-mkl.x) are cleaned copies of the
launchers used on the reference machine. The originals source a shared helper file; its logic is inlined here.

```bash
export QE_GPU_PREFIX=...                      # from build_qe_gpu.sh
NP=1 launchers/pw-gpu.x -in scf.in > scf.out  # 1 MPI rank on 1 GPU (no mpirun when NP=1)
NP=2 launchers/pw-gpu.x -in scf.in > scf.out  # mpirun -np 2, one rank per GPU (unverified, see below)
```

A working GPU run prints in its header:

```
     GPU acceleration is ACTIVE.  2 visible GPUs per MPI rank
```

The number is how many GPUs the rank can see (2 on the reference machine).
To pin a run to one card, set `CUDA_VISIBLE_DEVICES`.

All GPU production runs of the 411 project used one rank on one GPU (`NP=1`).

`pw-mkl.x` runs the CPU build used as the reference in [`test/`](test): QE 7.6 built with conda-forge gfortran 13.4,
OpenMPI 5.0.11 and Intel MKL 2026.1 (BLAS/LAPACK/ScaLAPACK and DFTI FFT), `-O3 -march=native`, `QE_ENABLE_SCALAPACK=ON`,
`QE_ENABLE_OPENMP=OFF`, `BLA_VENDOR=Intel10_64lp_seq`, `QE_FFTW_VENDOR=Intel_DFTI`, with `MKL_NUM_THREADS=1`.
Any CPU build of QE 7.6 can serve as the reference instead.

Note: `pw.x` has no `-v`/`--version` option. Running `pw-gpu.x -v </dev/null` prints the header
(`Program PWSCF v.7.6`) and stops with "could not find namelist &control". The version is read from that header.

## Test: CPU and GPU give the same result

[`test/`](test) has two small SCF inputs with the 411 settings (PBE, 65/390 Ry, MV smearing 0.01 Ry,
conv_thr 1e-8 Ry). It also has a script that runs them with a CPU and a GPU `pw.x` and compares the results.
See [`test/README.md`](test/README.md) for where to get the pseudopotentials.

```bash
cd test
export ESPRESSO_PSEUDO=/path/to/sssp_files
PW_CPU="mpirun -np 4 $QE_CPU_PREFIX/bin/pw.x" PW_GPU="mpirun -np 1 $QE_GPU_PREFIX/bin/pw.x" ./run_test.sh
```

Results on the reference machine (CPU: `pw-mkl.x`, 4 MPI ranks; GPU: `pw-gpu.x`, 1 rank on 1 GPU):

| Test | | Total energy (Ry) | Fermi energy (eV) | SCF iterations | max \|F\| (Ry/bohr) | Pressure (kbar) | Wall time* |
|---|---|---|---|---|---|---|---|
| `au_bulk` (fcc Au, k 16×16×16) | CPU | −274.67335359 | 19.2713 | 6 | 0 (symmetry) | −0.73 | 27.8 s |
| | GPU | −274.67335359 | 19.2713 | 6 | 0 (symmetry) | −0.73 | 16.5 s |
| `au3hg_distorted` (Au3Hg, k 8×8×8) | CPU | −931.77551214 | 18.8628 | 10 | 0.011604 | 72.09 | 6 min 53 s |
| | GPU | −931.77551214 | 18.8628 | 10 | 0.011604 | 72.10 | 13 min 34 s |

CPU and GPU totals agree in all printed digits (|ΔE| < 1e-8 Ry). The largest force difference is 9e-8 Ry/bohr
(2e-6 eV/Å), and the pressure differs by 0.01 kbar. `compare.py` prints `RESULT: PASS`.

Full outputs: [`test/reference/`](test/reference).

\* **Wall times are not a benchmark.** During the test the machine was running other jobs: CPU load average
~38 on 20 threads, and GPU 0 shared with another process at 100 % utilisation. The CPU runs used only 4 MPI
ranks with `nice -n 10`. The times show only that both builds finish; they do not compare CPU and GPU speed.

## Known issues

1. **The GPU SCF can stall at about 2e-9 Ry; use `upscale = 1` in `&IONS`.**
   During relaxations, QE tightens `conv_thr` as the forces get small, by up to a factor `upscale` (default 100).
   In a 37-atom Hg/Au(111) slab relaxation (PBE, conv_thr 1e-8 Ry) on the GPU build, QE lowered conv_thr to
   1.2e-9 Ry. The SCF then stayed at "estimated scf accuracy < 2.3E-09 Ry" for 200 iterations and stopped with
   "convergence NOT achieved". CPU (MKL) relaxations of the same slab with other Hg sites went down to conv_thr
   1e-10 Ry without trouble.
   The 411 project therefore sets `upscale = 1` (`&IONS`, in [Ne212/411](https://github.com/Ne212/411),
   `work/dft/qe_common.py`), so conv_thr stays at 1e-8 Ry. With this setting the GPU relaxations of the same slab
   (Hg on fcc and hcp sites, PBE and PBE-D3) converged in 9–15 BFGS steps.
   The root cause was not investigated. **Unverified:** whether this is a precision floor of the GPU code path or
   specific to this system.

2. **At run time `pw.x` loads a different Open MPI library than the one it was compiled with.** The build used the
   HPC-X Open MPI 5.0.10rc2 wrappers of NVHPC. The installed `pw.x` has a RUNPATH whose first entry is the
   build-tools conda environment, so `libmpi.so.40` resolves there (conda-forge Open MPI 5.0.11; its `ompi_info` lists the `cuda` MPI
   extension). The `comm_libs/mpi/lib` entry that `env.sh` adds to `LD_LIBRARY_PATH` does not exist in NVHPC 26.9
   (`comm_libs/mpi` links to `hpcx`, which only has `bin/`), so it has no effect. Single-rank runs work.
   **Unverified:** multi-rank / multi-GPU runs (`NP>1`), where HPC-X `mpirun` would start processes that use the
   conda Open MPI library. Check with `ldd $QE_GPU_PREFIX/bin/pw.x | grep libmpi`. To avoid the mismatch, build
   with a tools environment that has no MPI, or put the HPC-X `ompi5/lib` first.

3. **The GPU can run out of memory when it is shared.** One single-SCF run of the 37-atom slab (65/390 Ry,
   k 4×4×1, 1 rank) stopped with `CUDA_ERROR_OUT_OF_MEMORY` in `newq_acc` (`PW/src/newd_acc.f90`).
   Relaxations of the same slab on the same GPU finished. **Unverified:** the cause; other jobs may have been using
   GPU memory at that time. Check `nvidia-smi` before starting.

4. **For small systems the CPU build can be faster.** The RTX PRO 4000 Blackwell has low FP64 throughput. On the
   reference machine the CPU build (10 MPI ranks) was faster for small and medium cells, and the two were about
   equal near 64 atoms. **Unverified:** this comes from the machine's own notes and was not measured for this repository.

## Repository contents

| Path | |
|---|---|
| `build_qe_gpu.sh` | build commands (build tools, NVHPC, QE) |
| `launchers/pw-gpu.x`, `launchers/pw-mkl.x` | cleaned launchers for the GPU and CPU builds |
| `test/` | test inputs, run and compare scripts, reference outputs |
| `LICENSE` | MIT |

Quantum ESPRESSO is distributed under the GPL by its authors; this repository holds only scripts and documentation.
