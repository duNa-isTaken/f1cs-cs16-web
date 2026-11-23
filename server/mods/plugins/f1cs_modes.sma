// Game modes (cvar f1cs_mode): 0 normal, 1 deathmatch, 2 GunGame (Avalanche GunGame plugin, toggled with
// amx_gungame), 3 surf (auto on surf_ maps), 4 deathrun (auto on deathrun_/dr_ maps), 5 CSDM (random weapons and
// random spawns from configs/csdm/<map>.spawns.cfg). Modes 1/3/5 never end the round: deaths are faked and the
// player respawns instantly (forward f1cs_fake_death for other plugins). State: data/mode.json.
// Part of F1CS (https://github.com/duNa-isTaken/f1cs-cs16-web), GPL-3.0-or-later.

#include <amxmodx>
#include <cstrike>
#include <fun>
#include <fakemeta>
#include <hamsandwich>
#include <csx>
#include <amxmisc>

#define TASK_RESP  8100
#define TASK_EQUIP 8200
#define TASK_PROT  8300
#define TASK_NADE  8400
#define ADMIN_ACCESS (ADMIN_KICK|ADMIN_BAN|ADMIN_SLAY|ADMIN_MENU|ADMIN_LEVEL_A)

new const MFILE[] = "addons/amxmodx/data/mode.json";
new const MTMP[]  = "addons/amxmodx/data/mode.json.tmp";

new const RND_PRIM[][] = { "ak47","m4a1","awp","famas","galil","aug","sg552","mp5navy","p90","ump45","tmp","mac10","m3","xm1014","scout","m249","g3sg1","sg550" };
new const RND_SEC[][]  = { "deagle","usp","glock18","p228","fiveseven","elite" };
#define MAX_SPAWNS 128
new Float:g_sp[MAX_SPAWNS][6], g_nsp;

new const DM_PRIM[][] = { "ak47","m4a1","awp","famas","galil","aug","sg552","mp5navy","p90","ump45","m3","xm1014","scout","m249" };
new const DM_SEC[][]  = { "deagle","usp","glock18","p228","fiveseven","elite" };

new g_cvMode, g_cvRtNormal, g_cvDebug;
new g_prim[33][16], g_sec[33][16];
new bool:g_dirty;
new g_hitgrp[33];
new g_infl[33];
new Float:g_dmgAt[33];
new bool:g_inFake[33];
new g_fwFake, g_msgDeath, g_msgScore, g_msgFade;

public plugin_init() {
    register_plugin("F1CS Modes", "3.0", "F1CS");
    g_cvMode = register_cvar("f1cs_mode", "0");
    g_cvRtNormal = register_cvar("f1cs_rt_normal", "0");
    register_clcmd("web_mode", "cmd_mode");
    register_clcmd("web_dmgun", "cmd_dmgun");
    register_clcmd("drop", "cmd_drop");

    g_cvDebug = register_cvar("f1cs_debug", "0");
    register_cvar("f1cs_mapforced", "0");
    register_clcmd("web_dbgbreak", "cmd_dbgbreak");
    register_clcmd("web_dbgfront", "cmd_dbgfront");
    register_clcmd("web_dbgpos", "cmd_dbgpos");
    register_clcmd("web_dbgnet", "cmd_dbgnet");
    register_forward(FM_StartFrame, "fw_startframe");
    set_task(5.0, "glass_sweep", 8998, _, _, "b");
    register_clcmd("web_dbgkill", "cmd_dbgkill");
    register_clcmd("web_dbginfo", "cmd_dbginfo");
    register_clcmd("web_dbgtp", "cmd_dbgtp");
    register_event("DeathMsg", "ev_death", "a");
    RegisterHam(Ham_Spawn, "player", "fw_spawn", 1);
    RegisterHam(Ham_Killed, "player", "fw_killed_pre", 0);
    RegisterHam(Ham_TraceAttack, "player", "fw_trace_pre", 0);
    RegisterHam(Ham_TakeDamage, "player", "fw_takedmg_pre", 0);
    RegisterHam(Ham_Touch, "armoury_entity", "fw_pickup", 0);
    RegisterHam(Ham_Touch, "weaponbox", "fw_pickup", 0);
    set_task(0.15, "speedo", 8999, _, _, "b");
    g_fwFake = CreateMultiForward("f1cs_fake_death", ET_IGNORE, FP_CELL, FP_CELL, FP_CELL, FP_CELL, FP_CELL);
    g_msgDeath = get_user_msgid("DeathMsg");
    g_msgScore = get_user_msgid("ScoreInfo");
    g_msgFade  = get_user_msgid("ScreenFade");
    set_task(2.0, "flush_state", _, _, _, "b");
    g_dirty = true;
}

