/* coop_retkeep.h - lane 88, round 16: RETKEEP, a friend's ox keeps its timber cart when its own think finds no job.
 * Included once by coop_patch.c.
 *
 * Why (game runs l88K4, l88O1, l88O2 with UNEQSEEN; static read amtread/handcart_read.txt, ROUND 16): the friend's
 * ox loses its timber cart (345, Accessory +948h) by SMUnit::newTask_returnCart (4e15910, rcx = the unit), called from
 * the ox's own new-task routine (4de0230, the call at 4de15d5, return 4de15da) when it has no task and no job: with
 * the cart's owner building (dropsTo, +CC0h) 0 the routine's only act is unequip(ox, 4), the cart dropped where the
 * ox stands. On the host dropsTo is set (the game's own pickup sets it) and the same routine plans task 47, the park.
 * On a friend every cart comes from the cart module's give(), which sets no dropsTo. The cart module gave it back
 * 20 to 30 ms later; a reading in that gap saw a loose cart.
 *   RETKEEP ON | OFF       the entry hooked (its first instruction, 5 bytes, moved into a stub) / restored. ON counts
 *                          every call on a unit holding a cart (218, 345, 109) with dropsTo 0, by return address
 *   RETKEEP SKIP ON|OFF    with the hook on: a call from the OX site (OXRETCART) for a listed unit holding 345 with
 *                          dropsTo 0 returns at once (the ox keeps the cart; its think goes on: "ox go home", 17).
 *                          The other 12 sites that can reach the in-place drop are counted, not skipped.
 *   RETKEEP SKIP2 ON|OFF   (0.9.32, lane 88 round 18, lane 64's design_assignkeep.txt) with the hook on: a call from
 *                          Region::assignFamily's site (FAMRETCART, return 4C5B377: a family move, the game's or the
 *                          mod's) for a listed unit holding the hand cart (218) with dropsTo 0 returns at once (the
 *                          carrier keeps its cart; assignFamily goes on). Its own switch, refused when the site is missing.
 *   RETKEEP SET <unit hex>,...|-   the list (the host-named oxen's and hand-cart carriers' units on this copy, from the
 *                          cart module; each rule takes only its own good, so one list serves both)
 * The skip repeats at every think of a taskless ox: counted, and kept as one entry per unit and spell (RKLOG), never
 * logged per call. A fault in the hook keeps skipping off. ALLOFF restores the entry and empties the list.
 * Status: "RETKEEP off|count|on skip=on|off site=found|missing listed= calls= carts= skipped= faults= bad= skip2=on|off
 * site2=found|missing skipped2=",
 * "RKSEEN <rva>/<good>/<skip 0|1>x<n> ..." and "RKLOG <unit>/<rva>/<first ms>/<last ms>/<n> ..." (the last 16 spells). */
#define RK_LEN      5
#define RK_MAX      256       /* (0.9.32) oxen and hand-cart carriers together */
#define RK_SEEN_MAX 32
#define RK_LOG      16
#define RK_DROPSTO  0xCC0       /* SMUnit: the cart's owner building (0 = none) */
static const uint8_t RK_ORIG[RK_LEN] = { 0x48, 0x89, 0x7C, 0x24, 0x10 };
typedef struct { uint32_t rva; int32_t good; uint8_t skip; unsigned n; } rk_seen;
typedef struct { uint64_t unit, first, last; uint32_t rva; unsigned n; } rk_spell;
static struct {
    int avail; char why[160];
    uint8_t *entry, *stub; uint8_t jmp[RK_LEN];
    uint64_t oxret;             /* the ox site's return address (0 = not found) */
    uint64_t famret;            /* (0.9.32) Region::assignFamily's site's return address (0 = not found) */
    volatile LONG on, skip, skip2;
    unsigned long long skipped2;
    int n; uint64_t unit[RK_MAX];
    unsigned long long calls, carts, skipped, faults; unsigned bad; int latchSaid;
    int nseen; rk_seen seen[RK_SEEN_MAX];
    int nlog, ilog; rk_spell log[RK_LOG];
} RK;

