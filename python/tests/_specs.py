"""Where the specs are: the contract the suite replays (calendar files,
golden cases, JSON cases).

The directory is the one named by the environment variable
`TIMESCALES_SPECS` when it is set, and `specs/` of the repository this
binding lives in otherwise. A module that replays the specs calls
`require_specs()` first and is skipped when the directory is not there, as
in an installed copy of the tests without the repository around it.
"""
import os
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[2]


def specs_dir() -> Path:
    env = os.environ.get("TIMESCALES_SPECS")
    return Path(env) if env else REPO / "specs"


def require_specs(*parts: str) -> Path:
    """The specs directory, after checking that it holds `parts`; skips the
    calling module otherwise."""
    root = specs_dir()
    missing = [p for p in parts if not (root / p).is_dir()]
    if missing:
        pytest.skip("no specs at %s (%s missing); set TIMESCALES_SPECS to the "
                    "specs directory" % (root, ", ".join(missing)),
                    allow_module_level=True)
    return root
