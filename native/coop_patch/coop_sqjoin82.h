/* coop_sqjoin82.h - lane 82, task 82h: SQJOIN, a friend's man joins his unit by the game's own kit path only while this
 * copy's men count of the unit is below the host's (research/2026-11-10-game-probe/lanes/lane_s21_82/design_m82_join.txt).
 * Included once by coop_patch.c, after coop_rallyst.h (it uses the squad lookup the MEN module found: MV.p_find).
 *
 * The site: SMUnit::equipMilitaryEquipment (4df8f70) calls SMUnit::turnToSoldierJoinSquad (4e26820, rcx = the man,
 * edx = the squad, this copy's handle) at 4df90b7 and does not read its result (rax is loaded again at 4df90bc). That
 * call is the game's own join of a called-up man who reached his kit (the kit path); the mod's names step and the
 * retinue's gather join through the reflected thunk's call (4afd67e), which never passes here. ON writes the call's
 * rel32 only (4 bytes at the E8 + 1, inside one aligned 8-byte block) so that it reaches a stub:
 *   push rcx rdx r8 r9; sub rsp,28h; mov rax,sq_hook; call rax; add rsp,28h; pop r9 r8 rdx rcx;
 *   test eax,eax; jz +1; ret (held: back after the call, the rest of the kit routine runs: he takes his kit);
 *   jmp [rip+0] -> the join's entry (passed: the return address stays the site's, JOINSEEN's "kit").
 * The rule (sq_hook, game thread only, under its own exception guard): the squad is in the table the Lua side sends
 * and this copy's men count of it NOW (Squad +20h through the game's own lookup 4d63100, MV.p_find, on the engine's
 * SquadComponent: the man's masterPtr +318h, then +2D0h; the lookup the join itself calls a moment later) is at or
 * above the host's count: held. Several men reaching their kit in one frame are counted one by one.
 *   SQJOIN ON | OFF              the call redirected / its 4 bytes back (OFF empties the table)
 *   SQJOIN SET <h>=<n>,...|-     the table: this copy's handle and the host's head count (at most 128); each SET
 *                                renews the lease (2 s: an older table holds nobody)
 *   SQJOIN TEST <h> <k>          the next k joins of squad h by the kit path are held whatever the count (the test)
 * A fault in the hook stops holding for the session (every call then passes). ALLOFF and the DLL going off restore the
 * 4 bytes and empty the table. The site is found by its own pattern (the signature table is full: 128) in the scan of
 * .text; the known build and JOINSQ (exactly one hit) are required, and the call must reach JOINSQ's entry.
 * Log (at the tick): "SQJOIN held ms= unit= squad= here= host= why=count|test tries=" for a man's first hold, and again
 * when his tries reach 10, 100, 1000 (the game sends a held man home again: see the design).
 * Status (the word "on" only while redirected; the host never turns it on):
 *   "SQJOIN off|on|faulted listed= lease= calls= passed= held= tests= stale= unlisted= nolook= other= faults= bad= logged="
 *   "SQHELD <unit>/<squad>/<first ms>/<last ms>/<tries>/<here>/<host> ..." (the last 16 men held, oldest first) */
#ifndef COOP_SQJOIN82_H
#define COOP_SQJOIN82_H

#define SQ_MAX       128
#define SQ_HELDN     16
#define SQ_RING      128
#define SQ_LEASE_MS  2000ull
#define SQ_LOGMAX    6000
#define SQ_UNIT_MASTER 0x318      /* SMUnit.masterPtr (the engine) */
#define SQ_ENG_COMP    0x2D0      /* the engine's SquadComponent (the join reads it there: 4e268b6, 4e2690a) */
#define SQ_OFF_MEN     0x20       /* the squad record's men count (RALLYST: RS_OFF_MEN) */
#define SQ_OFF_ID      0x64       /* the record's own handle (RALLYST: RS_OFF_ID) */
#define SQ_KIT_RVA     0x4df90b7u /* the call in the known build (only reported: the site is found by its pattern) */
/* from the call's E8 - 15: mov [rsi+0AE0h],1.0; mov edx,edi; mov rcx,rsi; call <join>; mov rax,[rsi+318h]; mov edx,edi;
 * mov rcx,[rax+2D0h]; call <GetSquad>; mov r8d,[rax+20h]; mov r9d,[rax+360h] (the ready test's two counts) */
