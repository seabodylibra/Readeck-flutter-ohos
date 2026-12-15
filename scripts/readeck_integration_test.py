# SPDX-License-Identifier: GPL-3.0-or-later
"""Spin up an isolated Readeck 0.23.6 server and run the Dart client integration suite."""

import hashlib
import http.client
import http.cookiejar
import http.server
import json
import os
from pathlib import Path
import secrets
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
import urllib.parse
import urllib.request

READECK_VERSION = "0.23.6"
READECK_URL = (
    f"https://codeberg.org/readeck/readeck/releases/download/{READECK_VERSION}/"
    f"readeck-{READECK_VERSION}-windows-amd64.exe"
)
READECK_SHA256 = "6750261a33706c828feeab2d64655b9b6a76c7ad5c8e17973db569fc0b29fd00"

FIXTURE_ARTICLE_HTML = """<!DOCTYPE html>
<html lang="zh-CN">
<head><meta charset="utf-8"><title>鸿蒙 Flutter 实测文章</title></head>
<body>
  <article>
    <h1>鸿蒙 Flutter 实测文章</h1>
    <p>这是一篇用于隔离测试 Readeck Flutter 鸿蒙客户端的真实中英文混合文章。</p>
    <p>It verifies article extraction, HTML sanitization, offline caching, and TTS chunking.</p>
    <script>window.__xss_should_never_run = true;</script>
    <iframe src="https://evil.invalid/embed"></iframe>
    <p><a href="javascript:alert(1)">Dangerous Link</a> and <a href="https://readeck.org">Official Readeck</a></p>
  </article>
</body>
</html>
"""


def find_free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def ensure_readeck_binary(explicit_path: str | None = None) -> Path:
    if explicit_path:
        p = Path(explicit_path)
        if not p.is_file():
            raise FileNotFoundError(f"Readeck binary not found: {p}")
        return p

    cache_dir = Path(tempfile.gettempdir()) / "readeck-flutter-ohos-test-cache"
    cache_dir.mkdir(parents=True, exist_ok=True)
    binary = cache_dir / f"readeck-{READECK_VERSION}-windows-amd64.exe"

    if not binary.is_file():
        print(f"Downloading Readeck {READECK_VERSION} test binary...")
        tmp = binary.with_suffix(".tmp")
        urllib.request.urlretrieve(READECK_URL, tmp)
        tmp.replace(binary)

    digest = hashlib.sha256(binary.read_bytes()).hexdigest()
    if digest.lower() != READECK_SHA256.lower():
        binary.unlink(missing_ok=True)
        raise RuntimeError(f"Readeck binary SHA-256 mismatch: {digest}")
    return binary


class FixtureHandler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        data = FIXTURE_ARTICLE_HTML.encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, format, *args):
        return


def obtain_oauth_token(port: int, username: str, password: str) -> str:
    def api_req(method: str, route: str, body=None, expected=(200, 201)):
        conn = http.client.HTTPConnection("127.0.0.1", port, timeout=5)
        try:
            headers = {"Accept": "application/json"}
            payload = None
            if body is not None:
                headers["Content-Type"] = "application/json"
                payload = json.dumps(body)
            conn.request(method, f"/api/{route}", payload, headers)
            res = conn.getresponse()
            raw = res.read()
            if res.status not in expected:
                raise RuntimeError(f"{method} /api/{route} -> {res.status}: {raw!r}")
            return json.loads(raw) if raw else None
        finally:
            conn.close()

    grant = "urn:ietf:params:oauth:grant-type:device_code"
    client = api_req(
        "POST",
        "oauth/client",
        {
            "client_name": "ReadeckFlutterOhosTest",
            "client_uri": "https://readeck.org",
            "software_id": "org.readeck.flutter.test",
            "software_version": "0.3.4",
            "grant_types": [grant],
        },
    )
    device = api_req(
        "POST",
        "oauth/device",
        {
            "client_id": client["client_id"],
            "scope": "bookmarks:read bookmarks:write profile:read",
        },
    )

    cookies = http.cookiejar.CookieJar()
    opener = urllib.request.build_opener(
        urllib.request.ProxyHandler({}),
        urllib.request.HTTPCookieProcessor(cookies),
    )
    login_url = f"http://127.0.0.1:{port}/login"
    opener.open(login_url).close()
    form = urllib.parse.urlencode({"username": username, "password": password}).encode()
    opener.open(urllib.request.Request(login_url, form, {"Referer": login_url})).close()

    verify_page = opener.open(device["verification_uri_complete"])
    verify_url = verify_page.url
    verify_page.close()
    approve = urllib.parse.urlencode(
        {"granted": "1", "user_code": device["user_code"]}
    ).encode()
    opener.open(urllib.request.Request(verify_url, approve, {"Referer": verify_url})).close()

    token_resp = api_req(
        "POST",
        "oauth/token",
        {
            "grant_type": grant,
            "client_id": client["client_id"],
            "device_code": device["device_code"],
        },
    )
    return token_resp["access_token"]


