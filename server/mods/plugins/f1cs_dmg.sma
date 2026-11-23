// Damage report on death, round result log, round MVP (winning team only; headshots counted from DeathMsg)
// and MetaUI client commands (metaui_hit, metaui_killer, metaui_mvp).
// Part of F1CS (https://github.com/duNa-isTaken/f1cs-cs16-web), GPL-3.0-or-later.

#include <amxmodx>
#include <csx>
#include <cstrike>

new g_give[33][33], g_giveHits[33][33];
new g_rKills[33], g_rDmg[33], g_rHS[33], g_rHSx[33];
new g_planter, g_defuser, g_reason[40], bool:g_ended;

public plugin_init() {
    register_plugin("F1CS Damage", "1.5", "F1CS");
    register_event("DeathMsg", "ev_deathmsg", "a");
    register_event("HLTV", "ev_round_start", "a", "1=0", "2=0");

    register_event("SendAudio", "ev_win_t", "a", "2&%!MRAD_terwin");
    register_event("SendAudio", "ev_win_ct", "a", "2&%!MRAD_ctwin");
    register_event("SendAudio", "ev_draw", "a", "2&%!MRAD_rounddraw");
    register_event("TextMsg", "ev_reason", "a", "1=4", "2&#");
}

reset_all() {
    for (new a = 0; a <= 32; a++) {
        g_rKills[a] = 0; g_rDmg[a] = 0; g_rHS[a] = 0; g_rHSx[a] = 0;
        for (new v = 0; v <= 32; v++) { g_give[a][v] = 0; g_giveHits[a][v] = 0; }
    }
}
public ev_round_start() { reset_all(); g_planter = 0; g_defuser = 0; g_reason[0] = 0; g_ended = false; }
public bomb_planted(planter) { g_planter = planter; }
public bomb_defused(defuser) { g_defuser = defuser; }
public ev_reason() { read_data(2, g_reason, charsmax(g_reason)); }
public ev_win_t()  { if (!g_ended) { g_ended = true; set_task(0.2, "round_result", 1); } }
public ev_win_ct() { if (!g_ended) { g_ended = true; set_task(0.2, "round_result", 2); } }
public ev_draw()   { if (!g_ended) { g_ended = true; set_task(0.2, "round_result", 0); } }
public client_connect(id) {
    g_rKills[id] = 0; g_rDmg[id] = 0; g_rHS[id] = 0; g_rHSx[id] = 0;
    for (new o = 0; o <= 32; o++) { g_give[id][o] = 0; g_giveHits[id][o] = 0; g_give[o][id] = 0; g_giveHits[o][id] = 0; }
}

public client_damage(att, vic, damage, wpn, hitplace, TA) {
    if (att < 1 || att > 32 || vic < 1 || vic > 32 || att == vic || TA) return;
    g_give[att][vic] += damage; g_giveHits[att][vic]++;
    g_rDmg[att] += damage;
    if (!is_user_connected(att) || is_user_bot(att)) return;

    client_cmd(att, "metaui_hit %d %d %d", damage, hitplace == HIT_HEAD ? 1 : 0, vic);
}

public ev_deathmsg() {
    new killer = read_data(1), victim = read_data(2), hs = read_data(3);
    if (killer < 1 || killer > 32 || killer == victim || !hs) return;
    if (is_user_connected(victim) && get_user_team(killer) == get_user_team(victim)) return;
    g_rHS[killer]++;
}

public client_death(killer, victim, wpn, hitplace, TK) {
    if (victim < 1 || victim > 32) return;
    if (killer >= 1 && killer <= 32 && killer != victim && !TK) { g_rKills[killer]++; if (hitplace == HIT_HEAD) g_rHSx[killer]++; }
    if (is_user_connected(victim)) set_task(0.1, "report", victim);

    if (killer >= 1 && killer <= 32 && killer != victim && is_user_connected(victim) && is_user_connected(killer) && !is_user_bot(victim))
        client_cmd(victim, "metaui_killer %d %d %d %d %d %d %d", killer, get_user_health(killer), get_user_armor(killer),
                   g_give[victim][killer], g_giveHits[victim][killer], g_give[killer][victim], g_giveHits[killer][victim]);
}

public report(id) {
    if (!is_user_connected(id)) return;
    new n = 0;
    for (new o = 1; o <= 32; o++) {
        if (o == id || (!g_give[id][o] && !g_give[o][id])) continue;
        if (!is_user_connected(o)) continue;
        new on[32]; get_user_name(o, on, charsmax(on));
        if (n == 0) client_print(id, print_chat, "--- Damage report ---");
        client_print(id, print_chat, "%s: given %d (%d hits) | taken %d (%d hits)",
                     on, g_give[id][o], g_giveHits[id][o], g_give[o][id], g_giveHits[o][id]);
        if (++n >= 5) break;
    }

    new m = get_cvar_num("f1cs_mode");
    if (m == 1 || m == 3 || m == 5)
        for (new o = 0; o <= 32; o++) { g_give[id][o] = 0; g_giveHits[id][o] = 0; g_give[o][id] = 0; g_giveHits[o][id] = 0; }
}