static const uint8_t SQ_PAT[] = { 0xC7, 0x86, 0xE0, 0x0A, 0x00, 0x00, 0x00, 0x00, 0x80, 0x3F, 0x8B, 0xD7, 0x48, 0x8B, 0xCE,
                                  0xE8, 0, 0, 0, 0, 0x48, 0x8B, 0x86, 0x18, 0x03, 0x00, 0x00, 0x8B, 0xD7, 0x48, 0x8B, 0x88,
                                  0xD0, 0x02, 0x00, 0x00, 0xE8, 0, 0, 0, 0, 0x44, 0x8B, 0x40, 0x20, 0x44, 0x8B, 0x88, 0x60,
                                  0x03, 0x00, 0x00 };
#define SQ_PAT_E8   15            /* the join call's E8 in SQ_PAT */
#define SQ_PAT_WILD(i) (((i) >= 16 && (i) <= 19) || ((i) >= 37 && (i) <= 40))

typedef struct { int32_t h, host; } sq_ent;
typedef struct { uint64_t unit, first, last; int32_t squad, here, host; unsigned tries; } sq_held;
typedef struct { uint64_t ms, unit; int32_t squad, here, host; unsigned tries; uint8_t why; } sq_ev;   /* why 1 count, 2 test */
static struct {
    uint32_t found_rva; int found_hits;      /* set by the scan of .text (sqjoin_find) */
} SQF;
static struct {
    int avail; char why[160];
    uint8_t *site, *target, *stub;           /* the E8; the join's entry (the call's target); the stub */
    uint8_t rel_orig[4], rel_new[4];
    volatile LONG on, hold;                  /* on: the bytes redirected; hold: the rule may hold (a fault clears it) */
    int n; sq_ent e[SQ_MAX]; uint64_t setMs;
    int32_t testH; int testK;
    unsigned long long calls, passed, held, tests, stale, unlisted, nolook, other, faults;
    unsigned bad, sets, logged;
    int nheld, iheld; sq_held hl[SQ_HELDN];
    sq_ev ring[SQ_RING]; unsigned head, tail;
} SQ;

/* the scan of .text (the scan's thread, or the first tick): the kit path's join call by its own pattern */
static void sqjoin_find(const uint8_t *text, uint32_t text_rva, size_t len)
{
    size_t i, n = sizeof(SQ_PAT);
    int k;
    SQF.found_rva = 0; SQF.found_hits = 0;
    if (len < n) return;
    for (i = 0; i + n <= len; i++) {
        if (text[i] != 0xC7 || text[i + 1] != 0x86) continue;
        for (k = 2; k < (int)n; k++) if (!SQ_PAT_WILD(k) && text[i + (size_t)k] != SQ_PAT[k]) break;
        if (k < (int)n) continue;
        if (SQF.found_hits == 0) SQF.found_rva = text_rva + (uint32_t)i + SQ_PAT_E8;
        SQF.found_hits++;
    }
}

static uint64_t sq_ms(void)
{
    FILETIME ft; ULARGE_INTEGER u;
    GetSystemTimeAsFileTime(&ft); u.LowPart = ft.dwLowDateTime; u.HighPart = ft.dwHighDateTime;
    return (u.QuadPart - 116444736000000000ull) / 10000ull;
}

static int sqjoin_status(char *buf, size_t len)
{
    int n = 0, i;
    if (g_off) return _snprintf(buf, len, "SQJOIN unavailable dll is off\r\n");
    if (!SQ.avail) return _snprintf(buf, len, "SQJOIN unavailable %s\r\n", SQ.why);
    {   char lease[24];
        if (SQ.setMs) _snprintf(lease, sizeof(lease), "%llu", sq_ms() - SQ.setMs); else _snprintf(lease, sizeof(lease), "-");
        n += _snprintf(buf + n, len - (size_t)n, "SQJOIN %s listed=%d lease=%s calls=%llu passed=%llu held=%llu tests=%llu stale=%llu unlisted=%llu nolook=%llu other=%llu faults=%llu bad=%u logged=%u\r\nSQHELD",
                       !SQ.on ? "off" : SQ.hold ? "on" : "faulted", SQ.n, lease, SQ.calls, SQ.passed, SQ.held, SQ.tests, SQ.stale, SQ.unlisted,
                       SQ.nolook, SQ.other, SQ.faults, SQ.bad, SQ.logged); }
    for (i = 0; i < SQ.nheld; i++) {
        const sq_held *v = &SQ.hl[(SQ.iheld - SQ.nheld + i + SQ_HELDN) % SQ_HELDN];
        n += _snprintf(buf + n, len - (size_t)n, " %llX/%d/%llu/%llu/%u/%d/%d", v->unit, v->squad, v->first, v->last, v->tries, v->here, v->host);
    }
    if (!SQ.nheld) n += _snprintf(buf + n, len - (size_t)n, " -");
    n += _snprintf(buf + n, len - (size_t)n, "\r\n");
    return n < 0 ? 0 : n;
}

