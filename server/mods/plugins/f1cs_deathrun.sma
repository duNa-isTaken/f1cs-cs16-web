// Deathrun mode (f1cs_mode 4): one random T trapper per round, knives only, teammates pass through each other.
// Part of F1CS (https://github.com/duNa-isTaken/f1cs-cs16-web), GPL-3.0-or-later.

#include <amxmodx>
#include <cstrike>
#include <fun>
#include <fakemeta>
#include <hamsandwich>

new bool:g_restore[33];
new g_lastT;

dr() { return get_cvar_num("f1cs_mode") == 4; }

public plugin_init() {
    register_plugin("F1CS Deathrun", "1.0", "F1CS");
    RegisterHam(Ham_Spawn, "player", "fw_spawn", 1);
    RegisterHam(Ham_Touch, "armoury_entity", "fw_pickup", 0);
    RegisterHam(Ham_Touch, "weaponbox", "fw_pickup", 0);
    register_forward(FM_PlayerPreThink, "fw_pre");
    register_forward(FM_PlayerPostThink, "fw_post");
    register_forward(FM_AddToFullPack, "fw_atfp", 1);
    register_logevent("ev_round_end", 2, "1=Round_End");
    set_task(2.0, "team_check", 7400, _, _, "b");
}

public client_disconnected(id) { if (g_lastT == id) g_lastT = 0; g_restore[id] = false; }

public fw_spawn(id) {
    if (!dr() || !is_user_alive(id)) return HAM_IGNORED;
    set_task(0.1, "knife_only", id);
    return HAM_IGNORED;
}
public knife_only(id) {
    if (!is_user_alive(id) || !dr()) return;
    strip_user_weapons(id);
    give_item(id, "weapon_knife");
    cs_set_user_money(id, 0, 0);
    if (cs_get_user_team(id) == CS_TEAM_T) {
        set_hudmessage(255, 60, 60, -1.0, 0.25, 0, 0.5, 4.0, 0.2, 0.5, -1);
        show_hudmessage(id, "YOU ARE T!^nPress the buttons to trigger the traps");
    }
}
public fw_pickup(ent, id) { return (dr() && id >= 1 && id <= 32) ? HAM_SUPERCEDE : HAM_IGNORED; }

public fw_pre(id) {
    if (!dr() || !is_user_alive(id)) return FMRES_IGNORED;
    new CsTeams:t = cs_get_user_team(id);
    for (new o = 1; o <= 32; o++) {
        if (o == id || !is_user_alive(o) || cs_get_user_team(o) != t) continue;
        if (pev(o, pev_solid) == SOLID_SLIDEBOX) { set_pev(o, pev_solid, SOLID_NOT); g_restore[o] = true; }
    }
    return FMRES_IGNORED;
}
public fw_post(id) {
    for (new o = 1; o <= 32; o++) {
        if (!g_restore[o]) continue;
        g_restore[o] = false;
        if (is_user_alive(o)) set_pev(o, pev_solid, SOLID_SLIDEBOX);
    }
    return FMRES_IGNORED;
}
public fw_atfp(es, e, ent, host, flags, player, pset) {
    if (!player || ent == host || !dr()) return FMRES_IGNORED;
    if (ent < 1 || ent > 32 || host < 1 || host > 32) return FMRES_IGNORED;
    if (!is_user_alive(ent) || !is_user_alive(host)) return FMRES_IGNORED;
    if (cs_get_user_team(ent) != cs_get_user_team(host)) return FMRES_IGNORED;
    set_es(es, ES_Solid, SOLID_NOT);
    return FMRES_IGNORED;
}

players_in_teams(pl[32], &n) {
    n = 0;
    for (new i = 1; i <= 32; i++) {
        if (!is_user_connected(i)) continue;
        new CsTeams:t = cs_get_user_team(i);
        if (t == CS_TEAM_T || t == CS_TEAM_CT) pl[n++] = i;
    }
}
set_team(id, CsTeams:t, bool:respawn) {
    if (t == CS_TEAM_T) cs_set_user_team(id, CS_TEAM_T, CS_T_TERROR);
    else cs_set_user_team(id, CS_TEAM_CT, CS_CT_URBAN);
    if (respawn && is_user_alive(id)) ExecuteHamB(Ham_CS_RoundRespawn, id);
}
pick_random(pl[], n, exclude) {
    new c[32], k = 0;
    for (new i = 0; i < n; i++) if (pl[i] != exclude) c[k++] = pl[i];
    if (!k) return n ? pl[0] : 0;
    return c[random(k)];
}
announce(id) {
    new nm[32]; get_user_name(id, nm, charsmax(nm));
    client_print(0, print_chat, "[Deathrun] T (trapper): %s", nm);
}

public team_check() {
    if (!dr()) return;
    new pl[32], n; players_in_teams(pl, n);
    for (new i = 0; i < n; i++) if (cs_get_user_money(pl[i]) > 0) cs_set_user_money(pl[i], 0, 0);
    if (n < 2) return;
    new nT = 0, firstT = 0;
    for (new i = 0; i < n; i++) if (cs_get_user_team(pl[i]) == CS_TEAM_T) { nT++; if (!firstT || pl[i] == g_lastT) firstT = pl[i]; }
    if (nT == 0) {
        new t = pick_random(pl, n, g_lastT);
        set_team(t, CS_TEAM_T, true);
        g_lastT = t; announce(t);
    } else if (nT > 1) {
        for (new i = 0; i < n; i++)
            if (pl[i] != firstT && cs_get_user_team(pl[i]) == CS_TEAM_T) set_team(pl[i], CS_TEAM_CT, true);
        g_lastT = firstT;
    }
}

public ev_round_end() { if (dr()) set_task(1.0, "rotate", 7401); }
public rotate() {
    if (!dr()) return;
    new pl[32], n; players_in_teams(pl, n);
    if (n < 2) return;
    new curT = 0;
    for (new i = 0; i < n; i++) if (cs_get_user_team(pl[i]) == CS_TEAM_T) curT = pl[i];
    new t = pick_random(pl, n, curT);
    for (new i = 0; i < n; i++) set_team(pl[i], (pl[i] == t) ? CS_TEAM_T : CS_TEAM_CT, false);
    g_lastT = t;
    new nm[32]; get_user_name(t, nm, charsmax(nm));
    client_print(0, print_chat, "[Deathrun] Next round T: %s", nm);
}
