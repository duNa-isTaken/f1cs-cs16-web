// Web admin panel backend: "web_admin <action> [uid|map|text]" (kick, ban, slay, slap, freeze, money, god,
// swap, glow, map, say, restart, noclip and server toggles). Bans are written per ACCOUNT. Only the main admin
// (cvar f1cs_main_admin) can target the main admin; other admins cannot kick/ban/slay each other.
// Writes data/players.json for the web panel (atomic).
// Part of F1CS (https://github.com/duNa-isTaken/f1cs-cs16-web), GPL-3.0-or-later.

#include <amxmodx>
#include <cstrike>
#include <fun>
#include <hamsandwich>
#include <fakemeta>

#pragma reqlib f1cs_auth
native f1cs_get_account(id, buf[], len);

bool:acct_of(id, buf[], len) { buf[0] = 0; return f1cs_get_account(id, buf, len) != 0; }
bool:is_main(id) { new a[32], m[32]; get_cvar_string("f1cs_main_admin", m, charsmax(m)); return m[0] && acct_of(id, a, charsmax(a)) && equali(a, m); }

#define ADMIN_ACCESS (ADMIN_KICK|ADMIN_BAN|ADMIN_SLAY|ADMIN_MENU|ADMIN_LEVEL_A)
new const PFILE[] = "addons/amxmodx/data/players.json";
new const PTMP[]  = "addons/amxmodx/data/players.json.tmp";
new const BANFILE[] = "addons/amxmodx/data/f1cs_bans.txt";

new bool:g_god[33], bool:g_frz[33], bool:g_glow[33], bool:g_noclip[33];
new bool:g_respawnMode, bool:g_speedMode, bool:g_bhop, bool:g_norecoil, bool:g_hsonly;
new bool:g_nospread;
new Float:g_svel[33][3];

new const NS_WEAPONS[][] = {
    "weapon_ak47","weapon_m4a1","weapon_aug","weapon_sg552","weapon_galil","weapon_famas",
    "weapon_m249","weapon_scout","weapon_awp","weapon_sg550","weapon_g3sg1",
    "weapon_deagle","weapon_usp","weapon_glock18","weapon_p228","weapon_fiveseven","weapon_elite",
    "weapon_mp5navy","weapon_tmp","weapon_mac10","weapon_ump45","weapon_p90",
    "weapon_m3","weapon_xm1014"
};

public plugin_init() {
    register_plugin("F1CS Admin", "5.6", "F1CS");
    register_clcmd("web_admin", "cmd_admin");
    register_event("DeathMsg", "ev_death", "a");
    register_event("TeamInfo", "ev_teaminfo", "a");
    register_forward(FM_PlayerPreThink, "fw_prethink");
    register_forward(FM_PlayerPostThink, "fw_postthink");
    RegisterHam(Ham_TraceAttack, "player", "fw_traceattack");
    for (new i = 0; i < sizeof(NS_WEAPONS); i++) {
        RegisterHam(Ham_Weapon_PrimaryAttack, NS_WEAPONS[i], "fw_shoot_pre",  0);
        RegisterHam(Ham_Weapon_PrimaryAttack, NS_WEAPONS[i], "fw_shoot_post", 1);
    }
    set_task(3.0, "write_players", 100, "", 0, "b");
}
public client_connect(id)     { g_god[id] = false; g_frz[id] = false; g_glow[id] = false; g_noclip[id] = false; }
public client_disconnected(id){ g_god[id] = false; g_frz[id] = false; g_glow[id] = false; g_noclip[id] = false; }

stock bool:is_adm(id) { return (get_user_flags(id) & ADMIN_ACCESS) != 0; }

find_by_uid(uid) {
    new pl[32], n; get_players(pl, n);
    for (new i = 0; i < n; i++) if (get_user_userid(pl[i]) == uid) return pl[i];
    return 0;
}
swap_one(t) {
    new CsTeams:tm = cs_get_user_team(t);
    if (tm == CS_TEAM_T) cs_set_user_team(t, CS_TEAM_CT, CS_CT_URBAN);
    else if (tm == CS_TEAM_CT) cs_set_user_team(t, CS_TEAM_T, CS_T_TERROR);
    else return;
    ExecuteHamB(Ham_CS_RoundRespawn, t);
}
give_loadout(t, bool:awp) {
    if (!is_user_alive(t)) return;
    strip_user_weapons(t);
    give_item(t, "weapon_knife");
    if (awp) { give_item(t, "weapon_awp"); cs_set_user_bpammo(t, CSW_AWP, 90); }
}