public plugin_cfg() {

    new want = map_mode();
    if (want >= 0) { if (mode() != want) set_mode_value(want); set_cvar_num("f1cs_mapforced", 1); }
    else if (get_cvar_num("f1cs_mapforced") || mode() == 3 || mode() == 4) { set_mode_value(0); set_cvar_num("f1cs_mapforced", 0); }
    apply_cvars();
    load_spawns();
    set_task(3.0, "apply_cvars_t");
}
public apply_cvars_t() { apply_cvars(); sync_gungame(); }

sync_gungame() {
    if (!get_cvar_pointer("gg_enabled")) return;
    new want = (mode() == 2) ? 1 : 0;
    if (get_cvar_num("gg_enabled") != want) server_cmd("amx_gungame %d", want);
}

load_spawns() {
    g_nsp = 0;
    new map[32], cfg[64], path[128]; get_mapname(map, charsmax(map)); get_configsdir(cfg, charsmax(cfg));
    formatex(path, charsmax(path), "%s/csdm/%s.spawns.cfg", cfg, map);
    new fp = fopen(path, "rt");
    if (fp) {
        new line[160], a[10][12];
        while (!feof(fp) && g_nsp < MAX_SPAWNS) {
            fgets(fp, line, charsmax(line)); trim(line);
            if (!line[0] || line[0] == 47 || line[0] == 59) continue;
            if (parse(line, a[0], 11, a[1], 11, a[2], 11, a[3], 11, a[4], 11, a[5], 11, a[6], 11, a[7], 11, a[8], 11, a[9], 11) < 6) continue;
            for (new k = 0; k < 6; k++) g_sp[g_nsp][k] = str_to_float(a[k]);
            g_nsp++;
        }
        fclose(fp);
    }
    if (g_nsp) return;

    new const CLS[][] = { "info_player_start", "info_player_deathmatch" };
    for (new c = 0; c < 2; c++) {
        new e = -1;
        while ((e = engfunc(EngFunc_FindEntityByString, e, "classname", CLS[c])) > 0 && g_nsp < MAX_SPAWNS) {
            new Float:o[3], Float:an[3]; pev(e, pev_origin, o); pev(e, pev_angles, an);
            g_sp[g_nsp][0] = o[0]; g_sp[g_nsp][1] = o[1]; g_sp[g_nsp][2] = o[2];
            g_sp[g_nsp][3] = an[0]; g_sp[g_nsp][4] = an[1]; g_sp[g_nsp][5] = an[2];
            g_nsp++;
        }
    }
}

map_mode() {
    new map[32]; get_mapname(map, charsmax(map));
    if (containi(map, "surf_") == 0) return 3;
    if (containi(map, "deathrun_") == 0 || containi(map, "dr_") == 0) return 4;
    if (containi(map, "glassfloor") == 0) return 1;
    return -1;
}

bool:resp_mode() { new m = mode(); return (m == 1 || m == 3 || m == 5); }

mode() { return get_pcvar_num(g_cvMode); }

