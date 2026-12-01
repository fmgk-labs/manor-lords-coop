/* coop_fathold82.h - lane 82, task 82l: FATHOLD, the squad numbers a friend's player sees built from the host's values
 * (research/2026-11-10-game-probe/lanes/lane_s21_82/design_m82_l.txt). Included once by coop_patch.c, after
 * coop_ownhold82.h (it uses the squad lookup the MEN module found, MV.p_find, and sq_ms from coop_sqjoin82.h).
 *
 * THE STEP (a friend only): SquadComp::tickSquad (4d87a40) calls SquadComp::tickSquadSkills (4d8e1d0; rcx the
 * SquadComponent, edx the squad's handle, xmm2 dt as a double) at 4d88839: it moves each man's stamina (SMUnit +928h);
 * later in the same step 4d8d870 builds the squad's average stamina (record +228h, the army card's fatigue bar) and its
 * potential factors from the men's stamina. The mod (MU) writes the host's values on the men every tick; this copy's own
 * step moved them again before its average was built, so the bar showed values the host never had. ON writes the call's
 * rel32 only (4 bytes at the E8 + 1, inside one aligned 8-byte block) so that it reaches a stub: jmp [rip+0] -> ft_hook,
 * a C function of the routine's own shape. For a squad in the table each man's stamina is saved, the routine called,
 * and each man still at his place in the record's list gets his saved value back: every figure the step builds from
 * them afterwards is made of the host's values. Not listed, a stale table, an unreadable record, more than 256 men:
 * the routine runs as is (counted). Only the game thread; one squad at a time (a nested call passes).
 *   FATHOLD ON | OFF                the call redirected / its 4 bytes back (OFF empties both tables)
 *   FATHOLD SET <h>,<h>,...|-       the squads held (this copy's handles; at most 256); each SET renews the lease (2 s)
 * THE RECORD AT HOME AND THE NUMBERS NOT BUILT IN A STEP: with no man in it a squad has no step, so its record keeps
 * the numbers its last step left (a friend's own; the card still draws them); the combat numbers (att .. armorPierce,
 * +200h..+227h) are built only when a man's stats are rebuilt from his gear (equip, unequip, a spawn), on this copy
 * from its own gear and men. The host's record's numbers are written over this copy's at each native tick:
 *   FATHOLD AVG <h> <mask> <v0>,...,<v12>   the host's avgStats (13 floats in the record's order from +200h) for squad h
 *                                           (this copy's handle); mask: the members written (bit k = +200h + 4k);
 *                                           stamina (k 10) and morale (k 11) only while this copy's squad has no man;
 *                                           (task 82q, 0.9.42) mask bit 8192: stamina ALSO with men in it, while the squad
 *                                           is in the SET table and that table's lease is fresh (design_m82_q.txt: the
 *                                           step's own average came up to a step late, and under load over 3 s)
 *   FATHOLD AVG <h> -  |  FATHOLD AVG -     one entry out / all out (no lease: the mod takes them out)
 *   FATHOLD COMP <SquadComponent>           the component for the AVG writes (else the one the step was called with)
 * A fault in the hook or the tick's writes stops holding for the session (every call then passes, nothing written).
 * ALLOFF and the DLL going off restore the 4 bytes and empty the tables. The site is found by its own pattern in the scan
 * of .text; the known build is required, exactly one hit, and the call must reach a routine with tickSquadSkills' entry.
 * Status (the word "on" only while redirected; the host never turns it on):
 *   "FATHOLD off|on|faulted listed= lease= calls= held= put= stale= unlisted= nolook= big= other= nested= faults=
 *    bad= avg= avgput= avgmiss= comp= avglive=" (avglive: writes of the stamina with men; the
 *    field is also the word the Lua side reads to know this DLL takes the mask bit 8192) */
#ifndef COOP_FATHOLD82_H
#define COOP_FATHOLD82_H