public ev_death() {
    if (!g_respawnMode) return;
    new victim = read_data(2);
    if (victim) set_task(2.0, "do_respawn", victim);
}
public do_respawn(id) {
    if (!is_user_connected(id) || is_user_alive(id)) return;
    new CsTeams:tm = cs_get_user_team(id);
    if (tm == CS_TEAM_T || tm == CS_TEAM_CT) ExecuteHamB(Ham_CS_RoundRespawn, id);
}

public client_command(id) {
    new c[32]; read_argv(0, c, charsmax(c));
    if (!equali(c, "amx_", 4) && !equali(c, "rcon", 4)) return PLUGIN_CONTINUE;
    new nn[32], ra[160]; get_user_name(id, nn, charsmax(nn)); read_args(ra, charsmax(ra));
    if (equali(c, "rcon", 4)) { log_to_file("f1cs_admin.log", "CONSOLE rcon attempt: %s (command hidden)", nn); return PLUGIN_CONTINUE; }
    log_to_file("f1cs_admin.log", "CONSOLE %s %s: %s %s", is_adm(id) ? "ADMIN" : "UNAUTHORIZED", nn, c, ra);
    // IP/SteamID bans would ban EVERY web player (they all reach the server through the same proxy address)
    if (equali(c, "amx_ban") || equali(c, "amx_banip") || equali(c, "amx_addban") || equali(c, "amx_banmenu") || equali(c, "amx_voteban")) {
        client_print(id, print_console, "[F1CS] IP/ID bans are disabled on web servers - use the web admin panel (account ban).");
        return PLUGIN_HANDLED;
    }
    return PLUGIN_CONTINUE;
}