set_mode_value(m) {
    if (mode() == 0 && m != 0) set_pcvar_float(g_cvRtNormal, get_cvar_float("mp_roundtime"));
    if (mode() != 0 && m == 0 && get_pcvar_float(g_cvRtNormal) > 0.0) set_cvar_float("mp_roundtime", get_pcvar_float(g_cvRtNormal));
    set_pcvar_num(g_cvMode, m);
}

apply_cvars() {
    if (mode() == 4) set_cvar_float("mp_roundtime", 5.0);
    else if (mode() != 0) set_cvar_float("mp_roundtime", 9.0);
    set_cvar_num("mp_friendlyfire", (mode() == 4) ? 0 : 1);
    set_cvar_num("mp_autoteambalance", (mode() == 4) ? 0 : 1);
    set_cvar_num("mp_limitteams", (mode() == 4) ? 0 : 2);
    set_cvar_num("sv_airaccelerate", (mode() == 3) ? 100 : 10);
    set_cvar_num("sv_maxvelocity", (mode() == 3) ? 3500 : 2000);
    set_cvar_float("mp_buytime", (mode() == 3) ? 9999.0 : 1.5);
    if (mode() == 3) buy_anywhere();
}

public client_connect(id) { g_prim[id][0] = 0; g_sec[id][0] = 0; g_inFake[id] = false; g_dirty = true; }
public client_disconnected(id) {
    remove_task(id + TASK_RESP); remove_task(id + TASK_EQUIP); remove_task(id + TASK_PROT); remove_task(id + TASK_NADE);
    g_dirty = true;
}

public cmd_mode(id) {
    if (!(get_user_flags(id) & ADMIN_ACCESS)) { client_print(id, print_chat, "[F1CS] You do not have permission."); return PLUGIN_HANDLED; }
    new a[16]; read_argv(1, a, charsmax(a));
    new m = 0;
    if (equal(a, "dm")) m = 1; else if (equal(a, "gg")) m = 2; else if (equal(a, "surf")) m = 3; else if (equal(a, "csdm")) m = 5;
    if (m == 3) { client_print(id, print_chat, "[F1CS] For surf, open a surf map (admin panel > Surf)."); return PLUGIN_HANDLED; }
    if (map_mode() >= 0) { client_print(id, print_chat, "[F1CS] This map is tied to a special mode (surf/deathrun) - open a normal map first."); return PLUGIN_HANDLED; }
    set_mode_value(m);
    set_cvar_num("f1cs_mapforced", 0);
    new bool:ggChange = get_cvar_pointer("gg_enabled") && (get_cvar_num("gg_enabled") != ((m == 2) ? 1 : 0));
    apply_cvars();
    new an[32]; get_user_name(id, an, charsmax(an));
    new const NAMES[][] = { "NORMAL", "DEATHMATCH", "GUNGAME", "SURF", "DEATHRUN", "CSDM (RANDOM WEAPONS)" };
    set_hudmessage(255, 160, 40, -1.0, 0.22, 0, 1.0, 5.0, 0.3, 0.3, -1);
    show_hudmessage(0, "MODE: %s", NAMES[m]);
    client_print(0, print_chat, "[F1CS] Game mode: %s (%s).", NAMES[m], an);
    if (ggChange) sync_gungame();
    else server_cmd("sv_restartround 2");
    g_dirty = true;
    return PLUGIN_HANDLED;
}

bool:in_list(const w[], const list[][], n) {
    for (new i = 0; i < n; i++) if (equal(w, list[i])) return true;
    return false;
}
public cmd_dmgun(id) {
    new p[16], s[16];
    read_argv(1, p, charsmax(p)); read_argv(2, s, charsmax(s));
    if (in_list(p, DM_PRIM, sizeof(DM_PRIM))) copy(g_prim[id], 15, p);
    if (in_list(s, DM_SEC, sizeof(DM_SEC))) copy(g_sec[id], 15, s);
    if (mode() == 1 && is_user_alive(id)) set_task(0.1, "equip", id + TASK_EQUIP);
    return PLUGIN_HANDLED;
}
public cmd_drop(id) { return PLUGIN_CONTINUE; }
public fw_pickup(ent, id) { return HAM_IGNORED; }

