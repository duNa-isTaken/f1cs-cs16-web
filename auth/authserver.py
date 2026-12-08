
"""Account / settings backend for the web shell (stdlib only, SQLite).

Endpoints (JSON):
  POST /api/register {username,password}      POST /api/login {username,password}
  POST /api/logout {token}                    POST /api/password {token,old?,new}
  POST /api/gameticket {token}                GET  /api/me  (Authorization: Bearer or ?token=)
  GET  /api/gameauth?token=                   (used by the f1cs_auth AMXX plugin; accepts ticket or legacy token)
  POST /api/settings {token,settings}         POST/GET /api/spray
  GET  /api/admin/users?token= (admin)        POST /api/admin/user {token,username,action: reset|delete|setadmin}
  GET  /api/players /api/myteam /api/rank /api/state /api/busy   (read the plugin JSON files in /gamedata)

Security: PBKDF2 password hashes, one-time passwords after an admin reset (must_change), failed login limit per
client IP + user (X-Forwarded-For is trusted only from the "caddy" container), registration limit per IP, sessions
expire after 30 days. The main admin (env ADMIN_USER) is created on first start with ADMIN_INIT_PASS or a random
one-time password printed to the log; only the main admin can modify the main admin account.
"""
import json
import os
import re
import secrets
import sqlite3
import sys
import hashlib
import hmac
import ipaddress
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs

DB = os.environ.get("AUTH_DB", "/app/auth.db")
PORT = int(os.environ.get("AUTH_PORT", "27017"))
ADMIN_USER = os.environ.get("ADMIN_USER", "admin")
ADMIN_LOG = os.environ.get("ADMIN_LOG") or os.path.join(os.path.dirname(os.path.abspath(DB)), "admin_actions.log")

def _parse_ip_set(raw):
    out = set()
    for part in (raw or "").split(","):
        s = part.strip()
        if not s:
            continue
        try:
            out.add(str(ipaddress.ip_address(s)))
        except ValueError:
            pass
    return out

TRUSTED_PROXY_IPS = _parse_ip_set(os.environ.get("TRUSTED_PROXY_IPS", ""))
_CTRL_RE = re.compile(r"[\x00-\x1f\x7f]+")

def _log_field(val, limit=64):
    s = _CTRL_RE.sub(" ", str(val if val is not None else "")).strip()
    return s[:limit]

def admin_log(msg):
    """Account administration log (passwords are NEVER written)."""
    clean = _CTRL_RE.sub(" ", str(msg))
    try:
        with open(ADMIN_LOG, "a", encoding="utf-8") as f:
            f.write(time.strftime("%Y-%m-%d %H:%M:%S") + " " + clean + "\n")
    except OSError as e:
        print(f"warning: could not write admin log {ADMIN_LOG}: {e}", file=sys.stderr, flush=True)

USER_RE = re.compile(r"^[A-Za-z0-9_.\-]{2,24}$")
MIN_PW = 6
MAX_PW = 256
DUMMY_SALT = "00" * 16
SESSION_TTL = 30 * 86400
MAX_BODY = 1_000_000
FAIL_LIMIT, FAIL_WINDOW = 5, 300
IP_FAIL_LIMIT, IP_FAIL_WINDOW = 20, 300
REG_LIMIT, REG_WINDOW = 5, 3600
REG_PROBE_LIMIT, REG_PROBE_WINDOW = 15, 3600
SWEEP_INTERVAL = 60
SWEEP_MAX_KEYS = 1000
TICKET_TTL = 120
TICKET_MAX_PER_USER = 5

_fails = {}
_ip_fails = {}
_regs = {}
_reg_probes = {}
_last_sweep = 0.0
_fails_lock = threading.Lock()
_caddy_lock = threading.Lock()
_tickets = {}
_tickets_lock = threading.Lock()

def db():
    c = sqlite3.connect(DB, timeout=10)
    c.row_factory = sqlite3.Row
    return c