static int sqjoin_scan(void)
{
    int known = g_stamp == KNOWN_TIMESTAMP && g_imgsize == KNOWN_IMAGESIZE;
    uint8_t *ks = SQ.stub, kn[4];
    memcpy(kn, SQ.rel_new, 4);
    memset(&SQ, 0, sizeof(SQ)); SQ.stub = ks; memcpy(SQ.rel_new, kn, 4);
    if (!known) _snprintf(SQ.why, sizeof(SQ.why), "another game build (timestamp %X)", g_stamp);
    else if (g_hit[S_JOINSQ].hits != 1) _snprintf(SQ.why, sizeof(SQ.why), "JOINSQ signature has %d hits (need exactly 1)", g_hit[S_JOINSQ].hits);
    else if (SQF.found_hits != 1) _snprintf(SQ.why, sizeof(SQ.why), "the kit path's join call has %d hits (need exactly 1)", SQF.found_hits);
    else {
        uint8_t *e8 = g_base + SQF.found_rva, *entry = g_base + g_hit[S_JOINSQ].rva;
        int32_t rel; memcpy(&rel, e8 + 1, 4);
        if (e8[0] != 0xE8) _snprintf(SQ.why, sizeof(SQ.why), "the kit path's join call is no call");
        else if (((uintptr_t)(e8 + 1) & 7) + 4 > 8) _snprintf(SQ.why, sizeof(SQ.why), "the call's rel32 would cross an 8-byte block");
        else if (e8 + 5 + rel != entry && !(SQ.stub && e8 + 5 + rel == SQ.stub))
            _snprintf(SQ.why, sizeof(SQ.why), "the kit path's call does not reach JOINSQ's entry");
        else if (!MV.pace_avail || !MV.p_find) _snprintf(SQ.why, sizeof(SQ.why), "the squad lookup was not found (%s)", MV.avail ? MV.pace_why : MV.why);
        else {
            int32_t ro = (int32_t)((intptr_t)entry - (intptr_t)(e8 + 5));
            SQ.site = e8; SQ.target = entry; memcpy(SQ.rel_orig, &ro, 4); SQ.avail = 1;
        }
    }
    log_line("  SQJOIN %s %s (the kit path's join call %s at rva %X)", SQ.avail ? "available" : "unavailable", SQ.avail ? "" : SQ.why,
             SQF.found_hits == 1 ? "found" : "not found", SQF.found_rva);
    return SQ.avail;
}

/* this copy's men count of the squad now: the engine's SquadComponent through the game's own lookup; -1 if not readable */
static int32_t sq_men(uint8_t *unit, uint32_t squad)
{
    uint8_t *eng, *comp, *rec;
    if (!MV.p_find || !unit || !range_readable(unit + SQ_UNIT_MASTER, 8)) return -1;
    eng = *(uint8_t **)(unit + SQ_UNIT_MASTER);
    if (!eng || !range_readable(eng + SQ_ENG_COMP, 8)) return -1;
    comp = *(uint8_t **)(eng + SQ_ENG_COMP);
    if (!comp || ((uintptr_t)comp & 7) || !range_readable(comp, RS_COMP_BYTES)) return -1;
    rec = ((rs_find_fn)MV.p_find)((void *)comp, squad);
    if (!rec || !range_readable(rec, SQ_OFF_ID + 4)) return -1;
    if (*(const int32_t *)(rec + SQ_OFF_ID) != (int32_t)squad) return -1;
    return *(const int32_t *)(rec + SQ_OFF_MEN);
}

static void sq_note(uint8_t *unit, int32_t squad, int32_t here, int32_t host, uint8_t why)
{
    uint64_t now = sq_ms(), u = (uint64_t)(uintptr_t)unit;
    int i; sq_held *v = NULL; sq_ev *ev;
    for (i = 0; i < SQ.nheld; i++) {
        sq_held *x = &SQ.hl[(SQ.iheld - 1 - i + SQ_HELDN) % SQ_HELDN];
        if (x->unit == u && x->squad == squad && now - x->last < 60000ull) { v = x; break; }
    }
    if (v) { v->last = now; v->tries++; v->here = here; v->host = host; }
    else {
        v = &SQ.hl[SQ.iheld]; SQ.iheld = (SQ.iheld + 1) % SQ_HELDN; if (SQ.nheld < SQ_HELDN) SQ.nheld++;
        v->unit = u; v->squad = squad; v->first = v->last = now; v->tries = 1; v->here = here; v->host = host;
    }
    if (v->tries == 1 || v->tries == 10 || v->tries == 100 || v->tries == 1000) {
        ev = &SQ.ring[SQ.head % SQ_RING];
        ev->ms = now; ev->unit = u; ev->squad = squad; ev->here = here; ev->host = host; ev->tries = v->tries; ev->why = why;
        SQ.head++;
        if (SQ.head - SQ.tail > SQ_RING) SQ.tail = SQ.head - SQ_RING;
    }
    g_dirty = 1;
}

