"""Once per installation. The TV retains PKCE verifier and all credentials."""
import argparse
import hmac
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
import time
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.parse import parse_qs, urlencode, urlsplit

ROOT = Path(__file__).resolve().parents[1]
RESOURCE = "https://api.openai.com/v1"
AUTH = "https://auth.openai.com/api/accounts/authorize"
CALLBACK = "/auth/callback"


def check(ok, message="Invalid or expired request. Start again in Luma."):
    if not ok:
        raise ValueError(message)


def authorise(request, port):
    for key in ("nonce", "state", "challenge"):
        check(re.fullmatch(r"[A-Za-z0-9_-]{43}", request[key]))
    check(re.fullmatch(r"urn:uuid:[0-9a-f-]{36}", request["host"]))
    check(re.fullmatch(r"[A-Za-z0-9_-]{1,256}", request["client"]))
    check(-30 < time.time() - request["created"] < 295)
    fields = dict(client_id=request["client"], ext_agent_host_id=request["host"],
                  response_type="code", redirect_uri=f"http://127.0.0.1:{port}{CALLBACK}",
                  scope="openid profile email offline_access resource.invoke chatgpt.tokens.use.direct",
                  resource=RESOURCE, state=request["state"], nonce=request["nonce"],
                  code_challenge_method="S256", code_challenge=request["challenge"])
    if request["client"] == "dynamic_agent_client":
        fields["agent_name_hint"] = "Luma"
    elif request["consent"] is True:
        fields["prompt"] = "consent"
    return AUTH + "?" + urlencode(fields)


def parse_callback(target, host, state, port):
    url = urlsplit(target)
    check(host == f"127.0.0.1:{port}" and len(target) <= 12000)
    check(url.path == CALLBACK and not (url.scheme or url.netloc or url.fragment))
    fields = parse_qs(url.query, keep_blank_values=True, max_num_fields=30)
    check(all(len(v) == 1 for v in fields.values()))
    check(hmac.compare_digest(fields["state"][0], state))
    reply = dict(port=port, state=state)
    if "error" in fields:
        reply["error"] = "cancelled"
    else:
        check(0 < len(fields["code"][0]) < 8192)
        reply["code"] = fields["code"][0]
        if "client_id" in fields:
            check(re.fullmatch("[A-Za-z0-9_-]{1,256}", fields["client_id"][0]))
            reply["client"] = fields["client_id"][0]
    return reply


class Loopback(HTTPServer):
    allow_reuse_address = False
    timeout = 1

    def get_request(self):
        sock, addr = super().get_request()
        sock.settimeout(2)
        return sock, addr

    def handle_error(self, request, addr):
        pass  # Never log an OAuth response.


class CallbackHandler(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_GET(self):
        try:
            self.server.reply = parse_callback(self.path, self.headers.get("Host"),
                                               self.server.state, self.server.server_port)
        except (KeyError, ValueError, TypeError):
            self.send_error(400, "Invalid callback")
            return
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("Content-Security-Policy", "default-src 'none'; script-src 'unsafe-inline'; frame-ancestors 'none'")
        self.end_headers()
        self.wfile.write(b"<!doctype html><title>Luma</title><script>history.replaceState(null,'','/')</script>"
                         b"<h1>Luma</h1><p>Return to your Apple TV to check the result. You can close this tab.</p>")


def connect(folder, name=None, bundle=None):
    def ctl(*args):
        result = folder / "status.json"
        result.unlink(missing_ok=True)
        subprocess.run(["/usr/bin/xcrun", "devicectl", *args, "--timeout", "15", "--quiet", "-j", result],
                       check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=22)
        return json.loads(result.read_bytes())["result"]

    targets = [v for v in ctl("list", "devices")["devices"]
               if v["hardwareProperties"]["platform"] == "tvOS"
               and v["connectionProperties"]["pairingState"] == "paired"
               and (name is None or v["deviceProperties"]["name"] == name)]
    check(len(targets) == 1, "Choose one paired Apple TV with --device followed by its name in quotes.")
    device = targets[0]["identifier"]
    apps = ctl("device", "info", "apps", "--device", device)["apps"]
    installed = [a["bundleIdentifier"] for a in apps if a["name"] == "Luma" and a.get("builtByDeveloper")
                 and (bundle == a["bundleIdentifier"] if bundle else a["bundleIdentifier"].startswith("app.lumaplayer.tv.t"))]
    check(len(installed) == 1, "Check the installed Luma version and bundle identifier.")
    args = ["--device", device, "--domain-type", "appDataContainer", "--domain-identifier", installed[0]]

    def read():
        path = folder / "request.json"
        path.unlink(missing_ok=True)
        ctl("device", "copy", "from", *args, "--source", "Library/Caches/LumaPlan.json", "--destination", path)
        check(path.is_file() and path.stat().st_size < 4096)
        return json.loads(path.read_bytes())

    request = read()
    with Loopback(("127.0.0.1", 0), CallbackHandler) as server:
        url = authorise(request, server.server_port)
        server.state, server.reply = request["state"], None
        print("Approve Luma in your Mac browser. Leave this window open until the Apple TV confirms.", flush=True)
        subprocess.run(["/usr/bin/open", url], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        while not server.reply:
            check(time.time() < request["created"] + 295)
            server.handle_request()
        reply = server.reply
    check(read() == request)
    check(time.time() < request["created"] + 300)
    path = folder / ("LumaReply-" + request["state"] + ".json")
    path.write_text(json.dumps(reply))
    ctl("device", "copy", "to", *args, "--source", path, "--destination", "Library/Caches/" + path.name)
    print("Returned to Luma. Check your Apple TV for the result.")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--device")
    parser.add_argument("--bundle")
    args = parser.parse_args()
    os.umask(0o077)
    try:
        with tempfile.TemporaryDirectory(dir=ROOT, prefix=".luma-pair-") as tmp:
            os.environ["TMPDIR"] = tmp + "/"
            connect(Path(tmp), args.device, args.bundle)
    except KeyboardInterrupt:
        raise SystemExit("Sign-in cancelled.")
    except (OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError) as exc:
        msg = str(exc) if type(exc) is ValueError else "Open Continue with ChatGPT on your paired Apple TV first. Check Xcode and try again."
        raise SystemExit(msg) from None


if __name__ == "__main__":
    main()