public cmd_admin(id) {
    if (!is_adm(id)) {
        new nn[32], ra[96]; get_user_name(id, nn, charsmax(nn)); read_args(ra, charsmax(ra));
        log_to_file("f1cs_admin.log", "UNAUTHORIZED ATTEMPT: %s -> web_admin %s", nn, ra);
        client_print(id, print_chat, "[F1CS] You do not have permission."); return PLUGIN_HANDLED;
    }
    new action[16], arg[32];
    read_argv(1, action, charsmax(action));
    read_argv(2, arg, charsmax(arg));
    new an[32]; get_user_name(id, an, charsmax(an));
    {
        new ra[160]; read_args(ra, charsmax(ra));
        new tgt[40]; tgt[0] = 0;
        new tu = find_by_uid(str_to_num(arg));
        if (arg[0] && tu) { new tn0[32]; get_user_name(tu, tn0, charsmax(tn0)); formatex(tgt, charsmax(tgt), " (target: %s)", tn0); }
        log_to_file("f1cs_admin.log", "ADMIN %s: web_admin %s%s", an, ra, tgt);
    }
    new pl[32], n, i;

    if (equal(action, "map")) {
        if (is_map_valid(arg)) { announce("[F1CS] Changing map: %s (%s)", arg, an); server_cmd("changelevel %s", arg); }
        else client_print(id, print_chat, "[F1CS] Invalid map: %s", arg);
        return PLUGIN_HANDLED;
    }
    if (equal(action, "say")) {
        new full[192]; read_args(full, charsmax(full));
        i = 0; while (full[i] && full[i] != ' ') i++;
        while (full[i] == ' ') i++;
        new msg[192]; copy(msg, charsmax(msg), full[i]);
        if (msg[0]) {
            set_hudmessage(255, 170, 40, -1.0, 0.22, 0, 6.0, 7.0, 0.4, 0.4, -1);
            show_hudmessage(0, "%s", msg);
            announce("[ANNOUNCEMENT | %s] %s", an, msg);
        }
        return PLUGIN_HANDLED;
    }
    if (equal(action, "restart")) { server_cmd("sv_restartround 1"); server_exec(); announce("[F1CS] Round restarted (%s).", an); return PLUGIN_HANDLED; }
    if (equal(action, "noclip")) {
        if (!is_user_alive(id)) { client_print(id, print_chat, "[F1CS] You must be alive for noclip."); return PLUGIN_HANDLED; }
        g_noclip[id] = !g_noclip[id];
        set_pev(id, pev_movetype, g_noclip[id] ? MOVETYPE_NOCLIP : MOVETYPE_WALK);
        client_print(id, print_chat, "[F1CS] Noclip %s.", g_noclip[id] ? "ON" : "OFF");
        return PLUGIN_HANDLED;
    }
    if (equal(action, "ff")) {
        new v = get_cvar_num("mp_friendlyfire") ? 0 : 1; set_cvar_num("mp_friendlyfire", v);
        announce("[F1CS] Friendly fire %s (%s).", v ? "ON" : "OFF", an); write_players(); return PLUGIN_HANDLED;
    }
    if (equal(action, "grav")) {
        new g = get_cvar_num("sv_gravity");
        if (g >= 700) { set_cvar_num("sv_gravity", 280); announce("[F1CS] Low gravity ON (%s).", an); }
        else { set_cvar_num("sv_gravity", 800); announce("[F1CS] Gravity normal (%s).", an); }
        write_players(); return PLUGIN_HANDLED;
    }
    if (equal(action, "respawn")) {
        g_respawnMode = !g_respawnMode;
        announce("[F1CS] Respawn mode %s (%s).", g_respawnMode ? "ON" : "OFF", an); write_players(); return PLUGIN_HANDLED;
    }
    if (equal(action, "swapall")) {
        get_players(pl, n); for (i = 0; i < n; i++) swap_one(pl[i]);
        announce("[F1CS] Teams swapped (%s).", an); return PLUGIN_HANDLED;
    }
    if (equal(action, "slayall")) {
        get_players(pl, n, "a"); for (i = 0; i < n; i++) user_kill(pl[i]);
        announce("[F1CS] Everyone was slain (%s).", an); return PLUGIN_HANDLED;
    }
    if (equal(action, "awpround")) {
        get_players(pl, n, "a"); for (i = 0; i < n; i++) give_loadout(pl[i], true);
        set_hudmessage(80, 180, 255, -1.0, 0.25, 0, 3.0, 4.0, 0.3, 0.3, -1); show_hudmessage(0, "AWP ROUND!");
        announce("[F1CS] AWP round! (%s)", an); return PLUGIN_HANDLED;
    }
    if (equal(action, "kniferound")) {
        get_players(pl, n, "a"); for (i = 0; i < n; i++) give_loadout(pl[i], false);
        set_hudmessage(255, 90, 90, -1.0, 0.25, 0, 3.0, 4.0, 0.3, 0.3, -1); show_hudmessage(0, "KNIFE ROUND!");
        announce("[F1CS] Knife round! (%s)", an); return PLUGIN_HANDLED;
    }
    if (equal(action, "speed")) {
        g_speedMode = !g_speedMode;
        if (!g_speedMode) { get_players(pl, n); for (i = 0; i < n; i++) set_user_maxspeed(pl[i], -1.0); }
        announce("[F1CS] Speed mode %s (%s).", g_speedMode ? "ON" : "OFF", an); write_players(); return PLUGIN_HANDLED;
    }
    if (equal(action, "bhop")) {
        g_bhop = !g_bhop;

        set_cvar_num("sv_airaccelerate", (g_bhop || get_cvar_num("f1cs_mode") == 3) ? 100 : 10);
        announce("[F1CS] Bhop %s (%s).", g_bhop ? "ON" : "OFF", an); write_players(); return PLUGIN_HANDLED;
    }
    if (equal(action, "norecoil")) {
        g_norecoil = !g_norecoil;
        announce("[F1CS] No-recoil %s (%s).", g_norecoil ? "ON" : "OFF", an); write_players(); return PLUGIN_HANDLED;
    }
    if (equal(action, "nospread")) {
        g_nospread = !g_nospread;
        announce("[F1CS] No-spread %s (%s).", g_nospread ? "ON" : "OFF", an); write_players(); return PLUGIN_HANDLED;
    }
    if (equal(action, "hsonly")) {
        g_hsonly = !g_hsonly;
        set_hudmessage(255, 200, 60, -1.0, 0.25, 0, 3.0, 4.0, 0.3, 0.3, -1);
        show_hudmessage(0, g_hsonly ? "HEADSHOTS ONLY!" : "Normal damage");
        announce("[F1CS] Headshots-only %s (%s).", g_hsonly ? "ON" : "OFF", an); write_players(); return PLUGIN_HANDLED;
    }

    new uid = str_to_num(arg), t = find_by_uid(uid);
    if (!t) { client_print(id, print_chat, "[F1CS] Player not found."); return PLUGIN_HANDLED; }
    new tn[32]; get_user_name(t, tn, charsmax(tn));

    if (t != id && !is_main(id)) {
        if (is_main(t)) {
            log_to_file("f1cs_admin.log", "DENIED: %s -> web_admin %s (target is the main admin)", an, action);
            client_print(id, print_chat, "[F1CS] You cannot target the main admin."); return PLUGIN_HANDLED;
        }
        if (is_adm(t) && (equal(action, "kick") || equal(action, "ban") || equal(action, "slay") || equal(action, "slap") || equal(action, "freeze"))) {
            log_to_file("f1cs_admin.log", "DENIED: %s -> web_admin %s %s (target is an admin)", an, action, tn);
            client_print(id, print_chat, "[F1CS] You cannot do this to another admin."); return PLUGIN_HANDLED;
        }
    }

    if (equal(action, "kick")) {
        announce("[F1CS] %s was kicked (admin: %s)", tn, an); server_cmd("kick #%d", uid);
    } else if (equal(action, "slay")) {
        if (is_user_alive(t)) user_kill(t); announce("[F1CS] %s was slain (admin: %s)", tn, an);
    } else if (equal(action, "slap")) {
        if (is_user_alive(t)) user_slap(t, 5); announce("[F1CS] %s was slapped (admin: %s)", tn, an);
    } else if (equal(action, "ban")) {

        new ac[32];
        if (acct_of(t, ac, charsmax(ac))) {
            announce("[F1CS] %s was banned for 30 min (admin: %s)", ac, an);
            new bf = fopen(BANFILE, "at");
            if (bf) { new bl[80]; formatex(bl, charsmax(bl), "^"%s^" %d^n", ac, get_systime() + 1800); fputs(bf, bl); fclose(bf); }
            server_cmd("kick #%d ^"You are banned for 30 minutes^"", uid);
        } else {
            announce("[F1CS] %s was kicked - account not verified, no ban written (admin: %s)", tn, an);
            server_cmd("kick #%d", uid);
        }
    } else if (equal(action, "freeze")) {
        g_frz[t] = !g_frz[t];
        if (g_frz[t]) set_pev(t, pev_flags, pev(t, pev_flags) | FL_FROZEN);
        else set_pev(t, pev_flags, pev(t, pev_flags) & ~FL_FROZEN);
        announce("[F1CS] %s %s (admin: %s)", tn, g_frz[t] ? "frozen" : "unfrozen", an);
    } else if (equal(action, "money")) {
        new mo = cs_get_user_money(t) + 16000; if (mo > 16000) mo = 16000; cs_set_user_money(t, mo);
        announce("[F1CS] %s got money (admin: %s)", tn, an);
    } else if (equal(action, "god")) {
        g_god[t] = !g_god[t]; set_user_godmode(t, g_god[t] ? 1 : 0);
        announce("[F1CS] %s god mode %s (admin: %s)", tn, g_god[t] ? "ON" : "OFF", an);
    } else if (equal(action, "swap")) {
        swap_one(t); announce("[F1CS] %s changed team (admin: %s)", tn, an);
    } else if (equal(action, "glow")) {
        g_glow[t] = !g_glow[t];
        if (g_glow[t]) set_user_rendering(t, kRenderFxGlowShell, random_num(60,255), random_num(60,255), random_num(60,255), kRenderNormal, 20);
        else set_user_rendering(t, kRenderFxNone, 0, 0, 0, kRenderNormal, 0);
        announce("[F1CS] %s glow %s (admin: %s)", tn, g_glow[t] ? "ON" : "OFF", an);
    }
    server_exec();
    write_players();
    return PLUGIN_HANDLED;
}

