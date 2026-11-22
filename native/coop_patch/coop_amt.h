/* ------------------------------------------------------------------ AMT (lane 88, round 9): the amounts on the ground on the host's word
 * (research\2026-11-10-game-probe\lanes\lane_s21_88\design_amount_hold.txt; the read: amtread\). Included by coop_patch.c.
 * A friend's own game changes a Resource's amount (+308h) at its own moments: a villager's take (one unit; at 0 the item
 * is removed or a felled tree becomes a log) and the regrowth of bushes, mushrooms and fish on its own days. With
 * AMT HOLD ON a friend's game changes no amount; the mod writes the host's.
 *   TAKEHOLD   in the unit's take (4dc93a0): "dec eax" (FF C8, TAKE_ANY + 47) -> "jmp +7" (EB 07) past the store
 *              "mov [r15+308h],eax": the amount stays; the game re-reads the field after the take, so an item is never
 *              removed or converted here. The take is otherwise the game's (the good into the villager's inventory).
 *   REGROW10   the regrowth every 10 days (4d712b0, REGROW10_P1 - 1): its first byte 4C -> C3 (ret).
 *   REGROWDAY  the daily growth (4d74700, REGROWDAY_P1 - 1): 4C -> C3.
 * All three or none: ON writes them in turn and puts back what it wrote if one fails. Each lies inside one aligned
 * 8-byte block (write_bytes); the state is read from the bytes. A lease like FELL HOLD's: no ON for AMT_LEASE_MS (90 s)
 * and the hold goes off by itself in the tick. OFF, ALLOFF and the DLL's restore put the game's bytes back.
 *   AMT HOLD ON|OFF          AMT HOLD LEASE <ms> (1000 to 600000, for the desk test)
 *   AMT CACHE <region> <res> Region::addBuildingToStorageCache(region, res, 0) (4c49280, STORCACHE): after the mod turned
 *                            a felled tree into a log on the host's word, as the game does after its own conversion.
 * Known build only. Status: "AMT available hold=on|off ons= offs= refused= expired= caches= cachebad= cachefaults=" */
#define AMT_TAKE_AT    47
#define AMT_LEASE_MS   90000ULL
#define AMT_SITES      3
static const uint8_t AMT_ORIG[AMT_SITES][2] = { { 0xFF, 0xC8 }, { 0x4C, 0 }, { 0x4C, 0 } };
static const uint8_t AMT_HOLD[AMT_SITES][2] = { { 0xEB, 0x07 }, { 0xC3, 0 }, { 0xC3, 0 } };
static const int AMT_LEN[AMT_SITES] = { 2, 1, 1 };
static const char *const AMT_NAME[AMT_SITES] = { "TAKEHOLD", "REGROW10", "REGROWDAY" };
typedef void (*storcache_fn)(void *region, void *res, uint8_t flag);
static struct { int avail; char why[160]; uint8_t *at[AMT_SITES]; uint8_t *cache; int cache_off;
                unsigned ons, offs, refused, expired, caches, cachebad, cachefaults; unsigned long long on_t, lease; } AMT;

