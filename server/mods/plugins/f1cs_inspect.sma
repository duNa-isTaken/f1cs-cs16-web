// Weapon inspect ("inspect" command, bound to F). Based on hellmonja's CS:GO Inspect Weapon; sequence
// numbers match the "CS 1.6 Weapons | CS:GO Animations" pack.
// Part of F1CS (https://github.com/duNa-isTaken/f1cs-cs16-web), GPL-3.0-or-later.

#include <amxmodx>
#include <cstrike>
#include <fakemeta>
#include <hamsandwich>

const XoWeapon = 4;
const XoPlayer = 5;
const m_pPlayer = 41;
const m_flNextPrimaryAttack = 46;
const m_flTimeWeaponIdle = 48;
const m_fInSpecialReload = 55;
const m_flNextAttack = 83;
const m_pActiveItem = 373;

new const wpns_without_inspect = (1 << CSW_C4) | (1 << CSW_HEGRENADE) | (1 << CSW_FLASHBANG) | (1 << CSW_SMOKEGRENADE);
new const wpns_scoped = (1 << CSW_AUG) | (1 << CSW_AWP) | (1 << CSW_G3SG1) | (1 << CSW_SCOUT) | (1 << CSW_SG550) | (1 << CSW_SG552);

new const inspect_anim[] = {
    0, 7, 0, 5, 0, 7, 0, 6, 6, 0, 16, 6, 6, 5, 6, 6, 16, 13, 6, 6, 5, 7, 14, 6, 5, 0, 6, 6, 6, 8, 6
};

new const Float:idle_calltime[] = {
    0.0, 6.5, 0.0, 5.0, 0.0, 4.6, 0.0, 5.3, 4.4, 0.0, 4.6, 6.5, 6.9, 5.3, 4.6, 4.4, 6.5, 6.5, 5.0, 7.7, 6.9, 5.6, 5.3, 7.4, 4.4, 0.0, 5.7, 4.4, 4.6, 6.2, 5.4
};

public plugin_init() {
    register_plugin("F1CS Inspect", "1.0", "hellmonja/F1CS");
    new const prim[][] = { "weapon_p228","weapon_scout","weapon_xm1014","weapon_mac10","weapon_aug","weapon_elite",
        "weapon_fiveseven","weapon_ump45","weapon_sg550","weapon_galil","weapon_famas","weapon_usp","weapon_glock18",
        "weapon_awp","weapon_mp5navy","weapon_m249","weapon_m3","weapon_m4a1","weapon_tmp","weapon_g3sg1",
        "weapon_deagle","weapon_sg552","weapon_ak47","weapon_knife","weapon_p90" };
    for (new i = 0; i < sizeof(prim); i++) RegisterHam(Ham_Weapon_PrimaryAttack, prim[i], "fw_primary", true);
    new const scoped[][] = { "weapon_aug","weapon_awp","weapon_g3sg1","weapon_scout","weapon_sg550","weapon_sg552" };
    for (new i = 0; i < sizeof(scoped); i++) RegisterHam(Ham_Weapon_SecondaryAttack, scoped[i], "fw_secondary");
    register_clcmd("cl_inspect", "cmd_inspect");
    register_clcmd("inspect", "cmd_inspect");
}

public fw_primary(weapon) {
    new id = get_pdata_cbase(weapon, m_pPlayer, XoWeapon);
    if (!is_user_alive(id)) return;
    switch (get_user_weapon(id)) {
        case CSW_AWP, CSW_SCOUT, CSW_M3: set_pdata_float(weapon, m_flTimeWeaponIdle, 1.5, XoWeapon);
        case CSW_KNIFE: set_pdata_float(weapon, m_flTimeWeaponIdle, 2.0, XoWeapon);
        default: set_pdata_float(weapon, m_flTimeWeaponIdle, 0.5, XoWeapon);
    }
}

public fw_secondary(weapon) {
    new id = get_pdata_cbase(weapon, m_pPlayer, XoWeapon);
    if ((wpns_scoped & (1 << get_user_weapon(id))) && cs_get_user_zoom(id) <= 1) play_anim(id, 0);
}

knife_inspect(id, &Float:t) {
    new vm[64]; pev(id, pev_viewmodel2, vm, charsmax(vm));
    if (containi(vm, "f1cs_knife/") == -1) {
        if (random_num(0, 1)) { t = 6.2; return 8; }
        t = 3.9; return 9;
    }
    if (containi(vm, "butterfly") != -1) {
        new a = random_num(8, 10);
        t = (a == 8) ? 4.9 : ((a == 9) ? 4.7 : 4.3);
        return a;
    }
    if (containi(vm, "flutterby") != -1)  { t = 5.9; return 8; }
    if (containi(vm, "minds_eye") != -1)  { t = 9.1; return 8; }
    if (containi(vm, "oni_katana") != -1) { t = 7.6; return 8; }
    if (containi(vm, "yoru_comb") != -1)  { t = 5.6; return 8; }
    return 0;
}

public cmd_inspect(id) {
    if (!is_user_alive(id)) return PLUGIN_HANDLED;
    if (cs_get_user_zoom(id) > 1 || cs_get_user_shield(id)) return PLUGIN_HANDLED;
    new wpn = get_user_weapon(id);
    if (wpn <= 0 || wpn >= sizeof(inspect_anim) || (wpns_without_inspect & (1 << wpn))) return PLUGIN_HANDLED;
    new weapon = get_pdata_cbase(id, m_pActiveItem);
    if (weapon <= 0) return PLUGIN_HANDLED;
    if (get_pdata_float(id, m_flNextAttack, XoPlayer) > 0.0 || get_pdata_float(weapon, m_flNextPrimaryAttack, XoWeapon) > 0.0)
        return PLUGIN_HANDLED;
    if (get_pdata_int(weapon, m_fInSpecialReload, XoWeapon)) return PLUGIN_HANDLED;

    new anim = inspect_anim[wpn];
    new Float:t = idle_calltime[wpn];
    switch (wpn) {
        case CSW_USP:  if (!cs_get_weapon_silen(weapon)) anim = 17;
        case CSW_M4A1: if (!cs_get_weapon_silen(weapon)) anim = 15;
        case CSW_DEAGLE: { if (random_num(0, 1)) { anim = 7; t = 8.5; } else { anim = 6; t = 5.7; } }
        case CSW_KNIFE: anim = knife_inspect(id, t);
    }
    if (!anim) return PLUGIN_HANDLED;
    new cur = pev(id, pev_weaponanim);
    if (cur == anim) return PLUGIN_HANDLED;
    if (wpn == CSW_KNIFE && cur >= 8 && cur <= 10) return PLUGIN_HANDLED;
    play_anim(id, anim);
    set_pdata_float(weapon, m_flTimeWeaponIdle, t, XoWeapon);
    return PLUGIN_HANDLED;
}

play_anim(id, anim) {
    set_pev(id, pev_weaponanim, anim);
    message_begin(MSG_ONE_UNRELIABLE, SVC_WEAPONANIM, {0, 0, 0}, id);
    write_byte(anim);
    write_byte(pev(id, pev_body));
    message_end();
}
