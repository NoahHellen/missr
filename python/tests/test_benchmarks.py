"""The functions must get the shipped benchmark datasets right.

Each benchmark is real data with values removed by a known rule, so the true
mechanism is certain. A correct test at alpha = 0.05 still wrongly flags about
1 in 20 datasets where the null hypothesis is true, so the rules allow that.
"""

import warnings

import pytest

from missr import mar, mcar, missr


def flagged_mnar(d, instrument=None):
    return mar(d, instrument=instrument).result == "evidence_of_mnar"


# On MCAR/MAR data, "MNAR or MAR" counts against the check too: it should say
# "no evidence of MNAR".
def raises_mnar(d, instrument=None):
    return mar(d, instrument=instrument).result in ("evidence_of_mnar", "mnar_or_mar")


def flagged_not_mcar(d):
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        return mcar(d).p_value < 0.05


def test_twenty_of_each_mechanism(benchmarks):
    assert len(benchmarks) == 60
    assert benchmarks["mechanism"].value_counts().to_dict() == {"MCAR": 20, "MAR": 20, "MNAR": 20}
    assert all(d.isna().any().any() for d in benchmarks["data"])


def test_each_benchmark_names_a_valid_instrument(benchmarks):
    for d, inst in zip(benchmarks["data"], benchmarks["instrument"]):
        gappy = set(d.columns[d.isna().any()])
        complete = set(d.columns[~d.isna().any()])
        assert set(inst) <= gappy
        assert set(inst.values()) <= complete


@pytest.mark.parametrize("with_instrument", [True, False])
def test_mar_flags_at_most_2_of_40_null_benchmarks(benchmarks, with_instrument):
    null = benchmarks[benchmarks["mechanism"] != "MNAR"]
    flagged = [
        i
        for i, d, inst in zip(null["id"], null["data"], null["instrument"])
        if raises_mnar(d, inst if with_instrument else None)
    ]
    assert len(flagged) <= 2, flagged


def test_mar_with_instruments_never_calls_an_mnar_benchmark_mar(benchmarks):
    # Two MNAR benchmarks are caught only by the score test, and their
    # missingness bends with the fully recorded columns, so the honest answer
    # there is "MNAR or MAR". Every other one must be flagged as MNAR.
    sets = benchmarks[benchmarks["mechanism"] == "MNAR"]
    results = {i: mar(d, instrument=inst).result for i, d, inst in zip(sets["id"], sets["data"], sets["instrument"])}
    missed = [i for i, r in results.items() if r not in ("evidence_of_mnar", "mnar_or_mar")]
    assert missed == []
    assert sum(r == "evidence_of_mnar" for r in results.values()) >= 18


def test_mar_without_instruments_raises_mnar_on_about_half(benchmarks):
    sets = benchmarks[benchmarks["mechanism"] == "MNAR"]
    assert sum(raises_mnar(d) for d in sets["data"]) >= 10


def test_mcar_flags_at_most_1_of_20_mcar_benchmarks(benchmarks):
    sets = benchmarks[benchmarks["mechanism"] == "MCAR"]
    assert sum(flagged_not_mcar(d) for d in sets["data"]) <= 1


def test_mcar_flags_every_mar_and_mnar_benchmark(benchmarks):
    sets = benchmarks[benchmarks["mechanism"] != "MCAR"]
    missed = [i for i, d in zip(sets["id"], sets["data"]) if not flagged_not_mcar(d)]
    assert missed == []


def test_examples_come_out_as_labelled(data):
    assert not flagged_not_mcar(data["pollutionlevels"])
    assert not flagged_mnar(data["pollutionlevels"])
    assert not flagged_mnar(data["animalhealth"])
    assert flagged_not_mcar(data["healthcheck"])
    assert not flagged_mnar(data["healthcheck"])
    assert flagged_not_mcar(data["companydata"])
    assert flagged_mnar(data["companydata"], {"employees": "employees_last_year"})


def test_missr_with_instruments(benchmarks):
    def mechanisms(b):
        with warnings.catch_warnings():
            warnings.simplefilter("ignore")
            return [missr(d, instrument=inst).mechanism for d, inst in zip(b["data"], b["instrument"])]

    null = benchmarks[benchmarks["mechanism"] != "MNAR"]
    wrong = sum(m != truth for m, truth in zip(mechanisms(null), null["mechanism"]))
    assert wrong <= 3
    # None means "MNAR or MAR, unclear" here (see the mar() gate above).
    got = mechanisms(benchmarks[benchmarks["mechanism"] == "MNAR"])
    assert not any(m in ("MCAR", "MAR") for m in got)
    assert sum(m == "MNAR" for m in got) >= 18
