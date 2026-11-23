// Network diagnostics: logs abnormal ping/loss/server frame gaps and client reports ("web_hitch").
// Part of F1CS (https://github.com/duNa-isTaken/f1cs-cs16-web), GPL-3.0-or-later.

#include <amxmodx>
#include <fakemeta>

new Float:g_lastFrame, Float:g_maxGap;
new g_prevPing[33];
new Float:g_hitchAt[33];

public plugin_init() {
    register_plugin("F1CS NetMon", "1.1", "F1CS");
    register_clcmd("web_hitch", "cmd_hitch");
    register_forward(FM_StartFrame, "fw_frame");
    set_task(1.0, "tick", 7701, _, _, "b");
}

public fw_frame() {
    new Float:now = get_gametime();
    if (g_lastFrame > 0.0 && now - g_lastFrame > g_maxGap) g_maxGap = now - g_lastFrame;
    g_lastFrame = now;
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

public cmd_hitch(id) {
    new Float:now = get_gametime();
    if (now - g_hitchAt[id] < 10.0 && g_hitchAt[id] > 0.0) return PLUGIN_HANDLED;
    g_hitchAt[id] = now;
    new a[12], b[4], c[8]; read_argv(1, a, charsmax(a)); read_argv(2, b, charsmax(b)); read_argv(3, c, charsmax(c));
    new name[24]; get_user_name(id, name, charsmax(name));
    new pg, ls; get_user_ping(id, pg, ls);
    log_amx("[F1CS-NET] CLIENT %s: frame=%sms background=%s deltaTooOld=%s ping=%d loss=%d", name, a, b, c, pg, ls);
    return PLUGIN_HANDLED;
}
