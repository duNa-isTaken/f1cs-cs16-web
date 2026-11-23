// Applies the custom character chosen in the web inventory ("web_skin <model>"), only from the player's own team list.
// Part of F1CS (https://github.com/duNa-isTaken/f1cs-cs16-web), GPL-3.0-or-later.

#include <amxmodx>
#include <cstrike>
#include <hamsandwich>

new const T_OK[][]  = { "joker","gothloli","xiah","jennifer","mary","vector","alin","ismael","angelina","megatron","buffclass25s4tr","buffclass25s3tr","buffclass24s4tr","buffclass23s3tr","buffclass20s4tr","buffclasspirategirl","buffclass19s1tr","buffclass20s3tr","buffclass22s2tr","buffclass21s1tr","y20s1leechang" };
new const CT_OK[][] = { "sakura","mirage","soi","isabella","sonya","sfisher","ghost","ritsuka","bond","spiderman","cyborg","robocop","optimus","buffclass19s1ct","buffclass23s2ct","buffclass24s2ct","buffclass25s4ct","buffclasslycan","buffclass24s1ct","buffclass20s2ct","buffclass22s3ct","buffclass25s2ct","buffclass21s4ct" };

new g_skin[33][40];

bool:team_ok(id, const m[]) {
    new CsTeams:t = cs_get_user_team(id);
    if (t == CS_TEAM_T)  { for (new i = 0; i < sizeof(T_OK); i++)  if (equal(m, T_OK[i]))  return true; }
    if (t == CS_TEAM_CT) { for (new i = 0; i < sizeof(CT_OK); i++) if (equal(m, CT_OK[i])) return true; }
    return false;
}

public plugin_init() {
    register_plugin("F1CS Skins", "1.1", "F1CS");
    register_clcmd("web_skin", "cmd_skin");
    RegisterHam(Ham_Spawn, "player", "fw_spawn", 1);
}
public client_connect(id)     { g_skin[id][0] = 0; }
public client_disconnected(id){ g_skin[id][0] = 0; }

public cmd_skin(id) {
    new s[40]; read_argv(1, s, charsmax(s));
    if (equal(s, "-") || !s[0]) {
        g_skin[id][0] = 0;
        if (is_user_alive(id)) cs_reset_user_model(id);
        return PLUGIN_HANDLED;
    }

    new out[40], j = 0;
    for (new i = 0; s[i] && j < charsmax(out); i++) {
        new c = s[i];
        if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_')
            out[j++] = c;
    }
    out[j] = 0;
    if (!out[0]) return PLUGIN_HANDLED;
    copy(g_skin[id], charsmax(g_skin[]), out);
    if (is_user_alive(id)) set_task(0.1, "do_apply", id);
    return PLUGIN_HANDLED;
}
public fw_spawn(id) {
    if (is_user_alive(id) && g_skin[id][0]) set_task(0.1, "do_apply", id);
}
public do_apply(id) {
    if (!is_user_connected(id) || !g_skin[id][0]) return;
    if (team_ok(id, g_skin[id])) cs_set_user_model(id, g_skin[id]);
    else cs_reset_user_model(id);
}
