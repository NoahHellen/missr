"""The functions must get the shipped benchmark datasets right.

Each benchmark is real data with values removed by a known rule, so the true
mechanism is certain. missr only names a mechanism when it is confident, so
the rules are: confident answers must (almost) never be wrong, and with an
instrument most benchmarks must get a confident answer. A correct test at
alpha = 0.01 still wrongly rejects about 1 in 100 datasets where the null
hypothesis is true, so the rules allow one wrong answer.
"""

import warnings

from missr import mar, mcar, missr


def mar_results(b, with_instrument):
    return [
        mar(d, instrument=inst if with_instrument else None).result
        for d, inst in zip(b["data"], b["instrument"])
    ]


def missr_mechanisms(b, with_instrument):
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        return [
            missr(d, instrument=inst if with_instrument else None).mechanism
            for d, inst in zip(b["data"], b["instrument"])
        ]


def flagged_not_mcar(d):
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        res = mcar(d)
    return res.p_value < res.alpha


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


def test_missr_with_instruments_is_almost_never_confidently_wrong(benchmarks):
    got = missr_mechanisms(benchmarks, with_instrument=True)
    wrong = [
        i
        for i, m, truth in zip(benchmarks["id"], got, benchmarks["mechanism"])
        if m is not None and m != truth
    ]
    assert len(wrong) <= 1, wrong


def test_missr_with_instruments_gives_most_a_confident_answer(benchmarks):
    # Reported in the docs. The rest say they can't tell: their instrument
    # test has too little power to rule MNAR out.
    got = missr_mechanisms(benchmarks, with_instrument=True)
    right = {"MCAR": 0, "MAR": 0, "MNAR": 0}
    for m, truth in zip(got, benchmarks["mechanism"]):
        if m == truth:
            right[truth] += 1
    assert right["MNAR"] >= 16
    assert right["MAR"] >= 9
    assert right["MCAR"] >= 9


def test_missr_without_instruments_never_names_a_mechanism(benchmarks):
    # Telling MAR from MNAR, and confirming MCAR, needs an instrument.
    assert all(m is None for m in missr_mechanisms(benchmarks, with_instrument=False))


def test_mar_with_instruments_finds_mnar_only_where_it_is(benchmarks):
    got = mar_results(benchmarks, with_instrument=True)
    truth = list(benchmarks["mechanism"])
    ids = list(benchmarks["id"])
    wrong = [i for i, r, t in zip(ids, got, truth) if r == "evidence_of_mnar" and t != "MNAR"]
    assert len(wrong) <= 1, wrong
    assert sum(r == "evidence_of_mnar" and t == "MNAR" for r, t in zip(got, truth)) >= 16
    # Ruling MNAR out on an MNAR benchmark would be a wrong confident answer.
    assert not [i for i, r, t in zip(ids, got, truth) if r == "mnar_ruled_out" and t == "MNAR"]


def test_mar_without_instruments_never_claims_mnar(benchmarks):
    # The score test alone only raises "MNAR or MAR".
    got = mar_results(benchmarks, with_instrument=False)
    assert not any(r in ("evidence_of_mnar", "mnar_ruled_out") for r in got)


def test_mcar_flags_at_most_1_of_20_mcar_benchmarks(benchmarks):
    sets = benchmarks[benchmarks["mechanism"] == "MCAR"]
    assert sum(flagged_not_mcar(d) for d in sets["data"]) <= 1


def test_mcar_flags_every_mar_and_mnar_benchmark(benchmarks):
    sets = benchmarks[benchmarks["mechanism"] != "MCAR"]
    missed = [i for i, d in zip(sets["id"], sets["data"]) if not flagged_not_mcar(d)]
    assert missed == []


def test_examples_come_out_as_labelled(data):
    def mnar_found(d, instrument=None):
        return mar(d, instrument=instrument).result == "evidence_of_mnar"

    # MCAR examples
    assert not flagged_not_mcar(data["pollutionlevels"])
    assert not mnar_found(data["pollutionlevels"])
    assert not mnar_found(data["animalhealth"])
    # MAR example: Little's test alone misses it at alpha = 0.01, but its gaps
    # follow a recorded column, so missr() says it is not MCAR.
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        assert missr(data["healthcheck"]).verdict.startswith("Not MCAR")
    assert not mnar_found(data["healthcheck"])
    # MNAR example
    assert flagged_not_mcar(data["companydata"])
    assert mnar_found(data["companydata"], {"employees": "employees_last_year"})
