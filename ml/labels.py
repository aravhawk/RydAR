"""RSCD folder names to the three heads the phone uses.

The Mendeley class folders combine friction, material, and unevenness.
Snow and ice folders have no material and no unevenness. Gravel and mud
folders have no unevenness. A missing head is masked in the loss. It is
not the can't-tell class. Can't-tell is only for non-road images.
"""

from __future__ import annotations

MATERIAL = ("paved", "unpaved", "cant_tell")
FRICTION = ("dry", "wet", "water", "snow_ice", "cant_tell")
UNEVEN = ("smooth", "slight", "severe", "cant_tell")

MASK = -1


def _norm(folder_name: str) -> str:
    return folder_name.lower().replace("_", "-").replace(" ", "-")


def parse_folder(folder_name: str) -> tuple[int, int, int] | None:
    name = _norm(folder_name)
    if any(word in name for word in ("snow", "ice")):
        return (MASK, FRICTION.index("snow_ice"), MASK)

    if "asphalt" in name or "concrete" in name:
        material = MATERIAL.index("paved")
    elif "gravel" in name or "mud" in name or "dirt" in name:
        material = MATERIAL.index("unpaved")
    else:
        return None

    if "water" in name:
        friction = FRICTION.index("water")
    elif "wet" in name:
        friction = FRICTION.index("wet")
    elif "dry" in name:
        friction = FRICTION.index("dry")
    else:
        return None

    if "severe" in name:
        uneven = UNEVEN.index("severe")
    elif "slight" in name:
        uneven = UNEVEN.index("slight")
    elif "smooth" in name:
        uneven = UNEVEN.index("smooth")
    else:
        uneven = MASK
    return (material, friction, uneven)


def cant_tell_target() -> tuple[int, int, int]:
    return (
        MATERIAL.index("cant_tell"),
        FRICTION.index("cant_tell"),
        UNEVEN.index("cant_tell"),
    )


HEAD_NAMES = ("material", "friction", "uneven")
HEAD_CLASSES = (MATERIAL, FRICTION, UNEVEN)
UNKNOWN_WORDS = ("", "unknown", "ignore", "mask", "none", "nan", "-1")


def parse_head_label(head: int, text: str | None) -> int:
    """One head's label word to a class index. Blank or unknown words are MASK.

    cant_tell is a real class (a labeled non-road or unreadable crop). unknown
    means this dataset or this labeler did not label the head, so the loss and
    the metrics skip it.
    """
    raw = (text or "").strip().lower()
    if raw in UNKNOWN_WORDS:
        return MASK
    word = raw.replace("-", "_").replace(" ", "_")
    classes = HEAD_CLASSES[head]
    if word not in classes:
        raise ValueError(f"{HEAD_NAMES[head]}: {text!r} is not one of {classes} or unknown")
    return classes.index(word)


def label_word(head: int, index: int) -> str:
    return "unknown" if index < 0 else HEAD_CLASSES[head][index]
