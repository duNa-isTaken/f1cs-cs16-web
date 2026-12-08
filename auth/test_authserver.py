"""Standard-library unit tests for auth/authserver.py."""
import http.client
import io
import json
import os
import secrets
import sys
import tempfile
import threading
import time
import unittest
from unittest import mock

_TMPDIR = tempfile.TemporaryDirectory()
os.environ["AUTH_DB"] = os.path.join(_TMPDIR.name, "auth.db")
os.environ["ADMIN_USER"] = "mainadmin"
os.environ["ADMIN_INIT_PASS"] = "initpass123"
os.environ.pop("ADMIN_LOG", None)

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import authserver  # noqa: E402


class AuthServerTestCase(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        authserver.init_db()
        cls.srv = authserver.ThreadingHTTPServer(("127.0.0.1", 0), authserver.H)
        cls.port = cls.srv.server_address[1]
        cls.thread = threading.Thread(target=cls.srv.serve_forever, daemon=True)
        cls.thread.start()

    @classmethod
    def tearDownClass(cls):
        cls.srv.shutdown()
        cls.srv.server_close()
        _TMPDIR.cleanup()

    def setUp(self):
        # Fresh DB and rate limiters for each test.
        if os.path.exists(authserver.DB):
            os.remove(authserver.DB)
        if os.path.exists(authserver.ADMIN_LOG):
            os.remove(authserver.ADMIN_LOG)
        with authserver._fails_lock:
            authserver._fails.clear()
            authserver._ip_fails.clear()
            authserver._regs.clear()
            authserver._reg_probes.clear()
            authserver._last_sweep = 0.0
        with authserver._caddy_lock:
            authserver._caddy["ips"] = set()
            authserver._caddy["at"] = time.time()
        with authserver._tickets_lock:
            authserver._tickets.clear()
        authserver.TRUSTED_PROXY_IPS = set()
        authserver.init_db()

    def req(self, method, path, body=None, headers=None):
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=5)
        hdrs = dict(headers or {})
        raw = None
        if body is not None:
            raw = json.dumps(body).encode("utf-8")
            hdrs.setdefault("Content-Type", "application/json")
        conn.request(method, path, body=raw, headers=hdrs)
        resp = conn.getresponse()
        data = resp.read()
        resp_hdrs = dict(resp.getheaders())
        conn.close()
        parsed = json.loads(data.decode("utf-8")) if data else None
        return resp.status, parsed, resp_hdrs

    def login_main_admin(self):
        st, d, _ = self.req("POST", "/api/login", {"username": "mainadmin", "password": "initpass123"})
        self.assertEqual(st, 200)
        tok = d["token"]
        st, _, _ = self.req("POST", "/api/password", {"token": tok, "new": "mainpass123"})
        self.assertEqual(st, 200)
        return tok

    def register_user(self, username, password="password123"):
        st, d, _ = self.req("POST", "/api/register", {"username": username, "password": password})
        self.assertEqual(st, 200, d)
        return d["token"]

    # --- Item A: rate limits, sweep, password length, timing ---

    def test_register_probe_limit_before_409(self):
        for i in range(authserver.REG_PROBE_LIMIT):
            st, _, _ = self.req("POST", "/api/register", {"username": "mainadmin", "password": "password123"})
            self.assertEqual(st, 409, f"probe {i} should be 409")
        st, d, _ = self.req("POST", "/api/register", {"username": "mainadmin", "password": "password123"})
        self.assertEqual(st, 429)
        self.assertFalse(d["ok"])

    def test_register_real_limit(self):
        for i in range(authserver.REG_LIMIT):
            st, _, _ = self.req("POST", "/api/register", {"username": f"user_{i}", "password": "password123"})
            self.assertEqual(st, 200)
        st, _, _ = self.req("POST", "/api/register", {"username": "user_extra", "password": "password123"})
        self.assertEqual(st, 429)

    def test_login_per_ip_spray_limit(self):
        for i in range(authserver.IP_FAIL_LIMIT):
            st, _, _ = self.req("POST", "/api/login", {"username": f"victim_{i}", "password": "wrongpassword"})
            self.assertEqual(st, 401, f"attempt {i}")
        st, _, _ = self.req("POST", "/api/login", {"username": "victim_new", "password": "wrongpassword"})
        self.assertEqual(st, 429)

    def test_limiter_sweep_prunes_expired_keys(self):
        old = time.time() - 7200
        with authserver._fails_lock:
            authserver._fails[("198.51.100.1", "ghost")] = [old]
            authserver._ip_fails["198.51.100.1"] = [old]
            authserver._regs["198.51.100.1"] = [old]
            authserver._reg_probes["198.51.100.1"] = [old]
            authserver._last_sweep = 0.0
            authserver._sweep_limiters_locked(time.time())
            self.assertNotIn(("198.51.100.1", "ghost"), authserver._fails)
            self.assertNotIn("198.51.100.1", authserver._ip_fails)
            self.assertNotIn("198.51.100.1", authserver._regs)
            self.assertNotIn("198.51.100.1", authserver._reg_probes)

    def test_password_max_len_on_register_and_change_but_not_login(self):
        st, _, _ = self.req("POST", "/api/register", {"username": "longpw", "password": "x" * 257})
        self.assertEqual(st, 400)

        tok = self.register_user("normuser", "password123")
        st, _, _ = self.req("POST", "/api/password", {"token": tok, "old": "password123", "new": "y" * 257})
        self.assertEqual(st, 400)

        # Existing legacy account with a 300-char password must still be able to log in.
        long_pw = "z" * 300
        salt = secrets.token_hex(16)
        c = authserver.db()
        c.execute(
            "INSERT INTO users(username,pwhash,salt,is_admin,settings,created,must_change) VALUES(?,?,?,0,'{}',?,0)",
            ("legacy300", authserver.hash_pw(long_pw, salt), salt, int(time.time())),
        )
        c.commit()
        c.close()
        st, d, _ = self.req("POST", "/api/login", {"username": "legacy300", "password": long_pw})
        self.assertEqual(st, 200)
        self.assertTrue(d["ok"])

    def test_login_unknown_user_hashes_dummy_salt(self):
        orig = authserver.hash_pw
        calls = []

        def spy(pw, salt):
            calls.append(salt)
            return orig(pw, salt)

        with mock.patch.object(authserver, "hash_pw", side_effect=spy):
            st, _, _ = self.req("POST", "/api/login", {"username": "doesnotexist", "password": "password123"})
        self.assertEqual(st, 401)
        self.assertEqual(calls, [authserver.DUMMY_SALT])

    # --- Item B: co-admin hierarchy & demotion session cleanup ---

    def test_admin_hierarchy_and_demotion_kills_sessions(self):
        main_tok = self.login_main_admin()
        self.register_user("adminA")
        tok_b = self.register_user("adminB")
        self.register_user("player1")

        # Promote A and B via main admin.
        for u in ("adminA", "adminB"):
            st, _, _ = self.req("POST", "/api/admin/user", {"token": main_tok, "username": u, "action": "setadmin", "admin": True})
            self.assertEqual(st, 200)

        st, d, _ = self.req("POST", "/api/login", {"username": "adminA", "password": "password123"})
        self.assertEqual(st, 200)
        tok_a = d["token"]

        # Secondary admin A cannot reset, demote, or delete secondary admin B or mainadmin.
        for target in ("adminB", "mainadmin"):
            st, _, _ = self.req("POST", "/api/admin/user", {"token": tok_a, "username": target, "action": "reset", "password": "newpass123"})
            self.assertEqual(st, 403)
            st, _, _ = self.req("POST", "/api/admin/user", {"token": tok_a, "username": target, "action": "setadmin", "admin": False})
            self.assertEqual(st, 403)
            st, _, _ = self.req("POST", "/api/admin/user", {"token": tok_a, "username": target, "action": "delete"})
            self.assertEqual(st, 403)

        # Secondary admin A can still reset own password and manage normal users.
        st, _, _ = self.req("POST", "/api/admin/user", {"token": tok_a, "username": "adminA", "action": "reset", "password": "ownnewpass1"})
        self.assertEqual(st, 200)
        st, d, _ = self.req("POST", "/api/login", {"username": "adminA", "password": "ownnewpass1"})
        self.assertEqual(st, 200)
        tok_a = d["token"]
        st, _, _ = self.req("POST", "/api/admin/user", {"token": tok_a, "username": "player1", "action": "delete"})
        self.assertEqual(st, 200)

        # Main admin demotes B -> B's existing sessions are immediately revoked.
        st, _, _ = self.req("POST", "/api/admin/user", {"token": main_tok, "username": "adminB", "action": "setadmin", "admin": False})
        self.assertEqual(st, 200)
        st, _, _ = self.req("GET", f"/api/me?token={tok_b}")
        self.assertEqual(st, 401)

    def test_only_main_admin_can_grant_admin_and_is_main_flag(self):
        main_tok = self.login_main_admin()
        self.register_user("subadmin")
        self.register_user("regular")

        # Main admin has is_main=True on /api/me and /api/login.
        st, d, _ = self.req("GET", "/api/me", headers={"Authorization": f"Bearer {main_tok}"})
        self.assertEqual(st, 200)
        self.assertTrue(d["is_admin"])
        self.assertTrue(d["is_main"])
        st, d, _ = self.req("POST", "/api/login", {"username": "mainadmin", "password": "mainpass123"})
        self.assertEqual(st, 200)
        self.assertTrue(d["is_main"])

        # Main admin promotes subadmin -> succeeds.
        st, _, _ = self.req("POST", "/api/admin/user", {"token": main_tok, "username": "subadmin", "action": "setadmin", "admin": True})
        self.assertEqual(st, 200)

        # Secondary admin has is_admin=True, is_main=False on /api/login and /api/me.
        st, d, _ = self.req("POST", "/api/login", {"username": "subadmin", "password": "password123"})
        self.assertEqual(st, 200)
        self.assertTrue(d["is_admin"])
        self.assertFalse(d["is_main"])
        sub_tok = d["token"]
        st, d, _ = self.req("GET", "/api/me", headers={"Authorization": f"Bearer {sub_tok}"})
        self.assertEqual(st, 200)
        self.assertTrue(d["is_admin"])
        self.assertFalse(d["is_main"])

        # Secondary admin cannot promote a normal user (403, stays non-admin, logged).
        st, d, _ = self.req("POST", "/api/admin/user", {"token": sub_tok, "username": "regular", "action": "setadmin", "admin": True})
        self.assertEqual(st, 403)
        self.assertEqual(d["error"], "only the main admin can grant admin rights")

        c = authserver.db()
        row = c.execute("SELECT is_admin FROM users WHERE username='regular'").fetchone()
        c.close()
        self.assertEqual(row["is_admin"], 0)

        with open(authserver.ADMIN_LOG, "r", encoding="utf-8") as f:
            log_text = f.read()
        self.assertIn("DENIED (grant admin): subadmin -> setadmin regular", log_text)

        # Main admin can promote regular -> succeeds.
        st, _, _ = self.req("POST", "/api/admin/user", {"token": main_tok, "username": "regular", "action": "setadmin", "admin": True})
        self.assertEqual(st, 200)
        c = authserver.db()
        row = c.execute("SELECT is_admin FROM users WHERE username='regular'").fetchone()
        c.close()
        self.assertEqual(row["is_admin"], 1)

    # --- Item C: admin_actions.log persistence, sanitization, stderr warning ---

    def test_admin_log_location_and_newline_sanitization(self):
        self.assertEqual(
            os.path.dirname(os.path.abspath(authserver.ADMIN_LOG)),
            os.path.dirname(os.path.abspath(authserver.DB)),
        )
        st, _, _ = self.req(
            "POST",
            "/api/admin/user",
            {"token": "bad", "action": "reset\nADMIN mainadmin: forged", "username": "u\r\nforged"},
        )
        self.assertEqual(st, 403)
        with open(authserver.ADMIN_LOG, "r", encoding="utf-8") as f:
            lines = f.read().splitlines()
        self.assertEqual(len(lines), 1)
        self.assertIn("UNAUTHORIZED ATTEMPT", lines[0])
        self.assertNotIn("\r", lines[0])

    def test_admin_log_write_error_warns_stderr(self):
        bad_path = os.path.join(_TMPDIR.name, "no_such_dir", "admin_actions.log")
        buf = io.StringIO()
        with mock.patch.object(authserver, "ADMIN_LOG", bad_path), mock.patch.object(sys, "stderr", buf):
            authserver.admin_log("test entry")
        self.assertIn("warning:", buf.getvalue())

    # --- Item I: client_ip / X-Forwarded-For ---

    def _make_handler(self, peer_ip, xff=None):
        h = authserver.H.__new__(authserver.H)
        h.client_address = (peer_ip, 12345)
        h.headers = {"X-Forwarded-For": xff} if xff is not None else {}
        return h

    def test_client_ip_cases(self):
        # Direct non-proxy client cannot spoof XFF.
        h = self._make_handler("198.51.100.5", "1.2.3.4")
        self.assertEqual(h.client_ip(), "198.51.100.5")

        # Request from Caddy with single XFF returns client IP.
        with authserver._caddy_lock:
            authserver._caddy["ips"] = {"192.0.2.2"}
            authserver._caddy["at"] = time.time()
        h = self._make_handler("192.0.2.2", "203.0.113.5")
        self.assertEqual(h.client_ip(), "203.0.113.5")

        # Spoofed client prefix in XFF -> rightmost non-proxy entry wins.
        h = self._make_handler("192.0.2.2", "1.2.3.4, 203.0.113.5")
        self.assertEqual(h.client_ip(), "203.0.113.5")

        # Multi-hop with TRUSTED_PROXY_IPS skips trusted outer proxy and Caddy.
        authserver.TRUSTED_PROXY_IPS = {"198.51.100.10"}
        h = self._make_handler("192.0.2.2", "1.2.3.4, 203.0.113.5, 198.51.100.10")
        self.assertEqual(h.client_ip(), "203.0.113.5")

    # --- Item D: Bearer header, ?token fallback, game tickets, CORS ---

    def test_bearer_header_and_query_fallback(self):
        tok = self.register_user("beareruser")
        st, d, _ = self.req("GET", "/api/me", headers={"Authorization": f"Bearer {tok}"})
        self.assertEqual(st, 200)
        self.assertEqual(d["username"], "beareruser")

        # Legacy ?token= fallback still works.
        st, d, _ = self.req("GET", f"/api/me?token={tok}")
        self.assertEqual(st, 200)
        self.assertEqual(d["username"], "beareruser")

        # Authorization header takes precedence over query parameter.
        st, d, _ = self.req("GET", "/api/me?token=invalid", headers={"Authorization": f"Bearer {tok}"})
        self.assertEqual(st, 200)
        self.assertEqual(d["username"], "beareruser")

    def test_cors_preflight_allows_authorization(self):
        st, _, hdrs = self.req("OPTIONS", "/api/me")
        self.assertEqual(st, 204)
        allow_hdrs = hdrs.get("Access-Control-Allow-Headers", "")
        self.assertIn("Authorization", allow_hdrs)
        self.assertIn("Content-Type", allow_hdrs)

    def test_gameticket_issue_single_use_and_cap(self):
        tok = self.register_user("ticketuser")
        tickets = []
        for _ in range(authserver.TICKET_MAX_PER_USER + 1):
            st, d, _ = self.req("POST", "/api/gameticket", {"token": tok})
            self.assertEqual(st, 200)
            t = d["ticket"]
            self.assertEqual(len(t), 48)
            self.assertRegex(t, r"^[0-9a-f]{48}$")
            tickets.append(t)

        # Oldest (1st) ticket was dropped when the 6th was issued.
        st, _, _ = self.req("GET", f"/api/gameauth?token={tickets[0]}")
        self.assertEqual(st, 401)

        # 2nd ticket works once, then is consumed (single-use).
        st, d, _ = self.req("GET", f"/api/gameauth?token={tickets[1]}")
        self.assertEqual(st, 200)
        self.assertEqual(d["username"], "ticketuser")
        self.assertFalse(d["is_admin"])

        st, _, _ = self.req("GET", f"/api/gameauth?token={tickets[1]}")
        self.assertEqual(st, 401)

    def test_gameticket_expiry(self):
        tok = self.register_user("expireuser")
        t0 = 1_700_000_000.0
        with mock.patch.object(authserver.time, "time", return_value=t0):
            st, d, _ = self.req("POST", "/api/gameticket", headers={"Authorization": f"Bearer {tok}"})
            self.assertEqual(st, 200)
            ticket = d["ticket"]
        with mock.patch.object(authserver.time, "time", return_value=t0 + authserver.TICKET_TTL + 1):
            st, _, _ = self.req("GET", f"/api/gameauth?token={ticket}")
            self.assertEqual(st, 401)

    def test_gameauth_legacy_session_token_fallback(self):
        tok = self.register_user("legacygame")
        st, d, _ = self.req("GET", f"/api/gameauth?token={tok}")
        self.assertEqual(st, 200)
        self.assertEqual(d["username"], "legacygame")


if __name__ == "__main__":
    unittest.main()
