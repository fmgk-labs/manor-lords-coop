/* coop_fleeend82.h - lane 82, task 82r: FLEEEND, a friend's game ends a fleeing squad by itself only when the host's
 * list no longer holds that squad (research/2026-11-10-game-probe/lanes/lane_s21_82/design_m82_r.txt). Included once by
 * coop_patch.c, after coop_fathold82.h (it uses sq_ms of coop_sqjoin82.h).
 *
 * Why (game run l89ac): a routed brigand squad was ended by the friend's own game 1.3 s before the host's game ended
 * its own (8 men gone on the friend first). READ: SquadComp::updateFleeingSquad (4d812a0; rcx = the SquadComponent,
 * edx = the squad's handle, kept in ebx; its only caller is the squad's own tick) has three ends, each on this copy's
 * own squad at this copy's own place:
 *   A  4d81573  call 4cadb90 (engine, company)     off the map and the only squad of its company: the company ends
 *   B  4d81591  call 4b03800 (comp+138h, &handle)  off the map, any other squad: into the component's remove list
 *   C  4d81625  call RequestDisbandSquad (4d7f9b0) inside a region at its flee target (no reformable owner)
 * ON redirects the three calls to stubs of this DLL (no entry is hooked, no game routine is called in a new way):
 *   A, B: the call's rel32 only (4 bytes inside one aligned 8-byte block). Stub: push rcx rdx r8 r9; sub rsp,28h;
 *         mov ecx,ebx; mov edx,<site>; mov rax,fe_hook; call rax; add rsp,28h; pop r9 r8 rdx rcx; test eax,eax; jz +1;
 *         ret (held: back after the call, where the game jumps to the routine's end); jmp [rip] -> the call's target.
 *   C:    its rel32 lies across an 8-byte block, so the five bytes before the call (4d81620: "mov edx,ebx; mov
 *         rcx,rdi", a jump target at its first byte only) become a jmp to stub C: sub rsp,20h; mov ecx,ebx; mov edx,3;
 *         mov rax,fe_hook; call rax; add rsp,20h; test eax,eax; jnz held; mov edx,ebx; mov rcx,rdi; jmp [rip] -> the
 *         call (4d81625, the game's own); held: jmp [rip] -> the routine's end (4d8180b: it restores r12..r15 and
 *         returns), which also skips the block after the call (it appends a name to a list of the squad's first man).
 * The rule (fe_hook, game thread only, under its own exception guard): the squad is in the table the Lua side sends
 * (the squads the host's last full list held) and the table's lease is fresh: held. Anything else passes: the game ends
 * the squad as it does without this module.
 *   FLEEEND ON | WATCH | OFF     redirected and holding / redirected, counting only (what ON would hold: "seen") /
 *                                the bytes back (OFF empties the table)
 *   FLEEEND SET <h>,<h>,...|-    the table: this copy's handles (at most 256); each SET renews the lease (2 s: an
 *                                older table holds nobody)
 * A fault in the hook stops holding for the session. ALLOFF and the DLL going off restore the bytes and empty the
 * table. The sites are found by ONE pattern over 4d81560..4d81633 (the rel32s, the five bytes of C and P3b's call are
 * wild); the known build and exactly one hit are required.
 * Log (at the tick): "FLEEEND held|seen|pass ms= squad= site=A|B|C why= tries=" (a held squad at its first hold and at
 * its 10th, 100th, 1000th; every seen and every pass).
 * Status (the word "on" only while holding; the host never turns it on):
 *   "FLEEEND off|on|watch|faulted listed= lease= calls= held=a/b/c seen=a/b/c unlisted=a/b/c stale= other= faults=
 *    bad= sets= logged="
 *   "FEHELD <squad>/<site>/<first ms>/<last ms>/<tries> ..." (the last 16 squads held or seen, oldest first) */
#ifndef COOP_FLEEEND82_H
#define COOP_FLEEEND82_H