def init_db():
    c = db()
    c.executescript(
        """
        CREATE TABLE IF NOT EXISTS users(
            username   TEXT PRIMARY KEY,
            pwhash     TEXT NOT NULL,
            salt       TEXT NOT NULL,
            is_admin   INTEGER NOT NULL DEFAULT 0,
            settings   TEXT NOT NULL DEFAULT '{}',
            spray      TEXT,
            created    INTEGER NOT NULL
        );
        CREATE TABLE IF NOT EXISTS sessions(
            token    TEXT PRIMARY KEY,
            username TEXT NOT NULL,
            created  INTEGER NOT NULL
        );
        """
    )
    cols = [r["name"] for r in c.execute("PRAGMA table_info(users)").fetchall()]
    if "must_change" not in cols:

        c.execute("ALTER TABLE users ADD COLUMN must_change INTEGER NOT NULL DEFAULT 0")
        n = c.execute("UPDATE users SET must_change=1 WHERE is_admin=0").rowcount
        print(f"migration: must_change added, {n} accounts must set a new password", flush=True)
    c.commit()

    row = c.execute("SELECT username FROM users WHERE username=?", (ADMIN_USER,)).fetchone()
    if not row:
        pw = os.environ.get("ADMIN_INIT_PASS") or secrets.token_urlsafe(9)
        salt = secrets.token_hex(16)
        c.execute(
            "INSERT INTO users(username,pwhash,salt,is_admin,settings,created,must_change) VALUES(?,?,?,?,?,?,1)",
            (ADMIN_USER, hash_pw(pw, salt), salt, 1, "{}", int(time.time())),
        )
        c.commit()
        if not os.environ.get("ADMIN_INIT_PASS"):
            print(f"admin '{ADMIN_USER}' created, one-time password: {pw}", flush=True)
    c.execute("DELETE FROM sessions WHERE created < ?", (int(time.time()) - SESSION_TTL,))
    c.commit()
    c.close()

def hash_pw(pw, salt):
    return hashlib.pbkdf2_hmac("sha256", pw.encode(), bytes.fromhex(salt), 120000).hex()

def jloads(s):
    try:
        v = json.loads(s or "{}")
        return v if isinstance(v, dict) else {}
    except Exception:
        return {}

def new_token(c, username):
    tok = secrets.token_hex(24)
    now = int(time.time())
    c.execute("INSERT INTO sessions(token,username,created) VALUES(?,?,?)", (tok, username, now))
    c.execute("DELETE FROM sessions WHERE created < ?", (now - SESSION_TTL,))
    c.commit()
    return tok

def session_user(c, tok):
    """Session owner (even with must_change) - only for /api/me, /api/password, /api/logout."""
    if not tok or not isinstance(tok, str):
        return None
    s = c.execute("SELECT username FROM sessions WHERE token=? AND created>=?",
                  (tok, int(time.time()) - SESSION_TTL)).fetchone()
    if not s:
        return None
    return c.execute("SELECT * FROM users WHERE username=?", (s["username"],)).fetchone()

def user_from_token(c, tok):
    """Fully authorised session: nothing is allowed until a one-time password is changed."""
    me = session_user(c, tok)
    if not me or me["must_change"]:
        return None
    return me

def _sweep_limiters_locked(now):
    global _last_sweep
    need = (now - _last_sweep >= SWEEP_INTERVAL) or any(
        len(d) > SWEEP_MAX_KEYS for d in (_fails, _ip_fails, _regs, _reg_probes)
    )
    if not need:
        return
    for d, win in (
        (_fails, FAIL_WINDOW),
        (_ip_fails, IP_FAIL_WINDOW),
        (_regs, REG_WINDOW),
        (_reg_probes, REG_PROBE_WINDOW),
    ):
        dead = []
        for k, lst in d.items():
            fresh = [t for t in lst if now - t < win]
            if fresh:
                d[k] = fresh
            else:
                dead.append(k)
        for k in dead:
            d.pop(k, None)
    _last_sweep = now

