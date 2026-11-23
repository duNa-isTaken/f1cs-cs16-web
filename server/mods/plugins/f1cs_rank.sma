// Per-account stats (kills, deaths, headshots, hits, damage) for the web CS-Rank window.
// Only real PvP between verified human players counts. Files: data/rankstore.txt, data/rankings.json.
// Part of F1CS (https://github.com/duNa-isTaken/f1cs-cs16-web), GPL-3.0-or-later.

#include <amxmodx>
#include <csstats>

#pragma reqlib f1cs_auth
native bool:f1cs_is_verified(id);
native f1cs_get_account(id, buf[], len);

#define MAXE   200

new const RFILE[]  = "addons/amxmodx/data/rankings.json";
new const RTMP[]   = "addons/amxmodx/data/rankings.json.tmp";
new const RSTORE[] = "addons/amxmodx/data/rankstore.txt";

new g_name[MAXE][32];
new g_k[MAXE], g_d[MAXE], g_hs[MAXE], g_dmg[MAXE], g_hits[MAXE];
new g_count;
new g_idx[33];

public plugin_init() {
    register_plugin("F1CS Rank", "3.1", "F1CS");
    register_event("DeathMsg", "ev_deathmsg", "a");
    load_store();
    set_task(15.0, "flush", 0, "", 0, "b");
}
public plugin_end() { flush(); }

public client_putinserver(id) {
    g_idx[id] = -1;
    if (is_user_bot(id) || is_user_hltv(id)) return;
    set_task(3.0, "try_bind", id, _, _, "b");
}
public try_bind(id) {
    if (!is_user_connected(id)) { remove_task(id); return; }
    if (!f1cs_is_verified(id)) return;
    remove_task(id);
    new nm[32]; nm[0] = 0;
    if (!f1cs_get_account(id, nm, charsmax(nm)) || !nm[0]) return;
    g_idx[id] = find_or_create(nm);
    flush();
}
public client_disconnected(id) { g_idx[id] = -1; remove_task(id); }

find_or_create(const nm[]) {
    for (new i = 0; i < g_count; i++)
        if (equal(g_name[i], nm)) return i;
    if (g_count >= MAXE) return -1;
    new i = g_count;
    copy(g_name[i], charsmax(g_name[]), nm);
    g_k[i] = 0; g_d[i] = 0; g_hs[i] = 0; g_dmg[i] = 0; g_hits[i] = 0;
    g_count++;
    return i;
}

public client_death(killer, victim, wpnindex, hitplace, TK) {
    if (victim < 1 || victim > 32 || g_idx[victim] < 0) return;
    if (killer < 1 || killer > 32 || killer == victim) return;
    if (TK) return;
    if (is_user_bot(killer) || is_user_bot(victim)) return;
    g_d[g_idx[victim]]++;
    if (g_idx[killer] >= 0) g_k[g_idx[killer]]++;
}

public ev_deathmsg() {
    new killer = read_data(1), victim = read_data(2);
    if (!read_data(3)) return;
    if (killer < 1 || killer > 32 || victim < 1 || victim > 32 || killer == victim) return;
    if (g_idx[killer] < 0 || g_idx[victim] < 0) return;
    if (is_user_bot(killer) || is_user_bot(victim)) return;
    if (get_user_team(killer) == get_user_team(victim)) return;
    g_hs[g_idx[killer]]++;
}

public client_damage(attacker, victim, damage, wpnindex, hitplace, TA) {
    if (attacker < 1 || attacker > 32 || g_idx[attacker] < 0) return;
    if (TA) return;
    if (victim >= 1 && victim <= 32 && is_user_bot(victim)) return;
    g_dmg[g_idx[attacker]] += damage;
    g_hits[g_idx[attacker]]++;
}

read_num(const s[], &pos) {
    while (s[pos] == ' ') pos++;
    new neg = 0; if (s[pos] == '-') { neg = 1; pos++; }
    new v = 0;
    while (s[pos] >= '0' && s[pos] <= '9') { v = v * 10 + (s[pos] - '0'); pos++; }
    while (s[pos] == ' ') pos++;
    return neg ? -v : v;
}
load_store() {
    g_count = 0;
    new fp = fopen(RSTORE, "rt");
    if (!fp) return;
    new line[160];
    while (!feof(fp) && g_count < MAXE) {
        fgets(fp, line, charsmax(line));
        trim(line);
        if (!line[0]) continue;
        new pos = 0;
        new k = read_num(line, pos), d = read_num(line, pos), hs = read_num(line, pos);
        new dmg = read_num(line, pos), hits = read_num(line, pos);
        if (!line[pos]) continue;
        copy(g_name[g_count], charsmax(g_name[]), line[pos]);
        g_k[g_count] = k; g_d[g_count] = d; g_hs[g_count] = hs; g_dmg[g_count] = dmg; g_hits[g_count] = hits;
        g_count++;
    }
    fclose(fp);
}
save_store() {
    new fp = fopen(RSTORE, "wt");
    if (!fp) return;
    new line[160];
    for (new i = 0; i < g_count; i++) {
        formatex(line, charsmax(line), "%d %d %d %d %d %s", g_k[i], g_d[i], g_hs[i], g_dmg[i], g_hits[i], g_name[i]);
        fputs(fp, line); fputs(fp, "^n");
    }
    fclose(fp);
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

public flush() {
    save_store();

    new order[MAXE];
    for (new i = 0; i < g_count; i++) order[i] = i;
    for (new a = 0; a < g_count - 1; a++)
        for (new b = a + 1; b < g_count; b++)
            if (g_k[order[b]] > g_k[order[a]]) { new t = order[a]; order[a] = order[b]; order[b] = t; }

    new fp = fopen(RTMP, "wt");
    if (!fp) return;
    fputs(fp, "[");
    new lim = g_count; if (lim > 50) lim = 50;
    new line[256], esc[48];
    for (new r = 0; r < lim; r++) {
        new i = order[r];
        jsesc(g_name[i], esc, charsmax(esc));
        formatex(line, charsmax(line),
            "%s{^"rank^":%d,^"name^":^"%s^",^"kills^":%d,^"deaths^":%d,^"hs^":%d,^"shots^":%d,^"hits^":%d,^"dmg^":%d}",
            r ? "," : "", r + 1, esc, g_k[i], g_d[i], g_hs[i], 0, g_hits[i], g_dmg[i]);
        fputs(fp, line);
    }
    fputs(fp, "]");
    fclose(fp);
    rename_file(RTMP, RFILE, 1);
}

public f1cs_fake_death(killer, victim, wpn, hitplace, TK) { client_death(killer, victim, wpn, hitplace, TK); }
