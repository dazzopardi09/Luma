"""Offline contract tests for Luma's one-time Mac link."""
import sys
import time
import json
import threading
from http.client import HTTPConnection
from pathlib import Path
from urllib.parse import parse_qs, urlsplit, urlencode
from unittest.mock import patch
from tempfile import TemporaryDirectory

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Scripts"))
import link_plan as bridge

req = dict(host="urn:uuid:"+"d"*36, state="s"*43, nonce="n"*43, challenge="c"*43,
           client="dynamic_agent_client", consent=False, created=time.time())
with bridge.Loopback(("127.0.0.1", 0), bridge.CallbackHandler) as srv:
    srv.state, srv.reply = req["state"], None
    port = srv.server_port
    url = urlsplit(bridge.authorise(req, port))
    q = parse_qs(url.query)
    assert url.hostname == "auth.openai.com" and url.path == "/api/accounts/authorize"
    assert q["agent_name_hint"] == ["Luma"] and q["code_challenge_method"] == ["S256"]
    assert q["redirect_uri"] == [f"http://127.0.0.1:{port}/auth/callback"]
    assert "chatgpt.tokens.use.direct" in q["scope"][0] and "offline_access" in q["scope"][0]
    again = parse_qs(urlsplit(bridge.authorise(dict(req, client="issued", consent=True), port)).query)
    assert "agent_name_hint" not in again and again["client_id"] == ["issued"] and again["prompt"] == ["consent"]

    def send(path, status):
        t = threading.Thread(target=srv.handle_request)
        t.start()
        conn = HTTPConnection("127.0.0.1", port, timeout=3)
        conn.request("GET", path)
        reply = conn.getresponse()
        assert reply.status == status and b"single-use" not in reply.read()
        conn.close()
        t.join(timeout=3)
        assert not t.is_alive()

    route = bridge.CALLBACK + "?" + urlencode(dict(state=req["state"], code="single-use", client_id="issued"))
    send("/unrelated", 400)
    send(route + "&code=duplicate", 400)
    send(route.replace(req["state"], "wrong"), 400)
    assert srv.reply is None
    send(route, 200)
    assert srv.reply["port"] == port and srv.reply["code"] == "single-use"
    for host in ["remote", "127.0.0.1", "localhost:4444"]:
        try:
            bridge.parse_callback(route, host, req["state"], port)
        except ValueError:
            continue
        raise AssertionError("non-matching origin")
    assert bridge.parse_callback("/auth/callback?state=" + req["state"] + "&error=access_denied",
                                 f"127.0.0.1:{port}", req["state"], port)["error"] == "cancelled"
print("PASS loopback, client reuse, exact redirect, disallowed hosts, unrelated tabs, replay parameters, consent and cancellation")
