"""Shrink the R reference results to what tests/test_against_r.py checks."""

import json
import sys


def compact(r):
    return {
        "mcar": [r["mcar"]["statistic"], r["mcar"]["df"], r["mcar"]["p"]],
        "mar_result": r["mar"]["result"],
        "mar_verdict": r["mar"]["verdict"],
        "tests": [[t["variable"], t["test"], t.get("statistic"), t.get("p_value")] for t in r["mar"]["tests"]],
        "candidates": [[c["variable"], c["candidate"]] for c in r["mar"]["candidates"]],
        "mechanism": r["missr"]["mechanism"],
        "verdict": r["missr"]["verdict"],
    }


if __name__ == "__main__":
    ref = json.load(open(sys.argv[1]))
    out = {
        "examples": {k: compact(v) for k, v in ref["examples"].items()},
        "benchmarks": {
            b["id"]: {"plain": compact(b["plain"]), "inst": compact(b["inst"])} for b in ref["benchmarks"]
        },
    }
    json.dump(out, open(sys.argv[2], "w"), separators=(",", ":"))
