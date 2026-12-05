import pytest

import missr


@pytest.fixture(scope="session")
def data():
    return {name: missr.load_dataset(name) for name in missr.list_datasets()}


@pytest.fixture(scope="session")
def benchmarks():
    return missr.load_benchmarks()