static uint64_t rk_ms(void)
{
    FILETIME ft; ULARGE_INTEGER u;
    GetSystemTimeAsFileTime(&ft); u.LowPart = ft.dwLowDateTime; u.HighPart = ft.dwHighDateTime;
    return (u.QuadPart - 116444736000000000ull) / 10000ull;
}
static int retkeep_status(char *buf, size_t len)
{
    int n = 0, i, j, top[8], nt = 0;
    if (g_off) return _snprintf(buf, len, "RETKEEP unavailable dll is off\r\n");
    if (!RK.avail) return _snprintf(buf, len, "RETKEEP unavailable %s\r\n", RK.why);
    n += _snprintf(buf + n, len - (size_t)n, "RETKEEP %s skip=%s site=%s listed=%d calls=%llu carts=%llu skipped=%llu faults=%llu bad=%u skip2=%s site2=%s skipped2=%llu\r\nRKSEEN",
                   !RK.on ? "off" : (RK.skip || RK.skip2) ? "on" : "count", RK.skip ? "on" : "off", RK.oxret ? "found" : "missing", RK.n,
                   RK.calls, RK.carts, RK.skipped, RK.faults, RK.bad, RK.skip2 ? "on" : "off", RK.famret ? "found" : "missing", RK.skipped2);
    for (i = 0; i < RK.nseen && nt < 8; i++) {
        int best = -1;
        for (j = 0; j < RK.nseen; j++) {
            int k, used = 0;
            for (k = 0; k < nt; k++) if (top[k] == j) used = 1;
            if (!used && (best < 0 || RK.seen[j].n > RK.seen[best].n)) best = j;
        }
        if (best < 0) break;
        top[nt++] = best;
        n += _snprintf(buf + n, len - (size_t)n, " %X/%d/%ux%u", RK.seen[best].rva, RK.seen[best].good, RK.seen[best].skip, RK.seen[best].n);
    }
    n += _snprintf(buf + n, len - (size_t)n, "\r\nRKLOG");
    for (i = 0; i < RK.nlog; i++) {
        const rk_spell *v = &RK.log[(RK.ilog - RK.nlog + i + RK_LOG) % RK_LOG];
        n += _snprintf(buf + n, len - (size_t)n, " %llX/%X/%llu/%llu/%u", v->unit, v->rva, v->first, v->last, v->n);
    }
    n += _snprintf(buf + n, len - (size_t)n, "\r\n");
    return n < 0 ? 0 : n;
}

static int retkeep_scan(void)
{
    int known = g_stamp == KNOWN_TIMESTAMP && g_imgsize == KNOWN_IMAGESIZE;
    uint8_t *ks = RK.stub, kj[RK_LEN];
    memcpy(kj, RK.jmp, RK_LEN);
    memset(&RK, 0, sizeof(RK)); RK.stub = ks; memcpy(RK.jmp, kj, RK_LEN);
    if (!known) _snprintf(RK.why, sizeof(RK.why), "another game build (timestamp %X)", g_stamp);
    else if (g_hit[S_RETCART].hits != 1) _snprintf(RK.why, sizeof(RK.why), "RETCART signature has %d hits (need exactly 1)", g_hit[S_RETCART].hits);
    else {
        RK.entry = g_base + g_hit[S_RETCART].rva;
        if (memcmp(RK.entry, RK_ORIG, RK_LEN) != 0 && !(RK.stub && RK.entry[0] == 0xE9))
            _snprintf(RK.why, sizeof(RK.why), "the entry does not start with its known bytes");
        else if (((uintptr_t)RK.entry & 7) + RK_LEN > 8)
            _snprintf(RK.why, sizeof(RK.why), "the entry's first bytes would cross an 8-byte block");
        else RK.avail = 1;
        if (RK.avail && g_hit[S_OXRETCART].hits == 1) {
            const uint8_t *e8 = g_base + g_hit[S_OXRETCART].rva + 69;
            int32_t rel; memcpy(&rel, e8 + 1, 4);
            if (e8[0] == 0xE8 && e8 + 5 + rel == RK.entry) RK.oxret = (uint64_t)(uintptr_t)(e8 + 5);
        }
        /* (0.9.32) Region::assignFamily's call (its E8 38 bytes into the pattern; exactly one hit, aimed at the entry).
         * The instruction after it (mov rbx,[r14+318h]) does not read the call's result: the early return is safe. */
        if (RK.avail && g_hit[S_FAMRETCART].hits == 1) {
            const uint8_t *e8 = g_base + g_hit[S_FAMRETCART].rva + 38;
            int32_t rel; memcpy(&rel, e8 + 1, 4);
            if (e8[0] == 0xE8 && e8 + 5 + rel == RK.entry) RK.famret = (uint64_t)(uintptr_t)(e8 + 5);
        }
    }
    log_line("  RETKEEP %s %s (the ox site %s, the family-move site %s)", RK.avail ? "available" : "unavailable", RK.avail ? "" : RK.why, RK.oxret ? "found" : "missing", RK.famret ? "found" : "missing");
    return RK.avail;
}