buy_anywhere() {
    if (engfunc(EngFunc_FindEntityByString, -1, "targetname", "f1cs_buyall") > 0) return;
    new e = engfunc(EngFunc_CreateNamedEntity, engfunc(EngFunc_AllocString, "func_buyzone"));
    if (!e) return;
    set_pev(e, pev_targetname, "f1cs_buyall");
    dllfunc(DLLFunc_Spawn, e);
    set_pev(e, pev_solid, SOLID_TRIGGER);
    set_pev(e, pev_movetype, MOVETYPE_NONE);
    engfunc(EngFunc_SetSize, e, Float:{-8192.0, -8192.0, -8192.0}, Float:{8192.0, 8192.0, 8192.0});
    engfunc(EngFunc_SetOrigin, e, Float:{0.0, 0.0, 0.0});
    set_pev(e, pev_effects, pev(e, pev_effects) | EF_NODRAW);
}

public speedo() {
    if (mode() != 3) return;
    new pl[32], n; get_players(pl, n, "a");
    for (new i = 0; i < n; i++) {
        new id = pl[i], Float:v[3]; pev(id, pev_velocity, v);
        new sp = floatround(floatsqroot(v[0] * v[0] + v[1] * v[1]));
        if (sp >= 1500) set_hudmessage(255, 80, 60, -1.0, 0.72, 0, 0.0, 0.3, 0.0, 0.0, 3);
        else if (sp >= 800) set_hudmessage(255, 200, 60, -1.0, 0.72, 0, 0.0, 0.3, 0.0, 0.0, 3);
        else set_hudmessage(120, 220, 255, -1.0, 0.72, 0, 0.0, 0.3, 0.0, 0.0, 3);
        show_hudmessage(id, "%d u/s", sp);
        if (cs_get_user_money(id) < 16000) cs_set_user_money(id, 16000, 0);
    }
}

public fw_spawn(id) {
    if (!is_user_alive(id)) return HAM_IGNORED;
    g_hitgrp[id] = 0; g_infl[id] = 0;
    if (!resp_mode()) return HAM_IGNORED;
    if (mode() == 5) rand_spawn(id);
    if (mode() != 3) set_task(0.2, "equip", id + TASK_EQUIP);
    set_user_godmode(id, 1);
    set_user_rendering(id, kRenderFxGlowShell, 80, 160, 255, kRenderNormal, 12);
    remove_task(id + TASK_PROT);
    set_task(2.0, "unprotect", id + TASK_PROT);
    return HAM_IGNORED;
}

rand_spawn(id) {
    if (!g_nsp) return;
    new best = -1;
    for (new t = 0; t < 12; t++) {
        new k = random(g_nsp), bool:ok = true;
        for (new o = 1; o <= 32 && ok; o++) {
            if (o == id || !is_user_alive(o)) continue;
            new Float:po[3]; pev(o, pev_origin, po);
            new Float:dx = po[0] - g_sp[k][0], Float:dy = po[1] - g_sp[k][1], Float:dz = po[2] - g_sp[k][2];
            if (dx * dx + dy * dy + dz * dz < 250.0 * 250.0) ok = false;
        }
        best = k;
        if (ok) break;
    }
    if (best < 0) return;
    new Float:o[3], Float:an[3];
    o[0] = g_sp[best][0]; o[1] = g_sp[best][1]; o[2] = g_sp[best][2];
    an[0] = 0.0; an[1] = g_sp[best][4]; an[2] = 0.0;
    engfunc(EngFunc_SetOrigin, id, o);
    set_pev(id, pev_velocity, Float:{0.0, 0.0, 0.0});
    set_pev(id, pev_angles, an); set_pev(id, pev_v_angle, an); set_pev(id, pev_fixangle, 1);
}