#define FE_MAX       256
#define FE_HELDN     16
#define FE_RING      128
#define FE_LEASE_MS  2000ull
#define FE_LOGMAX    4000
#define FE_RVA       0x4d81560u   /* the pattern's first byte in the known build (only reported) */
#define FE_A_E8      0x13         /* offsets in the pattern */
#define FE_B_E8      0x31
#define FE_C_AT      0xC0         /* "mov edx,ebx; mov rcx,rdi" before the call */
#define FE_C_E8      0xC5
#define FE_END_JMP   0xBB         /* "jmp <the routine's end>" after P3b's call */
static const uint8_t FE_PAT[] = {
    0x41, 0x83, 0xFE, 0x01, 0x75, 0x17, 0x8B, 0x96, 0x4C, 0x01, 0x00, 0x00, 0x48, 0x8B, 0x8F, 0x58, 0x01, 0x00, 0x00, 0xE8,
    0x00, 0x00, 0x00, 0x00, 0xE9, 0x8E, 0x02, 0x00, 0x00, 0x48, 0x8D, 0x8F, 0x38, 0x01, 0x00, 0x00, 0x89, 0x9D, 0xB0, 0x00,
    0x00, 0x00, 0x48, 0x8D, 0x95, 0xB0, 0x00, 0x00, 0x00, 0xE8, 0x00, 0x00, 0x00, 0x00, 0xE9, 0x70, 0x02, 0x00, 0x00, 0xF2,
    0x0F, 0x10, 0x8E, 0x98, 0x00, 0x00, 0x00, 0xF2, 0x0F, 0x10, 0x86, 0xA0, 0x00, 0x00, 0x00, 0xF2, 0x0F, 0x5C, 0x86, 0x00,
    0x04, 0x00, 0x00, 0xF2, 0x0F, 0x5C, 0x8E, 0xF8, 0x03, 0x00, 0x00, 0xF2, 0x0F, 0x59, 0xC0, 0xF2, 0x0F, 0x59, 0xC9, 0xF2,
    0x0F, 0x58, 0xC1, 0x66, 0x0F, 0x2F, 0x05, 0x00, 0x00, 0x00, 0x00, 0x0F, 0x83, 0xD8, 0x00, 0x00, 0x00, 0x4D, 0x85, 0xFF,
    0x74, 0x46, 0x45, 0x38, 0xB7, 0x80, 0x0B, 0x00, 0x00, 0x75, 0x3D, 0x44, 0x39, 0xB6, 0x4C, 0x01, 0x00, 0x00, 0x7D, 0x34,
    0x48, 0x8B, 0x8F, 0x58, 0x01, 0x00, 0x00, 0xE8, 0x00, 0x00, 0x00, 0x00, 0xF3, 0x0F, 0x10, 0x8E, 0xC0, 0x03, 0x00, 0x00,
    0xF3, 0x0F, 0x5C, 0xC8, 0x0F, 0x2F, 0x0D, 0x00, 0x00, 0x00, 0x00, 0x0F, 0x86, 0xFA, 0x01, 0x00, 0x00, 0x8B, 0xD3, 0x48,
    0x8B, 0xCF, 0x00, 0x00, 0x00, 0x00, 0x00, 0xE9, 0xEB, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xE8, 0x00, 0x00,
    0x00, 0x00, 0x8B, 0xD3, 0x48, 0x8B, 0xCF, 0xE8, 0x00, 0x00, 0x00, 0x00 };
#define FE_PAT_WILD(i) (((i) >= 0x14 && (i) <= 0x17) || ((i) >= 0x32 && (i) <= 0x35) || ((i) >= 0x6B && (i) <= 0x6E) || \
                        ((i) >= 0x94 && (i) <= 0x97) || ((i) >= 0xA7 && (i) <= 0xAA) || ((i) >= 0xB6 && (i) <= 0xBA) || \
                        ((i) >= 0xC0 && (i) <= 0xC4) || ((i) >= 0xC6 && (i) <= 0xC9) || ((i) >= 0xD0 && (i) <= 0xD3))
static const uint8_t FE_C_ORIG[5] = { 0x8B, 0xD3, 0x48, 0x8B, 0xCF };