static void rk_note(uint32_t rva, int32_t good, uint8_t skip)
{
    int i;
    for (i = 0; i < RK.nseen; i++) if (RK.seen[i].rva == rva && RK.seen[i].good == good && RK.seen[i].skip == skip) { RK.seen[i].n++; return; }
    if (RK.nseen < RK_SEEN_MAX) { rk_seen *s = &RK.seen[RK.nseen++]; s->rva = rva; s->good = good; s->skip = skip; s->n = 1; }
}
static void rk_spell_note(uint64_t unit, uint32_t rva)
{
    uint64_t now = rk_ms();
    if (RK.nlog > 0) {
        rk_spell *v = &RK.log[(RK.ilog - 1 + RK_LOG) % RK_LOG];
        if (v->unit == unit && v->rva == rva && now - v->last < 5000) { v->last = now; v->n++; return; }   /* the same spell */
    }
    {   rk_spell *v = &RK.log[RK.ilog];
        v->unit = unit; v->rva = rva; v->first = now; v->last = now; v->n = 1;
        RK.ilog = (RK.ilog + 1) % RK_LOG; if (RK.nlog < RK_LOG) RK.nlog++; }
}
/* the hook: unit = rcx, frame = { r9, r8, rdx, rcx, return address }. Returns 1 = return at once. */
static int rk_event(uint8_t *unit, uint64_t *frame)
{
    int32_t acc; uint64_t dropsTo; uint32_t rva; int i, listed = 0, skip = 0;
    if (!RK.on) return 0;
    if (!WD.tid || GetCurrentThreadId() != WD.tid) return 0;
    RK.calls++;
    if (!unit) return 0;
    memcpy(&acc, unit + KC_SLOT, 4); memcpy(&dropsTo, unit + RK_DROPSTO, 8);
    if (!(acc == 218 || acc == 345 || acc == 109) || dropsTo != 0) return 0;
    RK.carts++; g_dirty = 1;
    rva = (uint32_t)(frame[4] - (uint64_t)(uintptr_t)g_base);
    if (RK.skip && acc == 345 && RK.oxret && frame[4] == RK.oxret) {
        for (i = 0; i < RK.n; i++) if (RK.unit[i] == (uint64_t)(uintptr_t)unit) { listed = 1; break; }
        skip = listed;
    } else if (RK.skip2 && acc == 218 && RK.famret && frame[4] == RK.famret) {      /* (0.9.32) the family move */
        for (i = 0; i < RK.n; i++) if (RK.unit[i] == (uint64_t)(uintptr_t)unit) { listed = 1; break; }
        skip = listed ? 2 : 0;
    }
    rk_note(rva, acc, (uint8_t)skip);
    rk_spell_note((uint64_t)(uintptr_t)unit, rva);
    if (skip == 1) { RK.skipped++; return 1; }
    if (skip == 2) { RK.skipped2++; return 1; }
    return 0;
}
static int rk_hook(uint8_t *unit, uint64_t *frame)
{
    __try { return rk_event(unit, frame); }
    __except (EXCEPTION_EXECUTE_HANDLER) { RK.faults++; InterlockedExchange(&RK.skip, 0); InterlockedExchange(&RK.skip2, 0); return 0; }
}

/* stub: push rcx rdx r8 r9; sub rsp,28h; lea rdx,[rsp+28h]; mov rax,<hook>; call rax; add rsp,28h; pop r9 r8 rdx rcx;
 * test eax,eax; jz +1; ret; mov [rsp+10h],rdi; jmp [rip+0] -> entry + 5 */