public unprotect(tid) {
    new id = tid - TASK_PROT;
    if (!is_user_connected(id)) return;
    set_user_godmode(id, 0);
    set_user_rendering(id, kRenderFxNone, 0, 0, 0, kRenderNormal, 0);
}

public fw_trace_pre(victim, attacker, Float:dmg, Float:dir[3], tr, bits) {
    if (victim >= 1 && victim <= 32) g_hitgrp[victim] = get_tr2(tr, TR_iHitgroup);
    return HAM_IGNORED;
}
public fw_takedmg_pre(victim, inflictor, attacker, Float:dmg, bits) {
    if (mode() == 3 && (bits & DMG_FALL)) return HAM_SUPERCEDE;
    if (victim >= 1 && victim <= 32) { g_infl[victim] = inflictor; g_dmgAt[victim] = get_gametime(); }
    return HAM_IGNORED;
}

public fw_killed_pre(victim, attacker, shouldgib) {
    if (!resp_mode() || victim < 1 || victim > 32 || !is_user_connected(victim) || g_inFake[victim]) return HAM_IGNORED;
    new CsTeams:vt = cs_get_user_team(victim);
    if (vt != CS_TEAM_T && vt != CS_TEAM_CT) return HAM_IGNORED;

    new bool:damaged = (get_gametime() - g_dmgAt[victim] < 0.05);
    if (attacker == victim && !damaged) return HAM_IGNORED;

    g_inFake[victim] = true;
    new killer = 0;
    if (attacker >= 1 && attacker <= 32 && is_user_connected(attacker)) killer = attacker;

    new wname[32], wid = 0;
    new infl = g_infl[victim];
    new icls[32]; icls[0] = 0;
    if (infl > 0 && pev_valid(infl)) pev(infl, pev_classname, icls, charsmax(icls));
    if (equal(icls, "grenade")) { copy(wname, charsmax(wname), "grenade"); wid = CSW_HEGRENADE; }
    else if (killer) {
        wid = get_user_weapon(killer);
        new full[32];
        if (wid > 0 && get_weaponname(wid, full, charsmax(full))) copy(wname, charsmax(wname), full[7]);
        else copy(wname, charsmax(wname), "world");
    } else {
        if (icls[0]) copy(wname, charsmax(wname), icls); else copy(wname, charsmax(wname), "worldspawn");
    }
    new hp = (killer && killer != victim) ? g_hitgrp[victim] : 0;
    new bool:tk = (killer && killer != victim && cs_get_user_team(killer) == vt);
    new bool:hs = (hp == HIT_HEAD);

    if (killer && killer != victim) set_user_frags(killer, get_user_frags(killer) + (tk ? -1 : 1));
    else set_user_frags(victim, get_user_frags(victim) - 1);
    cs_set_user_deaths(victim, cs_get_user_deaths(victim) + 1);
    if (killer) send_score(killer);
    send_score(victim);

    emessage_begin(MSG_ALL, g_msgDeath);
    ewrite_byte(killer); ewrite_byte(victim); ewrite_byte(hs ? 1 : 0); ewrite_string(wname);
    emessage_end();

    new ret; ExecuteForward(g_fwFake, ret, killer, victim, wid, hp, tk ? 1 : 0);

    message_begin(MSG_ONE_UNRELIABLE, g_msgFade, _, victim);
    write_short(1 << 12); write_short(1 << 10); write_short(0x0000);
    write_byte(200); write_byte(0); write_byte(0); write_byte(140);
    message_end();
    set_pev(victim, pev_health, 100.0);
    ExecuteHamB(Ham_CS_RoundRespawn, victim);
    g_inFake[victim] = false;
    g_dirty = true;
    return HAM_SUPERCEDE;
}

