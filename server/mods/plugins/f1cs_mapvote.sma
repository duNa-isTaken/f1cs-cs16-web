// Two-stage vote for the web overlay: game mode first, then a map from that mode's pool.
// "web_vote <index>", admin "web_votestart". State: data/vote.json.
// Part of F1CS (https://github.com/duNa-isTaken/f1cs-cs16-web), GPL-3.0-or-later.

#include <amxmodx>

#define MAXOPT   6
#define TASK_END 7001
#define TASK_CHG 7002
#define TASK_TICK 7003

new const VFILE[] = "addons/amxmodx/data/vote.json";
new const VTMP[]  = "addons/amxmodx/data/vote.json.tmp";
new const MAPS_CLASSIC[][] = {
    "fy_dust2","fy_snow","fy_pool_day","awp_india","fy_iceworld","ar_aztec","ar_texas","ar_pokemon","de_dust2","de_dust","de_inferno","de_nuke",
    "de_train","de_aztec","de_cbble","cs_assault","cs_office","de_mirage","de_dust2_2020"
};
new const MAPS_SURF[][] = { "surf_ski_2", "surf_green_delux2", "surf_combat" };

new const MAPS_GG[][] = { "fy_dust2","ar_aztec","ar_texas","ar_pokemon","fy_snow","fy_pool_day","awp_india","fy_iceworld","de_dust2","de_dust","de_inferno","de_aztec","cs_office","de_cbble" };

new const MAPS_DR[][] = { "deathrun_isle_beta1", "deathrun_inferno", "deathrun_jigsaw2" };

new const MAPS_CSDM[][] = { "de_dust2","de_dust","de_inferno","de_aztec","de_nuke","de_train","de_cbble","cs_office","cs_assault","cs_italy","fy_iceworld","fy_snow","fy_pool_day","awp_india" };
new const MAPS_TDM[][] = { "glassfloor2019_fnl3", "fy_dust2", "fy_snow", "fy_pool_day", "awp_india", "fy_iceworld", "de_dust2" };

new const MKEY[][]  = { "classic", "surf", "gg", "dr", "tdm", "csdm" };
new const MLBL[][]  = { "Classic", "Surf GunGame", "GunGame", "Deathrun", "Team Deathmatch", "CSDM (Random)" };
new const MVAL[]    = { 0, 3, 2, 4, 1, 5 };

new g_cvEvery, g_cvTime;
new Float:g_mapStart;
new bool:g_voting, g_ends, g_stage;
new g_opt[MAXOPT][32], g_lbl[MAXOPT][32], g_nopt, g_votes[MAXOPT];
new g_choice[33];
new g_next[32], g_changeAt, g_nextMode, g_selMode;

public plugin_init() {
    register_plugin("F1CS Map Vote", "2.1", "F1CS");
    g_cvEvery = register_cvar("f1cs_vote_every", "20");
    g_cvTime  = register_cvar("f1cs_vote_time", "20");
    register_clcmd("web_vote", "cmd_vote");
    register_clcmd("web_votestart", "cmd_votestart");
    g_mapStart = get_gametime();
    set_task(15.0, "check_timer", _, _, _, "b");
    write_state();
}

public client_connect(id) { g_choice[id] = -1; }
public client_disconnected(id) {
    if (g_voting && g_choice[id] >= 0) { g_votes[g_choice[id]]--; write_state(); }
    g_choice[id] = -1;
}

cur_mode_idx() {
    new m = get_cvar_num("f1cs_mode");
    if (m == 3) return 1;
    if (m == 2) return 2;
    if (m == 4) return 3;
    if (m == 1) return 4;
    if (m == 5) return 5;
    return 0;
}

public check_timer() {
    new every = get_pcvar_num(g_cvEvery);
    if (every <= 0 || g_voting || g_next[0]) return;
    if (get_playersnum() < 1) { g_mapStart = get_gametime(); return; }
    if (get_gametime() - g_mapStart >= float(every * 60)) start_mode_vote();
}

public cmd_votestart(id) {
    if (!(get_user_flags(id) & ADMIN_MAP)) { client_print(id, print_chat, "[F1CS] You do not have permission."); return PLUGIN_HANDLED; }
    if (g_voting || g_next[0]) { client_print(id, print_chat, "[F1CS] A vote or map change is already running."); return PLUGIN_HANDLED; }
    start_mode_vote();
    return PLUGIN_HANDLED;
}

vote_time() { new t = get_pcvar_num(g_cvTime); if (t < 10) t = 10; return t; }

begin(stage, const title[]) {
    for (new i = 0; i < MAXOPT; i++) g_votes[i] = 0;
    for (new i = 1; i <= 32; i++) g_choice[i] = -1;
    g_stage = stage;
    g_voting = true;
    new t = vote_time();
    g_ends = get_systime() + t;
    remove_task(TASK_END);
    set_task(float(t), "end_vote", TASK_END);
    set_hudmessage(80, 200, 255, -1.0, 0.18, 0, 1.0, 6.0, 0.3, 0.3, -1);
    show_hudmessage(0, "%s^nPick from the list on screen (%d s)", title, t);
    client_print(0, print_chat, "[F1CS] %s - pick from the list on screen (%d s).", title, t);
    write_state();
}

start_mode_vote() {
    g_nopt = 0;
    for (new i = 0; i < sizeof(MKEY); i++) {
        copy(g_opt[g_nopt], 31, MKEY[i]); copy(g_lbl[g_nopt], 31, MLBL[i]); g_nopt++;
    }
    begin(1, "MODE VOTE STARTED!");
}

