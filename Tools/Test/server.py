"""Stands in for Vela's server and Google in the simulator: the parts of Supabase's sign-in and tables that Vela uses, in memory.
server.py <port>. Every code is 481923. /test/... changes how it behaves."""
import base64, hashlib, json, re, struct, sys, threading, time, uuid, zlib
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, quote, unquote, urlparse
CODE, KEY = "481923", "sb_publishable_test"
people, access, refresh, libraries, parts, last_code, google = {}, {}, {}, {}, {}, {}, {}
down, slow, wait, quiet = False, 0.0, 60, False
GOOGLE = {"mara": ("g-mara", "Mara Lind", "mara@example.com"), "noa": ("g-noa", "Noa Berg", "noa@example.com")}
NOBODY = "00000000-0000-0000-0000-000000000000"
lines, lock = {}, threading.RLock()
def frame(sock, text):
    d = text.encode(); n = len(d)
    head = b"\x81" + (bytes([n]) if n < 126 else b"\x7e" + struct.pack(">H", n))
    try: sock.sendall(head + d)
    except OSError: pass
def tell(owner, number, device):
    """Realtime's broadcast from the database."""
    for sock, ref in list(lines.get(owner, [])):
        frame(sock, json.dumps({"topic": "realtime:library:" + owner, "event": "broadcast", "ref": None,
                                "payload": {"event": "saved", "type": "broadcast", "payload": {"number": number, "device": device}}}))
def other(p, do, name):
    """Another device (a computer) changes the library: what it has now, changed, saved under a new number."""
    def read(n):
        d = parts.get((p, n))
        if not d: return None
        raw = base64.b64decode(d[0])
        try: return json.loads(raw)
        except ValueError: return json.loads(zlib.decompress(raw, -15))
    def write(n, v): new[n] = v
    new, at = {}, time.time() - 978307200
    song = lambda i, t: {"artist": "Mara Lind", "artworkURL": f"https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg?{i}", "duration": "3:32", "isExplicit": False, "isVideo": False, "title": t, "videoID": f"other{i:06d}"}
    lists = {n: read(n) for (o, n) in list(parts) if o == p and n.startswith("playlist:")}
    key = next((n for n, v in lists.items() if v["name"] == name), None)
    if do == "new":
        i = str(uuid.uuid4()).upper()
        write("playlist:" + i.lower(), {"createdAt": at, "id": i, "name": name, "songs": [{"addedAt": at + n, "song": song(n, f"Computer song {n}")} for n in range(1, 4)]})
    if do == "rename": v = lists[key]; v["name"] = name + " two"; write(key, v)
    if do == "add": v = lists[key]; v["songs"].insert(0, {"addedAt": at, "song": song(9, "Added elsewhere")}); write(key, v)
    if do == "delete": write(key, None)
    if do == "like": v = read("liked") or []; write("liked", [{**{k: x for k, x in song(7, "Liked elsewhere").items() if k != "isVideo"}, "likedAt": at}] + v)
    if do == "colour": v = read("settings") or {"values": {}}; v["values"]["accentColorHex"] = name; v.setdefault("times", {})["accentColorHex"] = at; write("settings", v)
    if do == "name": write("profile", {"name": name})
    with lock:
        l = libraries[p]; l["number"] += 1; l["saved_at"] = now()
        for n, v in new.items():
            if v is None: parts.pop((p, n), None)
            else:
                z = zlib.compressobj(9, zlib.DEFLATED, -15); parts[p, n] = (pack(z.compress(json.dumps(v).encode()) + z.flush()), l["number"])
    print("OTHER", do, name, list(new), flush=True); tell(p, l["number"], str(uuid.uuid4()))
def pack(data): return base64.b64encode(data if isinstance(data, bytes) else data.encode()).decode()
now = lambda: datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")

class No(Exception):
    def __init__(self, status, code, message, **more): self.status, self.body = status, {"code": code, "message": message, **more}

def person(p):
    return {"id": p["id"], "aud": "authenticated", "email": p["email"], "created_at": p["made"], "confirmation_sent_at": p.get("sent"),
            "user_metadata": p.get("meta", {}), "identities": [{"identity_id": i["id"], "provider": i["provider"]} for i in p["ids"]]}
def session(p):
    a, r = uuid.uuid4().hex, uuid.uuid4().hex
    access[a] = refresh[r] = p["id"]
    return {"access_token": a, "refresh_token": r, "token_type": "bearer", "expires_in": 3600, "user": person(p)}