public fw_prethink(id) {
    if (!is_user_alive(id)) return FMRES_IGNORED;
    if (g_bhop) {

        set_pev(id, pev_fuser2, 0.0);
        if (pev(id, pev_button) & IN_JUMP) {
            new flags = pev(id, pev_flags);
            if ((flags & FL_ONGROUND) && pev(id, pev_waterlevel) < 2)
                set_pev(id, pev_oldbuttons, pev(id, pev_oldbuttons) & ~IN_JUMP);
        }
        if (g_speedMode) set_user_maxspeed(id, 600.0);
    } else if (g_speedMode) {
        set_user_maxspeed(id, 600.0);
    }
    return FMRES_IGNORED;
}
public fw_postthink(id) {
    if (g_bhop && is_user_alive(id)) set_pev(id, pev_fuser2, 0.0);
    if (!g_norecoil || !is_user_alive(id)) return FMRES_IGNORED;
    static Float:z[3]; z[0] = 0.0; z[1] = 0.0; z[2] = 0.0;
    set_pev(id, pev_punchangle, z);
    return FMRES_IGNORED;
}

public fw_shoot_pre(weapon) {
    if (!g_nospread) return HAM_IGNORED;
    new id = pev(weapon, pev_owner);
    if (id < 1 || id > 32 || !is_user_alive(id)) return HAM_IGNORED;
    pev(id, pev_velocity, g_svel[id]);
    static Float:z[3]; z[0] = 0.0; z[1] = 0.0; z[2] = 0.0;
    set_pev(id, pev_velocity, z);
    return HAM_IGNORED;
}
public fw_shoot_post(weapon) {
    if (!g_nospread) return HAM_IGNORED;
    new id = pev(weapon, pev_owner);
    if (id < 1 || id > 32 || !is_user_connected(id)) return HAM_IGNORED;
    set_pev(id, pev_velocity, g_svel[id]);
    return HAM_IGNORED;
}
public fw_traceattack(victim, attacker, Float:damage, Float:dir[3], tr, dmgbits) {
    if (!g_hsonly) return HAM_IGNORED;
    if (victim < 1 || victim > 32) return HAM_IGNORED;
    if (get_tr2(tr, TR_iHitgroup) != HIT_HEAD) return HAM_SUPERCEDE;
    return HAM_IGNORED;
}

