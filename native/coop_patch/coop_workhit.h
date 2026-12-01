/* coop_workhit.h - lane 87, round 4 (0.9.30): WORKHIT, a count only, for tests (design_goodshash.txt; report.txt 33 D
 * and 34). Included once by coop_patch.c, after coop_snap.h (it uses places_hash).
 *
 * Why: a friend's game shows another set of goods pieces with no stock change (18@9400,7460). From the code: the
 * goods-shown routine 4d21bf0 shows the Inventory as distributed over each goods place's own list (+3A8h of each
 * Resources entry), and the work-hit routine 4db43c0 ("goods made at a work hit", rcx = the unit), for a work of type
 * D8h (the unit's task at +898h, its type at +90h), takes the work's goods out of the lists of the places near the
 * worker (4db5295 to 4db53cc) before its own recountStorage call (4db552e); the GOODS hook puts the Inventory back at
 * that recount but not the places' lists. This item counts whether that is what happens, before any fix rests on it:
 *   WORKHIT ON   the work-hit routine's entry hooked: at each call (game thread only) the unit's task type (D8h or
 *                not, AT THE ENTRY: the branch is decided later inside), the building at the TASK's +98h (what the
 *                routine reads at its start: rcx = [unit+898h], r15 = [rcx+98h] at 4db43fd, kept at [rbp-30h], the
 *                recount's rcx at 4db5514) and that building's places' hash; at
 *                the routine's own recount (the GOODS recount hook, the call returning to WHRECOUNT's site + 5) of
 *                the same building, the hash again. Counted by building type, D8h at the entry, the places changed.
 *   WORKHIT OFF  the entry as it was.
 * The entry's first 7 bytes (mov rax,rsp; mov [rax+20h],r9b) move into the stub; the entry gets jmp rel32 + 2 nops,
 * written on the game thread. Every read is under SEH and checked readable first; a fault in the hook stops the
 * counting (the hook stays and passes every call through until OFF). Nothing is ever written by the hook. Off unless
 * commanded; not for a measured run (it reads every work hit's places twice).
 * Status: "WORKHIT off|count|unavailable <why> calls= d8= nobld= matched= changed= unchanged= unmatched= other= faults=
 * bad=" (count: hooked, counting; never the word "on", which the host's everything-off rule looks for: the host
 * counts too) and "WHSEEN <building type>/<D8h at the entry 0|1>/<places changed 0|1>x<n> ..." (12, the most
 * frequent). (c87pa: with the unit's own +98h read as the building, nobld 3 of 3; with "on" the host's rule sent ALLOFF.) */
#define WH_LEN      7
#define WH_SEEN_MAX 48
#define WH_TASK     0x898       /* SMUnit: its current task (a pointer; the routine compares [task+90h] with 0D8h at 4db5285) */
#define WH_TTYPE    0x90
#define WH_D8       0xD8
#define WH_BLD      0x98        /* the TASK's building: rcx = [unit+898h] at 4db43f3, r15 = [rcx+98h] at 4db43fd ([rbp-30h], the recount's rcx) */
#define WH_RES      0x308       /* SMBuildingMaster.Resources (the goods places) */
#define WH_PLIST    0x3A8       /* a place's own goods list (the goods-shown routine's, 4d21c74) */
static const uint8_t WH_ORIG[WH_LEN] = { 0x48, 0x8B, 0xC4, 0x44, 0x88, 0x48, 0x20 };
typedef struct { int32_t type; uint8_t d8, changed; unsigned n; } wh_seen;
static struct {
    int avail; char why[160];
    uint8_t *entry, *stub; uint8_t jmp[WH_LEN];
    uintptr_t ret_recount;      /* the routine's own recount call's return address */
    volatile LONG on, dead;     /* dead: a fault stopped the counting (the hook passes through) */
    int pending; uintptr_t pb; int64_t ph; int32_t ptype; uint8_t pd8;
    unsigned long long calls, d8, nobld, matched, changed, unchanged, unmatched, other, faults;
    unsigned bad;
    int nseen; wh_seen seen[WH_SEEN_MAX];
} WH;

static int workhit_status(char *buf, size_t len)
{
    int n = 0, i, j, top[12], nt = 0;
    if (g_off) return _snprintf(buf, len, "WORKHIT unavailable dll is off\r\n");
    if (!WH.avail) return _snprintf(buf, len, "WORKHIT unavailable %s\r\n", WH.why);
    n += _snprintf(buf + n, len - (size_t)n, "WORKHIT %s calls=%llu d8=%llu nobld=%llu matched=%llu changed=%llu unchanged=%llu unmatched=%llu other=%llu faults=%llu bad=%u%s\r\nWHSEEN",
                   WH.on ? "count" : "off", WH.calls, WH.d8, WH.nobld, WH.matched, WH.changed, WH.unchanged, WH.unmatched, WH.other, WH.faults, WH.bad, WH.dead ? " stopped" : "");
    for (i = 0; i < WH.nseen && nt < 12; i++) {
        int best = -1;
        for (j = 0; j < WH.nseen; j++) {
            int k, used = 0;
            for (k = 0; k < nt; k++) if (top[k] == j) used = 1;
            if (!used && (best < 0 || WH.seen[j].n > WH.seen[best].n)) best = j;
        }
        if (best < 0) break;
        top[nt++] = best;
        n += _snprintf(buf + n, len - (size_t)n, " %d/%u/%ux%u", WH.seen[best].type, WH.seen[best].d8, WH.seen[best].changed, WH.seen[best].n);
    }
    n += _snprintf(buf + n, len - (size_t)n, "\r\n");
    return n < 0 ? 0 : n;
}

