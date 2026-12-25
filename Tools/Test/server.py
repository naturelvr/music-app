"""Stands in for Vela's server and Google in the simulator: the parts of Supabase's sign-in and tables that Vela uses, in memory.
server.py <port>. Every code is 481923. /test/... changes how it behaves."""
import base64, hashlib, json, re, sys, time, uuid
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, quote, unquote, urlparse
CODE, KEY = "481923", "sb_publishable_test"
people, access, refresh, libraries, parts, last_code, google = {}, {}, {}, {}, {}, {}, {}
down, slow, wait = False, 0.0, 60
GOOGLE = {"mara": ("g-mara", "Mara Lind", "mara@example.com"), "noa": ("g-noa", "Noa Berg", "noa@example.com")}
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
        if not self.path.startswith("/test"): print(time.strftime("%H:%M:%S"), self.command, unquote(self.path)[:110], status, body.get("code", "") if isinstance(body, dict) else "", len(self.raw), flush=True)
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
            if what == "other":
                for l in libraries.values(): l["device"] = str(uuid.uuid4())
            return self.out(200, {"people": [{"email": p["email"], "ids": [i["provider"] for i in p["ids"]], "library": libraries.get(p["id"], {}).get("saved_at"),
                                             "parts": {n: len(d) for (o, n), d in sorted(parts.items()) if o == p["id"]}} for p in people.values()]})
        if down: self.close_connection = True; self.connection.close(); return
        if path == "/google/auth":
            back = lambda who: f'{q["redirect_uri"]}?state={quote(q["state"])}&code={who}.{q["nonce"]}.{q["code_challenge"]}'
            page = "<meta name=viewport content='width=device-width'><h1>Choose an account</h1>" + "".join(f"<p><a style='font-size:30px' href='{back(w)}'>{GOOGLE[w][1]}</a>" for w in GOOGLE)
            return self.out(200, page.encode(), "text/html")
        if path == "/google/token":
            f = {k: v[0] for k, v in parse_qs(self.raw.decode()).items()}; who, nonce, challenge = f["code"].split(".")
            assert base64.urlsafe_b64encode(hashlib.sha256(f["code_verifier"].encode()).digest()).decode().rstrip("=") == challenge, "verifier"
            return self.out(200, {"id_token": f"{who}.{nonce}", "access_token": "x"})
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
        if path.endswith("/use_here"): libraries[me] = {"device": b["device"], "saved_at": libraries.get(me, {}).get("saved_at", now())}; return self.out(204, b"")
        if path.endswith("/opens_with_password"):
            p = self.me(); has = bool(p.get("password")) and p["ok"]
            if has and not any(i["provider"] == "email" for i in p["ids"]): p["ids"].append({"id": str(uuid.uuid4()), "provider": "email"})
            return self.out(200, json.dumps(has).encode())
        if path.endswith("/delete_account"):
            people.pop(me); libraries.pop(me, None)
            for k in [k for k in parts if k[0] == me]: del parts[k]
            return self.out(204, b"")
        if path.endswith("/save_parts"):
            l = libraries.setdefault(me, {"device": b["device"]})
            if l["device"] != b["device"]: raise No(400, "P0001", "other_device")
            for x in b["parts"]:
                assert re.fullmatch("[a-z0-9:-]{1,80}", x["name"]), x["name"]
                if x["data"] is None: parts.pop((me, x["name"]), None)
                else: base64.b64decode(x["data"], validate=True); parts[me, x["name"]] = x["data"]
            print("  parts", [x["name"] + ("" if x["data"] else " GONE") for x in b["parts"]], flush=True)
            l["saved_at"] = now(); return self.out(200, json.dumps(l["saved_at"]).encode())
        if path.endswith("/libraries"): return self.out(200, json.dumps([libraries[me]] if me in libraries else []).encode())
        if path.endswith("/library_parts"):
            mine = sorted((n, d) for (o, n), d in parts.items() if o == me)
            if "name" in q: want = re.findall('"([^"]+)"', q["name"]); mine = [x for x in mine if x[0] in want]
            start = int(q.get("offset", 0)); mine = mine[start:start + int(q.get("limit", 1000))]
            return self.out(200, json.dumps([{"name": n, **({"data": d} if "data" in q["select"] else {})} for n, d in mine]).encode())
        raise No(404, "no_route", route)
    def do(self):
        self.raw = b""
        try: self.handle_one()
        except No as e: self.out(e.status, e.body)
        except Exception as e: print("BROKEN", self.path, repr(e), flush=True); self.out(500, {"code": "broken", "message": repr(e)})
    do_GET = do_POST = do_PUT = do_DELETE = do

class Quiet(ThreadingHTTPServer):
    def handle_error(self, *a): pass  # the app closed a connection

if __name__ == "__main__": Quiet(("127.0.0.1", int(sys.argv[1])), H).serve_forever()