typedef struct { int32_t squad; uint8_t site, what; uint64_t first, last; unsigned tries; } fe_held;
typedef struct { uint64_t ms; int32_t squad; uint8_t site, what; unsigned tries; } fe_ev;   /* what: 1 held, 2 seen, 3 pass unlisted, 4 pass stale */
static struct {
    uint32_t found_rva; int found_hits;      /* set by the scan of .text (fleeend_find) */
} FEF;
static struct {
    int avail; char why[160];
    uint8_t *pat, *stub, *stub_pat;          /* the pattern's first byte in the module; the stubs' page and the pattern address it was made for */
    uint8_t *tgtA, *tgtB, *end;              /* A's and B's own call targets; the routine's end */
    uint8_t a_orig[4], a_new[4], b_orig[4], b_new[4], c_new[5];
    volatile LONG on, hold;                  /* on: 0 off, 1 holding, 2 watching (the bytes redirected for 1 and 2); hold: a fault clears it */
    int n; int32_t e[FE_MAX]; uint64_t setMs;
    unsigned long long calls, held[3], seen[3], unlisted[3], stale, other, faults;
    unsigned bad, sets, logged;
    int nheld, iheld; fe_held hl[FE_HELDN];
    fe_ev ring[FE_RING]; unsigned head, tail;
    char last[3072];                         /* the last SET's text: the same table again (every 0.5 s) is not a log line */
} FE;

/* "FLEEEND SET <the table as it is>": the lease's renewal, kept out of the log (a changed table is logged) */
static int fe_quiet_cmd(const char *line)
{
    return _strnicmp(line, "FLEEEND SET ", 12) == 0 && FE.setMs && strcmp(line + 12, FE.last) == 0;
}

/* the scan of .text (the scan's thread, or the first tick): the three ends by one pattern */
static void fleeend_find(const uint8_t *text, uint32_t text_rva, size_t len)
{
    size_t i, n = sizeof(FE_PAT);
    int k;
    FEF.found_rva = 0; FEF.found_hits = 0;
    if (len < n) return;
    for (i = 0; i + n <= len; i++) {
        if (text[i] != 0x41 || text[i + 1] != 0x83 || text[i + 2] != 0xFE) continue;
        for (k = 3; k < (int)n; k++) if (!FE_PAT_WILD(k) && text[i + (size_t)k] != FE_PAT[k]) break;
        if (k < (int)n) continue;
        if (FEF.found_hits == 0) FEF.found_rva = text_rva + (uint32_t)i;
        FEF.found_hits++;
    }
}

static int fleeend_status(char *buf, size_t len)
{
    int n = 0, i;
    char lease[24];
    if (g_off) return _snprintf(buf, len, "FLEEEND unavailable dll is off\r\n");
    if (!FE.avail) return _snprintf(buf, len, "FLEEEND unavailable %s\r\n", FE.why);
    if (FE.setMs) _snprintf(lease, sizeof(lease), "%llu", sq_ms() - FE.setMs); else _snprintf(lease, sizeof(lease), "-");
    n += _snprintf(buf + n, len - (size_t)n, "FLEEEND %s listed=%d lease=%s calls=%llu held=%llu/%llu/%llu seen=%llu/%llu/%llu unlisted=%llu/%llu/%llu stale=%llu other=%llu faults=%llu bad=%u sets=%u logged=%u\r\nFEHELD",
                   !FE.on ? "off" : !FE.hold ? "faulted" : FE.on == 2 ? "watch" : "on", FE.n, lease, FE.calls, FE.held[0], FE.held[1], FE.held[2],
                   FE.seen[0], FE.seen[1], FE.seen[2], FE.unlisted[0], FE.unlisted[1], FE.unlisted[2], FE.stale, FE.other, FE.faults, FE.bad, FE.sets, FE.logged);
    for (i = 0; i < FE.nheld; i++) {
        const fe_held *v = &FE.hl[(FE.iheld - FE.nheld + i + FE_HELDN) % FE_HELDN];
        n += _snprintf(buf + n, len - (size_t)n, " %d/%c%s/%llu/%llu/%u", v->squad, 'A' + v->site, v->what == 2 ? "s" : "", v->first, v->last, v->tries);
    }
    if (!FE.nheld) n += _snprintf(buf + n, len - (size_t)n, " -");
    n += _snprintf(buf + n, len - (size_t)n, "\r\n");
    return n < 0 ? 0 : n;
}