static int rk_make(void)
{
    static const uint8_t pre[]  = { 0x51, 0x52, 0x41, 0x50, 0x41, 0x51, 0x48, 0x83, 0xEC, 0x28, 0x48, 0x8D, 0x54, 0x24, 0x28, 0x48, 0xB8 };
    static const uint8_t post[] = { 0xFF, 0xD0, 0x48, 0x83, 0xC4, 0x28, 0x41, 0x59, 0x41, 0x58, 0x5A, 0x59, 0x85, 0xC0, 0x74, 0x01, 0xC3 };
    uint8_t *p = alloc_near(g_base, g_imgsize), *resume = RK.entry + RK_LEN;
    void *fn = (void *)&rk_hook;
    size_t n = 0; int32_t rel; DWORD old;
    if (!p) return 0;
    memcpy(p + n, pre, sizeof(pre)); n += sizeof(pre);
    memcpy(p + n, &fn, 8); n += 8;
    memcpy(p + n, post, sizeof(post)); n += sizeof(post);
    memcpy(p + n, RK_ORIG, RK_LEN); n += RK_LEN;
    p[n++] = 0xFF; p[n++] = 0x25; p[n++] = 0; p[n++] = 0; p[n++] = 0; p[n++] = 0; memcpy(p + n, &resume, 8); n += 8;
    rel = (int32_t)((intptr_t)p - (intptr_t)(RK.entry + 5));
    RK.jmp[0] = 0xE9; memcpy(RK.jmp + 1, &rel, 4);
    if (!VirtualProtect(p, 0x1000, PAGE_EXECUTE_READ, &old)) { VirtualFree(p, 0, MEM_RELEASE); return 0; }
    FlushInstructionCache(GetCurrentProcess(), p, 0x1000);
    RK.stub = p;
    log_line("RETKEEP: stub at %p (newTask_returnCart %p)", (void *)p, (void *)RK.entry);
    return 1;
}
static int rk_set(int on)
{
    char w[160]; int r = 1;
    if (on) {
        if (!RK.stub && !rk_make()) { log_line("RETKEEP: no free memory near the game module for a stub"); return 0; }
        if (memcmp(RK.entry, RK.jmp, RK_LEN) == 0) return 1;
        r = write_bytes(RK.entry, RK_ORIG, RK.jmp, RK_LEN, w, sizeof(w));
    } else {
        if (!RK.stub || memcmp(RK.entry, RK.jmp, RK_LEN) != 0) return 1;
        r = write_bytes(RK.entry, RK.jmp, RK_ORIG, RK_LEN, w, sizeof(w));
    }
    if (r != 1) { log_line("RETKEEP: the entry not %s: %s", on ? "hooked" : "restored", w); if (r < 0) internal_failure("retkeep write failed"); return 0; }
    return 1;
}
static void retkeep_off(const char *why, int clear)
{
    if (!RK.avail) return;
    InterlockedExchange(&RK.skip, 0); InterlockedExchange(&RK.skip2, 0);
    InterlockedExchange(&RK.on, 0);
    rk_set(0);
    if (clear) RK.n = 0;
    log_line("RETKEEP off (%s): calls %llu, on carts %llu, skipped %llu", why, RK.calls, RK.carts, RK.skipped);
    g_dirty = 1;
}
static void retkeep_cmd(int argc, char **argv)
{
    int v;
    g_dirty = 1;
    if (!RK.avail) { RK.bad++; log_line("RETKEEP refused: unavailable (%s)", RK.why); return; }
    if (argc == 2 && on_off(argv[1], &v)) {
        if (!v) { retkeep_off("RETKEEP OFF", 0); return; }
        if (RK.on && memcmp(RK.entry, RK.jmp, RK_LEN) == 0) return;
        if (!WD.tid || GetCurrentThreadId() != WD.tid) { RK.bad++; log_line("RETKEEP ON refused: not on the game thread"); return; }
        InterlockedExchange(&RK.on, 1);
        if (!rk_set(1)) { InterlockedExchange(&RK.on, 0); RK.avail = 0; _snprintf(RK.why, sizeof(RK.why), "the entry could not be written"); return; }
        log_line("RETKEEP on (count only until SKIP ON)");
        return;
    }
    if (argc == 3 && _stricmp(argv[1], "SKIP") == 0 && on_off(argv[2], &v)) {
        if (v && !RK.oxret) { RK.bad++; log_line("RETKEEP SKIP ON refused: the ox site was not found"); return; }
        if (v && RK.faults) { if (!RK.latchSaid) { RK.latchSaid = 1; log_line("RETKEEP SKIP ON refused: the hook faulted (%llu), skipping stays off", RK.faults); } return; }
        if ((RK.skip != 0) != (v != 0)) log_line("RETKEEP SKIP %s", v ? "on" : "off");
        InterlockedExchange(&RK.skip, v ? 1 : 0);
        return;
    }
    if (argc == 3 && _stricmp(argv[1], "SKIP2") == 0 && on_off(argv[2], &v)) {      /* (0.9.32) */
        if (v && !RK.famret) { RK.bad++; log_line("RETKEEP SKIP2 ON refused: the family-move site was not found"); return; }
        if (v && RK.faults) { if (!RK.latchSaid) { RK.latchSaid = 1; log_line("RETKEEP SKIP2 ON refused: the hook faulted (%llu), skipping stays off", RK.faults); } return; }
        if ((RK.skip2 != 0) != (v != 0)) log_line("RETKEEP SKIP2 %s", v ? "on" : "off");
        InterlockedExchange(&RK.skip2, v ? 1 : 0);
        return;
    }
    if (argc == 3 && _stricmp(argv[1], "SET") == 0) {
        uint64_t u[RK_MAX]; int n = 0;
        if (strcmp(argv[2], "-") != 0) {
            char *s = argv[2];
            while (*s) {
                char *e; unsigned long long a = _strtoui64(s, &e, 16);
                if (e == s || (*e != ',' && *e != 0) || a == 0 || (a & 7) != 0 || n >= RK_MAX) { RK.bad++; log_line("RETKEEP SET refused: '%.40s' is not a unit list (hex,...)", argv[2]); return; }
                u[n++] = a; s = *e ? e + 1 : e;
            }
        }
        memcpy(RK.unit, u, sizeof(u[0]) * (size_t)n); RK.n = n;
        return;
    }
    RK.bad++; log_line("RETKEEP refused: needs ON | OFF | SKIP ON|OFF | SKIP2 ON|OFF | SET <unit hex>,...|-");
}
