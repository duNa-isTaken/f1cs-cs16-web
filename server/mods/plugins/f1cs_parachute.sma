// Parachute: hold USE (E) while falling. Cvars f1cs_parachute, f1cs_parachute_speed.
// Part of F1CS (https://github.com/duNa-isTaken/f1cs-cs16-web), GPL-3.0-or-later.

#include <amxmodx>
#include <fakemeta>
#include <hamsandwich>

#define MODEL "models/parachute.mdl"
#define TASK_IDLE 7300

new g_ent[33];
new g_cvOn, g_cvSpeed;

public plugin_precache() { precache_model(MODEL); }

public plugin_init() {
    register_plugin("F1CS Parachute", "1.1", "F1CS");
    g_cvOn    = register_cvar("f1cs_parachute", "1");
    g_cvSpeed = register_cvar("f1cs_parachute_speed", "100");
    register_forward(FM_PlayerPreThink, "fw_prethink");
    RegisterHam(Ham_Spawn, "player", "fw_spawn", 1);
    RegisterHam(Ham_Killed, "player", "fw_killed", 1);
}


public client_disconnected(id) { close_chute(id); }
public fw_spawn(id)  { close_chute(id); }
public fw_killed(id) { close_chute(id); }

close_chute(id) {
    remove_task(TASK_IDLE + id);
    if (g_ent[id] && pev_valid(g_ent[id])) engfunc(EngFunc_RemoveEntity, g_ent[id]);
    if (g_ent[id] && is_user_alive(id)) set_pev(id, pev_gravity, 1.0);
    g_ent[id] = 0;
}

bool:allowed() {
    if (!get_pcvar_num(g_cvOn)) return false;
    return true;
}

open_chute(id) {
    new e = engfunc(EngFunc_CreateNamedEntity, engfunc(EngFunc_AllocString, "info_target"));
    if (!pev_valid(e)) return;
    set_pev(e, pev_classname, "f1cs_parachute");
    engfunc(EngFunc_SetModel, e, MODEL);
    set_pev(e, pev_movetype, MOVETYPE_FOLLOW);
    set_pev(e, pev_aiment, id);
    set_pev(e, pev_owner, id);
    set_pev(e, pev_sequence, 0);
    set_pev(e, pev_frame, 0.0);
    set_pev(e, pev_animtime, get_gametime());
    set_pev(e, pev_framerate, 1.0);
    g_ent[id] = e;
    set_task(1.0, "to_idle", TASK_IDLE + id);
}

public to_idle(tid) {
    new id = tid - TASK_IDLE;
    if (!g_ent[id] || !pev_valid(g_ent[id])) return;
    set_pev(g_ent[id], pev_sequence, 1);
    set_pev(g_ent[id], pev_frame, 0.0);
    set_pev(g_ent[id], pev_animtime, get_gametime());
    set_pev(g_ent[id], pev_framerate, 1.0);
}

public fw_prethink(id) {
    if (!is_user_alive(id)) { if (g_ent[id]) close_chute(id); return FMRES_IGNORED; }
    if (!allowed()) { if (g_ent[id]) close_chute(id); return FMRES_IGNORED; }

    new onGround = pev(id, pev_flags) & FL_ONGROUND;
    new holding = pev(id, pev_button) & IN_USE;
    new Float:vel[3]; pev(id, pev_velocity, vel);

    if (onGround || !holding || pev(id, pev_movetype) == MOVETYPE_NOCLIP) {
        if (g_ent[id]) close_chute(id);
        return FMRES_IGNORED;
    }
    if (vel[2] >= 0.0) return FMRES_IGNORED;

    if (!g_ent[id]) open_chute(id);
    new Float:fall = -get_pcvar_float(g_cvSpeed);

    vel[2] = (vel[2] + 40.0 < fall) ? vel[2] + 40.0 : fall;
    set_pev(id, pev_velocity, vel);
    set_pev(id, pev_gravity, 0.1);
    return FMRES_IGNORED;
}
