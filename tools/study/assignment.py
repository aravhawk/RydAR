"""Condition assignment for RydAR study trips. Mirrors StudyAssignment in ios/RydAR/StudyModel.swift.

The Swift and Python versions are checked against the same SplitMix64 test vectors
(ios/RydARTests/StudyTests.swift and tools/study/test_study.py).
"""

M64 = (1 << 64) - 1

SPLITMIX_VECTORS = [
    (0, 16294208416658607535),
    (1, 10451216379200822465),
    (42, 13679457532755275413),
    (12345, 2454886589211414944),
    (18446744073709551615, 16490336266968443936),
    (987654321987654321, 1418594006178667361),
]


def splitmix64(seed):
    z = (seed + 0x9E3779B97F4A7C15) & M64
    z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & M64
    z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & M64
    return z ^ (z >> 31)


def coin(seed):
    return "on" if splitmix64(seed) & 1 == 0 else "muted"


def assign_randomized(prior, seed):
    """Blocks of two: seeded coin, then its opposite. prior is the earlier randomized conditions."""
    if len(prior) % 2 == 1:
        return "muted" if prior[-1] == "on" else "on"
    return coin(seed)