def by_email(e): return next((p for p in people.values() if p["email"] == e), None)
def code_to(p, kind, email):
    t = last_code.get(p["id"], 0) + wait - time.time()
    if t > 0: raise No(429, "over_email_send_rate_limit", f"For security purposes, you can only request this after {int(t) + 1} seconds.")
    last_code[p["id"]] = time.time(); print("CODE", kind, "to", email, flush=True)
def new(email, provider, **more):
    p = {"id": str(uuid.uuid4()), "email": email, "made": now(), "ids": [{"id": str(uuid.uuid4()), "provider": provider}], "ok": False, **more}
    people[p["id"]] = p; return p

class H(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass
    def out(self, status, body, kind="application/json", **head):
        data = body if isinstance(body, bytes) else json.dumps(body).encode()
        self.send_response(status); self.send_header("Content-Type", kind); self.send_header("Content-Length", str(len(data)))
        for k, v in head.items(): self.send_header(k, v)
        self.end_headers(); self.wfile.write(data)
        if not self.path.startswith("/test") and not quiet: print(time.strftime("%H:%M:%S"), self.command, unquote(self.path)[:110], status, body.get("code", "") if isinstance(body, dict) else "", len(self.raw), flush=True)
    def me(self):
        t = self.headers.get("Authorization", "").removeprefix("Bearer ")
        if t not in access: raise No(403, "bad_jwt", "invalid JWT: token is expired")
        if access[t] not in people: raise No(403, "user_not_found", "User from sub claim in JWT does not exist")
        return people[access[t]]
    def handle_one(self):
        global down, slow, wait
        u = urlparse(self.path); q = {k: v[0] for k, v in parse_qs(u.query).items()}; path = u.path
        self.raw = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        if path.startswith("/test/"):
            what = path[6:]
            if what == "down": down = q["on"] == "1"
            if what == "slow": slow = float(q["s"])
            if what == "wait": wait = int(q["s"]); last_code.clear()
            if what == "expire": access.clear()
            if what == "person": p = new(q["email"], "email", password="password11", ok=True)
            if what == "other": other(by_email(q["email"])["id"], q["do"], q.get("name", ""))
            if what == "old":  # as 0.57.1 left the account
                for l in libraries.values(): l.update(syncs=False, number=0)
            if what == "cut":
                for all in lines.values():
                    for sock, _ in all: sock.close()
            if what == "part":  # as it is: read by the tests
                p = by_email(q["email"]); d = parts.get((p["id"], q["name"])); return self.out(200, base64.b64decode(d[0]) if d else b"", "text/plain")
            if what == "write":  # another device saves
                p = by_email(q["email"])["id"]; l = libraries[p]; l["number"] += 1
                if self.raw: parts[p, q["name"]] = (pack(self.raw), l["number"])
                else: parts.pop((p, q["name"]), None)
                l["saved_at"] = now(); tell(p, l["number"], str(uuid.uuid4()))
            return self.out(200, {"people": [{"email": p["email"], "ids": [i["provider"] for i in p["ids"]], "library": libraries.get(p["id"], {}).get("saved_at"),
                                             "syncs": libraries.get(p["id"], {}).get("syncs", False), "number": libraries.get(p["id"], {}).get("number", 0), "listening": len(lines.get(p["id"], [])),
                                             "parts": {n: len(d[0]) for (o, n), d in sorted(parts.items()) if o == p["id"]}} for p in people.values()]})
        if down: self.close_connection = True; self.connection.close(); return
        if path == "/google/auth":
            back = lambda who: f'{q["redirect_uri"]}?state={quote(q["state"])}&code={who}.{q["nonce"]}.{q["code_challenge"]}'
            page = "<meta name=viewport content='width=device-width'><h1>Choose an account</h1>" + "".join(f"<p><a style='font-size:30px' href='{back(w)}'>{GOOGLE[w][1]}</a>" for w in GOOGLE)
            return self.out(200, page.encode(), "text/html")
        if path == "/google/token":
            f = {k: v[0] for k, v in parse_qs(self.raw.decode()).items()}; who, nonce, challenge = f["code"].split(".")
            assert base64.urlsafe_b64encode(hashlib.sha256(f["code_verifier"].encode()).digest()).decode().rstrip("=") == challenge, "verifier"
            return self.out(200, {"id_token": f"{who}.{nonce}", "access_token": "x"})
        if path == "/realtime/v1/websocket": return self.line(q)
        if self.headers.get("apikey") != KEY: raise No(401, "no_key", "No API key")
        time.sleep(slow)
        b = json.loads(self.raw) if self.raw else {}
        route = self.command + " " + path
        if route == "POST /auth/v1/signup":
            time.sleep(1); p = by_email(b["email"])
            if p and p["ok"]: return self.out(200, {**person(p), "id": str(uuid.uuid4()), "identities": []})
            p = p or new(b["email"], "email", password=b["password"]); code_to(p, "signup", p["email"]); p["sent"] = now()
            return self.out(200, person(p))
        if route == "POST /auth/v1/token":
            g = q["grant_type"]
            if g == "password":
                p = by_email(b["email"])
                if not p or p.get("password") != b["password"]: raise No(400, "invalid_credentials", "Invalid login credentials")
                if not p["ok"]: raise No(400, "email_not_confirmed", "Email not confirmed")
                return self.out(200, session(p))
            if g == "refresh_token":
                i = refresh.pop(b["refresh_token"], None)
                if i not in people: raise No(400, "refresh_token_not_found", "Invalid Refresh Token: Refresh Token Not Found")
                return self.out(200, session(people[i]))
            who, nonce = b["id_token"].split(".")
            if hashlib.sha256(b["nonce"].encode()).hexdigest() != nonce: raise No(400, "bad_nonce", "Nonces mismatch")
            gid, name, email = GOOGLE[who]
            owner = next((p for p in people.values() if any(i.get("google") == gid for i in p["ids"])), None)
            identity = {"id": str(uuid.uuid4()), "provider": "google", "google": gid}
            if b.get("link_identity"):
                p = self.me()
                if owner: raise No(422, "identity_already_exists", "Identity is already linked" + ("" if owner is p else " to another user"))
                p["ids"].append(identity); p["meta"] = {"full_name": name}; return self.out(200, session(p))
            p = owner or by_email(email)
            if not p: p = new(email, "google", ok=True, meta={"full_name": name}); p["ids"] = [identity]
            elif not owner: p["ids"].append(identity)
            return self.out(200, session(p))
        if route == "POST /auth/v1/verify":
            t, e = b["type"], b["email"]
            p = next((p for p in people.values() if p.get("next") == e), None) if t == "email_change" else by_email(e)
            if not p or b["token"] != CODE: raise No(403, "otp_expired", "Token has expired or is invalid")
            if t == "email_change":
                p["email"] = p.pop("next")
                if not any(i["provider"] == "email" for i in p["ids"]): p["ids"].append({"id": str(uuid.uuid4()), "provider": "email"})
            p["ok"] = True; return self.out(200, session(p))
        if route == "POST /auth/v1/recover":
            p = by_email(b["email"])
            if p: code_to(p, "recovery", p["email"])
            return self.out(200, {})
        if route == "POST /auth/v1/resend":
            p = by_email(b["email"]); code_to(p, b["type"], p["email"]); return self.out(200, {})
        if route == "GET /auth/v1/user": return self.out(200, person(self.me()))
        if route == "PUT /auth/v1/user":
            p = self.me()
            if "password" in b:
                if p.get("password") == b["password"]: raise No(422, "same_password", "New password should be different from the old password.")
                p["password"] = b["password"]
            if "email" in b:
                if by_email(b["email"]): raise No(422, "email_exists", "A user with this email address has already been registered")
                code_to(p, "email_change", b["email"]); p["next"] = b["email"]
            return self.out(200, person(p))
        if route.startswith("DELETE /auth/v1/user/identities/"):
            p = self.me()
            if len(p["ids"]) < 2: raise No(422, "single_identity_not_deletable", "User must have at least 1 identity after unlinking")
            p["ids"] = [i for i in p["ids"] if i["id"] != path.split("/")[-1]]; return self.out(200, {})
        if route == "POST /auth/v1/logout": self.me(); return self.out(204, b"")
        me = self.me()["id"]
        if path.endswith("/use_here"):
            l = libraries.setdefault(me, {"device": b["device"], "saved_at": now(), "number": 0, "syncs": False})
            if not l["syncs"]: l["device"] = b["device"]
            return self.out(204, b"")
        if path.endswith("/start_syncing"):
            l = libraries.setdefault(me, {"device": NOBODY, "saved_at": now(), "number": 1, "syncs": True})
            if not l["syncs"]: l.update(device=NOBODY, number=max(l["number"], 1), syncs=True)
            return self.out(204, b"")
        if path.endswith("/sync_parts"):
            with lock:
                l = libraries.get(me)
                if not l or not l["syncs"]: raise No(400, "P0001", "not_syncing")
                names = [x["name"] for x in b["parts"]]; assert len(names) == len(set(names)), "twice"
                for x in b["parts"]:
                    assert re.fullmatch("[a-z0-9:-]{1,80}", x["name"]), x["name"]
                    if parts.get((me, x["name"]), ("", 0))[1] != int(x["on"]): return self.out(200, b"null")
                l["number"] += 1
                for x in b["parts"]:
                    if x["data"] is None: parts.pop((me, x["name"]), None)
                    else: base64.b64decode(x["data"], validate=True); parts[me, x["name"]] = (x["data"], l["number"])
                l["saved_at"] = now()
                if not quiet: print("  parts", l["number"], [x["name"] + ("" if x["data"] else " GONE") for x in b["parts"]], flush=True)
                tell(me, l["number"], b["device"]); return self.out(200, str(l["number"]).encode())
        if path.endswith("/opens_with_password"):
            p = self.me(); has = bool(p.get("password")) and p["ok"]
            if has and not any(i["provider"] == "email" for i in p["ids"]): p["ids"].append({"id": str(uuid.uuid4()), "provider": "email"})
            return self.out(200, json.dumps(has).encode())
        if path.endswith("/delete_account"):
            people.pop(me); libraries.pop(me, None)
            for k in [k for k in parts if k[0] == me]: del parts[k]
            return self.out(204, b"")
        if path.endswith("/save_parts"):
            l = libraries.setdefault(me, {"device": b["device"], "number": 0, "syncs": False})
            if l["syncs"] or l["device"] != b["device"]: raise No(400, "P0001", "other_device")
            for x in b["parts"]:
                assert re.fullmatch("[a-z0-9:-]{1,80}", x["name"]), x["name"]
                if x["data"] is None: parts.pop((me, x["name"]), None)
                else: base64.b64decode(x["data"], validate=True); parts[me, x["name"]] = (x["data"], 1)
            print("  parts", [x["name"] + ("" if x["data"] else " GONE") for x in b["parts"]], flush=True)
            l["saved_at"] = now(); return self.out(200, json.dumps(l["saved_at"]).encode())
        if path.endswith("/libraries"): return self.out(200, json.dumps([libraries[me]] if me in libraries else []).encode())
        if path.endswith("/library_parts"):
            mine = sorted((n, d) for (o, n), d in parts.items() if o == me)
            if "name" in q: want = re.findall('"([^"]+)"', q["name"]); mine = [x for x in mine if x[0] in want]
            start = int(q.get("offset", 0)); mine = mine[start:start + int(q.get("limit", 1000))]
            return self.out(200, json.dumps([{"name": n, "number": d[1], **({"data": d[0]} if "data" in q["select"] else {})} for n, d in mine]).encode())
        raise No(404, "no_route", route)
    def line(self, q):
        """Realtime: joining a private channel, heartbeats, new keys."""
        key = base64.b64encode(hashlib.sha1((self.headers["Sec-WebSocket-Key"] + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode()).digest()).decode()
        assert q["apikey"] == KEY and q["vsn"] == "1.0.0"
        self.send_response(101); self.send_header("Upgrade", "websocket"); self.send_header("Connection", "Upgrade"); self.send_header("Sec-WebSocket-Accept", key); self.end_headers(); self.wfile.flush()
        self.close_connection = True; mine = None; sock = self.connection
        try:
            while True:
                a, c = self.rfile.read(2); n = c & 127
                if n == 126: n = struct.unpack(">H", self.rfile.read(2))[0]
                elif n == 127: n = struct.unpack(">Q", self.rfile.read(8))[0]
                mask = self.rfile.read(4) if c & 128 else b"\0" * 4
                d = bytes(x ^ mask[i % 4] for i, x in enumerate(self.rfile.read(n)))
                if a & 15 == 8: break
                if a & 15 != 1: continue
                m = json.loads(d); ok = True
                if m["event"] == "phx_join":
                    owner = access.get(m["payload"]["access_token"]); ok = bool(owner) and m["topic"] == "realtime:library:" + owner and m["payload"]["config"]["private"]
                    if ok: mine = (owner, (sock, m["ref"])); lines.setdefault(owner, []).append(mine[1])
                    print("LINE", "joined" if ok else "refused", flush=True)
                if m["event"] in ("phx_join", "heartbeat"):
                    frame(sock, json.dumps({"topic": m["topic"], "event": "phx_reply", "ref": m["ref"], "payload": {"status": "ok" if ok else "error", "response": {}}}))
        except (OSError, ValueError): pass
        finally:
            if mine: lines[mine[0]].remove(mine[1])
            print("LINE gone", flush=True)
    def do(self):
        self.raw = b""
        try: self.handle_one()
        except No as e: self.out(e.status, e.body)
        except Exception as e: print("BROKEN", self.path, repr(e), flush=True); self.out(500, {"code": "broken", "message": repr(e)})
    do_GET = do_POST = do_PUT = do_DELETE = do

class Quiet(ThreadingHTTPServer):
    def handle_error(self, *a): pass  # the app closed a connection

if __name__ == "__main__": Quiet(("127.0.0.1", int(sys.argv[1])), H).serve_forever()
