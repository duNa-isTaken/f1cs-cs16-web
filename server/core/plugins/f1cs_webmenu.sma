// Web team join. Players are put into a team automatically on connect and the native team menus are hidden
// (the browser overlay uses "web_join <1|2> <model 1-4>").
// Part of F1CS (https://github.com/duNa-isTaken/f1cs-cs16-web), GPL-3.0-or-later.

#include <amxmodx>
#include <cstrike>
#include <engine>
#include <hamsandwich>

new g_model[33];
new bool:g_explicit[33];
new g_msgShow, g_msgVgui;
new bool:g_joinwin[33];
new bool:g_wasAlive[33];
new bool:g_firstJoin[33];

public plugin_init() {
    register_plugin("F1CS Web Join", "15.0", "F1CS");
    register_clcmd("web_join", "cmd_join");
    g_msgShow = get_user_msgid("ShowMenu");
    g_msgVgui = get_user_msgid("VGUIMenu");
    register_message(g_msgShow, "msg_showmenu");
    register_message(g_msgVgui, "msg_vguimenu");
}

public msg_showmenu(msgid, dest, id) {
    if (id >= 1 && id <= 32 && g_joinwin[id]) return PLUGIN_HANDLED;
    new txt[32];
    get_msg_arg_string(4, txt, charsmax(txt));
    if (containi(txt, "Team_Select") != -1) return PLUGIN_HANDLED;
    return PLUGIN_CONTINUE;
}

public msg_vguimenu(msgid, dest, id) {
    if (id >= 1 && id <= 32 && g_joinwin[id]) return PLUGIN_HANDLED;
    return PLUGIN_CONTINUE;
}

clear_menu(id) {
    if (!is_user_connected(id)) return;
    message_begin(MSG_ONE, g_msgShow, _, id);
    write_short(0); write_char(0); write_byte(0); write_string("");
    message_end();
}

public client_connect(id) { g_model[id] = 1; g_explicit[id] = false; g_joinwin[id] = false; }

public client_putinserver(id) {
    if (is_user_bot(id) || is_user_hltv(id)) return;
    set_task(1.2, "auto_join", id);
}
public auto_join(id) {
    if (!is_user_connected(id)) return;
    new CsTeams:t = cs_get_user_team(id);
    if (t == CS_TEAM_T || t == CS_TEAM_CT) return;
    do_join(id, 5, 1);
}

do_join(id, team, model) {
    g_model[id] = model;
    new ts[4], ms[4]; num_to_str(team, ts, charsmax(ts)); num_to_str(model, ms, charsmax(ms));
    new CsTeams:prev = cs_get_user_team(id);
    g_firstJoin[id] = (prev != CS_TEAM_T && prev != CS_TEAM_CT);
    g_wasAlive[id] = bool:is_user_alive(id);
    g_joinwin[id] = true;
    engclient_cmd(id, "jointeam", ts);
    engclient_cmd(id, "joinclass", ms);
    set_task(0.4, "finish", id);
    log_amx("[F1CS-JOIN] join id=%d team=%s model=%s", id, ts, ms);
}

public cmd_join(id) {
    if (!is_user_connected(id)) return PLUGIN_HANDLED;
    new t[4], m[4]; read_argv(1, t, charsmax(t)); read_argv(2, m, charsmax(m));
    new team = str_to_num(t), model = str_to_num(m);
    if (team != 1 && team != 2) return PLUGIN_HANDLED;
    if (model < 1 || model > 4) model = 1;
    g_explicit[id] = true;
    do_join(id, team, model);
    return PLUGIN_HANDLED;
}

public finish(id) {
    g_joinwin[id] = false;
    if (!is_user_connected(id)) return;
    clear_menu(id);

    if (!is_user_alive(id) && (g_firstJoin[id] || g_wasAlive[id])) ExecuteHamB(Ham_CS_RoundRespawn, id);
    log_amx("[F1CS-JOIN] spawn id=%d team=%d alive=%d", id, _:cs_get_user_team(id), is_user_alive(id));

    if (g_explicit[id] && get_playersnum() <= 1) {
        server_cmd("sv_restartround 1");
        server_exec();
    }
    g_explicit[id] = false;
}
