"""Offline integration checks for scanner failures, provider limits and local installation."""
import concurrent.futures
import json
import os
from pathlib import Path
import subprocess
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, HTTPServer

ROOT = Path(__file__).resolve().parents[1]


def run(script, cwd, env, data=""):
    return subprocess.run(["bash", str(ROOT / "scripts" / script)], cwd=cwd, env=env,
                          input=data, text=True, capture_output=True, timeout=15)


class Provider(BaseHTTPRequestHandler):
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        assert self.path == "/v1/chat/completions"
        assert self.headers["Authorization"] == "Bearer fixture"
        assert body["messages"][0]["content"] == "review input"
        assert body["max_tokens"] == 4096
        self.send_response(200)
        self.end_headers()
        self.wfile.write(b'{"choices":[{"message":{"content":"reviewed"}}]}')

    def log_message(self, *args):
        pass


def main():
    with tempfile.TemporaryDirectory() as fixture:
        work = Path(fixture)
        env = dict(os.environ, HOME=fixture, XDG_CACHE_HOME=str(work / "cache"),
                   PATH=fixture + os.pathsep + os.environ["PATH"])
        docker = work / "docker"
        docker.write_text("#!/bin/sh\nexit 125\n")
        docker.chmod(0o700)
        (work / "name with spaces").touch()
        (work / "changed-files.z").write_bytes(b"name with spaces\0")
        (work / "semgrep.json").write_text('{"results":[]}')
        assert run("run-semgrep.sh", work, env).returncode != 0
        assert not (work / "semgrep.json").exists()
        print("PASS scanner failure invalidates stale clean report")

        server = HTTPServer(("127.0.0.1", 0), Provider)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            env.update(AI_MODEL="openai-compat", OPENAI_COMPAT_API_KEY="fixture",
                       OPENAI_COMPAT_BASE_URL=f"http://127.0.0.1:{server.server_port}/v1")
            def request(_):
                return run("invoke-model.sh", work, env, "review input")
            with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
                responses = list(pool.map(request, range(12)))
            assert sum(r.returncode == 0 and r.stdout.strip() == "reviewed" for r in responses) == 10
            assert sum("Local review limit" in r.stderr for r in responses) == 2
            assert "exceeds 256 KiB" in run("invoke-model.sh", work, env, "x" * 262145).stderr
            print("PASS ten mock API completions, two throttled, oversized input refused")
        finally:
            server.shutdown()
            server.server_close()
            thread.join()

        settings = work / ".claude/settings.json"
        settings.parent.mkdir()
        backup = b'{"custom":true}\n'
        settings.write_bytes(backup)
        for _ in range(2):
            assert run("install-machine.sh", work, env).returncode == 0
        installed = json.loads(settings.read_bytes())
        assert installed["custom"] is True
        for group in installed["hooks"].values():
            assert len(group) == 1 and len(group[0]["hooks"]) == 1
        assert installed["hooks"]["PostToolUse"][0]["matcher"] == "Task|Agent"
        settings.write_bytes(backup)
        for name in ("security-review-gate.sh", "mark-security-reviewed.sh"):
            (settings.parent / "hooks" / name).unlink()
        assert settings.read_bytes() == backup
        assert not list((settings.parent / "hooks").iterdir())
        print("PASS two installs and rollback in an isolated home")


if __name__ == "__main__":
    main()
