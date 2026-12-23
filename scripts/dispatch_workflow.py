"""Trigger the GitHub Actions build workflow and download the resulting IPA.

Uses only the Python standard library.

    python3 scripts/dispatch_workflow.py --repo OWNER/NAME --token ghp_... \
        --input ipa_source=release --input sign_mode=trollstore \
        --input bundle_id=com.kiloo.subwaysurf --input team_id=TEAMID12345 \
        --wait --output SnowSubwayMod.ipa

    python3 scripts/dispatch_workflow.py --selftest
"""

import argparse
import io
import json
import os
import sys
import time
import urllib.error
import urllib.request
import zipfile


class _RedirectNoAuth(urllib.request.HTTPRedirectHandler):
    """Do not leak the GitHub Authorization header to artifact storage hosts."""

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        new = super().redirect_request(req, fp, code, msg, headers, newurl)
        if new is not None and new.host != req.host:
            new.headers.pop("Authorization", None)
        return new


class GitHubClient:
    def __init__(self, token, api_base="https://api.github.com", timeout=60):
        self.token = token
        self.api_base = api_base.rstrip("/")
        self.timeout = timeout
        self.opener = urllib.request.build_opener(_RedirectNoAuth())

    def request(self, method, path, payload=None, raw=False):
        url = path if path.startswith("http://") or path.startswith("https://") \
            else self.api_base + path
        data = json.dumps(payload).encode("utf-8") if payload is not None else None
        headers = {"Accept": "application/vnd.github+json",
                   "User-Agent": "snow-subway-build/1.0"}
        if self.token:
            headers["Authorization"] = f"Bearer {self.token}"
        if data is not None:
            headers["Content-Type"] = "application/json"
        req = urllib.request.Request(url, data=data, headers=headers, method=method)
        with self.opener.open(req, timeout=self.timeout) as resp:
            return resp.read() if raw else json.loads(resp.read().decode("utf-8") or "{}")

    def dispatch(self, repo, workflow, ref, inputs):
        path = f"/repos/{repo}/actions/workflows/{workflow}/dispatches"
        self.request("POST", path, {"ref": ref, "inputs": inputs})
        return f"https://github.com/{repo}/actions/workflows/{workflow}"

    def latest_dispatch_run(self, repo, workflow, after_id=0):
        path = f"/repos/{repo}/actions/workflows/{workflow}/runs?per_page=10&event=workflow_dispatch"
        data = self.request("GET", path)
        for run in data.get("workflow_runs", []):
            if run.get("id", 0) > after_id:
                return run
        return None

    def wait_for_run(self, repo, workflow, after_id=0, poll=15, max_wait=3600):
        start = time.monotonic()
        while time.monotonic() - start < max_wait:
            run = self.latest_dispatch_run(repo, workflow, after_id)
            if run and run.get("status") == "completed":
                return run
            time.sleep(poll)
        raise TimeoutError("workflow run did not finish within max_wait seconds")

    def download_artifact(self, repo, run_id, artifact_name, output):
        data = self.request("GET", f"/repos/{repo}/actions/runs/{run_id}/artifacts")
        for art in data.get("artifacts", []):
            if art.get("name") == artifact_name or artifact_name in art.get("name", ""):
                blob = self.request("GET", art["archive_download_url"], raw=True)
                with zipfile.ZipFile(io.BytesIO(blob)) as z:
                    ipas = [n for n in z.namelist() if n.lower().endswith(".ipa")]
                    if not ipas:
                        raise RuntimeError("artifact zip contains no .ipa")
                    os.makedirs(os.path.dirname(os.path.abspath(output)), exist_ok=True)
                    with open(output, "wb") as f:
                        f.write(z.read(ipas[0]))
                return output
        raise RuntimeError(f"artifact '{artifact_name}' not found for run {run_id}")