public cmd_dbgkill(id) {
    if (!get_pcvar_num(g_cvDebug) || !(get_user_flags(id) & ADMIN_ACCESS)) return PLUGIN_HANDLED;
    new a[8]; read_argv(1, a, charsmax(a));
    new v = find_player("k", str_to_num(a));
    if (!v || !is_user_alive(v) || !is_user_alive(id)) { client_print(id, print_console, "F1DBG kill: no target"); return PLUGIN_HANDLED; }
    set_user_godmode(v, 0);
    g_hitgrp[v] = HIT_HEAD;
    ExecuteHamB(Ham_TakeDamage, v, id, id, 500.0, DMG_BULLET);
    client_print(id, print_console, "F1DBG kill: uid=%d alive=%d hp=%d", str_to_num(a), is_user_alive(v), get_user_health(v));
    return PLUGIN_HANDLED;
}
public cmd_dbginfo(id) {
    if (!get_pcvar_num(g_cvDebug)) return PLUGIN_HANDLED;
    new Float:o[3], Float:v[3]; pev(id, pev_origin, o); pev(id, pev_velocity, v);
    client_print(id, print_console, "F1DBG eco money=%d wpn=%d buyzone=%d", cs_get_user_money(id), get_user_weapon(id), cs_get_user_buyzone(id));
    client_print(id, print_console, "F1DBG info z=%.1f vz=%.1f hspeed=%.1f ground=%d maxspeed=%.0f airacc=%d mode=%d alive=%d",
        o[2], v[2], floatsqroot(v[0]*v[0] + v[1]*v[1]), (pev(id, pev_flags) & FL_ONGROUND) ? 1 : 0, get_user_maxspeed(id), get_cvar_num("sv_airaccelerate"), mode(), is_user_alive(id));
    return PLUGIN_HANDLED;
}

new Float:g_brokeAt[2048];
public glass_sweep() {
    if (!resp_mode()) return;
    new Float:now = get_gametime();
    new e = -1;
    while ((e = engfunc(EngFunc_FindEntityByString, e, "classname", "func_breakable")) > 0) {
        if (e >= sizeof(g_brokeAt)) continue;
        new bool:broken = (pev(e, pev_solid) == SOLID_NOT && (pev(e, pev_effects) & EF_NODRAW));
        if (!broken) { g_brokeAt[e] = 0.0; continue; }
        if (g_brokeAt[e] == 0.0) { g_brokeAt[e] = now; continue; }
        if (now - g_brokeAt[e] < 20.0) continue;
        new Float:mn[3], Float:mx[3]; pev(e, pev_absmin, mn); pev(e, pev_absmax, mx);
        new bool:occ = false;
        for (new id = 1; id <= 32 && !occ; id++) {
            if (!is_user_alive(id)) continue;
            new Float:o[3]; pev(id, pev_origin, o);
            if (o[0] > mn[0] - 20.0 && o[0] < mx[0] + 20.0 && o[1] > mn[1] - 20.0 && o[1] < mx[1] + 20.0
                && o[2] > mn[2] - 40.0 && o[2] < mx[2] + 40.0) occ = true;
        }
        if (occ) continue;
        ExecuteHamB(Ham_CS_Restart, e);
        g_brokeAt[e] = 0.0;
    }
}
public cmd_dbgbreak(id) {
    if (!get_pcvar_num(g_cvDebug) || !(get_user_flags(id) & ADMIN_ACCESS)) return PLUGIN_HANDLED;
    new a[8]; read_argv(1, a, charsmax(a));
    new e = -1, nb = 0, total = 0, broke = 0;
    new Float:o[3]; pev(id, pev_origin, o);
    while ((e = engfunc(EngFunc_FindEntityByString, e, "classname", "func_breakable")) > 0) {
        total++;
        if (a[0] == 'k' && pev(e, pev_takedamage) != DAMAGE_NO) {
            new Float:mn[3], Float:mx[3], Float:c[3]; pev(e, pev_absmin, mn); pev(e, pev_absmax, mx);
            for (new i = 0; i < 3; i++) c[i] = (mn[i] + mx[i]) * 0.5;
            if (get_distance_f(c, o) < 400.0 && broke < 6) { ExecuteHamB(Ham_TakeDamage, e, id, id, 5000.0, DMG_BULLET); broke++; }
        }
        if (pev(e, pev_solid) == SOLID_NOT && (pev(e, pev_effects) & EF_NODRAW)) nb++;
    }
    client_print(id, print_console, "F1DBG glass total=%d broken=%d justbroke=%d", total, nb, broke);
    return PLUGIN_HANDLED;
}