static int fleeend_scan(void)
{
    int known = g_stamp == KNOWN_TIMESTAMP && g_imgsize == KNOWN_IMAGESIZE;
    uint8_t *ks = FE.stub, *kp = FE.stub_pat, ka[4], kb[4], kc[5];
    memcpy(ka, FE.a_new, 4); memcpy(kb, FE.b_new, 4); memcpy(kc, FE.c_new, 5);
    memset(&FE, 0, sizeof(FE)); FE.stub = ks; FE.stub_pat = kp; memcpy(FE.a_new, ka, 4); memcpy(FE.b_new, kb, 4); memcpy(FE.c_new, kc, 5);
    if (!known) _snprintf(FE.why, sizeof(FE.why), "another game build (timestamp %X)", g_stamp);
    else if (FEF.found_hits != 1) _snprintf(FE.why, sizeof(FE.why), "the fleeing squad's ends have %d hits (need exactly 1)", FEF.found_hits);
    else {
        uint8_t *p = g_base + FEF.found_rva, *a = p + FE_A_E8, *b = p + FE_B_E8, *c = p + FE_C_AT;
        if (FE.stub && FE.stub_pat != p) FE.stub = NULL;      /* stubs made for another module image: made again at ON */
        int32_t ra, rb, r1, r2, r3;
        memcpy(&ra, a + 1, 4); memcpy(&rb, b + 1, 4);
        memcpy(&r1, p + FE_A_E8 + 6, 4); memcpy(&r2, p + FE_B_E8 + 6, 4); memcpy(&r3, p + FE_END_JMP + 1, 4);
        if ((((uintptr_t)(a + 1) & 7) + 4 > 8) || (((uintptr_t)(b + 1) & 7) + 4 > 8) || (((uintptr_t)c & 7) + 5 > 8))
            _snprintf(FE.why, sizeof(FE.why), "a site's bytes would cross an 8-byte block");
        else if (p + FE_A_E8 + 10 + r1 != p + FE_END_JMP + 5 + r3 || p + FE_B_E8 + 10 + r2 != p + FE_END_JMP + 5 + r3)
            _snprintf(FE.why, sizeof(FE.why), "the three jumps to the routine's end do not agree");
        else if (memcmp(c, FE_C_ORIG, 5) != 0 && !(FE.stub && c[0] == 0xE9 && memcmp(c, FE.c_new, 5) == 0))
            _snprintf(FE.why, sizeof(FE.why), "the bytes before the disband call are not the known ones");
        else {
            FE.pat = p; FE.end = p + FE_END_JMP + 5 + r3;
            if (FE.stub && memcmp(a + 1, FE.a_new, 4) == 0) FE.tgtA = NULL; else FE.tgtA = a + 5 + ra;
            if (FE.stub && memcmp(b + 1, FE.b_new, 4) == 0) FE.tgtB = NULL; else FE.tgtB = b + 5 + rb;
            if (!FE.tgtA || !FE.tgtB) _snprintf(FE.why, sizeof(FE.why), "the sites are still redirected from before the scan");
            else { memcpy(FE.a_orig, &ra, 4); memcpy(FE.b_orig, &rb, 4); FE.avail = 1; }
        }
    }
    log_line("  FLEEEND %s %s (the fleeing squad's ends %s at rva %X)", FE.avail ? "available" : "unavailable", FE.avail ? "" : FE.why,
             FEF.found_hits == 1 ? "found" : "not found", FEF.found_rva);
    return FE.avail;
}