def selftest():
    import threading
    from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

    fake_ipa = b"PK\x03\x04snow-selftest-ipa"
    artifact_zip = io.BytesIO()
    with zipfile.ZipFile(artifact_zip, "w") as z:
        z.writestr("SnowSubwayMod.ipa", fake_ipa)
    artifact_bytes = artifact_zip.getvalue()

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def do_POST(self):
            length = int(self.headers.get("Content-Length", "0"))
            body = json.loads(self.rfile.read(length) or b"{}")
            assert body["inputs"]["sign_mode"] == "unsigned"
            self.send_response(204)
            self.end_headers()

        def do_GET(self):
            port = self.server.server_port
            if "/runs?" in self.path:
                payload = {"workflow_runs": [
                    {"id": 42, "status": "completed", "conclusion": "success",
                     "html_url": "http://local/run/42"}]}
            elif "/artifacts" in self.path:
                assert self.headers.get("Authorization") == "Bearer test-token"
                payload = {"artifacts": [{"name": "SnowSubwayMod",
                                          "archive_download_url":
                                              f"http://127.0.0.1:{port}/download/artifact"}]}
            elif self.path == "/download/artifact":
                assert self.headers.get("Authorization") == "Bearer test-token"
                self.send_response(302)
                self.send_header("Location", f"http://localhost:{port}/storage/artifact.zip")
                self.end_headers()
                return
            elif self.path == "/storage/artifact.zip":
                # storage host redirect must not receive Authorization
                assert not self.headers.get("Authorization"), "token leaked to storage"
                self.send_response(200)
                self.send_header("Content-Type", "application/zip")
                self.send_header("Content-Length", str(len(artifact_bytes)))
                self.end_headers()
                self.wfile.write(artifact_bytes)
                return
            else:
                self.send_response(404)
                self.end_headers()
                return
            raw = json.dumps(payload).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(raw)))
            self.end_headers()
            self.wfile.write(raw)

    srv = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    thread = threading.Thread(target=srv.serve_forever, daemon=True)
    thread.start()
    try:
        import tempfile
        client = GitHubClient("test-token", api_base=f"http://127.0.0.1:{srv.server_port}")
        client.dispatch("snow/test", "ios.yml", "main",
                        {"sign_mode": "unsigned"})
        run = client.wait_for_run("snow/test", "ios.yml", poll=0)
        assert run["conclusion"] == "success"
        with tempfile.TemporaryDirectory() as t:
            out = os.path.join(t, "SnowSubwayMod.ipa")
            client.download_artifact("snow/test", run["id"], "SnowSubwayMod", out)
            assert open(out, "rb").read() == fake_ipa
        print("[snow] selftest passed: dispatch, run poll, artifact download, token isolation")
    finally:
        srv.shutdown()
        srv.server_close()


def main():
    ap = argparse.ArgumentParser(description="Dispatch SnowSubwayMod GitHub Actions build")
    ap.add_argument("--repo", help="OWNER/NAME")
    ap.add_argument("--token", help="GitHub PAT with actions:write (or GITHUB_TOKEN env)")
    ap.add_argument("--workflow", default="ios.yml")
    ap.add_argument("--ref", default="main")
    ap.add_argument("--input", action="append", default=[], metavar="KEY=VALUE")
    ap.add_argument("--wait", action="store_true", help="poll until the run completes")
    ap.add_argument("--output", default="SnowSubwayMod.ipa", help="local path for the built IPA")
    ap.add_argument("--artifact", default="SnowSubwayMod")
    ap.add_argument("--selftest", action="store_true")
    args = ap.parse_args()

    if args.selftest:
        selftest()
        return 0
    if not args.repo:
        ap.error("--repo is required unless --selftest is used")
    token = args.token or os.environ.get("GITHUB_TOKEN")
    if not token:
        ap.error("provide --token or GITHUB_TOKEN")

    inputs = {}
    for item in args.input:
        if "=" not in item:
            ap.error(f"invalid --input '{item}', expected KEY=VALUE")
        k, v = item.split("=", 1)
        inputs[k] = v

    client = GitHubClient(token)
    before = client.latest_dispatch_run(args.repo, args.workflow)
    before_id = before["id"] if before else 0
    url = client.dispatch(args.repo, args.workflow, args.ref, inputs)
    print(f"[snow] dispatched: {url}")

    if not args.wait:
        return 0
    run = client.wait_for_run(args.repo, args.workflow, after_id=before_id)
    print(f"[snow] run {run['id']} finished: {run.get('conclusion')} ({run.get('html_url')})")
    if run.get("conclusion") != "success":
        return 1
    client.download_artifact(args.repo, run["id"], args.artifact, args.output)
    print(f"[snow] downloaded {args.output}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
