import sys
from pathlib import Path

ML = Path(__file__).resolve().parents[1]
for p in (ML, ML / "labeling"):
    if str(p) not in sys.path:
        sys.path.insert(0, str(p))
