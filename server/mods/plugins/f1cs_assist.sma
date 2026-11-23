// Assist announcement: players who dealt >= f1cs_assist_dmg damage to a victim get "metaui_ribbon assist".
// Part of F1CS (https://github.com/duNa-isTaken/f1cs-cs16-web), GPL-3.0-or-later.

#include <amxmodx>
#include <fakemeta>
#include <hamsandwich>

new g_dmg[33][33];
new Float:g_hpPre[33];
new g_cvMin;

public plugin_init() {
    register_plugin("F1CS Assist", "1.0", "F1CS");
    g_cvMin = register_cvar("f1cs_assist_dmg", "40");
    RegisterHam(Ham_TakeDamage, "player", "fw_takedmg_pre", 0);
    RegisterHam(Ham_TakeDamage, "player", "fw_takedmg_post", 1);
    RegisterHam(Ham_Spawn, "player", "fw_spawn_post", 1);
    register_event("DeathMsg", "ev_death", "a");
    register_clcmd("f1cs_assist_test", "cmd_test");
}

public cmd_test(id) { client_cmd(id, "metaui_ribbon assist"); return PLUGIN_HANDLED; }

public client_disconnected(id) { reset_victim(id); for (new v = 1; v <= 32; v++) g_dmg[v][id] = 0; }

reset_victim(v) { for (new a = 0; a <= 32; a++) g_dmg[v][a] = 0; }

public fw_spawn_post(id) { if (is_user_alive(id)) reset_victim(id); }

public fw_takedmg_pre(victim, inflictor, attacker, Float:damage, bits) {
    if (victim >= 1 && victim <= 32) pev(victim, pev_health, g_hpPre[victim]);
    return HAM_IGNORED;
}

public fw_takedmg_post(victim, inflictor, attacker, Float:damage, bits) {
    if (victim < 1 || victim > 32 || attacker < 1 || attacker > 32 || attacker == victim) return HAM_IGNORED;
    if (!is_user_connected(attacker) || get_user_team(attacker) == get_user_team(victim)) return HAM_IGNORED;
    new Float:hp; pev(victim, pev_health, hp);
    new Float:lost = g_hpPre[victim] - (hp > 0.0 ? hp : 0.0);
    if (lost > 0.0) g_dmg[victim][attacker] += floatround(lost);
    return HAM_IGNORED;
}

public ev_death() {
    new killer = read_data(1), victim = read_data(2);
    if (victim < 1 || victim > 32) return;
    new minDmg = get_pcvar_num(g_cvMin);
    for (new a = 1; a <= 32; a++) {
        if (a == killer || a == victim || g_dmg[victim][a] < minDmg || !is_user_connected(a)) continue;
        client_cmd(a, "metaui_ribbon assist");
    }
    reset_victim(victim);
}
