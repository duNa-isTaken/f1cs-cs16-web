// Account verification. The web client sends its session token with "web_auth <token>"; the plugin asks the
// auth service (GET http://auth:27017/api/gameauth). Verified players get their in-game name locked to the account
// name and admin flags from the account. Unverified players carry a "[?]" name prefix and are kicked after 40 s.
// Account bans: data/f1cs_bans.txt ("<account> <unix_until>", written by f1cs_admin).
// Cvar f1cs_main_admin: account name that gets all flags; other admin accounts get kick/ban/slay/map/vote/menu.
// Part of F1CS (https://github.com/duNa-isTaken/f1cs-cs16-web), GPL-3.0-or-later.

#include <amxmodx>
#include <amxmisc>
#include <sockets>
#include <fakemeta>

#if AMXX_VERSION_NUM >= 190
    #define SOCK_READY(%1) socket_is_readable(%1, 1)
#else
    #define SOCK_READY(%1) socket_change(%1, 1)
#endif

#define AUTH_HOST     "auth"
#define AUTH_PORT     27017
#define AUTH_TIMEOUT  40.0
#define ADMIN_FLAGS   "abcdefghijklmnopqrstu"

#define SUBADMIN_FLAGS "cdefjmu"
#define TASK_POLL     1000
#define TASK_DEAD     2000
#define TASK_FLAG     3000
#define TASK_NAME     4000
#define BUFLEN        1024

new const BANFILE[] = "addons/amxmodx/data/f1cs_bans.txt";

new g_cvMain;
bool:is_main_admin(const acct[]) { new m[32]; get_pcvar_string(g_cvMain, m, charsmax(m)); return m[0] && equali(acct, m); }
new bool:g_ok[33], bool:g_adm[33];
new g_acct[33][32];
new g_sock[33], g_polls[33];
new g_buf[33][BUFLEN];
new g_fixes[33];
new Float:g_joinAt[33];
new Float:g_act[33];
new g_btn[33], Float:g_ang[33][3];
#define IDLE_KICK 30.0

public plugin_init() {
    g_cvMain = register_cvar("f1cs_main_admin", "");
    register_plugin("F1CS Auth", "1.3", "F1CS");
    register_forward(FM_CmdStart, "fw_cmdstart");
    register_clcmd("web_auth", "cmd_auth");
    set_task(5.0, "sweep", 9999, _, _, "b");
}

public plugin_cfg() {
    server_cmd("exec addons/amxmodx/configs/f1cs.cfg");
}

public plugin_natives() {
    register_library("f1cs_auth");
    register_native("f1cs_is_verified", "nat_verified");
    register_native("f1cs_get_account", "nat_account");
}
public bool:nat_verified(plugin, params) { new id = get_param(1); return (id >= 1 && id <= 32) ? g_ok[id] : false; }
public nat_account(plugin, params) { new id = get_param(1); if (id < 1 || id > 32) return 0; set_string(2, g_acct[id], get_param(3)); return g_ok[id] ? 1 : 0; }

reset_slot(id) {
    g_ok[id] = false; g_adm[id] = false; g_acct[id][0] = 0; g_fixes[id] = 0; g_joinAt[id] = 0.0;
    close_sock(id);
    remove_task(id + TASK_DEAD); remove_task(id + TASK_FLAG); remove_task(id + TASK_NAME);
}
close_sock(id) {
    remove_task(id + TASK_POLL);
    if (g_sock[id] > 0) socket_close(g_sock[id]);
    g_sock[id] = 0; g_polls[id] = 0; g_buf[id][0] = 0;
}

public client_connect(id) { reset_slot(id); g_act[id] = get_gametime(); g_btn[id] = 0; }
public client_disconnected(id) { reset_slot(id); }

public client_putinserver(id) {
    if (is_user_bot(id) || is_user_hltv(id)) return;
    g_joinAt[id] = get_gametime();
    g_act[id] = get_gametime();
    mark_unverified(id);
    set_task(1.5, "ask_resync", id + TASK_DEAD);
}