static void fe_note(int32_t squad, int site, uint8_t what)
{
    uint64_t now = sq_ms();
    int i; fe_held *v = NULL; fe_ev *ev;
    unsigned tries = 1;
    if (what == 1 || what == 2) {
        for (i = 0; i < FE.nheld; i++) {
            fe_held *x = &FE.hl[(FE.iheld - 1 - i + FE_HELDN) % FE_HELDN];
            if (x->squad == squad && x->site == (uint8_t)site && x->what == what && now - x->last < 60000ull) { v = x; break; }
        }
        if (v) { v->last = now; v->tries++; }
        else {
            v = &FE.hl[FE.iheld]; FE.iheld = (FE.iheld + 1) % FE_HELDN; if (FE.nheld < FE_HELDN) FE.nheld++;
            v->squad = squad; v->site = (uint8_t)site; v->what = what; v->first = v->last = now; v->tries = 1;
        }
        tries = v->tries;
        if (what == 1 && !(tries == 1 || tries == 10 || tries == 100 || tries == 1000)) { g_dirty = 1; return; }
    }
    ev = &FE.ring[FE.head % FE_RING];
    ev->ms = now; ev->squad = squad; ev->site = (uint8_t)site; ev->what = what; ev->tries = tries;
    FE.head++;
    if (FE.head - FE.tail > FE_RING) FE.tail = FE.head - FE_RING;
    g_dirty = 1;
}

/* the hook: 1 = held (the stub skips the game's call), 0 = the game's call runs. site: 1 A, 2 B, 3 C */
static int fe_event(int32_t squad, int site)
{
    int i, idx = -1, s = site - 1;
    LONG mode = FE.on;
    if (!mode || !FE.hold || s < 0 || s > 2) return 0;
    if (!WD.tid || GetCurrentThreadId() != WD.tid) { InterlockedIncrement64((volatile LONG64 *)&FE.other); return 0; }
    FE.calls++;
    for (i = 0; i < FE.n; i++) if (FE.e[i] == squad) { idx = i; break; }
    if (idx < 0) { FE.unlisted[s]++; fe_note(squad, s, 3); return 0; }
    if (sq_ms() - FE.setMs > FE_LEASE_MS) { FE.stale++; fe_note(squad, s, 4); return 0; }
    if (mode == 2) { FE.seen[s]++; fe_note(squad, s, 2); return 0; }
    FE.held[s]++;
    fe_note(squad, s, 1);
    return 1;
}
static int fe_hook(int32_t squad, int site)
{
    __try { return fe_event(squad, site); }
    __except (EXCEPTION_EXECUTE_HANDLER) { FE.faults++; InterlockedExchange(&FE.hold, 0); return 0; }
}

/* the tick (game thread): the new events to the log */
static void fleeend_tick(void)
{
    static const char *const W[5] = { "?", "held", "seen", "pass", "pass" };
    static const char *const Y[5] = { "?", "listed", "listed (watching)", "unlisted", "stale" };
    while (FE.tail != FE.head) {
        const fe_ev *v = &FE.ring[FE.tail % FE_RING];
        FE.tail++;
        if (FE.logged >= FE_LOGMAX) continue;
        FE.logged++;
        log_line("FLEEEND %s ms=%llu squad=%d site=%c why=%s tries=%u", W[v->what <= 4 ? v->what : 0], v->ms, v->squad, 'A' + v->site, Y[v->what <= 4 ? v->what : 0], v->tries);
    }
}

