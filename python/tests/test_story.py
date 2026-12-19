"""The likely story: a guess at why the gaps happen, in everyday words."""

import warnings

import numpy as np
import pandas as pd
import pytest

import missr
from missr._story import story_lines, story_topic


def plogis(x):
    return 1 / (1 + np.exp(-x))


def wage_data(mech="MAR", n=1500, seed=3):
    rng = np.random.default_rng(seed)
    d = pd.DataFrame(
        {"hours": np.round(rng.normal(40, 8, n)), "age": np.round(rng.uniform(20, 65, n)),
         "female": rng.binomial(1, 0.5, n).astype(float)}
    )  # fmt: skip
    wage = np.round(1500 + 40 * d["hours"] + 20 * d["age"] + rng.normal(0, 300, n))
    if mech == "MAR":
        p = plogis(-4 + 0.12 * (d["hours"] - 40))
    else:
        p = plogis(-3 + 0.01 * (wage - wage.mean()))
    wage[rng.uniform(size=n) < p] = np.nan
    d["wage"] = wage
    return d


def test_topics_are_recognised_from_names_and_labels():
    assert story_topic("language") == "migration"
    assert story_topic("wage") == "income"
    assert story_topic("agegroup") == "age"
    assert story_topic("x", {"x": "Hours worked per week"}) == "work"
    assert story_topic("foreign_born") == "migration"
    assert story_topic("x", {"x": "Shoe size"}) == "other"
    assert story_topic("employees_last_year") == "other"


def test_a_mar_story_names_the_group_with_more_gaps_and_a_reason():
    d = wage_data("MAR")
    labels = {"hours": "Hours worked per week"}
    text = " ".join(story_lines(d, "MAR", ["wage"], labels=labels))
    assert "A likely story (a guess" in text
    assert "more common among people with higher hours worked per week (`hours`)" in text
    assert "work long hours" in text
    assert "MNAR. The data can't rule that out." in text
    # Backed by tests: says so.
    text2 = " ".join(story_lines(d, "MAR", ["wage"], labels=labels, confident=True))
    assert "missr's tests found it isn't that." in text2


def test_an_mnar_story_also_gives_the_mar_story_when_the_gaps_follow_a_column():
    d = wage_data("MAR")
    text = " ".join(story_lines(d, "MNAR", ["wage"], labels={"wage": "Monthly wage"}))
    assert "People with high incomes often prefer not to say" in text
    assert "But the gaps also follow `hours`" in text
    assert "it is MAR instead" in text


def test_an_mcar_story_is_about_chance_and_none_without_an_answer():
    data = missr.load_dataset("pollutionlevels")
    assert "The gaps look like chance" in " ".join(story_lines(data, "MCAR", ["all"]))
    assert story_lines(data, None, ["x"]) == []


def test_category_values_are_used_for_the_group():
    rng = np.random.default_rng(4)
    n = 2000
    ft = rng.binomial(1, 0.5, n)
    d = pd.DataFrame({"ft": pd.Categorical(np.where(ft == 1, "Yes", "No")), "z": rng.normal(size=n)})
    y = rng.normal(size=n)
    y[rng.uniform(size=n) < np.where(ft == 1, 0.15, 0.02)] = np.nan
    d["y"] = y
    text = " ".join(story_lines(d, "MAR", ["y"], labels={"ft": "Do you work full time?"}))
    assert 'people who answered "Yes" to "Do you work full time?" (`ft`)' in text


def test_missr_returns_the_story_and_prints_it():
    d = wage_data("MAR")
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        res = missr.missr(d, model=True, labels={"wage": "Monthly wage"})
    head = "A likely story (a guess from the patterns, not a finding):"
    assert res.story
    assert head in res.summary().splitlines()
    assert head in res.summary(verbose=True).splitlines()
    with pytest.raises(ValueError, match="`labels` must be"):
        missr.missr(d, labels={"nope": "x"})
    with pytest.raises(ValueError, match="`labels` must be"):
        missr.missr(d, labels="Monthly wage")


def test_without_labels_the_story_says_how_to_add_them():
    d = wage_data("MAR")
    text = " ".join(story_lines(d, "MAR", ["wage"]))
    assert "Tip: this story would be clearer" in text
    assert 'labels={"hours": "...", "wage": "..."}' in text
    assert "pyreadstat" in text
    # Labels for every column the story names: no tip.
    full = story_lines(d, "MAR", ["wage"], labels={"wage": "Monthly wage", "hours": "Hours worked"})
    assert not any("Tip:" in line for line in full)
