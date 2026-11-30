#!/usr/bin/env python3
"""Format Semgrep JSON into a PR comment body.

Usage: format-review-comment.py <semgrep.json>
Prints the formatted comment to stdout.
"""
import html
import json
import sys


def format_semgrep(path):
    with open(path) as f:
        data = json.load(f)
    results = data["results"]
    if not results:
        return "No Semgrep findings."
    lines = []
    for r in results[:50]:
        path_ = r.get("path", "?")
        line = r.get("start", {}).get("line", "?")
        severity = r.get("extra", {}).get("severity", "?")
        check_id = r.get("check_id", "?")
        label = " ".join(f"{path_}:{line} ({severity}, {check_id})".split())[:400]
        lines.append(f"- <code>{html.escape(label)}</code>")
    if len(results) > 50:
        lines.append(f"Showing 50 of {len(results)} findings.")
    return "\n".join(lines)


def main():
    semgrep_path = sys.argv[1]
    semgrep_section = format_semgrep(semgrep_path)
    print("## Semgrep review\n")
    print(semgrep_section)


if __name__ == "__main__":
    main()
