// Character voice sets: replaces hit/headshot/death sounds for selected models (sound/f1cs_<set>/).
// Part of F1CS (https://github.com/duNa-isTaken/f1cs-cs16-web), GPL-3.0-or-later.

#include <amxmodx>
#include <fakemeta>
#include <cstrike>

new const SETS[][] = { "angelina" };

new const SKIN_MODEL[][] = {
    "angelina", "gothloli", "xiah", "jennifer", "mary", "alin",
    "sakura", "mirage", "soi", "isabella", "sonya", "ritsuka",

    "buffclass25s4tr", "buffclass25s3tr", "buffclass24s4tr", "buffclass23s3tr", "buffclass20s4tr", "buffclasspirategirl", "buffclass19s1ct", "buffclass23s2ct", "buffclass24s2ct", "buffclass25s4ct", "buffclasslycan", "buffclass24s1ct"
};
new const SKIN_SET[] = { 0, 0, 0, 0, 0, 0,  0, 0, 0, 0, 0, 0,  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 };

new const HIT[][]  = { "f_hit_flesh_1.wav", "f_hit_flesh_2.wav", "f_hit_flesh_3.wav" };
new const HEAD[][] = { "headshot1.wav", "headshot2.wav" };
new const DIE[][]  = { "die1.wav", "die2.wav", "die3.wav", "die4.wav" };

public plugin_precache() {
    new path[96];
    for (new s = 0; s < sizeof(SETS); s++) {
        for (new i = 0; i < sizeof(HIT); i++)  { formatex(path, charsmax(path), "f1cs_%s/%s", SETS[s], HIT[i]);  precache_sound(path); }
        for (new i = 0; i < sizeof(HEAD); i++) { formatex(path, charsmax(path), "f1cs_%s/%s", SETS[s], HEAD[i]); precache_sound(path); }
        for (new i = 0; i < sizeof(DIE); i++)  { formatex(path, charsmax(path), "f1cs_%s/%s", SETS[s], DIE[i]);  precache_sound(path); }
    }
}

public plugin_init() {
    register_plugin("F1CS Skin Sound", "1.2", "F1CS");
    register_forward(FM_EmitSound, "fw_emitsound");
}

set_of(id) {
    static model[32];
    cs_get_user_model(id, model, charsmax(model));
    for (new s = 0; s < sizeof(SKIN_MODEL); s++)
        if (equali(model, SKIN_MODEL[s])) return SKIN_SET[s];
    return -1;
}

public fw_emitsound(id, channel, const sample[], Float:volume, Float:attn, flags, pitch) {
    if (id < 1 || id > 32 || !is_user_connected(id)) return FMRES_IGNORED;
    if (!equal(sample, "player/", 7)) return FMRES_IGNORED;
    new s = set_of(id);
    if (s < 0) return FMRES_IGNORED;

    static path[96];

    if (equal(sample, "player/bhit_", 12))
        formatex(path, charsmax(path), "f1cs_%s/%s", SETS[s], HIT[random(sizeof(HIT))]);

    else if (equal(sample, "player/headshot", 15))
        formatex(path, charsmax(path), "f1cs_%s/%s", SETS[s], HEAD[random(sizeof(HEAD))]);

    else if (equal(sample, "player/die", 10) || equal(sample, "player/death", 12))
        formatex(path, charsmax(path), "f1cs_%s/%s", SETS[s], DIE[random(sizeof(DIE))]);
    else
        return FMRES_IGNORED;

    emit_sound(id, channel, path, volume, attn, flags, pitch);
    return FMRES_SUPERCEDE;
}
