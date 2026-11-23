// Forces cl_dlmax 32000 in every client's userinfo so the server never splits packets (avoids a crash in
// the fragment path of some Xash builds).
// Part of F1CS (https://github.com/duNa-isTaken/f1cs-cs16-web), GPL-3.0-or-later.

#include <amxmodx>

#define DLMAX "32000"

public plugin_init() {
    register_plugin("F1CS NetFix", "1.0", "F1CS");
}

fix(id, const where[]) {
    new v[16]; get_user_info(id, "cl_dlmax", v, charsmax(v));
    if (str_to_num(v) < 32000) {
        log_amx("[F1CS-NET] %s id=%d cl_dlmax=%s -> %s", where, id, v, DLMAX);
        set_user_info(id, "cl_dlmax", DLMAX);
    }
}
public client_connect(id)    { fix(id, "connect"); }
public client_putinserver(id){ fix(id, "putin"); }
public client_infochanged(id){ if (is_user_connected(id)) fix(id, "info"); }