static int workhit_scan(void)
{
    uint8_t *ks = WH.stub, kj[WH_LEN];
    memcpy(kj, WH.jmp, WH_LEN);
    memset(&WH, 0, sizeof(WH)); WH.stub = ks; memcpy(WH.jmp, kj, WH_LEN);
    if (g_hit[S_WORKHIT].hits != 1) _snprintf(WH.why, sizeof(WH.why), "WORKHIT signature has %d hits (need exactly 1)", g_hit[S_WORKHIT].hits);
    else if (g_hit[S_WHRECOUNT].hits != 1) _snprintf(WH.why, sizeof(WH.why), "WHRECOUNT signature has %d hits (need exactly 1)", g_hit[S_WHRECOUNT].hits);
    else {
        const uint8_t *e8 = g_base + g_hit[S_WHRECOUNT].rva + 6;     /* the site's E8 (its pattern begins 6 bytes before it) */
        int32_t rel; memcpy(&rel, e8 + 1, 4);
        WH.entry = g_base + g_hit[S_WORKHIT].rva;
        if (memcmp(WH.entry, WH_ORIG, WH_LEN) != 0 && !(WH.stub && WH.entry[0] == 0xE9))
            _snprintf(WH.why, sizeof(WH.why), "the entry does not start with its known bytes");
        else if (((uintptr_t)WH.entry & 7) + WH_LEN > 8)
            _snprintf(WH.why, sizeof(WH.why), "the entry's first bytes would cross an 8-byte block");
        else if (e8[0] != 0xE8 || g_hit[S_RECOUNT].hits != 1 || e8 + 5 + rel != g_base + g_hit[S_RECOUNT].rva)
            _snprintf(WH.why, sizeof(WH.why), "the work hit's recount call does not reach recountStorage");
        else { WH.ret_recount = (uintptr_t)(e8 + 5); WH.avail = 1; }
    }
    log_line("  WORKHIT %s %s", WH.avail ? "available" : "unavailable", WH.avail ? "(a count only, off unless commanded)" : WH.why);
    return WH.avail;
}

static void wh_note(int32_t type, uint8_t d8, uint8_t changed)
{
    int i;
    for (i = 0; i < WH.nseen; i++) if (WH.seen[i].type == type && WH.seen[i].d8 == d8 && WH.seen[i].changed == changed) { WH.seen[i].n++; return; }
    if (WH.nseen < WH_SEEN_MAX) { wh_seen *s = &WH.seen[WH.nseen++]; s->type = type; s->d8 = d8; s->changed = changed; s->n = 1; }
}
/* the entry hook: unit = rcx; frame = { r9, r8, rdx, rcx, return address } (unused) */
static void wh_event(uint8_t *unit)
{
    uint8_t *task = NULL, *b = NULL; int32_t tt = -1;
    WH.pending = 0;
    if (!WH.on || WH.dead) return;
    if (!WD.tid || GetCurrentThreadId() != WD.tid) { WH.other++; return; }
    WH.calls++;
    if (!unit || !range_readable(unit + WH_TASK, 8)) { WH.nobld++; return; }
    memcpy(&task, unit + WH_TASK, 8);
    if (!task || !range_readable(task + WH_BLD, 8) || !range_readable(task + WH_TTYPE, 4)) { WH.nobld++; return; }
    memcpy(&b, task + WH_BLD, 8); memcpy(&tt, task + WH_TTYPE, 4);
    if (!b || !range_readable(b + WH_RES, 16) || !range_readable(b + BTYPE_OFF, 4)) { WH.nobld++; return; }
    WH.pb = (uintptr_t)b; WH.pd8 = tt == WH_D8; memcpy(&WH.ptype, b + BTYPE_OFF, 4);
    WH.ph = places_hash((uintptr_t)b, WH_RES, WH_PLIST, 0);
    WH.pending = 1;
    if (WH.pd8) WH.d8++;
}
static void wh_hook(uint8_t *unit, uint64_t *frame)
{
    (void)frame;
    __try { wh_event(unit); }
    __except (EXCEPTION_EXECUTE_HANDLER) { WH.faults++; WH.pending = 0; InterlockedExchange(&WH.dead, 1); }
}
/* from the GOODS recount hook (goods_event, the game thread, before GOODS acts): the work hit's own recount */
static void wh_recount(uint8_t *b, uintptr_t ret)
{
    __try {
        int64_t h1;
        if (!WH.on || WH.dead || !WH.pending || ret != WH.ret_recount) return;
        WH.pending = 0;
        if ((uintptr_t)b != WH.pb) { WH.unmatched++; return; }
        h1 = places_hash((uintptr_t)b, WH_RES, WH_PLIST, 0);
        WH.matched++;
        if (h1 != WH.ph) WH.changed++; else WH.unchanged++;
        wh_note(WH.ptype, WH.pd8, (uint8_t)(h1 != WH.ph));
    } __except (EXCEPTION_EXECUTE_HANDLER) { WH.faults++; WH.pending = 0; InterlockedExchange(&WH.dead, 1); }
}

