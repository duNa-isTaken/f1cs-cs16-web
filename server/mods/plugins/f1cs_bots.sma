// Admin-controlled YaPB bots: add/remove per team, fill-empty-slots mode, per-team difficulty, persistent
// per-bot costume (data/f1cs_botskins.ini). "web_bots add|remove t|ct | kickall | fill | diff t|ct <0-4>".
// Part of F1CS (https://github.com/duNa-isTaken/f1cs-cs16-web), GPL-3.0-or-later.

#include <amxmodx>
#include <cstrike>
#include <hamsandwich>

#define ADMIN_ACCESS (ADMIN_KICK|ADMIN_BAN|ADMIN_SLAY|ADMIN_MENU|ADMIN_LEVEL_A)
new const SAVE[] = "addons/amxmodx/data/f1cs_bots.ini";
new const DNAME[][] = { "Very Easy", "Easy", "Normal", "Hard", "Expert" };

new g_cvFill, g_cvT, g_cvCT, g_cvDT, g_cvDCT, g_cvNT, g_cvNCT;
new g_botDiff[33];

new const T_MODELS[][]  = { "terror","leet","arctic","guerilla","joker","gothloli","xiah","jennifer","mary","vector","alin","ismael","angelina","megatron" , "buffclass25s4tr", "buffclass25s3tr", "buffclass24s4tr", "buffclass23s3tr", "buffclass20s4tr", "buffclasspirategirl", "buffclass19s1tr", "buffclass20s3tr", "buffclass22s2tr", "buffclass21s1tr", "y20s1leechang"};
new const CT_MODELS[][] = { "urban","gsg9","sas","gign","sakura","mirage","soi","isabella","sonya","sfisher","ghost","ritsuka","bond","spiderman","cyborg","robocop","optimus" , "buffclass19s1ct", "buffclass23s2ct", "buffclass24s2ct", "buffclass25s4ct", "buffclasslycan", "buffclass24s1ct", "buffclass20s2ct", "buffclass22s3ct", "buffclass25s2ct", "buffclass21s4ct"};
new g_botModel[33], CsTeams:g_botModelTeam[33];
new bool:g_isBot[33];

new const SKINFILE[] = "addons/amxmodx/data/f1cs_botskins.ini";
new Trie:g_skinOf;
new g_pendDiff = -1;
new Float:g_lastAdd;
new bool:g_ready;

public plugin_init() {
    register_plugin("F1CS Bots", "1.0", "F1CS");
    g_cvFill = register_cvar("f1cs_bot_fill", "0");
    g_cvT    = register_cvar("f1cs_bot_t", "0");
    g_cvCT   = register_cvar("f1cs_bot_ct", "0");
    g_cvDT   = register_cvar("f1cs_bot_dt", "2");
    g_cvDCT  = register_cvar("f1cs_bot_dct", "2");
    g_cvNT   = register_cvar("f1cs_bot_nt", "0");
    g_cvNCT  = register_cvar("f1cs_bot_nct", "0");
    register_clcmd("web_bots", "cmd_bots");
    register_event("HLTV", "ev_round_start", "a", "1=0", "2=0");
    RegisterHam(Ham_Spawn, "player", "fw_spawn", 1);
    g_skinOf = TrieCreate();
    load_skins();
}

public plugin_end() { if (g_ready) { server_cmd("yb_quota 0"); server_exec(); } }

public plugin_cfg() {
    load_state();
    set_task(3.0, "setup");
}

public setup() {
    if (!get_cvar_pointer("yb_quota")) { log_amx("[F1CS-BOT] yb_quota missing - YaPB is not loaded"); return; }

    server_cmd("yb_quota 0");
    server_cmd("yb_quota_mode normal");
    server_cmd("yb_autovacate 0");
    server_cmd("yb_join_after_player 0");
    server_cmd("yb_join_team any");
    server_cmd("yb_difficulty_auto 0");
    server_cmd("yb_chat 0");
    server_cmd("yb_radio_mode 1");
    server_exec();
    g_ready = true;
    set_task(1.0, "maintain", 7700, _, _, "b");
}

bool:bots_allowed() {
    new map[32]; get_mapname(map, charsmax(map));
    if (containi(map, "surf_") == 0 || containi(map, "deathrun_") == 0 || containi(map, "dr_") == 0 || containi(map, "glassfloor") == 0) return false;
    return true;
}

count(&hT, &hCT, &hAll, &bT, &bCT) {
    hT = hCT = hAll = bT = bCT = 0;
    for (new i = 1; i <= 32; i++) {
        if (!is_user_connected(i) || is_user_hltv(i)) continue;
        new CsTeams:t = cs_get_user_team(i);
        if (is_user_bot(i)) { if (t == CS_TEAM_T) bT++; else if (t == CS_TEAM_CT) bCT++; }
        else { hAll++; if (t == CS_TEAM_T) hT++; else if (t == CS_TEAM_CT) hCT++; }
    }
}