mark_unverified(id) {
    if (!is_user_connected(id) || g_ok[id] || is_user_bot(id) || is_user_hltv(id)) return;
    new nm[32]; get_user_info(id, "name", nm, charsmax(nm));
    if (equal(nm, "[?]", 3)) return;
    new nn[32]; formatex(nn, charsmax(nn), "[?]%s", nm);
    set_user_info(id, "name", nn);
}
public ask_resync(tid) {
    new id = tid - TASK_DEAD;
    if (is_user_connected(id) && !g_ok[id]) client_cmd(id, "echo F1CS_RESYNC");
}

public fw_cmdstart(id, uc, seed) {
    if (id < 1 || id > 32) return FMRES_IGNORED;
    new b = get_uc(uc, UC_Buttons);
    new Float:a[3]; get_uc(uc, UC_ViewAngles, a);
    if (b != g_btn[id] || floatabs(a[0] - g_ang[id][0]) > 0.01 || floatabs(a[1] - g_ang[id][1]) > 0.01)
        g_act[id] = get_gametime();
    g_btn[id] = b; g_ang[id][0] = a[0]; g_ang[id][1] = a[1];
    return FMRES_IGNORED;
}

dup_sweep(Float:now) {
    for (new a = 1; a <= 32; a++) {
        if (!g_ok[a] || !is_user_connected(a)) continue;
        for (new b = a + 1; b <= 32; b++) {
            if (!g_ok[b] || !is_user_connected(b) || !equali(g_acct[a], g_acct[b])) continue;
            new loser = (g_act[a] <= g_act[b]) ? a : b;
            if (now - g_act[loser] < IDLE_KICK) continue;
            log_amx("[F1CS-AUTH] same account, idle slot kicked: %s id=%d", g_acct[loser], loser);
            server_cmd("kick #%d ^"This account connected from another place^"", get_user_userid(loser));
            reset_slot(loser);
        }
    }
}

public sweep() {
    new Float:now = get_gametime();
    dup_sweep(now);
    for (new id = 1; id <= 32; id++) {
        if (!is_user_connected(id) || g_ok[id] || g_joinAt[id] <= 0.0) continue;
        if (is_user_bot(id) || is_user_hltv(id)) continue;
        if (now - g_joinAt[id] >= AUTH_TIMEOUT) {
            log_amx("[F1CS-AUTH] not verified -> kicked: id=%d", id);
            g_joinAt[id] = 0.0;
            server_cmd("kick #%d ^"Session could not be verified - reload the page and log in again^"", get_user_userid(id));
        } else client_cmd(id, "echo F1CS_RESYNC");
    }
}

