import sys
from pathlib import Path

TOOLS = Path(__file__).resolve().parents[1]
for p in (TOOLS, TOOLS / "tests", TOOLS / "advisory_validation"):
    if str(p) not in sys.path:
        sys.path.insert(0, str(p))
