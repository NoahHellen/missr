"""missr: find how your data went missing (MCAR, MAR or MNAR).

>>> from missr import missr, load_dataset
>>> missr(load_dataset("companydata"), model=True)  # doctest: +ELLIPSIS
Probably MNAR in `employees` (estimated probability 66%)...
"""

from ._core import MissrResult, missr
from ._datasets import list_datasets, load_benchmarks, load_dataset
from ._mar import MarResult, mar, mnar
from ._mcar import McarResult, mcar

__version__ = "2.3.0"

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
