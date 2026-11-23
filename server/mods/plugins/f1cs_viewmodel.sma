// CT arm sleeves (models/ctsleeve/) and per-player custom knives ("web_knife <id>", models/f1cs_knife/).
// Part of F1CS (https://github.com/duNa-isTaken/f1cs-cs16-web), GPL-3.0-or-later.

#include <amxmodx>
#include <fakemeta>
#include <hamsandwich>
#include <cstrike>

new const V_MODELS[][] = {
    "v_ak47","v_aug","v_awp","v_c4","v_deagle","v_elite","v_famas","v_fiveseven",
    "v_flashbang","v_g3sg1","v_galil","v_glock18","v_hegrenade","v_knife","v_m249",
    "v_m3","v_m4a1","v_mac10","v_mp5","v_p228","v_p90","v_scout","v_sg550","v_sg552",
    "v_smokegrenade","v_tmp","v_ump45","v_usp","v_xm1014"
};
new const WEAPON_CLASSES[][] = {
    "weapon_knife","weapon_usp","weapon_glock18","weapon_deagle","weapon_p228",
    "weapon_fiveseven","weapon_elite","weapon_m3","weapon_xm1014","weapon_mp5navy",
    "weapon_tmp","weapon_mac10","weapon_ump45","weapon_p90","weapon_ak47","weapon_m4a1",
    "weapon_aug","weapon_sg552","weapon_galil","weapon_famas","weapon_m249","weapon_scout",
    "weapon_awp","weapon_sg550","weapon_g3sg1","weapon_hegrenade","weapon_flashbang",
    "weapon_smokegrenade","weapon_c4"
};

new const KNIVES[][] = { "butterfly","karambit_ch","karambit_dp","karambit_ds","wolverine",
                          "karambit_lynx","mc_diamond","alien_bong","flutterby",
                          "oni_katana","minds_eye","yoru_comb" };

new g_stockIdx[sizeof(V_MODELS)];
new g_ctIdx[sizeof(V_MODELS)];
new g_n;

new g_knCT[sizeof(KNIVES)][64], g_knT[sizeof(KNIVES)][64];
new g_knife[33];

public plugin_precache() {
    g_n = 0;
    new path[64];
    for (new i = 0; i < sizeof(V_MODELS); i++) {
        formatex(path, charsmax(path), "models/%s.mdl", V_MODELS[i]);
        new s = precache_model(path);
        formatex(path, charsmax(path), "models/ctsleeve/%s.mdl", V_MODELS[i]);
        new c = precache_model(path);
        if (s && c) { g_stockIdx[g_n] = s; g_ctIdx[g_n] = c; g_n++; }
    }
    for (new k = 0; k < sizeof(KNIVES); k++) {
        formatex(g_knCT[k], 63, "models/f1cs_knife/%s_ct.mdl", KNIVES[k]);
        precache_model(g_knCT[k]);
        formatex(g_knT[k], 63, "models/f1cs_knife/%s_t.mdl", KNIVES[k]);
        precache_model(g_knT[k]);
    }
}

public plugin_init() {
    register_plugin("F1CS Viewmodel", "1.2", "F1CS");
    register_clcmd("web_knife", "cmd_knife");
    for (new i = 0; i < sizeof(WEAPON_CLASSES); i++)
        RegisterHam(Ham_Item_Deploy, WEAPON_CLASSES[i], "fw_deploy_post", 1);
}

public client_connect(id) { g_knife[id] = -1; }

bool:apply_knife(id) {
    new k = g_knife[id];
    if (k < 0) return false;
    if (cs_get_user_team(id) == CS_TEAM_CT) set_pev(id, pev_viewmodel2, g_knCT[k]);
    else set_pev(id, pev_viewmodel2, g_knT[k]);
    return true;
}

public cmd_knife(id) {
    new a[24]; read_argv(1, a, charsmax(a));
    g_knife[id] = -1;
    for (new k = 0; k < sizeof(KNIVES); k++) if (equal(a, KNIVES[k])) { g_knife[id] = k; break; }

    if (is_user_alive(id) && get_user_weapon(id) == CSW_KNIFE) {
        if (!apply_knife(id)) {
            set_pev(id, pev_viewmodel2, "models/v_knife.mdl");
        }
    }
    return PLUGIN_HANDLED;
}

public fw_deploy_post(weapon) {
    new id = pev(weapon, pev_owner);
    if (id < 1 || id > 32 || !is_user_alive(id)) return HAM_IGNORED;
    if (cs_get_weapon_id(weapon) == CSW_KNIFE && apply_knife(id)) return HAM_IGNORED;
    if (cs_get_user_team(id) != CS_TEAM_CT) return HAM_IGNORED;
    new vm = pev(id, pev_viewmodel);
    for (new i = 0; i < g_n; i++) {
        if (g_stockIdx[i] == vm) { set_pev(id, pev_viewmodel, g_ctIdx[i]); break; }
    }
    return HAM_IGNORED;
}