public cmd_dbgfront(id) {
    if (!get_pcvar_num(g_cvDebug) || !(get_user_flags(id) & ADMIN_ACCESS)) return PLUGIN_HANDLED;
    new a[8], b[8]; read_argv(1, a, charsmax(a)); read_argv(2, b, charsmax(b));
    new m = find_player("k", str_to_num(a)), t = find_player("k", str_to_num(b));
    if (!m || !t) return PLUGIN_HANDLED;
    new Float:o[3], Float:ang[3], Float:fw[3]; pev(m, pev_origin, o); pev(m, pev_v_angle, ang);
    ang[0] = 0.0; engfunc(EngFunc_MakeVectors, ang); global_get(glb_v_forward, fw);
    o[0] += fw[0] * 80.0; o[1] += fw[1] * 80.0;
    engfunc(EngFunc_SetOrigin, t, o); set_pev(t, pev_velocity, Float:{0.0, 0.0, 0.0});
    client_print(id, print_console, "F1DBG front ok");
    return PLUGIN_HANDLED;
}
public cmd_dbgpos(id) {
    if (!get_pcvar_num(g_cvDebug)) return PLUGIN_HANDLED;
    new a[8]; read_argv(1, a, charsmax(a));
    new t = find_player("k", str_to_num(a)); if (!t) return PLUGIN_HANDLED;
    new Float:o[3]; pev(t, pev_origin, o);
    client_print(id, print_console, "F1DBG pos uid=%s x=%.1f y=%.1f z=%.1f team=%d wpn=%d money=%d ff=%d", a, o[0], o[1], o[2], _:cs_get_user_team(t), get_user_weapon(t), cs_get_user_money(t), get_cvar_num("mp_friendlyfire"));
    return PLUGIN_HANDLED;
}

new g_frames, Float:g_winStart, Float:g_lastFr, Float:g_maxGap, g_fps, Float:g_gapOut;
public fw_startframe() {
    if (!get_pcvar_num(g_cvDebug)) return FMRES_IGNORED;
    new Float:t = get_gametime();
    if (g_lastFr > 0.0 && t - g_lastFr > g_maxGap) g_maxGap = t - g_lastFr;
    g_lastFr = t; g_frames++;
    if (t - g_winStart >= 3.0) { g_fps = floatround(float(g_frames) / (t - g_winStart)); g_gapOut = g_maxGap; g_frames = 0; g_maxGap = 0.0; g_winStart = t; }
    return FMRES_IGNORED;
}
public cmd_dbgnet(id) {
    if (!get_pcvar_num(g_cvDebug)) return PLUGIN_HANDLED;
    new line[256], len = formatex(line, charsmax(line), "F1DBG net fps=%d maxgap=%dms |", g_fps, floatround(g_gapOut * 1000.0));
    for (new i = 1; i <= 32; i++) {
        if (!is_user_connected(i) || is_user_bot(i)) continue;
        new pg, ls; get_user_ping(i, pg, ls);
        len += formatex(line[len], charsmax(line) - len, " %d:%dms/%d", get_user_userid(i), pg, ls);
    }
    client_print(id, print_console, "%s", line);
    return PLUGIN_HANDLED;
}

