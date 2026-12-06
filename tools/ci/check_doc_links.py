"""Check relative Markdown links and images in the Git checkout."""

from collections import Counter
from functools import cache
from pathlib import Path
import re
import subprocess
import unicodedata
from urllib.parse import unquote, urlsplit

from markdown_it import MarkdownIt

ROOT = Path(__file__).resolve().parents[2]
MARKDOWN = MarkdownIt("commonmark").enable("table")


@cache
def document(path):
    return MARKDOWN.parse(path.read_text(encoding="utf-8"))


@cache
def anchors(path):
    seen = Counter()
    result = set()
    tokens = document(path)
    for i, token in enumerate(tokens):
        if token.type != "heading_open":
            continue
        text = "".join(t.content for t in tokens[i + 1].children if t.type in {"text", "code_inline", "image"})
        slug = "".join(c for c in text.lower() if c in " -_" or unicodedata.category(c)[0] in "LMN").replace(" ", "-")
        anchor = slug
        while anchor in result:
            seen[slug] += 1
            anchor = f"{slug}-{seen[slug]}"
        result.add(anchor)
    result.update(re.findall(r'<a\s+(?:id|name)=[\'"]([^\'"]+)', path.read_text(encoding="utf-8"), re.I))
    return result


def main():
    files = subprocess.check_output(
        ["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard", "--", "*.md"], cwd=ROOT
    ).decode().split("\0")
    failures = 0
    for name in sorted(set(files) - {""}):
        source = ROOT / name
        if not source.is_file():
            continue
        for block in document(source):
            for token in block.children or []:
                link = token.attrGet("href") if token.type == "link_open" else token.attrGet("src") if token.type == "image" else None
                if not link:
                    continue
                url = urlsplit(link)
                if url.scheme or url.netloc:
                    continue
                path = unquote(url.path)
                target = (ROOT / path.lstrip("/") if path.startswith("/") else source.parent / path if path else source).resolve()
                if not target.is_relative_to(ROOT) or not target.exists():
                    problem = "missing target"
                elif url.fragment and target.suffix.lower() == ".md" and unquote(url.fragment) not in anchors(target):
                    problem = "missing section"
                else:
                    continue
                print(f"{name}:{block.map[0] + 1}: {problem}: {link}")
                failures += 1
    if not failures:
        print("Relative Markdown links passed.")
    return int(bool(failures))


if __name__ == "__main__":
    raise SystemExit(main())