wanted(&wT, &wCT) {
    if (!bots_allowed()) { wT = wCT = 0; return; }
    new hT, hCT, hAll, bT, bCT; count(hT, hCT, hAll, bT, bCT);
    if (hAll == 0) { wT = wCT = 0; return; }
    if (!get_pcvar_num(g_cvFill)) { wT = get_pcvar_num(g_cvT); wCT = get_pcvar_num(g_cvCT); return; }
    new total = get_maxplayers() - 1 - hAll;
    if (total < 0) total = 0;
    wT = 0; wCT = 0;
    new pT = hT, pCT = hCT;
    for (new k = 0; k < total; k++) {
        if (pT <= pCT) { wT++; pT++; } else { wCT++; pCT++; }
    }
}

kick_team(bool:ct) { server_cmd(ct ? "yb kick_ct" : "yb kick_t"); server_exec(); g_lastAdd = get_gametime(); }

add_bot(bool:ct) {
    new d = clamp(get_pcvar_num(ct ? g_cvDCT : g_cvDT), 0, 4);
    server_cmd(ct ? "yb add_ct %d" : "yb add_t %d", d);
    server_exec();
    g_pendDiff = d;
    g_lastAdd = get_gametime();
}

public client_putinserver(id) {
    g_isBot[id] = is_user_bot(id) ? true : false;
    if (g_isBot[id]) {
        g_botDiff[id] = g_pendDiff; g_pendDiff = -1;
        set_user_info(id, "f1bot", "1");
    }
}
public client_disconnected(id) { g_botDiff[id] = -1; g_botModelTeam[id] = CS_TEAM_UNASSIGNED; g_isBot[id] = false; }

public fw_spawn(id) {
    if (is_user_alive(id) && (g_isBot[id] || is_user_bot(id))) set_task(0.2, "bot_skin", id + 7800);
}
public bot_skin(tid) {
    new id = tid - 7800;
    if (!is_user_alive(id) || !(g_isBot[id] || is_user_bot(id))) return;
    new CsTeams:t = cs_get_user_team(id);
    if (t != CS_TEAM_T && t != CS_TEAM_CT) return;
    if (g_botModelTeam[id] != t) {
        new nm[32], key[40], tc[2]; get_user_name(id, nm, charsmax(nm));
        if (t == CS_TEAM_T) copy(tc, charsmax(tc), "T"); else copy(tc, charsmax(tc), "C");
        formatex(key, charsmax(key), "%s %s", tc, nm);
        new v;
        new lim = (t == CS_TEAM_T) ? sizeof(T_MODELS) : sizeof(CT_MODELS);
        if (TrieGetCell(g_skinOf, key, v) && v >= 0 && v < lim) g_botModel[id] = v;
        else {
            if (t == CS_TEAM_T) g_botModel[id] = random_num(0, sizeof(T_MODELS) - 1);
            else g_botModel[id] = random_num(0, sizeof(CT_MODELS) - 1);
            TrieSetCell(g_skinOf, key, g_botModel[id]);
            new fp = fopen(SKINFILE, "at");
            if (fp) { fprintf(fp, "%s %d %s^n", tc, g_botModel[id], nm); fclose(fp); }
        }
        g_botModelTeam[id] = t;
    }
    if (t == CS_TEAM_T) cs_set_user_model(id, T_MODELS[g_botModel[id]]);
    else cs_set_user_model(id, CT_MODELS[g_botModel[id]]);
}

public maintain() {
    if (!g_ready) return;
    new hT, hCT, hAll, bT, bCT; count(hT, hCT, hAll, bT, bCT);
    set_pcvar_num(g_cvNT, bT); set_pcvar_num(g_cvNCT, bCT);
    new wT, wCT; wanted(wT, wCT);
    if (wT + wCT > 0) {
        if (get_cvar_num("mp_limitteams")) set_cvar_num("mp_limitteams", 0);
        if (get_cvar_num("mp_autoteambalance")) set_cvar_num("mp_autoteambalance", 0);
    }

    if (get_gametime() - g_lastAdd < 1.5) return;
    if (bT > wT) { kick_team(false); return; }
    if (bCT > wCT) { kick_team(true); return; }
    new used = hAll + bT + bCT;
    if (used >= get_maxplayers() - 1) return;
    if (bT < wT && (bT - wT) <= (bCT - wCT)) { add_bot(false); return; }
    if (bCT < wCT) { add_bot(true); return; }
    if (bT < wT) { add_bot(false); return; }
}

public ev_round_start() {
    if (!g_ready) return;
    new dT = get_pcvar_num(g_cvDT), dCT = get_pcvar_num(g_cvDCT);
    new bool:badT = false, bool:badCT = false;
    for (new i = 1; i <= 32; i++) {
        if (!is_user_connected(i) || !is_user_bot(i) || g_botDiff[i] < 0) continue;
        new CsTeams:t = cs_get_user_team(i);
        if (t == CS_TEAM_T && g_botDiff[i] != dT) badT = true;
        if (t == CS_TEAM_CT && g_botDiff[i] != dCT) badCT = true;
    }

    if (badT) { server_cmd("yb kickall_t"); log_amx("[F1CS-BOT] T difficulty changed, replacing T bots"); }
    if (badCT) { server_cmd("yb kickall_ct"); log_amx("[F1CS-BOT] CT difficulty changed, replacing CT bots"); }
    if (badT || badCT) { server_exec(); g_lastAdd = get_gametime(); }
}