public cmd_dbgtp(id) {
    if (!get_pcvar_num(g_cvDebug) || !(get_user_flags(id) & ADMIN_ACCESS) || !is_user_alive(id)) return PLUGIN_HANDLED;
    new cls[32]; if (cs_get_user_team(id) == CS_TEAM_CT) copy(cls, charsmax(cls), "info_player_deathmatch"); else copy(cls, charsmax(cls), "info_player_start");
    new e = engfunc(EngFunc_FindEntityByString, -1, "classname", cls);
    if (e > 0) { new Float:o[3]; pev(e, pev_origin, o); o[2] += 10.0; engfunc(EngFunc_SetOrigin, id, o); }
    client_print(id, print_console, "F1DBG tp ent=%d", e);
    return PLUGIN_HANDLED;
}

send_score(id) {
    message_begin(MSG_ALL, g_msgScore);
    write_byte(id);
    write_short(get_user_frags(id));
    write_short(cs_get_user_deaths(id));
    write_short(0);
    write_short(_:cs_get_user_team(id));
    message_end();
}

give_full(id, const w[]) {
    new cls[24]; formatex(cls, charsmax(cls), "weapon_%s", w);
    give_item(id, cls);
    new wid = get_weaponid(cls);
    if (wid && wid != CSW_KNIFE && wid != CSW_HEGRENADE) cs_set_user_bpammo(id, wid, 200);
}

public equip(tid) {
    new id = tid - TASK_EQUIP;
    if (!is_user_alive(id) || !resp_mode() || mode() == 3) return;
    strip_user_weapons(id);
    give_item(id, "weapon_knife");
    cs_set_user_money(id, 0, 0);
    cs_set_user_armor(id, 100, CS_ARMOR_VESTHELM);
    if (mode() == 1) {
        new CsTeams:t = cs_get_user_team(id);

        if (g_prim[id][0]) give_full(id, g_prim[id]);
        else if (t == CS_TEAM_CT) give_full(id, "m4a1");
        else give_full(id, "ak47");
        if (g_sec[id][0]) give_full(id, g_sec[id]); else give_full(id, "deagle");
    } else if (mode() == 5) {
        new p = random(sizeof(RND_PRIM)), q = random(sizeof(RND_SEC));
        give_full(id, RND_SEC[q]);
        give_full(id, RND_PRIM[p]);
        give_item(id, "weapon_hegrenade");
        new cls[24]; formatex(cls, charsmax(cls), "weapon_%s", RND_PRIM[p]);
        engclient_cmd(id, cls);
    }
}

public ev_death() {
    new victim = read_data(2);
    if (!resp_mode()) return;

    if (victim >= 1 && victim <= 32) { remove_task(victim + TASK_RESP); set_task(1.5, "respawn", victim + TASK_RESP); }
}
public respawn(tid) {
    new id = tid - TASK_RESP;
    if (!is_user_connected(id) || is_user_alive(id) || !resp_mode()) return;
    new CsTeams:t = cs_get_user_team(id);
    if (t == CS_TEAM_T || t == CS_TEAM_CT) ExecuteHamB(Ham_CS_RoundRespawn, id);
}

stock jsesc(const in[], out[], len) {
    new j = 0;
    for (new i = 0; in[i] && j < len - 1; i++) { new c = in[i]; if (c == 34 || c == 92) c = 39; else if (c < 32) c = 32; out[j++] = c; }
    out[j] = 0;
}

public flush_state() {
    if (!g_dirty) return;
    g_dirty = false;
    new fp = fopen(MTMP, "wt");
    if (!fp) return;
    new line[160];

    formatex(line, charsmax(line), "{^"mode^":%d,^"levels^":0,^"gg^":[]}", mode());
    fputs(fp, line);
    fclose(fp);
    rename_file(MTMP, MFILE, 1);
}