def fail_check(ip, un):
    k = (ip, un.lower()); now = time.time()
    with _fails_lock:
        _sweep_limiters_locked(now)
        lst = [t for t in _fails.get(k, []) if now - t < FAIL_WINDOW]
        if lst:
            _fails[k] = lst
        else:
            _fails.pop(k, None)
        iplst = [t for t in _ip_fails.get(ip, []) if now - t < IP_FAIL_WINDOW]
        if iplst:
            _ip_fails[ip] = iplst
        else:
            _ip_fails.pop(ip, None)
        return len(lst) >= FAIL_LIMIT or len(iplst) >= IP_FAIL_LIMIT

def fail_add(ip, un):
    now = time.time()
    with _fails_lock:
        _sweep_limiters_locked(now)
        _fails.setdefault((ip, un.lower()), []).append(now)
        _ip_fails.setdefault(ip, []).append(now)

def fail_clear(ip, un):
    with _fails_lock:
        _fails.pop((ip, un.lower()), None)

_caddy = {"ips": set(), "at": 0.0}
def caddy_ips():
    """Docker DNS: 'caddy' service address(es), cached for 60 s."""
    import socket
    now = time.time()
    with _caddy_lock:
        if now - _caddy["at"] <= 60:
            return set(_caddy["ips"])
    ips = None
    try:
        ips = {str(ipaddress.ip_address(i[4][0])) for i in socket.getaddrinfo("caddy", None)}
    except (OSError, ValueError):
        pass
    with _caddy_lock:
        if ips is not None:
            _caddy["ips"] = ips
        _caddy["at"] = now
        return set(_caddy["ips"])

def reg_probe_check_add(ip):
    now = time.time()
    with _fails_lock:
        _sweep_limiters_locked(now)
        lst = [t for t in _reg_probes.get(ip, []) if now - t < REG_PROBE_WINDOW]
        if len(lst) >= REG_PROBE_LIMIT:
            _reg_probes[ip] = lst
            return False
        lst.append(now); _reg_probes[ip] = lst
        return True

def reg_check_add(ip):
    now = time.time()
    with _fails_lock:
        _sweep_limiters_locked(now)
        lst = [t for t in _regs.get(ip, []) if now - t < REG_WINDOW]
        if len(lst) >= REG_LIMIT:
            _regs[ip] = lst
            return False
        lst.append(now); _regs[ip] = lst
        return True

def _prune_tickets_locked(now):
    dead = [t for t, (_, ts) in _tickets.items() if now - ts >= TICKET_TTL]
    for t in dead:
        _tickets.pop(t, None)

def issue_ticket(username):
    now = time.time()
    with _tickets_lock:
        _prune_tickets_locked(now)
        mine = sorted((ts, t) for t, (u, ts) in _tickets.items() if u == username)
        while len(mine) >= TICKET_MAX_PER_USER:
            _, oldest = mine.pop(0)
            _tickets.pop(oldest, None)
        tok = secrets.token_hex(24)
        _tickets[tok] = (username, now)
        return tok

def consume_ticket(tok):
    if not tok or not isinstance(tok, str):
        return None
    now = time.time()
    with _tickets_lock:
        _prune_tickets_locked(now)
        entry = _tickets.pop(tok, None)
        if not entry:
            return None
        username, ts = entry
        if now - ts >= TICKET_TTL:
            return None
        return username

def read_json(path):
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        return json.load(f)

