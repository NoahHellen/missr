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
        if flagged_mnar(d, inst if with_instrument else None)
    ]
    assert len(flagged) <= 2, flagged


def test_mar_with_instruments_flags_every_mnar_benchmark(benchmarks):
    sets = benchmarks[benchmarks["mechanism"] == "MNAR"]
    missed = [i for i, d, inst in zip(sets["id"], sets["data"], sets["instrument"]) if not flagged_mnar(d, inst)]
    assert missed == []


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
    mnar_sets = benchmarks[benchmarks["mechanism"] == "MNAR"]
    assert all(m == "MNAR" for m in mechanisms(mnar_sets))