/* the hook: 1 = held (the stub returns at once), 0 = the join runs */
static int sq_event(uint8_t *unit, uint32_t squad)
{
    int i, idx = -1; int32_t host = -1, here;
    if (!SQ.on || !SQ.hold) return 0;
    if (!WD.tid || GetCurrentThreadId() != WD.tid) { InterlockedIncrement64((volatile LONG64 *)&SQ.other); return 0; }
    SQ.calls++;
    for (i = 0; i < SQ.n; i++) if (SQ.e[i].h == (int32_t)squad) { idx = i; break; }
    if (SQ.testK > 0 && SQ.testH == (int32_t)squad) {
        SQ.testK--; SQ.tests++; SQ.held++;
        sq_note(unit, (int32_t)squad, sq_men(unit, squad), idx >= 0 ? SQ.e[idx].host : -1, 2);
        return 1;
    }
    if (idx < 0) { SQ.unlisted++; return 0; }
    if (sq_ms() - SQ.setMs > SQ_LEASE_MS) { SQ.stale++; return 0; }
    host = SQ.e[idx].host;
    here = sq_men(unit, squad);
    if (here < 0) { SQ.nolook++; return 0; }
    if (here < host) { SQ.passed++; return 0; }
    SQ.held++;
    sq_note(unit, (int32_t)squad, here, host, 1);
    return 1;
}
static int sq_hook(uint8_t *unit, uint32_t squad)
{
    __try { return sq_event(unit, squad); }
    __except (EXCEPTION_EXECUTE_HANDLER) { SQ.faults++; InterlockedExchange(&SQ.hold, 0); return 0; }
}

/* the tick (game thread): the new holds to the log */
static void sqjoin_tick(void)
{
    while (SQ.tail != SQ.head) {
        const sq_ev *v = &SQ.ring[SQ.tail % SQ_RING];
        SQ.tail++;
        if (SQ.logged >= SQ_LOGMAX) continue;
        SQ.logged++;
        log_line("SQJOIN held ms=%llu unit=%llX squad=%d here=%d host=%d why=%s tries=%u", v->ms, v->unit, v->squad, v->here, v->host, v->why == 2 ? "test" : "count", v->tries);
    }
}