/* stub: push rcx rdx r8 r9; sub rsp,28h; lea rdx,[rsp+28h]; mov rax,<hook>; call rax; add rsp,28h; pop r9 r8 rdx rcx;
 * mov rax,rsp; mov [rax+20h],r9b; jmp [rip+0] -> entry + 7 */
static int wh_make(void)
{
    static const uint8_t pre[]  = { 0x51, 0x52, 0x41, 0x50, 0x41, 0x51, 0x48, 0x83, 0xEC, 0x28, 0x48, 0x8D, 0x54, 0x24, 0x28, 0x48, 0xB8 };
    static const uint8_t post[] = { 0xFF, 0xD0, 0x48, 0x83, 0xC4, 0x28, 0x41, 0x59, 0x41, 0x58, 0x5A, 0x59 };
    uint8_t *p = alloc_near(g_base, g_imgsize), *resume = WH.entry + WH_LEN;
    void *fn = (void *)&wh_hook;
    size_t n = 0; int32_t rel; DWORD old;
    if (!p) return 0;
    memcpy(p + n, pre, sizeof(pre)); n += sizeof(pre);
    memcpy(p + n, &fn, 8); n += 8;
    memcpy(p + n, post, sizeof(post)); n += sizeof(post);
    memcpy(p + n, WH_ORIG, WH_LEN); n += WH_LEN;
    p[n++] = 0xFF; p[n++] = 0x25; p[n++] = 0; p[n++] = 0; p[n++] = 0; p[n++] = 0; memcpy(p + n, &resume, 8); n += 8;
    rel = (int32_t)((intptr_t)p - (intptr_t)(WH.entry + 5));
    WH.jmp[0] = 0xE9; memcpy(WH.jmp + 1, &rel, 4); WH.jmp[5] = 0x90; WH.jmp[6] = 0x90;
    if (!VirtualProtect(p, 0x1000, PAGE_EXECUTE_READ, &old)) { VirtualFree(p, 0, MEM_RELEASE); return 0; }
    FlushInstructionCache(GetCurrentProcess(), p, 0x1000);
    WH.stub = p;
    log_line("WORKHIT: stub at %p (the work hit %p)", (void *)p, (void *)WH.entry);
    return 1;
}
static int wh_set(int on)
{
    char w[160]; int r = 1;
    if (on) {
        if (!WH.stub && !wh_make()) { log_line("WORKHIT: no free memory near the game module for a stub"); return 0; }
        if (memcmp(WH.entry, WH.jmp, WH_LEN) == 0) return 1;
        r = write_bytes(WH.entry, WH_ORIG, WH.jmp, WH_LEN, w, sizeof(w));
    } else {
        if (!WH.stub || memcmp(WH.entry, WH.jmp, WH_LEN) != 0) return 1;
        r = write_bytes(WH.entry, WH.jmp, WH_ORIG, WH_LEN, w, sizeof(w));
    }
    if (r != 1) { log_line("WORKHIT: the entry not %s: %s", on ? "hooked" : "restored", w); if (r < 0) internal_failure("workhit write failed"); return 0; }
    return 1;
}
static void workhit_off(const char *why)
{
    if (!WH.avail) return;
    InterlockedExchange(&WH.on, 0); WH.pending = 0;
    wh_set(0);
    log_line("WORKHIT off (%s): calls %llu, d8 %llu, matched %llu, changed %llu", why, WH.calls, WH.d8, WH.matched, WH.changed);
    g_dirty = 1;
}
static void workhit_cmd(int argc, char **argv)
{
    int v;
    g_dirty = 1;
    if (!WH.avail) { WH.bad++; log_line("WORKHIT refused: unavailable (%s)", WH.why); return; }
    if (argc == 2 && on_off(argv[1], &v)) {
        if (!v) { workhit_off("WORKHIT OFF"); return; }
        if (WH.on && memcmp(WH.entry, WH.jmp, WH_LEN) == 0) return;
        if (!WD.tid || GetCurrentThreadId() != WD.tid) { WH.bad++; log_line("WORKHIT ON refused: not on the game thread"); return; }
        InterlockedExchange(&WH.dead, 0);
        InterlockedExchange(&WH.on, 1);
        if (!wh_set(1)) { InterlockedExchange(&WH.on, 0); WH.avail = 0; _snprintf(WH.why, sizeof(WH.why), "the entry could not be written"); return; }
        log_line("WORKHIT on (a count only)");
        return;
    }
    WH.bad++; log_line("WORKHIT refused: needs ON | OFF");
}