reason_tr(const r[], out[], len) {
    if (equal(r, "#Target_Bombed")) copy(out, len, "the bomb exploded");
    else if (equal(r, "#Bomb_Defused")) copy(out, len, "the bomb was defused");
    else if (equal(r, "#Target_Saved")) copy(out, len, "time ran out, the bomb was not planted");
    else if (equal(r, "#Hostages_Not_Rescued")) copy(out, len, "time ran out, hostages not rescued");
    else if (equal(r, "#All_Hostages_Rescued")) copy(out, len, "hostages rescued");
    else if (equal(r, "#VIP_Escaped")) copy(out, len, "the VIP escaped");
    else if (equal(r, "#VIP_Assassinated")) copy(out, len, "the VIP was assassinated");
    else if (equal(r, "#VIP_Not_Escaped")) copy(out, len, "the VIP did not escape");
    else if (equal(r, "#Terrorists_Win") || equal(r, "#CTs_Win")) copy(out, len, "the whole enemy team died");
    else if (equal(r, "#Round_Draw")) copy(out, len, "draw");
    else copy(out, len, r);
}

reason_code(const r[]) {
    if (equal(r, "#Terrorists_Win") || equal(r, "#CTs_Win")) return 1;
    if (equal(r, "#Target_Bombed")) return 2;
    if (equal(r, "#Bomb_Defused")) return 3;
    if (equal(r, "#Target_Saved")) return 4;
    if (equal(r, "#Hostages_Not_Rescued")) return 5;
    if (equal(r, "#All_Hostages_Rescued")) return 6;
    if (equal(r, "#VIP_Escaped")) return 7;
    if (equal(r, "#VIP_Assassinated")) return 8;
    if (equal(r, "#VIP_Not_Escaped")) return 9;
    return 0;
}

public round_result(winner) {
    new aliveT = 0, aliveCT = 0;
    for (new i = 1; i <= 32; i++) {
        if (!is_user_connected(i) || !is_user_alive(i)) continue;
        new CsTeams:t = cs_get_user_team(i);
        if (t == CS_TEAM_T) aliveT++; else if (t == CS_TEAM_CT) aliveCT++;
    }
    new why[64]; reason_tr(g_reason, why, charsmax(why));
    log_amx("[F1CS-ROUND] winner=%s reason=%s alive_T=%d alive_CT=%d planter=%d defuser=%d", winner == 1 ? "T" : (winner == 2 ? "CT" : "-"), g_reason, aliveT, aliveCT, g_planter, g_defuser);
    if (winner == 0) { client_print(0, print_chat, "[F1CS] Round draw."); client_cmd(0, "metaui_mvp 0 0 0 0 0 0 0"); return; }
    client_print(0, print_chat, "[F1CS] %s won the round: %s.", winner == 1 ? "T" : "CT", why);

    new CsTeams:wt = (winner == 1) ? CS_TEAM_T : CS_TEAM_CT;
    new best = 0, what[48];
    if (equal(g_reason, "#Target_Bombed") && g_planter && is_user_connected(g_planter) && cs_get_user_team(g_planter) == wt) {
        best = g_planter; copy(what, charsmax(what), "planted the bomb");
    } else if (equal(g_reason, "#Bomb_Defused") && g_defuser && is_user_connected(g_defuser) && cs_get_user_team(g_defuser) == wt) {
        best = g_defuser; copy(what, charsmax(what), "defused the bomb");
    } else {
        for (new i = 1; i <= 32; i++) {
            if (!is_user_connected(i) || cs_get_user_team(i) != wt) continue;
            if (g_rKills[i] == 0 && g_rDmg[i] == 0) continue;
            if (!best || g_rKills[i] > g_rKills[best] || (g_rKills[i] == g_rKills[best] && g_rDmg[i] > g_rDmg[best])) best = i;
        }
        copy(what, charsmax(what), "most kills");
    }

    new kind = equal(what, "planted the bomb") ? 1 : (equal(what, "defused the bomb") ? 2 : 0);
    client_cmd(0, "metaui_mvp %d %d %d %d %d %d %d", winner, best, kind, best ? g_rKills[best] : 0, best ? g_rDmg[best] : 0, best ? g_rHS[best] : 0, reason_code(g_reason));
    if (!best) return;
    new nm[32]; get_user_name(best, nm, charsmax(nm));
    client_print(0, print_chat, "[MVP] %s - %s, %d kills, %d damage", nm, what, g_rKills[best], g_rDmg[best]);
    log_amx("[F1CS-MVP] %s kills=%d hs=%d hs_csx=%d damage=%d", nm, g_rKills[best], g_rHS[best], g_rHSx[best], g_rDmg[best]);
}

public f1cs_fake_death(killer, victim, wpn, hitplace, TK) { client_death(killer, victim, wpn, hitplace, TK); }