jsesc(const in[], out[], len) {
    new j = 0;
    for (new i = 0; in[i] && j < len - 1; i++) {
        new c = in[i];
        if (c == 34 || c == 92) c = 39;
        else if (c < 32) c = 32;
        out[j++] = c;
    }
    out[j] = 0;
}

public ev_teaminfo() { remove_task(101); set_task(0.3, "write_players", 101); }

public write_players() {
    new fp = fopen(PTMP, "wt");
    if (!fp) return;
    fputs(fp, "{^"players^":[");
    new pl[32], n; get_players(pl, n);
    for (new i = 0; i < n; i++) {
        new pid = pl[i], raw[32], nm[48], team[6];
        get_user_name(pid, raw, charsmax(raw));
        jsesc(raw, nm, charsmax(nm));
        new CsTeams:tm = cs_get_user_team(pid);
        if (tm == CS_TEAM_T) copy(team, charsmax(team), "T");
        else if (tm == CS_TEAM_CT) copy(team, charsmax(team), "CT");
        else copy(team, charsmax(team), "SPEC");
        new line[192];
        formatex(line, charsmax(line), "%s{^"uid^":%d,^"name^":^"%s^",^"team^":^"%s^",^"admin^":%d,^"alive^":%d,^"bot^":%d}",
                 i ? "," : "", get_user_userid(pid), nm, team, is_adm(pid) ? 1 : 0, is_user_alive(pid) ? 1 : 0, is_user_bot(pid) ? 1 : 0);
        fputs(fp, line);
    }
    fputs(fp, "]");
    new mdz[512];
    formatex(mdz, charsmax(mdz), ",^"modes^":{^"speed^":%d,^"bhop^":%d,^"respawn^":%d,^"ff^":%d,^"grav^":%d,^"norecoil^":%d,^"nospread^":%d,^"hsonly^":%d},^"bots^":{^"on^":%d,^"fill^":%d,^"t^":%d,^"ct^":%d,^"dt^":%d,^"dct^":%d,^"nt^":%d,^"nct^":%d}}",
             g_speedMode ? 1 : 0, g_bhop ? 1 : 0, g_respawnMode ? 1 : 0,
             get_cvar_num("mp_friendlyfire") ? 1 : 0, (get_cvar_num("sv_gravity") < 700) ? 1 : 0,
             g_norecoil ? 1 : 0, g_nospread ? 1 : 0, g_hsonly ? 1 : 0,
             get_cvar_pointer("yb_quota") ? 1 : 0, get_cvar_num("f1cs_bot_fill"), get_cvar_num("f1cs_bot_t"), get_cvar_num("f1cs_bot_ct"),
             get_cvar_num("f1cs_bot_dt"), get_cvar_num("f1cs_bot_dct"), get_cvar_num("f1cs_bot_nt"), get_cvar_num("f1cs_bot_nct"));
    fputs(fp, mdz);
    fclose(fp);
    rename_file(PTMP, PFILE, 1);
}

#define ADMLOG "f1cs_admin.log"

stock announce(const fmt[], any:...) {
    new msg[192]; vformat(msg, charsmax(msg), fmt, 2);
    client_print(0, print_chat, "%s", msg);
    log_to_file(ADMLOG, "%s", msg);
}
