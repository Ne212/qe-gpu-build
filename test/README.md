# CPU vs GPU test

Two small SCF calculations with the settings of the 411 project
([Ne212/411](https://github.com/Ne212/411), `work/dft/qe_common.py`): PBE, ecutwfc 65 Ry,
ecutrho 390 Ry, Marzari-Vanderbilt smearing 0.01 Ry, spin-unpolarized, conv_thr 1e-8 Ry,
local-TF mixing with beta 0.3. The one change is `tstress = .true.`, so the stress can be compared as well.

| Input | What it is | k-points |
|---|---|---|
| `inputs/au_bulk.in` | fcc Au, 1 atom, a = 4.15 Å | 16×16×16 |
| `inputs/au3hg_distorted.in` | 4-atom cubic Au3Hg cell (L1_2-like), a = 4.15 Å, Hg moved off its site so that forces are non-zero. A made-up structure, used only to test the Au and Hg pseudopotentials together and to compare forces. | 8×8×8 |

## Pseudopotentials (not included)

The files are not redistributed here. Take them from SSSP 1.3.0 PBE precision
(Materials Cloud, https://www.materialscloud.org/discover/sssp) and put them in one folder:

| Element | File | Type | md5 |
|---|---|---|---|
| Au | `Au_ONCV_PBE-1.0.oncvpsp.upf` | SG15 ONCV, norm-conserving, scalar-relativistic | `d14007822ba0e19f0206237467fc06c2` |
| Hg | `Hg.us.z_12.uspp.gbrv.v1.upf` | GBRV 1.0, ultrasoft, scalar-relativistic | `8f42caffe07f7fd9c0a564347f8c5498` |

## Run

```bash
export ESPRESSO_PSEUDO=/path/to/sssp_files
PW_CPU="mpirun -np 4 $QE_CPU_PREFIX/bin/pw.x" \
PW_GPU="mpirun -np 1 $QE_GPU_PREFIX/bin/pw.x" \
./run_test.sh                                   # outputs go to ./out
python3 compare.py out --check reference/expected.json
```

`run_test.sh` runs every input with both commands and calls `compare.py`, which prints energy,
Fermi energy, SCF iterations, forces and pressure for each run and the CPU-GPU differences.
Both runs must agree within 1e-6 Ry in energy, 1e-4 Ry/bohr in every force component and 0.5 kbar in pressure,
and the GPU output must contain "GPU acceleration is ACTIVE". `--check` also compares both runs with the
energies stored in `reference/expected.json`. Any other CPU build of QE 7.6 can serve as the reference.
