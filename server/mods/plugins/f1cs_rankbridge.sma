// Bridge between OciXCrom's Rank System and the MetaUI scoreboard: sends "metaui_ptab <32 chars>" to clients
// (rank level per player, 'B' for bots) and blocks XP for unverified players.
// Part of F1CS (https://github.com/duNa-isTaken/f1cs-cs16-web), GPL-3.0-or-later.

#include <amxmodx>
#include <crxranks>

#pragma reqlib f1cs_auth
native bool:f1cs_is_verified(id);

new bool:g_bot[33];
new bool:g_dirty;

public plugin_init()
{
	register_plugin("F1CS Rank Bridge", "1.1", "F1CS")
	set_task(3.0, "push_all", 7310, _, _, "b")
	set_task(0.5, "push_dirty", 7311, _, _, "b")
}

public client_putinserver(id) { g_bot[id] = is_user_bot(id) ? true : false; g_dirty = true; }
public client_disconnected(id) { g_bot[id] = false; g_dirty = true; }

public crxranks_user_level_updated(id, level, bool:levelup) g_dirty = true

public crxranks_user_receive_xp(id, xp, CRXRanks_XPSources:source)
{
	if (source == CRXRANKS_XPS_ADMIN) return CRXRANKS_CONTINUE
	if (!is_user_bot(id) && !f1cs_is_verified(id)) return CRXRANKS_HANDLED
	return CRXRANKS_CONTINUE
}

public push_dirty() { if (g_dirty) push_all(); }

public push_all()
{
	g_dirty = false
	new tab[34]
	for (new i = 1; i <= 32; i++)
	{
		new c = '-'
		if (is_user_connected(i))
		{
			if (g_bot[i] || is_user_bot(i)) c = 'B'
			else if (f1cs_is_verified(i))
			{
				new lv = crxranks_get_user_level(i)
				if (lv >= 1 && lv <= 18) c = 'a' + lv
			}
		}
		tab[i - 1] = c
	}
	tab[32] = 0
	new pl[32], n; get_players(pl, n, "c")
	for (new k = 0; k < n; k++) client_cmd(pl[k], "metaui_ptab %s", tab)
}