public cmd_auth(id) {
    if (g_ok[id] || g_sock[id] > 0) return PLUGIN_HANDLED;
    new tok[64], clean[64], j = 0;
    read_argv(1, tok, charsmax(tok));
    for (new i = 0; tok[i] && j < charsmax(clean); i++) {
        new c = tok[i];
        if ((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f')) clean[j++] = c;
    }
    clean[j] = 0;
    if (j < 16) return PLUGIN_HANDLED;

    new err;
    g_sock[id] = socket_open(AUTH_HOST, AUTH_PORT, SOCKET_TCP, err);
    if (err || g_sock[id] <= 0) { g_sock[id] = 0; log_amx("[F1CS-AUTH] cannot reach the auth service (err=%d)", err); return PLUGIN_HANDLED; }
    new req[256];
    new len = formatex(req, charsmax(req), "GET /api/gameauth?token=%s HTTP/1.0^r^nHost: auth^r^nConnection: close^r^n^r^n", clean);
    socket_send(g_sock[id], req, len);
    g_buf[id][0] = 0; g_polls[id] = 0;
    set_task(0.1, "poll", id + TASK_POLL, _, _, "b");
    return PLUGIN_HANDLED;
}

public poll(tid) {
    new id = tid - TASK_POLL;
    if (g_sock[id] <= 0) { remove_task(tid); return; }
    new bool:done = false;
    while (SOCK_READY(g_sock[id])) {
        new chunk[512];
        new n = socket_recv(g_sock[id], chunk, charsmax(chunk));
        if (n <= 0) { done = true; break; }
        add(g_buf[id], BUFLEN - 1, chunk);
    }
    if (contain(g_buf[id], "}") != -1) done = true;
    if (++g_polls[id] > 50) done = true;
    if (!done) return;
    new resp[BUFLEN]; copy(resp, charsmax(resp), g_buf[id]);
    close_sock(id);
    handle_resp(id, resp);
}

handle_resp(id, const r[]) {
    if (!is_user_connected(id)) return;
    if (contain(r, "^"ok^": true") == -1) {
        log_amx("[F1CS-AUTH] invalid token: id=%d", id);
        return;
    }
    new acct[32];
    new p = contain(r, "^"username^": ^"");
    if (p == -1) return;
    p += 13;
    new j = 0;
    while (r[p] && r[p] != '"' && j < charsmax(acct)) acct[j++] = r[p++];
    acct[j] = 0;
    if (!acct[0]) return;

    if (is_banned(acct)) {
        server_cmd("kick #%d ^"This account is temporarily banned^"", get_user_userid(id));
        return;
    }

    for (new o = 1; o <= 32; o++) {
        if (o != id && g_ok[o] && is_user_connected(o) && equali(g_acct[o], acct)) {
            if (g_act[id] < g_act[o]) {
                log_amx("[F1CS-AUTH] same account: the newly verified slot is idle, kicked: %s id=%d", acct, id);
                server_cmd("kick #%d ^"This account connected from another place^"", get_user_userid(id));
                reset_slot(id);
                return;
            }
            server_cmd("kick #%d ^"This account connected from another place^"", get_user_userid(o));
            reset_slot(o);
        }
    }
    g_ok[id] = true;
    copy(g_acct[id], charsmax(g_acct[]), acct);
    g_adm[id] = (contain(r, "^"is_admin^": true") != -1);
    remove_task(id + TASK_DEAD);
    g_joinAt[id] = 0.0;
    log_amx("[F1CS-AUTH] verified: id=%d account=%s admin=%d", id, acct, g_adm[id]);
    set_task(0.5, "enforce_name", id + TASK_NAME);
    set_task(0.3, "apply_flags", id + TASK_FLAG);
}

public apply_flags(tid) {
    new id = tid - TASK_FLAG;
    if (!is_user_connected(id)) return;
    remove_user_flags(id, -1);
    if (g_ok[id] && g_adm[id]) set_user_flags(id, read_flags(is_main_admin(g_acct[id]) ? ADMIN_FLAGS : SUBADMIN_FLAGS));
    else set_user_flags(id, read_flags("z"));
}

public enforce_name(tid) {
    new id = tid - TASK_NAME;
    if (!is_user_connected(id) || !g_ok[id]) return;
    new nm[32]; get_user_info(id, "name", nm, charsmax(nm));
    if (!equal(nm, g_acct[id]) && g_fixes[id] < 5) {
        g_fixes[id]++;
        set_user_info(id, "name", g_acct[id]);
    }
}

public client_infochanged(id) {
    if (!is_user_connected(id)) return PLUGIN_CONTINUE;
    if (!g_ok[id]) { if (g_joinAt[id] > 0.0) mark_unverified(id); return PLUGIN_CONTINUE; }
    new nm[32]; get_user_info(id, "name", nm, charsmax(nm));
    if (!equal(nm, g_acct[id])) {
        if (g_fixes[id] < 5) { g_fixes[id]++; set_user_info(id, "name", g_acct[id]); }
        else {

            log_amx("[F1CS-AUTH] name lock forced -> kicked: account=%s name=%s", g_acct[id], nm);
            server_cmd("kick #%d ^"Your in-game name is locked to your account name^"", get_user_userid(id));
            reset_slot(id);
            return PLUGIN_CONTINUE;
        }
    } else g_fixes[id] = 0;
    set_task(0.3, "apply_flags", id + TASK_FLAG);
    return PLUGIN_CONTINUE;
}

bool:is_banned(const acct[]) {
    new fp = fopen(BANFILE, "rt");
    if (!fp) return false;
    new line[96], name[40], until[24], bool:b = false;
    new now = get_systime();
    while (!feof(fp)) {
        fgets(fp, line, charsmax(line)); trim(line);
        if (!line[0]) continue;
        parse(line, name, charsmax(name), until, charsmax(until));
        if (equali(name, acct) && str_to_num(until) > now) { b = true; break; }
    }
    fclose(fp);
    return b;
}