static size_t fe_stub_ab(uint8_t *p, int site, const uint8_t *target)
{
    static const uint8_t pre[]  = { 0x51, 0x52, 0x41, 0x50, 0x41, 0x51, 0x48, 0x83, 0xEC, 0x28, 0x89, 0xD9, 0xBA };
    static const uint8_t post[] = { 0xFF, 0xD0, 0x48, 0x83, 0xC4, 0x28, 0x41, 0x59, 0x41, 0x58, 0x5A, 0x59, 0x85, 0xC0, 0x74, 0x01, 0xC3,
                                    0xFF, 0x25, 0x00, 0x00, 0x00, 0x00 };
    void *fn = (void *)&fe_hook; const void *to = (const void *)target;
    size_t n = 0; int32_t s = site;
    memcpy(p + n, pre, sizeof(pre)); n += sizeof(pre);
    memcpy(p + n, &s, 4); n += 4;
    p[n++] = 0x48; p[n++] = 0xB8; memcpy(p + n, &fn, 8); n += 8;
    memcpy(p + n, post, sizeof(post)); n += sizeof(post);
    memcpy(p + n, &to, 8); n += 8;
    return n;
}
static int fe_make(void)
{
    static const uint8_t cpre[]  = { 0x48, 0x83, 0xEC, 0x20, 0x89, 0xD9, 0xBA, 0x03, 0x00, 0x00, 0x00, 0x48, 0xB8 };
    static const uint8_t cpost[] = { 0xFF, 0xD0, 0x48, 0x83, 0xC4, 0x20, 0x85, 0xC0, 0x75, 0x13, 0x8B, 0xD3, 0x48, 0x8B, 0xCF,
                                     0xFF, 0x25, 0x00, 0x00, 0x00, 0x00 };
    static const uint8_t cheld[] = { 0xFF, 0x25, 0x00, 0x00, 0x00, 0x00 };
    uint8_t *p = alloc_near(g_base, g_imgsize), *sa, *sb, *sc;
    void *fn = (void *)&fe_hook; const void *back = (const void *)(FE.pat + FE_C_E8), *end = (const void *)FE.end;
    size_t n = 0; int32_t rel; DWORD old;
    if (!p) return 0;
    sa = p; n += fe_stub_ab(p + n, 1, FE.tgtA);
    while (n & 15) p[n++] = 0xCC;
    sb = p + n; n += fe_stub_ab(p + n, 2, FE.tgtB);
    while (n & 15) p[n++] = 0xCC;
    sc = p + n;
    memcpy(p + n, cpre, sizeof(cpre)); n += sizeof(cpre);
    memcpy(p + n, &fn, 8); n += 8;
    memcpy(p + n, cpost, sizeof(cpost)); n += sizeof(cpost);
    memcpy(p + n, &back, 8); n += 8;
    memcpy(p + n, cheld, sizeof(cheld)); n += sizeof(cheld);
    memcpy(p + n, &end, 8); n += 8;
    rel = (int32_t)((intptr_t)sa - (intptr_t)(FE.pat + FE_A_E8 + 5)); memcpy(FE.a_new, &rel, 4);
    rel = (int32_t)((intptr_t)sb - (intptr_t)(FE.pat + FE_B_E8 + 5)); memcpy(FE.b_new, &rel, 4);
    rel = (int32_t)((intptr_t)sc - (intptr_t)(FE.pat + FE_C_AT + 5)); FE.c_new[0] = 0xE9; memcpy(FE.c_new + 1, &rel, 4);
    if (!VirtualProtect(p, 0x1000, PAGE_EXECUTE_READ, &old)) { VirtualFree(p, 0, MEM_RELEASE); return 0; }
    FlushInstructionCache(GetCurrentProcess(), p, 0x1000);
    FE.stub = p; FE.stub_pat = FE.pat;
    log_line("FLEEEND: stubs at %p (the ends at %p; A's target %p, B's %p, the routine's end %p)", (void *)p, (void *)FE.pat, (void *)FE.tgtA, (void *)FE.tgtB, (void *)FE.end);
    return 1;
}
/* one site's bytes: 1 written or as wanted already, 0 not written (nothing changed), -1 a failed write */
static int fe_put(uint8_t *at, const uint8_t *from, const uint8_t *to, int len, const char *name, int on)
{
    char why[160]; int r;
    if (memcmp(at, to, (size_t)len) == 0) return 1;
    r = write_bytes(at, from, to, len, why, sizeof(why));
    if (r != 1) { log_line("FLEEEND: site %s not %s: %s", name, on ? "redirected" : "restored", why); if (r < 0) internal_failure("fleeend write failed"); }
    return r;
}
static int fe_set(int on)
{
    uint8_t *a = FE.pat + FE_A_E8 + 1, *b = FE.pat + FE_B_E8 + 1, *c = FE.pat + FE_C_AT;
    if (on) {
        if (!FE.stub && !fe_make()) { log_line("FLEEEND: no free memory near the game module for the stubs"); return 0; }
        if (fe_put(a, FE.a_orig, FE.a_new, 4, "A", 1) != 1) return 0;
        if (fe_put(b, FE.b_orig, FE.b_new, 4, "B", 1) != 1) { fe_put(a, FE.a_new, FE.a_orig, 4, "A", 0); return 0; }
        if (fe_put(c, FE_C_ORIG, FE.c_new, 5, "C", 1) != 1) { fe_put(a, FE.a_new, FE.a_orig, 4, "A", 0); fe_put(b, FE.b_new, FE.b_orig, 4, "B", 0); return 0; }
        return 1;
    }
    if (!FE.stub) return 1;
    {   int r1 = fe_put(a, FE.a_new, FE.a_orig, 4, "A", 0), r2 = fe_put(b, FE.b_new, FE.b_orig, 4, "B", 0), r3 = fe_put(c, FE.c_new, FE_C_ORIG, 5, "C", 0);
        return r1 == 1 && r2 == 1 && r3 == 1; }
}
static void fleeend_off(const char *why)
{
    if (!FE.avail) return;
    __try { fleeend_tick(); } __except (EXCEPTION_EXECUTE_HANDLER) { (void)0; }
    InterlockedExchange(&FE.on, 0);
    fe_set(0);
    FE.n = 0; FE.setMs = 0; FE.last[0] = 0;
    log_line("FLEEEND off (%s): calls %llu, held %llu/%llu/%llu, seen %llu/%llu/%llu", why, FE.calls, FE.held[0], FE.held[1], FE.held[2], FE.seen[0], FE.seen[1], FE.seen[2]);
    g_dirty = 1;
}
static void fleeend_cmd(int argc, char **argv)
{
    int v = 0, watch = argc == 2 && _stricmp(argv[1], "WATCH") == 0;
    g_dirty = 1;
    if (!FE.avail) { FE.bad++; log_line("FLEEEND refused: unavailable (%s)", FE.why); return; }
    if (watch || (argc == 2 && on_off(argv[1], &v))) {
        LONG mode = watch ? 2 : 1;
        if (!watch && !v) { fleeend_off("FLEEEND OFF"); return; }
        if (!WD.tid || GetCurrentThreadId() != WD.tid) { FE.bad++; log_line("FLEEEND %s refused: not on the game thread", watch ? "WATCH" : "ON"); return; }
        if (FE.faults) { FE.bad++; log_line("FLEEEND %s refused: the hook faulted (%llu)", watch ? "WATCH" : "ON", FE.faults); return; }
        if (FE.on == mode) return;
        InterlockedExchange(&FE.hold, 1);
        InterlockedExchange(&FE.on, mode);
        if (!fe_set(1)) { InterlockedExchange(&FE.on, 0); FE.avail = 0; _snprintf(FE.why, sizeof(FE.why), "the sites could not be written"); return; }
        log_line(watch ? "FLEEEND watch (this copy's game ends a fleeing squad as before; what ON would hold is counted)"
                       : "FLEEEND on (this copy's game ends a fleeing squad only when the host's list no longer holds it)");
        return;
    }
    if (argc == 3 && _stricmp(argv[1], "SET") == 0) {
        static int32_t t[FE_MAX]; int n = 0;
        if (strcmp(argv[2], "-") != 0) {
            char *s = argv[2];
            while (*s) {
                char *e; long h = strtol(s, &e, 10);
                if (e == s || (*e != ',' && *e != 0) || n >= FE_MAX || h == 0) { FE.bad++; log_line("FLEEEND SET refused: '%.60s' is not <handle>,<handle>,... (at most %d)", argv[2], FE_MAX); return; }
                t[n++] = (int32_t)h;
                s = *e ? e + 1 : e;
            }
        }
        memcpy(FE.e, t, sizeof(t[0]) * (size_t)n); FE.n = n; FE.setMs = sq_ms(); FE.sets++;
        strncpy(FE.last, argv[2], sizeof(FE.last) - 1); FE.last[sizeof(FE.last) - 1] = 0;
        return;
    }
    FE.bad++; log_line("FLEEEND refused: needs ON | WATCH | OFF | SET <handle>,<handle>,...|-");
}

#endif