#define FT_MAX        256
#define FT_MEN        256
#define FT_AVGMAX     128
#define FT_LEASE_MS   2000ull
#define FT_OFF_LIST   0x18        /* the record's men (an array of SMUnit*) */
#define FT_OFF_MEN    0x20        /* their count */
#define FT_OFF_ID     0x64        /* the record's own handle */
#define FT_OFF_AVG    0x200       /* avgStats: 13 floats att def block rangedAtt range shootingRange charge chargeStop Speed
                                     armorPierce stamina morale potential (the struct's order, read at run time in 82k) */
#define FT_AVG_N      13
#define FT_K_STAMINA  10
#define FT_K_MORALE   11
#define FT_M_STLIVE   (1u << FT_AVG_N)   /* (task 82q) mask bit 8192: stamina also with men (no 14th number: v[] stays 13) */
#define FT_MASK_LIM   (1 << (FT_AVG_N + 1))
#define FT_REC_BYTES  (FT_OFF_AVG + 4 * FT_AVG_N)
#define FT_UNIT_ST    0x928       /* SMUnit.stamina */
#define FT_SITE_RVA   0x4d88839u  /* the call in the known build (only reported: the site is found by its pattern) */
/* from 4d8882c: xorps xmm2,xmm2; mov edx,ebx; cvtss2sd xmm2,xmm15; mov rcx,r14; call <tickSquadSkills>; mov r8,[rbp-20h];
 * movaps xmm3,xmm15; mov edx,ebx; mov rcx,r14; call <calculateMorale> */
static const uint8_t FT_PAT[] = { 0x0F, 0x57, 0xD2, 0x8B, 0xD3, 0xF3, 0x41, 0x0F, 0x5A, 0xD7, 0x49, 0x8B, 0xCE, 0xE8, 0, 0, 0, 0,
                                  0x4C, 0x8B, 0x45, 0xE0, 0x41, 0x0F, 0x28, 0xDF, 0x8B, 0xD3, 0x49, 0x8B, 0xCE, 0xE8 };
#define FT_PAT_E8   13
#define FT_PAT_WILD(i) ((i) >= 14 && (i) <= 17)
/* tickSquadSkills' entry: mov [rsp+8],rbx; mov [rsp+10h],rsi; push rdi; sub rsp,80h; movaps [rsp+70h],xmm6; mov ebx,edx;
 * movaps xmm6,xmm2; mov rcx... (mov rsi,rcx); call <GetSquadMutable> */
static const uint8_t FT_TGT[] = { 0x48, 0x89, 0x5C, 0x24, 0x08, 0x48, 0x89, 0x74, 0x24, 0x10, 0x57, 0x48, 0x81, 0xEC, 0x80, 0x00,
                                  0x00, 0x00, 0x0F, 0x29, 0x74, 0x24, 0x70, 0x8B, 0xDA, 0x0F, 0x28, 0xF2, 0x48, 0x8B, 0xF1, 0xE8 };

typedef void (*ft_fn)(void *comp, uint32_t h, double dt);
typedef struct { int32_t h; uint32_t mask; uint32_t v[FT_AVG_N]; } ft_avg;
static struct {
    uint32_t found_rva; int found_hits;      /* set by the scan of .text (fathold_find) */
} FTF;
static struct {
    int avail; char why[160];
    uint8_t *site, *target, *stub;           /* the E8; tickSquadSkills' entry (the call's target); the stub */
    uint8_t rel_orig[4], rel_new[4];
    volatile LONG on, hold;                  /* on: the bytes redirected; hold: the rule may act (a fault clears it) */
    int n; int32_t e[FT_MAX]; uint64_t setMs;
    int navg; ft_avg avg[FT_AVGMAX];
    void *comp, *compLua;
    int busy;
    uint8_t *srec; int sn; uint8_t *su[FT_MEN]; uint32_t sv[FT_MEN];
    unsigned long long calls, held, put, stale, unlisted, nolook, big, other, nested, faults, avgput, avgmiss, avglive;
    unsigned bad;
} FT;

/* the scan of .text (the scan's thread, or the first tick): the call by its own pattern */
static void fathold_find(const uint8_t *text, uint32_t text_rva, size_t len)
{
    size_t i, n = sizeof(FT_PAT);
    int k;
    FTF.found_rva = 0; FTF.found_hits = 0;
    if (len < n) return;
    for (i = 0; i + n <= len; i++) {
        if (text[i] != 0x0F || text[i + 1] != 0x57 || text[i + 2] != 0xD2) continue;
        for (k = 3; k < (int)n; k++) if (!FT_PAT_WILD(k) && text[i + (size_t)k] != FT_PAT[k]) break;
        if (k < (int)n) continue;
        if (FTF.found_hits == 0) FTF.found_rva = text_rva + (uint32_t)i + FT_PAT_E8;
        FTF.found_hits++;
    }
}

static int fathold_status(char *buf, size_t len)
{
    char lease[24];
    if (g_off) return _snprintf(buf, len, "FATHOLD unavailable dll is off\r\n");
    if (!FT.avail) return _snprintf(buf, len, "FATHOLD unavailable %s\r\n", FT.why);
    if (FT.setMs) _snprintf(lease, sizeof(lease), "%llu", sq_ms() - FT.setMs); else _snprintf(lease, sizeof(lease), "-");
    return _snprintf(buf, len, "FATHOLD %s listed=%d lease=%s calls=%llu held=%llu put=%llu stale=%llu unlisted=%llu nolook=%llu big=%llu other=%llu nested=%llu faults=%llu bad=%u avg=%d avgput=%llu avgmiss=%llu comp=%d avglive=%llu\r\n",
                     !FT.on ? "off" : FT.hold ? "on" : "faulted", FT.n, lease, FT.calls, FT.held, FT.put, FT.stale, FT.unlisted, FT.nolook,
                     FT.big, FT.other, FT.nested, FT.faults, FT.bad, FT.navg, FT.avgput, FT.avgmiss, (FT.compLua || FT.comp) ? 1 : 0, FT.avglive);
}

static int fathold_scan(void)
{
    int known = g_stamp == KNOWN_TIMESTAMP && g_imgsize == KNOWN_IMAGESIZE;
    uint8_t *ks = FT.stub;
    memset(&FT, 0, sizeof(FT)); FT.stub = ks;
    if (!known) _snprintf(FT.why, sizeof(FT.why), "another game build (timestamp %X)", g_stamp);
    else if (FTF.found_hits != 1) _snprintf(FT.why, sizeof(FT.why), "the squad step's call of its skills routine has %d hits (need exactly 1)", FTF.found_hits);
    else {
        uint8_t *e8 = g_base + FTF.found_rva, *to;
        int32_t rel; memcpy(&rel, e8 + 1, 4);
        to = e8 + 5 + rel;
        if (e8[0] != 0xE8) _snprintf(FT.why, sizeof(FT.why), "the squad step's call is no call");
        else if (((uintptr_t)(e8 + 1) & 7) + 4 > 8) _snprintf(FT.why, sizeof(FT.why), "the call's rel32 would cross an 8-byte block");
        else if (!to || to < g_base || to + sizeof(FT_TGT) > g_base + g_imgsize || memcmp(to, FT_TGT, sizeof(FT_TGT)) != 0)
            _snprintf(FT.why, sizeof(FT.why), "the squad step's call does not reach a routine with tickSquadSkills' entry");
        else if (!MV.pace_avail || !MV.p_find) _snprintf(FT.why, sizeof(FT.why), "the squad lookup was not found (%s)", MV.avail ? MV.pace_why : MV.why);
        else {
            int32_t ro = (int32_t)((intptr_t)to - (intptr_t)(e8 + 5));
            FT.site = e8; FT.target = to; memcpy(FT.rel_orig, &ro, 4); FT.avail = 1;
        }
    }
    log_line("  FATHOLD %s %s (the squad step's call of tickSquadSkills %s at rva %X)", FT.avail ? "available" : "unavailable", FT.avail ? "" : FT.why,
             FTF.found_hits == 1 ? "found" : "not found", FTF.found_rva);
    return FT.avail;
}

/* the record of squad h through the game's own lookup, its id checked; NULL if not readable */
static uint8_t *ft_rec(void *comp, uint32_t h, size_t need)
{
    uint8_t *rec;
    if (!comp || ((uintptr_t)comp & 7) || !range_readable(comp, RS_COMP_BYTES)) return NULL;
    rec = ((rs_find_fn)MV.p_find)(comp, h);
    if (!rec || !range_readable(rec, need)) return NULL;
    if (*(const int32_t *)(rec + FT_OFF_ID) != (int32_t)h) return NULL;
    return rec;
}

/* before the routine: the men's stamina saved; the number saved (0: nothing held) */
static int ft_save(void *comp, uint32_t h)
{
    int i, idx = -1, cnt;
    uint8_t *rec, **list;
    FT.calls++;
    FT.comp = comp;
    for (i = 0; i < FT.n; i++) if (FT.e[i] == (int32_t)h) { idx = i; break; }
    if (idx < 0) { FT.unlisted++; return 0; }
    if (sq_ms() - FT.setMs > FT_LEASE_MS) { FT.stale++; return 0; }
    rec = ft_rec(comp, h, FT_OFF_ID + 4);
    if (!rec) { FT.nolook++; return 0; }
    cnt = *(const int32_t *)(rec + FT_OFF_MEN);
    if (cnt <= 0) return 0;                                   /* no man: the routine returns at once */
    if (cnt > FT_MEN) { FT.big++; return 0; }
    list = *(uint8_t ***)(rec + FT_OFF_LIST);
    if (!list || !range_readable(list, (size_t)cnt * 8)) { FT.nolook++; return 0; }
    for (i = 0; i < cnt; i++) {
        uint8_t *u = list[i];
        if (!u || !range_readable(u + FT_UNIT_ST, 4)) { FT.nolook++; return 0; }
        FT.su[i] = u; memcpy(&FT.sv[i], u + FT_UNIT_ST, 4);
    }
    FT.srec = rec; FT.sn = cnt; FT.held++;
    return cnt;
}

/* after the routine: each man still at his place gets his saved stamina back */
static void ft_put(void *comp, uint32_t h, int n)
{
    int i, cnt;
    uint8_t *rec = ft_rec(comp, h, FT_OFF_ID + 4), **list;
    if (!rec) { FT.nolook++; return; }
    cnt = *(const int32_t *)(rec + FT_OFF_MEN);
    list = *(uint8_t ***)(rec + FT_OFF_LIST);
    if (cnt > n) cnt = n;
    if (cnt <= 0 || !list || !range_readable(list, (size_t)cnt * 8)) return;
    for (i = 0; i < cnt; i++) {
        uint8_t *u = list[i]; uint32_t now;
        if (u != FT.su[i]) continue;
        memcpy(&now, u + FT_UNIT_ST, 4);
        if (now != FT.sv[i]) { memcpy(u + FT_UNIT_ST, &FT.sv[i], 4); FT.put++; }
    }
}

static int ft_save_guarded(void *comp, uint32_t h)
{
    __try { return ft_save(comp, h); }
    __except (EXCEPTION_EXECUTE_HANDLER) { FT.faults++; InterlockedExchange(&FT.hold, 0); return 0; }
}
static void ft_put_guarded(void *comp, uint32_t h, int n)
{
    __try { ft_put(comp, h, n); }
    __except (EXCEPTION_EXECUTE_HANDLER) { FT.faults++; InterlockedExchange(&FT.hold, 0); }
}

/* the stub's target: the routine's own shape (the caller converts dt to a double: cvtss2sd xmm2,xmm15). The game's
 * routine itself is called outside the guards: an exception of its own is not ours to take. */
static void ft_hook(void *comp, uint32_t h, double dt)
{
    int n = 0;
    if (FT.on && FT.hold) {
        if (!WD.tid || GetCurrentThreadId() != WD.tid) InterlockedIncrement64((volatile LONG64 *)&FT.other);
        else if (FT.busy) FT.nested++;
        else { FT.busy = 1; n = ft_save_guarded(comp, h); if (n <= 0) FT.busy = 0; }
    }
    ((ft_fn)(void *)FT.target)(comp, h, dt);
    if (n > 0) { ft_put_guarded(comp, h, n); FT.busy = 0; }
}

/* (task 82q) is squad h held now: in the SET table, and that table's lease fresh (ft_save's own test; no SET since OFF: no) */
static int ft_listed_fresh(int32_t h)
{
    int i;
    if (!FT.setMs || sq_ms() - FT.setMs > FT_LEASE_MS) return 0;
    for (i = 0; i < FT.n; i++) if (FT.e[i] == h) return 1;
    return 0;
}
/* the tick (game thread): the host's avgStats over this copy's record; stamina and morale only with no man in it;
 * (task 82q) stamina also with men when the entry's mask has FT_M_STLIVE and the squad is held now */
static void ft_avg_write(void)
{
    int i, k;
    void *comp = FT.compLua ? FT.compLua : FT.comp;
    if (!comp) return;
    for (i = 0; i < FT.navg; i++) {
        const ft_avg *a = &FT.avg[i];
        uint8_t *rec = ft_rec(comp, (uint32_t)a->h, FT_REC_BYTES);
        int32_t men; int live;
        if (!rec) { FT.avgmiss++; continue; }
        men = *(const int32_t *)(rec + FT_OFF_MEN);
        live = men > 0 && (a->mask & FT_M_STLIVE) && ft_listed_fresh(a->h);
        for (k = 0; k < FT_AVG_N; k++) {
            uint32_t now;
            if (!(a->mask & (1u << k))) continue;
            if (k == FT_K_MORALE && men != 0) continue;
            if (k == FT_K_STAMINA && men != 0 && !live) continue;
            memcpy(&now, rec + FT_OFF_AVG + 4 * k, 4);
            if (now != a->v[k]) { memcpy(rec + FT_OFF_AVG + 4 * k, &a->v[k], 4); FT.avgput++; if (k == FT_K_STAMINA && men != 0) FT.avglive++; }
        }
    }
}
static void fathold_tick(void)
{
    if (!FT.avail || !FT.on || !FT.hold || FT.navg == 0) return;
    if (!WD.tid || GetCurrentThreadId() != WD.tid) return;
    __try { ft_avg_write(); }
    __except (EXCEPTION_EXECUTE_HANDLER) { FT.faults++; InterlockedExchange(&FT.hold, 0); }
}

/* the stub (jmp [rip+0] -> ft_hook) near the module; the call's new rel32 to it (again for each site: a test's
 * second image has its own) */
static int ft_make(void)
{
    uint8_t *p;
    void *fn = (void *)&ft_hook;
    DWORD old;
    long long d;
    if (FT.stub) {
        d = (long long)((intptr_t)FT.stub - (intptr_t)(FT.site + 5));
        if (d >= INT32_MIN && d <= INT32_MAX) { int32_t rel = (int32_t)d; memcpy(FT.rel_new, &rel, 4); return 1; }
    }
    p = alloc_near(g_base, g_imgsize);
    if (!p) return 0;
    p[0] = 0xFF; p[1] = 0x25; p[2] = 0; p[3] = 0; p[4] = 0; p[5] = 0; memcpy(p + 6, &fn, 8);
    d = (long long)((intptr_t)p - (intptr_t)(FT.site + 5));
    if (d < INT32_MIN || d > INT32_MAX) { VirtualFree(p, 0, MEM_RELEASE); return 0; }
    { int32_t rel = (int32_t)d; memcpy(FT.rel_new, &rel, 4); }
    if (!VirtualProtect(p, 0x1000, PAGE_EXECUTE_READ, &old)) { VirtualFree(p, 0, MEM_RELEASE); return 0; }
    FlushInstructionCache(GetCurrentProcess(), p, 0x1000);
    FT.stub = p;
    log_line("FATHOLD: stub at %p (the squad step's call %p, tickSquadSkills %p)", (void *)p, (void *)FT.site, (void *)FT.target);
    return 1;
}
static int ft_set(int on)
{
    char why[160]; int r = 1;
    if (on) {
        if (!ft_make()) { log_line("FATHOLD: no free memory near the game module for a stub"); return 0; }
        if (memcmp(FT.site + 1, FT.rel_new, 4) == 0) return 1;
        r = write_bytes(FT.site + 1, FT.rel_orig, FT.rel_new, 4, why, sizeof(why));
    } else {
        if (!FT.stub || memcmp(FT.site + 1, FT.rel_orig, 4) == 0) return 1;
        r = write_bytes(FT.site + 1, FT.rel_new, FT.rel_orig, 4, why, sizeof(why));
    }
    if (r != 1) { log_line("FATHOLD: the call not %s: %s", on ? "redirected" : "restored", why); if (r < 0) internal_failure("fathold write failed"); return 0; }
    return 1;
}
static void fathold_off(const char *why)
{
    if (!FT.avail) return;
    InterlockedExchange(&FT.on, 0);
    ft_set(0);
    FT.n = 0; FT.setMs = 0; FT.navg = 0; FT.compLua = NULL; FT.busy = 0;
    log_line("FATHOLD off (%s): calls %llu, held %llu, put %llu, avgput %llu", why, FT.calls, FT.held, FT.put, FT.avgput);
    g_dirty = 1;
}
/* "FATHOLD AVG <h> <mask> <v0>,...,<v12>": 1 = taken */
static int ft_avg_cmd(int argc, char **argv)
{
    int h, mask, i, k;
    ft_avg a; char *s;
    if (argc == 3 && strcmp(argv[2], "-") == 0) { FT.navg = 0; return 1; }
    if (argc == 4 && strcmp(argv[3], "-") == 0) {
        if (!parse_i32(argv[2], &h) || h == 0) return 0;
        for (i = 0; i < FT.navg; i++) if (FT.avg[i].h == h) { FT.avg[i] = FT.avg[--FT.navg]; break; }
        return 1;
    }
    if (argc != 5 || !parse_i32(argv[2], &h) || h == 0 || !parse_i32(argv[3], &mask) || mask < 0 || mask >= FT_MASK_LIM) return 0;
    memset(&a, 0, sizeof(a)); a.h = h; a.mask = (uint32_t)mask;
    s = argv[4];
    for (k = 0; k < FT_AVG_N; k++) {
        char *e; double d = strtod(s, &e); float f;
        if (e == s || (k < FT_AVG_N - 1 && *e != ',') || (k == FT_AVG_N - 1 && *e != 0) || !(d == d) || d > 1e9 || d < -1e9) return 0;
        f = (float)d; memcpy(&a.v[k], &f, 4);
        s = *e ? e + 1 : e;
    }
    for (i = 0; i < FT.navg; i++) if (FT.avg[i].h == h) { FT.avg[i] = a; return 1; }
    if (FT.navg >= FT_AVGMAX) return 0;
    FT.avg[FT.navg++] = a;
    return 1;
}
static void fathold_cmd(int argc, char **argv)
{
    int v;
    g_dirty = 1;
    if (!FT.avail) { FT.bad++; log_line("FATHOLD refused: unavailable (%s)", FT.why); return; }
    if (argc == 2 && on_off(argv[1], &v)) {
        if (!v) { fathold_off("FATHOLD OFF"); return; }
        if (FT.on && memcmp(FT.site + 1, FT.rel_new, 4) == 0) return;
        if (!WD.tid || GetCurrentThreadId() != WD.tid) { FT.bad++; log_line("FATHOLD ON refused: not on the game thread"); return; }
        if (FT.faults) { FT.bad++; log_line("FATHOLD ON refused: the hook faulted (%llu)", FT.faults); return; }
        InterlockedExchange(&FT.hold, 1);
        InterlockedExchange(&FT.on, 1);
        if (!ft_set(1)) { InterlockedExchange(&FT.on, 0); FT.avail = 0; _snprintf(FT.why, sizeof(FT.why), "the call could not be written"); return; }
        log_line("FATHOLD on (a listed squad's men keep their stamina through this copy's own squad step)");
        return;
    }
    if (argc == 3 && _stricmp(argv[1], "SET") == 0) {
        int32_t t[FT_MAX]; int n = 0;
        if (strcmp(argv[2], "-") != 0) {
            char *s = argv[2];
            while (*s) {
                char *e; long h = strtol(s, &e, 10);
                if (e == s || (*e != ',' && *e != 0) || h == 0 || n >= FT_MAX) { FT.bad++; log_line("FATHOLD SET refused: '%.60s' is not <handle>,<handle>,...", argv[2]); return; }
                t[n++] = (int32_t)h;
                s = *e ? e + 1 : e;
            }
        }
        memcpy(FT.e, t, sizeof(t[0]) * (size_t)n); FT.n = n; FT.setMs = sq_ms();
        return;
    }
    if (argc >= 3 && _stricmp(argv[1], "AVG") == 0) {
        if (!ft_avg_cmd(argc, argv)) { FT.bad++; log_line("FATHOLD AVG refused: needs <handle> <mask 0..16383> <13 numbers>, <handle> - or -"); }
        return;
    }
    if (argc == 3 && _stricmp(argv[1], "COMP") == 0) {
        unsigned long long addr = 0; char why[160];
        if (!parse_u64(argv[2], &addr) || !comp_sane(addr, RS_COMP_BYTES, why, sizeof(why))) { FT.bad++; log_line("FATHOLD COMP refused: %s", addr ? "not a component" : "needs <address>"); return; }
        FT.compLua = (void *)(uintptr_t)addr;
        return;
    }
    FT.bad++; log_line("FATHOLD refused: needs ON | OFF | SET <handle>,...|- | AVG ... | COMP <address>");
}

#endif
