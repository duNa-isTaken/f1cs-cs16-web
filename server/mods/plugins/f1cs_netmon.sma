// Network diagnostics: logs abnormal ping/loss/server frame gaps and client reports ("web_hitch").
// v1.2: every 10 s while humans are online, a summary line:
//   [F1CS-NET2] N=<humans> B=<bots> sfps=<server frames/s> gap=<longest frame ms> | name:ping/msec/cps/lerp/rate/ur
//   msec = client frame time (average usercmd msec, 16.7 = 60 fps), cps = commands per second (~client fps),
//   lerp = usercmd lerp_msec (ex_interp), rate/ur = userinfo rate / cl_updaterate.
//   Reported ping ~ network RTT + server tick wait + ~1.5 client frames - 10 ms - msec/2, so this tells
//   whether a ping increase comes from the client's frame time (msec grows) or from the network/server.
// Part of F1CS (https://github.com/duNa-isTaken/f1cs-cs16-web), GPL-3.0-or-later.

#include <amxmodx>
#include <fakemeta>

new Float:g_lastFrame, Float:g_maxGap;
new g_prevPing[33];
new Float:g_hitchAt[33];          // web_hitch log limit (10 s)
// v1.2 counters
new g_msecSum[33], g_lerpSum[33], g_cmdCnt[33];
new g_frames, Float:g_maxGap10, Float:g_winStart;

public plugin_init() {
    register_plugin("F1CS NetMon", "1.2", "F1CS");
    register_clcmd("web_hitch", "cmd_hitch");
    register_forward(FM_StartFrame, "fw_frame");
    register_forward(FM_CmdStart, "fw_cmdstart");
    set_task(1.0, "tick", 7701, _, _, "b");
    set_task(10.0, "summary", 7702, _, _, "b");
    g_winStart = get_gametime();
}

public fw_frame() {
    new Float:now = get_gametime();
    if (g_lastFrame > 0.0) {
        new Float:d = now - g_lastFrame;
        if (d > g_maxGap) g_maxGap = d;
        if (d > g_maxGap10) g_maxGap10 = d;
    }
    g_lastFrame = now;
    g_frames++;
}

public fw_cmdstart(id, uc_handle, seed) {
    if (id < 1 || id > 32) return FMRES_IGNORED;
    g_msecSum[id] += get_uc(uc_handle, UC_Msec);
    g_lerpSum[id] += get_uc(uc_handle, UC_LerpMsec);
    g_cmdCnt[id]++;
    return FMRES_IGNORED;
}

public tick() {
    new line[300], len, bool:bad = false;
    new gapMs = floatround(g_maxGap * 1000.0);
    if (gapMs >= 100) bad = true;
    len = formatex(line, charsmax(line), "gap=%dms |", gapMs);
    for (new i = 1; i <= 32; i++) {
        if (!is_user_connected(i) || is_user_bot(i)) { g_prevPing[i] = 0; continue; }
        new pg, ls; get_user_ping(i, pg, ls);
        new name[24]; get_user_name(i, name, charsmax(name));
        if (ls > 0 || pg > 200 || (g_prevPing[i] > 0 && pg - g_prevPing[i] > 100)) bad = true;
        len += formatex(line[len], charsmax(line) - len, " %s:%d/%d", name, pg, ls);
        g_prevPing[i] = pg;
    }
    g_maxGap = 0.0;
    if (bad) log_amx("[F1CS-NET] %s", line);
}

public summary() {
    new Float:now = get_gametime();
    new Float:win = now - g_winStart;
    if (win < 1.0) win = 1.0;
    new humans = 0, bots = 0;
    new line[1000], len;
    len = formatex(line, charsmax(line), "|");
    for (new i = 1; i <= 32; i++) {
        if (!is_user_connected(i)) continue;
        if (is_user_bot(i)) { bots++; continue; }
        humans++;
        new pg, ls; get_user_ping(i, pg, ls);
        new name[24]; get_user_name(i, name, charsmax(name));
        new rate[12], ur[8]; get_user_info(i, "rate", rate, charsmax(rate)); get_user_info(i, "cl_updaterate", ur, charsmax(ur));
        new n = g_cmdCnt[i];
        new msec10 = n > 0 ? (g_msecSum[i] * 10) / n : 0;      // 0.1 ms
        new lerp = n > 0 ? g_lerpSum[i] / n : 0;
        new cps = floatround(float(n) / win);
        if (len < charsmax(line) - 60)
            len += formatex(line[len], charsmax(line) - len, " %s:%d/%d.%d/%d/%d/%s/%s", name, pg, msec10 / 10, msec10 % 10, cps, lerp, rate, ur);
    }
    if (humans > 0)
        log_amx("[F1CS-NET2] N=%d B=%d sfps=%d gap=%dms %s", humans, bots, floatround(float(g_frames) / win), floatround(g_maxGap10 * 1000.0), line);
    for (new i = 0; i <= 32; i++) { g_msecSum[i] = 0; g_lerpSum[i] = 0; g_cmdCnt[i] = 0; }
    g_frames = 0; g_maxGap10 = 0.0; g_winStart = now;
}

// client: web_hitch <longest frame ms> <tab in background 0/1> <delta-too-old count>
public cmd_hitch(id) {
    new Float:now = get_gametime();
    if (now - g_hitchAt[id] < 10.0 && g_hitchAt[id] > 0.0) return PLUGIN_HANDLED;   // no log flood
    g_hitchAt[id] = now;
    new a[12], b[4], c[8]; read_argv(1, a, charsmax(a)); read_argv(2, b, charsmax(b)); read_argv(3, c, charsmax(c));
    new name[24]; get_user_name(id, name, charsmax(name));
    new pg, ls; get_user_ping(id, pg, ls);
    log_amx("[F1CS-NET] CLIENT %s: frame=%sms background=%s deltaTooOld=%s ping=%d loss=%d", name, a, b, c, pg, ls);
    return PLUGIN_HANDLED;
}