add_pool(const pool[][], n, const cur[]) {
    new idx[32], np = 0;
    for (new i = 0; i < n && np < 32; i++)
        if (!equali(pool[i], cur) && is_map_valid(pool[i])) idx[np++] = i;
    while (g_nopt < MAXOPT && np > 0) {
        new k = random(np);
        copy(g_opt[g_nopt], 31, pool[idx[k]]); copy(g_lbl[g_nopt], 31, pool[idx[k]]); g_nopt++;
        idx[k] = idx[--np];
    }
}

start_map_vote(midx) {
    g_selMode = midx;
    new cur[32]; get_mapname(cur, charsmax(cur));
    g_nopt = 0;
    if (midx == cur_mode_idx()) { copy(g_opt[0], 31, "extend"); copy(g_lbl[0], 31, "extend"); g_nopt = 1; }
    if (midx == 1) add_pool(MAPS_SURF, sizeof(MAPS_SURF), cur);
    else if (midx == 2) add_pool(MAPS_GG, sizeof(MAPS_GG), cur);
    else if (midx == 3) add_pool(MAPS_DR, sizeof(MAPS_DR), cur);
    else if (midx == 4) add_pool(MAPS_TDM, sizeof(MAPS_TDM), cur);
    else if (midx == 5) add_pool(MAPS_CSDM, sizeof(MAPS_CSDM), cur);
    else add_pool(MAPS_CLASSIC, sizeof(MAPS_CLASSIC), cur);
    if (g_nopt == 0) { copy(g_opt[0], 31, "extend"); copy(g_lbl[0], 31, "extend"); g_nopt = 1; }
    new title[64]; formatex(title, charsmax(title), "%s - MAP VOTE", MLBL[midx]);
    begin(2, title);
}

public cmd_vote(id) {
    if (!g_voting) return PLUGIN_HANDLED;
    new a[8]; read_argv(1, a, charsmax(a));
    new st[8]; read_argv(2, st, charsmax(st));
    if (st[0] && str_to_num(st) != g_stage) return PLUGIN_HANDLED;
    new i = str_to_num(a);
    if (i < 0 || i >= g_nopt) return PLUGIN_HANDLED;
    if (g_choice[id] >= 0) g_votes[g_choice[id]]--;
    g_choice[id] = i; g_votes[i]++;
    write_state();
    return PLUGIN_HANDLED;
}

pick_winner(defidx) {
    new best = defidx, bv = g_votes[defidx];
    for (new i = 0; i < g_nopt; i++) {
        if (i == defidx) continue;
        if (g_votes[i] > bv || (g_votes[i] == bv && bv > 0 && random(2))) { best = i; bv = g_votes[i]; }
    }
    return best;
}

public end_vote() {
    if (g_stage == 1) {
        new w = pick_winner(cur_mode_idx());
        client_print(0, print_chat, "[F1CS] Mode vote finished: %s (%d votes). Now pick the map.", MLBL[w], g_votes[w]);
        start_map_vote(w);
        return;
    }
    g_voting = false;
    new best = pick_winner(0);
    if (equal(g_opt[best], "extend")) {
        g_mapStart = get_gametime();
        client_print(0, print_chat, "[F1CS] Vote finished: current map EXTENDED (%d votes).", g_votes[best]);
        set_hudmessage(80, 255, 120, -1.0, 0.18, 0, 1.0, 4.0, 0.3, 0.3, -1);
        show_hudmessage(0, "Map extended");
        g_next[0] = 0;
        write_state();
        return;
    }
    copy(g_next, charsmax(g_next), g_opt[best]);
    g_nextMode = MVAL[g_selMode];
    g_changeAt = get_systime() + 10;
    client_print(0, print_chat, "[F1CS] Vote finished: NEXT MAP %s [%s] (%d votes) - in 10 s.", g_next, MLBL[g_selMode], g_votes[best]);
    set_task(1.0, "tick", TASK_TICK, _, _, "a", 10);
    set_task(10.0, "do_change", TASK_CHG);
    write_state();
}

public tick() {
    new left = g_changeAt - get_systime(); if (left < 0) left = 0;
    set_hudmessage(255, 200, 60, -1.0, 0.18, 0, 0.0, 1.1, 0.0, 0.0, -1);
    show_hudmessage(0, "Next map: %s [%s]  (%d)", g_next, MLBL[g_selMode], left);
}

public do_change() {
    if (!g_next[0]) return;

    new cur = get_cvar_num("f1cs_mode");
    if (cur == 0 && g_nextMode != 0) set_cvar_float("f1cs_rt_normal", get_cvar_float("mp_roundtime"));
    if (cur != 0 && g_nextMode == 0 && get_cvar_float("f1cs_rt_normal") > 0.0) set_cvar_float("mp_roundtime", get_cvar_float("f1cs_rt_normal"));
    set_cvar_num("f1cs_mode", g_nextMode);
    set_cvar_num("f1cs_mapforced", 0);
    server_cmd("changelevel %s", g_next);
}

write_state() {
    new fp = fopen(VTMP, "wt");
    if (!fp) return;
    new line[200];
    formatex(line, charsmax(line), "{^"active^":%d,^"stage^":%d,^"ends^":%d,^"next^":^"%s^",^"change_at^":%d,^"options^":[",
             g_voting ? 1 : 0, g_stage, g_ends, g_next, g_next[0] ? g_changeAt : 0);
    fputs(fp, line);
    if (g_voting) {
        for (new i = 0; i < g_nopt; i++) {
            formatex(line, charsmax(line), "%s{^"map^":^"%s^",^"label^":^"%s^",^"votes^":%d}", i ? "," : "", g_opt[i], g_lbl[i], g_votes[i]);
            fputs(fp, line);
        }
    }
    fputs(fp, "]}");
    fclose(fp);
    rename_file(VTMP, VFILE, 1);
}