public cmd_bots(id) {
    if (!(get_user_flags(id) & ADMIN_ACCESS)) { client_print(id, print_chat, "[F1CS] You do not have permission."); return PLUGIN_HANDLED; }
    new a[12], b[8], c[8]; read_argv(1, a, charsmax(a)); read_argv(2, b, charsmax(b)); read_argv(3, c, charsmax(c));
    new an[32]; get_user_name(id, an, charsmax(an));
    new bool:ct = equali(b, "ct") ? true : false;
    new msg[128]; msg[0] = 0;
    if (!g_ready) { client_print(id, print_chat, "[F1CS] Bots are disabled on this server (no YaPB)."); return PLUGIN_HANDLED; }
    if (!bots_allowed()) { client_print(id, print_chat, "[F1CS] No bots on this map (surf/deathrun)."); return PLUGIN_HANDLED; }
    if (equal(a, "add") || equal(a, "remove")) {
        if (get_pcvar_num(g_cvFill)) { client_print(id, print_chat, "[F1CS] Fill slots is on - turn it off first."); return PLUGIN_HANDLED; }
        new pc = ct ? g_cvCT : g_cvT;
        new v = get_pcvar_num(pc) + (equal(a, "add") ? 1 : -1);
        set_pcvar_num(pc, clamp(v, 0, 31));
        formatex(msg, charsmax(msg), "[F1CS] %s bot: %d (%s)", ct ? "CT" : "T", get_pcvar_num(pc), an);
    } else if (equal(a, "kickall")) {
        set_pcvar_num(g_cvFill, 0); set_pcvar_num(g_cvT, 0); set_pcvar_num(g_cvCT, 0);
        server_cmd("yb kickall"); server_exec();
        formatex(msg, charsmax(msg), "[F1CS] All bots removed (%s).", an);
    } else if (equal(a, "fill")) {
        new on = get_pcvar_num(g_cvFill) ? 0 : 1;
        set_pcvar_num(g_cvFill, on);
        if (!on) {
            new hT, hCT, hAll, bT, bCT; count(hT, hCT, hAll, bT, bCT);
            set_pcvar_num(g_cvT, bT); set_pcvar_num(g_cvCT, bCT);
        }
        formatex(msg, charsmax(msg), "[F1CS] Fill empty slots with bots: %s (%s)", on ? "ON" : "OFF", an);
    } else if (equal(a, "diff")) {
        new d = clamp(str_to_num(c), 0, 4);
        set_pcvar_num(ct ? g_cvDCT : g_cvDT, d);
        formatex(msg, charsmax(msg), "[F1CS] %s bot difficulty: %s (%s) - applies next round", ct ? "CT" : "T", DNAME[d], an);
    } else return PLUGIN_HANDLED;
    client_print(0, print_chat, "%s", msg);
    log_to_file("f1cs_admin.log", "ADMIN %s: web_bots %s %s %s", an, a, b, c);
    save_state();
    if (callfunc_begin("write_players", "f1cs_admin.amxx") == 1) callfunc_end();
    return PLUGIN_HANDLED;
}

load_state() {
    new fp = fopen(SAVE, "rt"); if (!fp) return;
    new line[64]; fgets(fp, line, charsmax(line)); fclose(fp);
    new p[5][8];
    parse(line, p[0], 7, p[1], 7, p[2], 7, p[3], 7, p[4], 7);
    set_pcvar_num(g_cvFill, str_to_num(p[0])); set_pcvar_num(g_cvT, str_to_num(p[1])); set_pcvar_num(g_cvCT, str_to_num(p[2]));
    set_pcvar_num(g_cvDT, clamp(str_to_num(p[3]), 0, 4)); set_pcvar_num(g_cvDCT, clamp(str_to_num(p[4]), 0, 4));
}
save_state() {
    new fp = fopen(SAVE, "wt"); if (!fp) return;
    fprintf(fp, "%d %d %d %d %d^n", get_pcvar_num(g_cvFill), get_pcvar_num(g_cvT), get_pcvar_num(g_cvCT), get_pcvar_num(g_cvDT), get_pcvar_num(g_cvDCT));
    fclose(fp);
}

load_skins() {
    new fp = fopen(SKINFILE, "rt"); if (!fp) return;
    new line[80], tm[4], no[8], key[40];
    while (!feof(fp)) {
        fgets(fp, line, charsmax(line)); trim(line);
        if (!line[0]) continue;

        new p1 = contain(line, " "); if (p1 < 1) continue;
        copy(tm, min(p1, charsmax(tm)), line);
        new rest[76]; copy(rest, charsmax(rest), line[p1 + 1]);
        new p2 = contain(rest, " "); if (p2 < 1) continue;
        copy(no, min(p2, charsmax(no)), rest);
        formatex(key, charsmax(key), "%s %s", tm, rest[p2 + 1]);
        TrieSetCell(g_skinOf, key, str_to_num(no));
    }
    fclose(fp);
}
