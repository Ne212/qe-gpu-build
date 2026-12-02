#!/usr/bin/env python3
"""Compare CPU and GPU pw.x outputs written by run_test.sh.

usage: compare.py OUT_DIR [--write-reference test/reference/expected.json]
       compare.py OUT_DIR --check test/reference/expected.json

Prints total energy, Fermi energy, number of SCF iterations, largest force component and
stress for every <name>.cpu.out / <name>.gpu.out pair, and the CPU-GPU differences.
"""
import glob
import json
import os
import re
import sys

RY_EV = 13.605693122994
RY_BOHR_EV_A = 25.71104309541616

# Tolerances for "same result" (CPU vs GPU, and run vs reference).
TOL = {"energy_Ry": 1e-6, "force_Ry_bohr": 1e-4, "stress_kbar": 0.5}


def parse(path):
    txt = open(path, errors="ignore").read()
    e = re.findall(r"^!\s+total energy\s+=\s+(-?\d+\.\d+) Ry", txt, re.M)
    ef = re.findall(r"the Fermi energy is\s+(-?\d+\.\d+) ev", txt)
    it = re.findall(r"convergence has been achieved in\s+(\d+) iterations", txt)
    forces = [[float(x) for x in m] for m in re.findall(
        r"atom\s+\d+ type\s+\d+\s+force =\s+(-?\d+\.\d+)\s+(-?\d+\.\d+)\s+(-?\d+\.\d+)", txt)]
    p = re.findall(r"total\s+stress\s+\(Ry/bohr\*\*3\)\s+\(kbar\)\s+P=\s*(-?\d+\.\d+)", txt)
    wall = re.findall(r"PWSCF\s+:.*CPU\s+(.*)WALL", txt)
    gpu = "GPU acceleration is ACTIVE" in txt
    nat = int(re.search(r"number of atoms/cell\s+=\s+(\d+)", txt).group(1)) if "atoms/cell" in txt else 0
    return {
        "job_done": "JOB DONE" in txt and "convergence NOT achieved" not in txt,
        "gpu_active": gpu,
        "energy_Ry": float(e[-1]) if e else None,
        "fermi_eV": float(ef[-1]) if ef else None,
        "scf_iterations": int(it[-1]) if it else None,
        "forces_Ry_bohr": forces[:nat],
        "pressure_kbar": float(p[-1]) if p else None,
        "wall": wall[-1].strip() if wall else None,
    }


def max_abs_diff(a, b):
    return max((abs(x - y) for fa, fb in zip(a, b) for x, y in zip(fa, fb)), default=0.0)


def main():
    out = sys.argv[1]
    results, ok = {}, True
    for cpu in sorted(glob.glob(os.path.join(out, "*.cpu.out"))):
        name = os.path.basename(cpu)[:-len(".cpu.out")]
        gpu = os.path.join(out, name + ".gpu.out")
        rc, rg = parse(cpu), parse(gpu) if os.path.exists(gpu) else None
        results[name] = {"cpu": rc, "gpu": rg}
        print(f"\n== {name}")
        for tag, r in (("cpu", rc), ("gpu", rg)):
            if r is None:
                print(f"  {tag}: missing"); ok = False; continue
            fmax = max((abs(x) for f in r["forces_Ry_bohr"] for x in f), default=0.0)
            print(f"  {tag}: E = {r['energy_Ry']} Ry  Ef = {r['fermi_eV']} eV  "
                  f"scf iter = {r['scf_iterations']}  max|F| = {fmax:.6f} Ry/bohr  "
                  f"P = {r['pressure_kbar']} kbar  GPU active = {r['gpu_active']}  wall = {r['wall']}")
            ok &= r["job_done"] and r["energy_Ry"] is not None
        if rg and rc["energy_Ry"] is not None and rg["energy_Ry"] is not None:
            dE = abs(rc["energy_Ry"] - rg["energy_Ry"])
            dF = max_abs_diff(rc["forces_Ry_bohr"], rg["forces_Ry_bohr"])
            dP = abs(rc["pressure_kbar"] - rg["pressure_kbar"]) if rc["pressure_kbar"] is not None else 0.0
            same = dE <= TOL["energy_Ry"] and dF <= TOL["force_Ry_bohr"] and dP <= TOL["stress_kbar"]
            ok &= same and rg["gpu_active"]
            print(f"  |dE| = {dE:.2e} Ry ({dE * RY_EV * 1000:.2e} meV)  max|dF| = {dF:.2e} Ry/bohr "
                  f"({dF * RY_BOHR_EV_A:.2e} eV/A)  |dP| = {dP:.2f} kbar  -> {'SAME' if same else 'DIFFERENT'}")

    if "--check" in sys.argv:
        ref = json.load(open(sys.argv[sys.argv.index("--check") + 1]))
        print("\n== against reference")
        for name, rr in ref["results"].items():
            for tag in ("cpu", "gpu"):
                r = (results.get(name) or {}).get(tag)
                if not r or r["energy_Ry"] is None:
                    print(f"  {name} {tag}: no result"); ok = False; continue
                d = abs(r["energy_Ry"] - rr["cpu"]["energy_Ry"])
                good = d <= TOL["energy_Ry"]
                ok &= good
                print(f"  {name} {tag}: |E - E_ref(cpu)| = {d:.2e} Ry -> {'OK' if good else 'DIFFERENT'}")
    if "--write-reference" in sys.argv:
        path = sys.argv[sys.argv.index("--write-reference") + 1]
        json.dump({"tolerances": TOL, "results": results}, open(path, "w"), indent=1)
        print(f"\nwrote {path}")
    print("\nRESULT:", "PASS" if ok else "FAIL")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