class H(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *a):
        pass

    def _cors(self):
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "GET,POST,OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Content-Type, Authorization")

    def _bearer_token(self):
        auth = self.headers.get("Authorization") or ""
        if auth.lower().startswith("bearer "):
            tok = auth[7:].strip()
            if tok:
                return tok
        return ""

    def _get_token(self, q):
        return self._bearer_token() or (q.get("token") or [""])[0]

    def _send(self, obj, code=200):
        body = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self._cors()
        self.end_headers()
        self.wfile.write(body)

    def _body(self):
        try:
            n = int(self.headers.get("Content-Length", "0"))
            if n < 0 or n > MAX_BODY:
                return {}
            v = json.loads(self.rfile.read(n) or b"{}")
            return v if isinstance(v, dict) else {}
        except Exception:
            return {}

    def client_ip(self):
        """If the request came from a trusted proxy (Caddy or TRUSTED_PROXY_IPS), take the rightmost
        non-proxy IP in X-Forwarded-For so a client-supplied XFF prefix cannot spoof the rate-limit key."""
        ip = self.client_address[0]
        try:
            ip = str(ipaddress.ip_address(ip))
        except ValueError:
            pass
        trusted = caddy_ips() | TRUSTED_PROXY_IPS
        if ip in trusted:
            raw = self.headers.get("X-Forwarded-For") or ""
            for part in reversed(raw.split(",")):
                cand = part.strip()
                if not cand:
                    continue
                try:
                    norm = str(ipaddress.ip_address(cand))
                except ValueError:
                    continue
                if norm not in trusted:
                    return norm
        return ip

    def do_OPTIONS(self):
        self.send_response(204)
        self._cors()
        self.send_header("Content-Length", "0")
        self.end_headers()

    def do_GET(self):
        u = urlparse(self.path)
        q = parse_qs(u.query)
        tok = self._get_token(q)
        c = db()
        try:
            if u.path == "/api/me":
                me = session_user(c, tok)
                if not me:
                    return self._send({"ok": False, "error": "invalid session"}, 401)
                return self._send({"ok": True, "username": me["username"],
                                   "is_admin": bool(me["is_admin"]),
                                   "is_main": bool(me["is_admin"]) and me["username"].lower() == ADMIN_USER.lower(),
                                   "settings": jloads(me["settings"]),
                                   "has_spray": bool(me["spray"]),
                                   "must_change": bool(me["must_change"])})
            if u.path == "/api/gameauth":
                me = None
                tuser = consume_ticket(tok)
                if tuser:
                    row = c.execute("SELECT * FROM users WHERE username=?", (tuser,)).fetchone()
                    if row and not row["must_change"]:
                        me = row
                if not me:
                    # Legacy session-token fallback for rolling deploy compatibility; remove in a later release.
                    me = user_from_token(c, tok)
                if not me:
                    return self._send({"ok": False, "error": "invalid session"}, 401)
                return self._send({"ok": True, "username": me["username"], "is_admin": bool(me["is_admin"])})
            if u.path == "/api/spray":
                me = user_from_token(c, tok)
                if not me or not me["spray"]:
                    return self._send({"ok": False}, 404)
                return self._send({"ok": True, "spray": me["spray"]})
            if u.path == "/api/admin/users":
                me = user_from_token(c, tok)
                if not me or not me["is_admin"]:
                    return self._send({"ok": False, "error": "not allowed"}, 403)
                rows = c.execute("SELECT username,is_admin,created,must_change FROM users ORDER BY created").fetchall()
                return self._send({"ok": True, "users": [dict(r) for r in rows]})
            if u.path == "/api/players":
                me = user_from_token(c, tok)
                if not me or not me["is_admin"]:
                    return self._send({"ok": False, "error": "not allowed"}, 403)
                players, modes, bots = [], {}, {}
                try:
                    data = read_json("/gamedata/players.json")
                    if isinstance(data, list):
                        players = data
                    elif isinstance(data, dict):
                        players = data.get("players", [])
                        modes = data.get("modes", {})
                        bots = data.get("bots", {})
                except Exception:
                    players, modes, bots = [], {}, {}
                return self._send({"ok": True, "players": players, "modes": modes, "bots": bots})
            if u.path == "/api/myteam":
                me = user_from_token(c, tok)
                if not me:
                    return self._send({"ok": False, "error": "invalid session"}, 401)
                team = None
                try:
                    data = read_json("/gamedata/players.json")
                    pl = data.get("players", []) if isinstance(data, dict) else data
                    for p in pl:
                        if str(p.get("name", "")).lower() == me["username"].lower():
                            team = p.get("team"); break
                except Exception:
                    team = None
                return self._send({"ok": True, "team": team})
            if u.path == "/api/rank":
                if not user_from_token(c, tok):
                    return self._send({"ok": False, "error": "invalid session"}, 401)
                rows = []
                try:
                    rows = read_json("/gamedata/rankings.json")
                except Exception:
                    rows = []
                return self._send({"ok": True, "rank": rows})
            if u.path == "/api/busy":

                try:
                    n = len((read_json("/gamedata/players.json") or {}).get("players") or [])
                except Exception:
                    n = 0
                return self._send({"ok": True, "players": n})
            if u.path == "/api/state":

                if not user_from_token(c, tok):
                    return self._send({"ok": False, "error": "invalid session"}, 401)
                out = {"ok": True}
                for k, f in (("vote", "/gamedata/vote.json"), ("mode", "/gamedata/mode.json")):
                    try:
                        out[k] = read_json(f)
                    except Exception:
                        out[k] = None
                try:
                    out["modes"] = (read_json("/gamedata/players.json") or {}).get("modes")
                except Exception:
                    out["modes"] = None
                return self._send(out)
            return self._send({"ok": False, "error": "not found"}, 404)
        finally:
            c.close()

    def do_POST(self):
        u = urlparse(self.path)
        d = self._body()
        ip = self.client_ip()
        c = db()
        try:
            if u.path == "/api/register":
                if not reg_probe_check_add(ip):
                    return self._send({"ok": False, "error": "too many registration attempts from this address, try again in 1 hour"}, 429)
                un = str(d.get("username") or "").strip()
                pw = str(d.get("password") or "")
                if not USER_RE.match(un):
                    return self._send({"ok": False, "error": "invalid username (2-24 chars, letters/digits/_.-)"}, 400)
                if len(pw) < MIN_PW or len(pw) > MAX_PW:
                    return self._send({"ok": False, "error": f"password must be {MIN_PW}-{MAX_PW} characters"}, 400)
                if c.execute("SELECT 1 FROM users WHERE username=? COLLATE NOCASE", (un,)).fetchone():
                    return self._send({"ok": False, "error": "this username is taken"}, 409)
                if not reg_check_add(ip):
                    return self._send({"ok": False, "error": "too many registrations from this address, try again in 1 hour"}, 429)
                salt = secrets.token_hex(16)
                c.execute("INSERT INTO users(username,pwhash,salt,is_admin,settings,created,must_change) VALUES(?,?,?,0,'{}',?,0)",
                          (un, hash_pw(pw, salt), salt, int(time.time())))
                c.commit()
                tok = new_token(c, un)
                return self._send({"ok": True, "token": tok, "username": un, "is_admin": False,
                                   "settings": {}, "must_change": False})

            if u.path == "/api/login":
                un = str(d.get("username") or "").strip()
                pw = str(d.get("password") or "")
                if fail_check(ip, un):
                    return self._send({"ok": False, "error": "too many failed attempts, try again in 5 minutes"}, 429)
                row = c.execute("SELECT * FROM users WHERE username=? COLLATE NOCASE", (un,)).fetchone()
                if not row:
                    hash_pw(pw, DUMMY_SALT)
                    fail_add(ip, un)
                    return self._send({"ok": False, "error": "wrong username or password"}, 401)
                if not hmac.compare_digest(row["pwhash"], hash_pw(pw, row["salt"])):
                    fail_add(ip, un)
                    return self._send({"ok": False, "error": "wrong username or password"}, 401)
                fail_clear(ip, un)
                tok = new_token(c, row["username"])
                return self._send({"ok": True, "token": tok, "username": row["username"],
                                   "is_admin": bool(row["is_admin"]),
                                   "is_main": bool(row["is_admin"]) and row["username"].lower() == ADMIN_USER.lower(),
                                   "settings": jloads(row["settings"]),
                                   "has_spray": bool(row["spray"]),
                                   "must_change": bool(row["must_change"])})

            if u.path == "/api/logout":
                tok = self._bearer_token() or d.get("token")
                if isinstance(tok, str) and tok:
                    c.execute("DELETE FROM sessions WHERE token=?", (tok,))
                    c.commit()
                return self._send({"ok": True})

            if u.path == "/api/gameticket":
                tok = self._bearer_token() or d.get("token")
                me = user_from_token(c, tok)
                if not me:
                    return self._send({"ok": False, "error": "invalid session"}, 401)
                return self._send({"ok": True, "ticket": issue_ticket(me["username"])})

            if u.path == "/api/password":
                tok = d.get("token")
                me = session_user(c, tok)
                if not me:
                    return self._send({"ok": False, "error": "invalid session"}, 401)
                new = str(d.get("new") or "")
                if not me["must_change"]:
                    old = str(d.get("old") or "")
                    if fail_check(ip, me["username"]):
                        return self._send({"ok": False, "error": "too many failed attempts, try again in 5 minutes"}, 429)
                    if not hmac.compare_digest(me["pwhash"], hash_pw(old, me["salt"])):
                        fail_add(ip, me["username"])
                        return self._send({"ok": False, "error": "current password is wrong"}, 401)
                if len(new) < MIN_PW or len(new) > MAX_PW:
                    return self._send({"ok": False, "error": f"new password must be {MIN_PW}-{MAX_PW} characters"}, 400)
                if hmac.compare_digest(me["pwhash"], hash_pw(new, me["salt"])):
                    return self._send({"ok": False, "error": "the new password must differ from the old one"}, 400)
                salt = secrets.token_hex(16)
                c.execute("UPDATE users SET pwhash=?, salt=?, must_change=0 WHERE username=?",
                          (hash_pw(new, salt), salt, me["username"]))

                c.execute("DELETE FROM sessions WHERE username=? AND token<>?", (me["username"], tok))
                c.commit()
                return self._send({"ok": True})

            if u.path == "/api/settings":
                me = user_from_token(c, d.get("token"))
                if not me:
                    return self._send({"ok": False, "error": "invalid session"}, 401)
                st = d.get("settings")
                if not isinstance(st, dict):
                    return self._send({"ok": False, "error": "invalid settings"}, 400)
                blob = json.dumps(st)
                if len(blob) > 8000:
                    return self._send({"ok": False, "error": "settings too large (the spray is uploaded separately)"}, 400)
                c.execute("UPDATE users SET settings=? WHERE username=?", (blob, me["username"]))
                c.commit()
                return self._send({"ok": True})

            if u.path == "/api/spray":
                me = user_from_token(c, d.get("token"))
                if not me:
                    return self._send({"ok": False, "error": "invalid session"}, 401)
                spray = d.get("spray") or ""
                if not isinstance(spray, str) or not spray.startswith("data:image/") or len(spray) > 700000:
                    return self._send({"ok": False, "error": "invalid or too large image (<512KB)"}, 400)
                c.execute("UPDATE users SET spray=? WHERE username=?", (spray, me["username"]))
                c.commit()
                return self._send({"ok": True})

            if u.path == "/api/admin/user":
                me = user_from_token(c, d.get("token"))
                if not me or not me["is_admin"]:
                    admin_log(f"UNAUTHORIZED ATTEMPT: {me['username'] if me else '(no session)'} -> {_log_field(d.get('action'))} {_log_field(d.get('username'))}")
                    return self._send({"ok": False, "error": "not allowed"}, 403)
                action = d.get("action") or ""
                target = str(d.get("username") or "").strip()
                if not target:
                    return self._send({"ok": False, "error": "no user given"}, 400)
                row = c.execute("SELECT * FROM users WHERE username=? COLLATE NOCASE", (target,)).fetchone()
                if not row:
                    return self._send({"ok": False, "error": "user not found"}, 404)
                tname = row["username"]

                is_main = me["username"].lower() == ADMIN_USER.lower()
                if tname.lower() == ADMIN_USER.lower() and not is_main:
                    admin_log(f"DENIED (protected account): {me['username']} -> {_log_field(action)} {tname}")
                    return self._send({"ok": False, "error": "this account is protected"}, 403)
                if row["is_admin"] and not is_main and tname != me["username"]:
                    admin_log(f"DENIED (admin target): {me['username']} -> {_log_field(action)} {tname}")
                    return self._send({"ok": False, "error": "only the main admin can modify another admin"}, 403)
                if action == "reset":
                    npw = str(d.get("password") or "")
                    if len(npw) < MIN_PW or len(npw) > MAX_PW:
                        return self._send({"ok": False, "error": f"password must be {MIN_PW}-{MAX_PW} characters"}, 400)
                    salt = secrets.token_hex(16)

                    mc = 0 if tname == me["username"] else 1
                    c.execute("UPDATE users SET pwhash=?, salt=?, must_change=? WHERE username=?",
                              (hash_pw(npw, salt), salt, mc, tname))
                    c.execute("DELETE FROM sessions WHERE username=?", (tname,))
                    c.commit()
                    admin_log(f"ADMIN {me['username']}: password reset -> {tname}" + (" (one-time)" if mc else " (own password)"))
                    return self._send({"ok": True, "msg": "one-time password set" if mc else "password changed"})
                if action == "delete":
                    if row["is_admin"]:
                        return self._send({"ok": False, "error": "admin accounts cannot be deleted"}, 400)
                    c.execute("DELETE FROM users WHERE username=?", (tname,))
                    c.execute("DELETE FROM sessions WHERE username=?", (tname,))
                    c.commit()
                    admin_log(f"ADMIN {me['username']}: account deleted -> {tname}")
                    return self._send({"ok": True, "msg": "user deleted"})
                if action == "setadmin":
                    val = 1 if d.get("admin") else 0
                    if val and not is_main:
                        admin_log(f"DENIED (grant admin): {me['username']} -> {_log_field(action)} {_log_field(tname)}")
                        return self._send({"ok": False, "error": "only the main admin can grant admin rights"}, 403)
                    if not val:
                        if tname == me["username"]:
                            return self._send({"ok": False, "error": "you cannot remove your own admin rights"}, 400)
                        n_adm = c.execute("SELECT count(*) FROM users WHERE is_admin=1").fetchone()[0]
                        if row["is_admin"] and n_adm <= 1:
                            return self._send({"ok": False, "error": "the last admin cannot lose admin rights"}, 400)
                    c.execute("UPDATE users SET is_admin=? WHERE username=?", (val, tname))
                    if not val:
                        c.execute("DELETE FROM sessions WHERE username=?", (tname,))
                    c.commit()
                    admin_log(f"ADMIN {me['username']}: {tname} " + ("made ADMIN" if val else "admin rights removed"))
                    return self._send({"ok": True, "msg": "permissions updated"})
                return self._send({"ok": False, "error": "invalid action"}, 400)

            return self._send({"ok": False, "error": "not found"}, 404)
        finally:
            c.close()

if __name__ == "__main__":
    init_db()
    print(f"cs16-auth listening on :{PORT}  (db={DB})", flush=True)
    ThreadingHTTPServer(("0.0.0.0", PORT), H).serve_forever()