static int sq_make(void)
{
    static const uint8_t pre[]  = { 0x51, 0x52, 0x41, 0x50, 0x41, 0x51, 0x48, 0x83, 0xEC, 0x28, 0x48, 0xB8 };
    static const uint8_t post[] = { 0xFF, 0xD0, 0x48, 0x83, 0xC4, 0x28, 0x41, 0x59, 0x41, 0x58, 0x5A, 0x59, 0x85, 0xC0, 0x74, 0x01, 0xC3 };
    uint8_t *p = alloc_near(g_base, g_imgsize);
    void *fn = (void *)&sq_hook, *to = (void *)SQ.target;
    size_t n = 0; int32_t rel; DWORD old;
    if (!p) return 0;
    memcpy(p + n, pre, sizeof(pre)); n += sizeof(pre);
    memcpy(p + n, &fn, 8); n += 8;
    memcpy(p + n, post, sizeof(post)); n += sizeof(post);
    p[n++] = 0xFF; p[n++] = 0x25; p[n++] = 0; p[n++] = 0; p[n++] = 0; p[n++] = 0; memcpy(p + n, &to, 8); n += 8;
    rel = (int32_t)((intptr_t)p - (intptr_t)(SQ.site + 5));
    memcpy(SQ.rel_new, &rel, 4);
    if (!VirtualProtect(p, 0x1000, PAGE_EXECUTE_READ, &old)) { VirtualFree(p, 0, MEM_RELEASE); return 0; }
    FlushInstructionCache(GetCurrentProcess(), p, 0x1000);
    SQ.stub = p;
    log_line("SQJOIN: stub at %p (the kit path's join call %p, the join %p)", (void *)p, (void *)SQ.site, (void *)SQ.target);
    return 1;
}
static int sq_set(int on)
{
    char why[160]; int r = 1;
    if (on) {
        if (!SQ.stub && !sq_make()) { log_line("SQJOIN: no free memory near the game module for a stub"); return 0; }
        if (memcmp(SQ.site + 1, SQ.rel_new, 4) == 0) return 1;
        r = write_bytes(SQ.site + 1, SQ.rel_orig, SQ.rel_new, 4, why, sizeof(why));
    } else {
        if (!SQ.stub || memcmp(SQ.site + 1, SQ.rel_new, 4) != 0) return 1;
        r = write_bytes(SQ.site + 1, SQ.rel_new, SQ.rel_orig, 4, why, sizeof(why));
    }
    if (r != 1) { log_line("SQJOIN: the call not %s: %s", on ? "redirected" : "restored", why); if (r < 0) internal_failure("sqjoin write failed"); return 0; }
    return 1;
}
static void sqjoin_off(const char *why)
{
    if (!SQ.avail) return;
    __try { sqjoin_tick(); } __except (EXCEPTION_EXECUTE_HANDLER) { (void)0; }
    InterlockedExchange(&SQ.on, 0);
    sq_set(0);
    SQ.n = 0; SQ.setMs = 0; SQ.testK = 0;
    log_line("SQJOIN off (%s): calls %llu, passed %llu, held %llu", why, SQ.calls, SQ.passed, SQ.held);
    g_dirty = 1;
}
static void sqjoin_cmd(int argc, char **argv)
{
    int v;
    g_dirty = 1;
    if (!SQ.avail) { SQ.bad++; log_line("SQJOIN refused: unavailable (%s)", SQ.why); return; }
    if (argc == 2 && on_off(argv[1], &v)) {
        if (!v) { sqjoin_off("SQJOIN OFF"); return; }
        if (SQ.on && memcmp(SQ.site + 1, SQ.rel_new, 4) == 0) return;
        if (!WD.tid || GetCurrentThreadId() != WD.tid) { SQ.bad++; log_line("SQJOIN ON refused: not on the game thread"); return; }
        if (SQ.faults) { SQ.bad++; log_line("SQJOIN ON refused: the hook faulted (%llu)", SQ.faults); return; }
        InterlockedExchange(&SQ.hold, 1);
        InterlockedExchange(&SQ.on, 1);
        if (!sq_set(1)) { InterlockedExchange(&SQ.on, 0); SQ.avail = 0; _snprintf(SQ.why, sizeof(SQ.why), "the call could not be written"); return; }
        log_line("SQJOIN on (the kit path's joins held while this copy's men count is at the host's)");
        return;
    }
    if (argc == 3 && _stricmp(argv[1], "SET") == 0) {
        sq_ent t[SQ_MAX]; int n = 0;
        if (strcmp(argv[2], "-") != 0) {
            char *s = argv[2];
            while (*s) {
                char *e; long h = strtol(s, &e, 10), c;
                if (e == s || *e != '=' || n >= SQ_MAX) { SQ.bad++; log_line("SQJOIN SET refused: '%.60s' is not <handle>=<count>,...", argv[2]); return; }
                s = e + 1; c = strtol(s, &e, 10);
                if (e == s || (*e != ',' && *e != 0) || c < 0 || c > 100000 || h == 0) { SQ.bad++; log_line("SQJOIN SET refused: '%.60s' is not <handle>=<count>,...", argv[2]); return; }
                t[n].h = (int32_t)h; t[n].host = (int32_t)c; n++;
                s = *e ? e + 1 : e;
            }
        }
        memcpy(SQ.e, t, sizeof(t[0]) * (size_t)n); SQ.n = n; SQ.setMs = sq_ms(); SQ.sets++;
        return;
    }
    if (argc == 4 && _stricmp(argv[1], "TEST") == 0) {
        int h, k;
        if (!parse_i32(argv[2], &h) || h == 0 || !parse_i32(argv[3], &k) || k < 0 || k > 100) { SQ.bad++; log_line("SQJOIN TEST refused: needs <handle> <0..100>"); return; }
        SQ.testH = h; SQ.testK = k;
        log_line("SQJOIN TEST: the next %d joins of squad %d by the kit path are held", k, h);
        return;
    }
    SQ.bad++; log_line("SQJOIN refused: needs ON | OFF | SET <handle>=<count>,...|- | TEST <handle> <k>");
}

#endif