static void amt_scan(int known)
{
    memset(&AMT, 0, sizeof(AMT));
    if (!known) _snprintf(AMT.why, sizeof(AMT.why), "another game build (timestamp %X)", g_stamp);
    else if (g_hit[S_TAKEANY].hits != 1) _snprintf(AMT.why, sizeof(AMT.why), "TAKE signature has %d hits (need exactly 1)", g_hit[S_TAKEANY].hits);
    else if (g_hit[S_REGROW10].hits != 1) _snprintf(AMT.why, sizeof(AMT.why), "REGROW10 signature has %d hits (need exactly 1)", g_hit[S_REGROW10].hits);
    else if (g_hit[S_REGROWDAY].hits != 1) _snprintf(AMT.why, sizeof(AMT.why), "REGROWDAY signature has %d hits (need exactly 1)", g_hit[S_REGROWDAY].hits);
    else if (g_hit[S_STORCACHE].hits != 1) _snprintf(AMT.why, sizeof(AMT.why), "STORCACHE signature has %d hits (need exactly 1)", g_hit[S_STORCACHE].hits);
    else {
        int k;
        AMT.at[0] = g_base + g_hit[S_TAKEANY].rva + AMT_TAKE_AT;
        AMT.at[1] = g_base + g_hit[S_REGROW10].rva - 1;
        AMT.at[2] = g_base + g_hit[S_REGROWDAY].rva - 1;
        AMT.cache = g_base + g_hit[S_STORCACHE].rva;
        AMT.avail = 1;
        for (k = 0; k < AMT_SITES; k++) {
            uintptr_t a = (uintptr_t)AMT.at[k];
            if (((a + (uintptr_t)AMT_LEN[k] - 1) & ~(uintptr_t)7) != (a & ~(uintptr_t)7)) {
                AMT.avail = 0; _snprintf(AMT.why, sizeof(AMT.why), "%s lies across an 8-byte block", AMT_NAME[k]); break;
            }
            if (memcmp(AMT.at[k], AMT_ORIG[k], (size_t)AMT_LEN[k]) != 0 && memcmp(AMT.at[k], AMT_HOLD[k], (size_t)AMT_LEN[k]) != 0) {
                AMT.avail = 0; _snprintf(AMT.why, sizeof(AMT.why), "%s holds neither the game's bytes nor the hold", AMT_NAME[k]); break;
            }
        }
    }
    log_line("  AMT %s %s", AMT.avail ? "available" : "unavailable", AMT.avail ? "" : AMT.why);
}
/* 1 = all three held, 0 = all three the game's, -1 = mixed or unavailable */
static int amt_state(void)
{
    int k, on = 0, off = 0;
    if (!AMT.avail) return -1;
    for (k = 0; k < AMT_SITES; k++) {
        if (memcmp(AMT.at[k], AMT_HOLD[k], (size_t)AMT_LEN[k]) == 0) on++;
        else if (memcmp(AMT.at[k], AMT_ORIG[k], (size_t)AMT_LEN[k]) == 0) off++;
    }
    return on == AMT_SITES ? 1 : off == AMT_SITES ? 0 : -1;
}
static void amt_set(int on)
{
    char why[160]; int k, r = 1, done = 0;
    g_dirty = 1;
    if (!AMT.avail) { AMT.refused++; log_line("AMT HOLD refused: unavailable (%s)", AMT.why); return; }
    if (amt_state() == (on ? 1 : 0)) return;
    for (k = 0; k < AMT_SITES; k++) {
        const uint8_t *from = on ? AMT_ORIG[k] : AMT_HOLD[k], *to = on ? AMT_HOLD[k] : AMT_ORIG[k];
        if (memcmp(AMT.at[k], to, (size_t)AMT_LEN[k]) == 0) continue;       /* (a site already as wanted) */
        r = write_bytes(AMT.at[k], from, to, AMT_LEN[k], why, sizeof(why));
        if (r != 1) break;
        done = k + 1;
    }
    if (r != 1) {
        int j; char why2[160];
        AMT.refused++;
        log_line("AMT HOLD %s FAILED at %s: %s; the sites written are put back", on ? "ON" : "OFF", AMT_NAME[k], why);
        for (j = done - 1; j >= 0 && on; j--) {                              /* ON failed: back to the game's bytes */
            if (memcmp(AMT.at[j], AMT_HOLD[j], (size_t)AMT_LEN[j]) == 0 && write_bytes(AMT.at[j], AMT_HOLD[j], AMT_ORIG[j], AMT_LEN[j], why2, sizeof(why2)) != 1)
                log_line("AMT HOLD: %s could not be put back: %s", AMT_NAME[j], why2);
        }
        if (r < 0) internal_failure("amt hold write failed");
        return;
    }
    if (on) AMT.ons++; else AMT.offs++;
    log_line("AMT HOLD %s (a friend's takes and regrowth change no amount%s)", on ? "on" : "off", on ? "" : ": back to the game's own");
}
static void amt_off(const char *why) { if (AMT.avail && amt_state() != 0) { log_line("AMT HOLD off (%s)", why); amt_set(0); } }
static void amt_tick(void)
{
    if (!AMT.avail || amt_state() != 1) return;
    if (GetTickCount64() - AMT.on_t >= (AMT.lease ? AMT.lease : AMT_LEASE_MS)) { AMT.expired++; amt_off("no ON within the lease"); }
}
static int amt_hex(const char *s, unsigned long long *v) { char *e; if (!s || !*s) return 0; *v = _strtoui64(s, &e, 16); return *e == 0 && *v != 0; }
static void amt_cache(int argc, char **argv)
{
    char why[200]; unsigned long long reg = 0, res = 0; DWORD code;
    g_dirty = 1;
    if (!AMT.avail || AMT.cache_off) { AMT.cachebad++; log_line("AMT CACHE refused: unavailable (%s)", AMT.cache_off ? "an earlier exception" : AMT.why); return; }
    if (argc != 4 || !amt_hex(argv[2], &reg) || !amt_hex(argv[3], &res)) { AMT.cachebad++; log_line("AMT CACHE refused: needs <hex region> <hex resource>"); return; }
    if (!comp_sane(reg, 0x200, why, sizeof(why))) { AMT.cachebad++; log_line("AMT CACHE refused: the region: %s", why); return; }
    if (!comp_sane(res, 0x330, why, sizeof(why))) { AMT.cachebad++; log_line("AMT CACHE refused: the resource: %s", why); return; }
    __try { ((storcache_fn)AMT.cache)((void *)(uintptr_t)reg, (void *)(uintptr_t)res, 0); AMT.caches++; }
    __except (EXCEPTION_EXECUTE_HANDLER) { code = GetExceptionCode(); AMT.cachefaults++; AMT.cache_off = 1; log_line("AMT CACHE: exception %08lX: not called again", code); return; }
    log_line("AMT CACHE %llX %llX: called", reg, res);
}
static void amt_cmd(int argc, char **argv)
{
    char *e; int v;
    g_dirty = 1;
    if (argc == 4 && _stricmp(argv[1], "HOLD") == 0 && _stricmp(argv[2], "LEASE") == 0) {
        unsigned long ms = strtoul(argv[3], &e, 10);
        if (*e || ms < 1000 || ms > 600000) { AMT.refused++; log_line("AMT HOLD LEASE refused: 1000 to 600000 ms"); }
        else { AMT.lease = ms; log_line("AMT HOLD LEASE %lu ms", ms); }
        return;
    }
    if (argc == 3 && _stricmp(argv[1], "HOLD") == 0 && on_off(argv[2], &v)) { if (v) AMT.on_t = GetTickCount64(); amt_set(v); return; }
    if (argc >= 2 && _stricmp(argv[1], "CACHE") == 0) { amt_cache(argc, argv); return; }
    AMT.refused++; log_line("AMT refused: AMT HOLD ON|OFF, AMT HOLD LEASE <ms> or AMT CACHE <region> <resource>");
}
static int amt_status(char *buf, size_t len)
{
    if (g_off) return _snprintf(buf, len, "AMT unavailable dll is off\r\n");
    if (!AMT.avail) return _snprintf(buf, len, "AMT unavailable %s\r\n", AMT.why);
    return _snprintf(buf, len, "AMT available hold=%s ons=%u offs=%u refused=%u expired=%u caches=%u cachebad=%u cachefaults=%u\r\n",
                     amt_state() == 1 ? "on" : amt_state() == 0 ? "off" : "mixed", AMT.ons, AMT.offs, AMT.refused, AMT.expired, AMT.caches, AMT.cachebad, AMT.cachefaults);
}