def main() -> int:
    repo_root = Path(__file__).resolve().parent.parent
    flutter_sdk = Path(
        os.environ.get(
            "FLUTTER_OHOS_SDK",
            r"D:\Projects\HarmonyOS-Dev\flclashohos\.dart_tool\toolchains\flutter-ohos",
        )
    )
    dart_bat = flutter_sdk / "bin" / "dart.bat"
    if not dart_bat.is_file():
        raise FileNotFoundError(f"dart.bat not found at {dart_bat}")

    readeck_bin = ensure_readeck_binary(sys.argv[1] if len(sys.argv) > 1 else None)
    work_dir = Path(tempfile.mkdtemp(prefix="readeck-ohos-it-"))
    data_dir = work_dir / "data"
    data_dir.mkdir(parents=True, exist_ok=True)

    readeck_port = find_free_port()
    fixture_port = find_free_port()
    password = secrets.token_urlsafe(16)
    username = "ohostest"

    fixture_server = http.server.ThreadingHTTPServer(
        ("127.0.0.1", fixture_port), FixtureHandler
    )
    fixture_thread = threading.Thread(target=fixture_server.serve_forever, daemon=True)
    fixture_thread.start()

    server_env = {
        k: v
        for k, v in os.environ.items()
        if k.upper() in ("SYSTEMROOT", "TEMP", "TMP", "WINDIR")
    }

    server_proc = None
    try:
        # Initialize database schema and isolated test user
        subprocess.run(
            [str(readeck_bin), "migrate"],
            cwd=str(work_dir),
            env=server_env,
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.PIPE,
        )
        subprocess.run(
            [
                str(readeck_bin),
                "user",
                "-u",
                username,
                "-email",
                "ohostest@example.invalid",
                "-p",
                "env:RD_TEST_PW",
            ],
            cwd=str(work_dir),
            env=dict(server_env, RD_TEST_PW=password),
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.PIPE,
        )

        server_proc = subprocess.Popen(
            [
                str(readeck_bin),
                "serve",
                "-host",
                "127.0.0.1",
                "-port",
                str(readeck_port),
            ],
            cwd=str(work_dir),
            env=server_env,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )

        # Wait for Readeck server to accept connections
        ready = False
        for _ in range(80):
            if server_proc.poll() is not None:
                raise RuntimeError(
                    f"Readeck server exited early with code {server_proc.returncode}"
                )
            try:
                conn = http.client.HTTPConnection("127.0.0.1", readeck_port, timeout=2)
                conn.request("GET", "/api/bookmarks")
                res = conn.getresponse()
                res.read()
                conn.close()
                if res.status in (401, 403):
                    ready = True
                    break
            except OSError:
                time.sleep(0.1)
        if not ready:
            raise RuntimeError("Readeck server startup timed out")

        token = obtain_oauth_token(readeck_port, username, password)
        base_url = f"http://127.0.0.1:{readeck_port}"
        fixture_url = f"http://127.0.0.1:{fixture_port}/article.html"
        print(f"Isolated Readeck {READECK_VERSION} running at {base_url}")

        result = subprocess.run(
            [
                str(dart_bat),
                "run",
                str(repo_root / "scripts" / "run_dart_verification.dart"),
                base_url,
                token,
                fixture_url,
            ],
            cwd=str(repo_root),
            check=False,
        )
        return result.returncode
    finally:
        fixture_server.shutdown()
        fixture_server.server_close()
        if server_proc is not None and server_proc.poll() is None:
            server_proc.terminate()
            try:
                server_proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                server_proc.kill()
        shutil.rmtree(work_dir, ignore_errors=True)


if __name__ == "__main__":
    raise SystemExit(main())
