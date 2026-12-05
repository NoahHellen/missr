"""missr: find how your data went missing (MCAR, MAR or MNAR), in plain English.

>>> from missr import missr, load_dataset
>>> missr(load_dataset("healthcheck"))  # doctest: +ELLIPSIS
Not MCAR, consistent with MAR: ...
"""

from ._core import MissrResult, missr
from ._datasets import list_datasets, load_benchmarks, load_dataset
from ._mar import MarResult, mar, mnar
from ._mcar import McarResult, mcar

__version__ = "2.1.0"

__all__ = [
    "MarResult",
    "McarResult",
    "MissrResult",
    "list_datasets",
    "load_benchmarks",
    "load_dataset",
    "mar",
    "mcar",
    "missr",
    "mnar",
]
