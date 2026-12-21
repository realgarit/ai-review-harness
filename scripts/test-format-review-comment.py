"""Unit tests for scripts/format-review-comment.py."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "scripts" / "format-review-comment.py"


def run_formatter(results):
    with tempfile.NamedTemporaryFile(mode="w", suffix=".json", delete=False, encoding="utf-8") as fh:
        json.dump({"results": results}, fh)
        path = Path(fh.name)
    try:
        proc = subprocess.run([sys.executable, "-I", str(SCRIPT), str(path)],
                              check=True, capture_output=True, text=True, encoding="utf-8")
        return proc.stdout
    finally:
        path.unlink(missing_ok=True)


def main():
    empty = run_formatter([])
    assert "No Semgrep findings." in empty
    print("PASS empty report")

    mixed = run_formatter([
        {"path": "b.py", "start": {"line": 2}, "check_id": "rule.info",
         "extra": {"severity": "INFO", "message": "low note"}},
        {"path": "a.py", "start": {"line": 9}, "check_id": "rule.err",
         "extra": {"severity": "ERROR", "message": "Use <safe> & avoid\nnewlines"}},
        {"path": "c.py", "start": {"line": 4}, "check_id": "rule.warn",
         "extra": {"severity": "WARNING", "message": "check input"}},
    ])
    assert "3 findings: 1 ERROR, 1 WARNING, 1 INFO" in mixed
    assert mixed.index("a.py:9") < mixed.index("c.py:4") < mixed.index("b.py:2")
    assert "&lt;safe&gt; &amp; avoid newlines" in mixed
    assert "<safe>" not in mixed
    print("PASS severity sorting, summary counts, message escaping")

    many = [
        {"path": f"f{i}.py", "start": {"line": i + 1}, "check_id": "rule.x",
         "extra": {"severity": "WARNING", "message": "msg"}}
        for i in range(55)
    ]
    truncated = run_formatter(many)
    assert "55 findings: 55 WARNING" in truncated
    assert "Showing 50 of 55 findings." in truncated
    print("PASS >50 finding truncation")


if __name__ == "__main__":
    main()
