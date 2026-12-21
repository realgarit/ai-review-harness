#!/usr/bin/env python3
"""Format Semgrep JSON into a PR comment body.

Usage: format-review-comment.py <semgrep.json>
Prints the formatted comment to stdout.
"""
from collections import Counter
import html
import json
import sys

SEVERITY_RANK = {
    "CRITICAL": 0,
    "ERROR": 1,
    "HIGH": 1,
    "WARNING": 2,
    "MEDIUM": 2,
    "INFO": 3,
    "LOW": 3,
}


def _clean(value, limit):
    return " ".join(str(value).split())[:limit]


def _severity(result):
    raw = (result.get("extra") or {}).get("severity") or "?"
    return _clean(raw, 32).upper()


def _line(result):
    start = result.get("start") or {}
    val = start.get("line", "?")
    return val if isinstance(val, int) else _clean(val, 16)


def _sort_key(result):
    sev = _severity(result)
    rank = SEVERITY_RANK.get(sev, 9)
    path = str(result.get("path") or "?")
    line = result.get("start", {}).get("line", 0)
    line_num = line if isinstance(line, int) else 0
    return (rank, path, line_num, str(result.get("check_id") or "?"))


def format_semgrep(path):
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
    results = sorted(data["results"], key=_sort_key)
    if not results:
        return "No Semgrep findings."

    counts = Counter(_severity(r) for r in results)
    summary_parts = [
        f"{count} {sev}"
        for sev, count in sorted(counts.items(), key=lambda kv: (SEVERITY_RANK.get(kv[0], 9), kv[0]))
    ]
    noun = "finding" if len(results) == 1 else "findings"
    lines = [f"{len(results)} {noun}: {', '.join(summary_parts)}", ""]

    for r in results[:50]:
        path_ = r.get("path", "?")
        line = _line(r)
        severity = _severity(r)
        check_id = r.get("check_id", "?")
        label = _clean(f"{path_}:{line} ({severity}, {check_id})", 400)
        entry = f"- <code>{html.escape(label)}</code>"
        message = (r.get("extra") or {}).get("message")
        if isinstance(message, str) and message.strip():
            entry += f" - {html.escape(_clean(message, 240))}"
        lines.append(entry)
    if len(results) > 50:
        lines.append(f"Showing 50 of {len(results)} findings.")
    return "\n".join(lines)


def main():
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    semgrep_path = sys.argv[1]
    semgrep_section = format_semgrep(semgrep_path)
    print("## Semgrep review\n")
    print(semgrep_section)


if __name__ == "__main__":
    main()
