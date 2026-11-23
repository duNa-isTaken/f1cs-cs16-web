// Hit / headshot / kill confirmation sounds, played only for the attacker (spk).
// Part of F1CS (https://github.com/duNa-isTaken/f1cs-cs16-web), GPL-3.0-or-later.

#include <amxmodx>
#include <csx>

new const SND_HIT[]  = "buttons/bell1";
new const SND_HS[]   = "weapons/headshot2";
new const SND_KILL[] = "buttons/button9";

public plugin_init() {
    register_plugin("F1CS Hit Sounds", "1.1", "F1CS");
}

bool:human(id) { return id >= 1 && id <= 32 && is_user_connected(id) && !is_user_bot(id); }

public client_damage(attacker, victim, damage, wpnindex, hitplace, TA) {
    if (attacker == victim || TA || !human(attacker)) return;
    if (hitplace == HIT_HEAD) {
        client_cmd(attacker, "spk %s", SND_HS);
    } else {
        new d = damage; if (d > 100) d = 100;
        new pitch = 140 - (d * 55) / 100;
        client_cmd(attacker, "spk ^"%s(p%d)^"", SND_HIT, pitch);
    }
}

public client_death(killer, victim, wpnindex, hitplace, TK) {
    if (killer == victim || TK || !human(killer)) return;
    client_cmd(killer, "spk %s", SND_KILL);
}

public f1cs_fake_death(killer, victim, wpn, hitplace, TK) { client_death(killer, victim, wpn, hitplace, TK); }
