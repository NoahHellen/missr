"""Shrink the R reference results to what tests/test_against_r.py checks."""

import json
import sys

FEATURES = [
    "log_n", "frac", "n_cov", "n_gappy", "little", "link", "lin_all",
    "pseudo_r2", "bend", "r2", "score", "idx_share", "idx_beyond", "idx_p",
    "cosine", "cross", "steep", "steep_max",
]  # fmt: skip


def compact(r):
    return {
        "mcar": [r["mcar"]["statistic"], r["mcar"]["df"], r["mcar"]["p"], r["mcar"].get("power")],
        "mar_result": r["mar"]["result"],
        "mar_verdict": r["mar"]["verdict"],
        "tests": [
            [t["variable"], t["test"], t.get("statistic"), t.get("p_value"), t.get("power"), t["conclusion"], t.get("note")]
            for t in r["mar"]["tests"]
        ],
        "link": [[k["variable"], k.get("p_value")] for k in r["mar"]["link"]],
        "candidates": [[c["variable"], c["candidate"]] for c in r["mar"]["candidates"]],
        "mechanism": r["missr"]["mechanism"],
        "verdict": r["missr"]["verdict"],
        "next_steps": r["missr"]["next_steps"],
        "probability": r["missr"]["probability"],
        "confident": r["missr"]["confident"],
        "columns": [
            [c["variable"], c["likely"], c["MCAR"], c["MAR"], c["MNAR"], c.get("reason")] for c in r["missr"]["columns"]
        ],
        "story": r["missr"].get("story", []),
        "assumptions": r["missr"].get("assumptions", []),
        "findings": r["missr"].get("findings", []),
        "mar_assumptions": r.get("mar_assumptions", []),
        "skips": [
            [k["variable"], k["asked_when"], k["not_asked"], k["missing_answers"]] for k in r.get("skips", [])
        ],
        "mcar_left_out": r.get("mcar_left_out", []),
        "features": [
            [f["variable"]] + [f.get(k) for k in FEATURES] for f in r["missr"]["features"]
        ],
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
