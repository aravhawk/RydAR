"""BendAhead: rank road bends by how likely drivers are to slow before entry.

The model ranks and prioritizes bends only. It never sets an advisory speed and
never suppresses, delays, or silences a warning. Everything here is standard
library Python so the pipeline runs, and is tested, without numpy or torch.
"""

LICENSE_STATUS = "research-only"
"""Argoverse 2 is CC BY-NC-SA 4.0 (non-commercial, ShareAlike). Weights trained on
it stay in the research build. Change this only with written clearance on file."""
