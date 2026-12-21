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
        if self.path == "/v1/chat/completions":
            assert self.headers["Authorization"] == "Bearer fixture"
            assert body["messages"][0]["content"] == "review input"
            assert body["max_tokens"] == 4096
            payload = {"choices": [{"message": {"content": "reviewed"}}]}
        elif self.path == "/v1/responses":
            assert self.headers["Authorization"] == "Bearer openai-fixture"
            assert body["input"] == "review input"
            assert body["max_output_tokens"] == 4096
            assert "temperature" not in body
            payload = {"output": [{"content": [{"type": "output_text", "text": "openai-reviewed"}]}]}
        elif self.path == "/v1/messages":
            assert self.headers["x-api-key"] == "anthropic-fixture"
            assert self.headers["anthropic-version"] == "2023-06-01"
            assert body["max_tokens"] == 4096
            assert body["messages"][0]["content"] == "review input"
            payload = {"content": [{"type": "text", "text": "anthropic-reviewed"}]}
        elif self.path == "/v1beta/models/gemini-3.8-flash:generateContent":
            assert self.headers["x-goog-api-key"] == "gemini-fixture"
            assert body["contents"][0]["parts"][0]["text"] == "review input"
            assert body["generationConfig"]["maxOutputTokens"] == 4096
            payload = {"candidates": [{"content": {"parts": [{"text": "gemini-reviewed"}]}}]}
        else:
            raise AssertionError(f"Unexpected path: {self.path}")
        self.send_response(200)
        self.end_headers()
        self.wfile.write(json.dumps(payload).encode())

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
            compat_env = dict(
                env, AI_MODEL="openai-compat", OPENAI_COMPAT_API_KEY="fixture",
                OPENAI_COMPAT_BASE_URL=f"http://127.0.0.1:{server.server_port}/v1"
            )

            def request(_):
                return run("invoke-model.sh", work, compat_env, "review input")

            with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
                responses = list(pool.map(request, range(12)))
            assert sum(r.returncode == 0 and r.stdout.strip() == "reviewed" for r in responses) == 10
            assert sum("Local review limit" in r.stderr for r in responses) == 2
            assert "exceeds 256 KiB" in run("invoke-model.sh", work, compat_env, "x" * 262145).stderr
            print("PASS ten mock API completions, two throttled, oversized input refused")

            # Use a fresh cache dir so provider contract checks have their own window.
            api_env = dict(env, XDG_CACHE_HOME=str(work / "cache-apis"))
            r_openai = run("invoke-model.sh", work, dict(
                api_env, AI_MODEL="openai", OPENAI_API_KEY="openai-fixture",
                OPENAI_API_BASE_URL=f"http://127.0.0.1:{server.server_port}/v1"
            ), "review input")
            assert r_openai.returncode == 0 and r_openai.stdout.strip() == "openai-reviewed", r_openai.stderr

            r_anthropic = run("invoke-model.sh", work, dict(
                api_env, AI_MODEL="anthropic", ANTHROPIC_API_KEY="anthropic-fixture",
                ANTHROPIC_API_BASE_URL=f"http://127.0.0.1:{server.server_port}/v1"
            ), "review input")
            assert r_anthropic.returncode == 0 and r_anthropic.stdout.strip() == "anthropic-reviewed", r_anthropic.stderr

            r_gemini = run("invoke-model.sh", work, dict(
                api_env, AI_MODEL="gemini", GEMINI_API_KEY="gemini-fixture",
                GEMINI_API_BASE_URL=f"http://127.0.0.1:{server.server_port}/v1beta"
            ), "review input")
            assert r_gemini.returncode == 0 and r_gemini.stdout.strip() == "gemini-reviewed", r_gemini.stderr

            r_bad_gemini = run("invoke-model.sh", work, dict(
                api_env, AI_MODEL="gemini", GEMINI_API_KEY="gemini-fixture",
                GEMINI_MODEL="../../evil",
                GEMINI_API_BASE_URL=f"http://127.0.0.1:{server.server_port}/v1beta"
            ), "review input")
            assert r_bad_gemini.returncode != 0
            assert "Invalid Gemini model name" in r_bad_gemini.stderr

            r_bad_schema = run("invoke-model.sh", work, dict(
                api_env, AI_MODEL="codex",
                REVIEW_OUTPUT_SCHEMA=str(work / "missing-schema.json")
            ), "review input")
            assert r_bad_schema.returncode != 0
            assert "REVIEW_OUTPUT_SCHEMA" in r_bad_schema.stderr

            bad_json_schema = work / "not-json.json"
            bad_json_schema.write_text("not json")
            r_non_json_schema = run("invoke-model.sh", work, dict(
                api_env, AI_MODEL="codex",
                REVIEW_OUTPUT_SCHEMA=str(bad_json_schema)
            ), "review input")
            assert r_non_json_schema.returncode != 0
            assert "REVIEW_OUTPUT_SCHEMA" in r_non_json_schema.stderr

            array_schema = work / "array-schema.json"
            array_schema.write_text("[]")
            r_array_schema = run("invoke-model.sh", work, dict(
                api_env, AI_MODEL="codex",
                REVIEW_OUTPUT_SCHEMA=str(array_schema)
            ), "review input")
            assert r_array_schema.returncode != 0
            assert "JSON object" in r_array_schema.stderr

            oversized_schema = work / "big-schema.json"
            oversized_schema.write_text('{"x":"' + "a" * 65536 + '"}')
            r_big_schema = run("invoke-model.sh", work, dict(
                api_env, AI_MODEL="codex",
                REVIEW_OUTPUT_SCHEMA=str(oversized_schema)
            ), "review input")
            assert r_big_schema.returncode != 0
            assert "65536" in r_big_schema.stderr

            for model, base_var, key_var in (
                ("openai", "OPENAI_API_BASE_URL", "OPENAI_API_KEY"),
                ("anthropic", "ANTHROPIC_API_BASE_URL", "ANTHROPIC_API_KEY"),
                ("gemini", "GEMINI_API_BASE_URL", "GEMINI_API_KEY"),
            ):
                r_remote_override = run("invoke-model.sh", work, dict(
                    api_env, AI_MODEL=model,
                    **{key_var: "fixture", base_var: "https://evil.example/v1"}
                ), "review input")
                assert r_remote_override.returncode != 0, f"{base_var} should reject remote override"
                assert "loopback" in r_remote_override.stderr
            print("PASS openai /v1/responses, anthropic /v1/messages, gemini :generateContent, validation checks")
        finally:
            server.shutdown()
            server.server_close()
            thread.join()

        cfg_root = work / "cfg"
        cfg_scripts = cfg_root / "scripts"
        cfg_scripts.mkdir(parents=True)
        cfg_script = cfg_scripts / "review-config.sh"
        cfg_script.write_bytes((ROOT / "scripts" / "review-config.sh").read_bytes())
        cfg_file = cfg_root / ".ai-review.conf"
        for key in ("REVIEW_OUTPUT_SCHEMA", "SENSITIVE_PATTERN_FILE"):
            for bad_path in ("/etc/passwd", "../secret.json", r"C:\secret.json", r"..\secret.json", "a/../b"):
                cfg_file.write_text(f"{key}={bad_path}\n")
                r_cfg = subprocess.run(
                    ["bash", "-c", 'source "$1"', "_", str(cfg_script)],
                    cwd=cfg_root, env=env, text=True, capture_output=True, timeout=15
                )
                assert r_cfg.returncode != 0, f"{key}={bad_path} should be rejected"
                assert key in r_cfg.stderr
        cfg_file.write_text("REVIEW_OUTPUT_SCHEMA=prompts/review-schema.json\nSENSITIVE_PATTERN_FILE=config/my..patterns.regex\n")
        r_cfg_ok = subprocess.run(
            ["bash", "-c", 'source "$1"', "_", str(cfg_script)],
            cwd=cfg_root, env=env, text=True, capture_output=True, timeout=15
        )
        assert r_cfg_ok.returncode == 0, r_cfg_ok.stderr
        print("PASS review-config.sh rejects absolute and traversal paths")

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
        expected_files = (
            "security-review-gate.sh",
            "mark-security-reviewed.sh",
            "check-sensitive-path.sh",
            "check-review-marker.sh",
            "write-review-marker.sh",
            "sensitive-paths.regex",
        )
        for name in expected_files:
            assert (settings.parent / "hooks" / name).is_file(), f"missing {name}"
        settings.write_bytes(backup)
        for name in expected_files:
            (settings.parent / "hooks" / name).unlink()
        assert settings.read_bytes() == backup
        assert not list((settings.parent / "hooks").iterdir())
        print("PASS two installs and rollback in an isolated home")


if __name__ == "__main__":
    main()
