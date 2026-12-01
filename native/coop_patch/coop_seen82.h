/* coop_seen82.h - lane 82, task 82g: two count-only watches, to see on a friend's copy (and on the host's) who kills a
 * man and who puts a man in a unit (research/2026-11-10-game-probe/lanes/lane_s21_82/design_m82_seen.txt). Nothing is
 * skipped or changed: each hooked routine always runs as before. Included once by coop_patch.c.
 *   DIESEEN ON | OFF   SMUnit::just_die (4e03010, rcx = the unit). The game's own ten direct calls return to known
 *                      places (the NODEATH and NOKILL sites, the two trade-route merchant clean-ups, the charge's action
 *                      40); a call through the reflected function (the mod's Lua, a blueprint) tail-jumps in from its
 *                      thunk (4afcc95), so its return address is the reflection's own: named "refl".
 *   JOINSEEN ON | OFF  SMUnit::turnToSoldierJoinSquad (4e26820, rcx = the unit, edx = the squad id). Its two direct
 *                      calls: the kit path's (equipMilitaryEquipment, 4df90b7, returns to 4df90bc: "kit") and the
 *                      reflected thunk's (4afd67e, returns to 4afd683: "refl", the mod's names step or a blueprint).
 *                      A man who joins the same unit again by the kit path within 60 s is counted ("again").
 * Each watch: its entry's first 5 bytes moved into a stub, jmp written on the game thread; off by default; ALLOFF and
 * the DLL going off restore both. A call is counted on the game thread only (another thread's is counted as "other"
 * and nothing else). Each counted call goes into a ring of 256; the tick writes the new ones to the log, at most 6000
 * lines a watch:
 *   "DIESEEN death ms=<unix ms> unit=<addr> squad=<+2B8h> site=<name> rva=<return rva>"
 *   "JOINSEEN join ms=<unix ms> unit=<addr> squad=<edx> was=<+2B8h before> site=kit|refl|<rva> again=0|1"
 * Status (never the word "on": the host's everything-off rule):
 *   "DIESEEN off|count calls= refl= other= faults= bad= logged=" and "DSSEEN <site>x<n> ..." (the 12 most frequent)
 *   "JOINSEEN off|count calls= kit= refl= again= other= faults= bad= logged=" and "JSSEEN <site>/<squad>x<n> ..." */
#define SN_LEN   5
#define SN_RING  256
#define SN_CNT   64
#define SN_KITS  512
#define SN_LOGMAX 6000
static const uint8_t SN_ORIG_DIE[SN_LEN]  = { 0x48, 0x89, 0x5C, 0x24, 0x10 };   /* mov [rsp+10h],rbx */
static const uint8_t SN_ORIG_JOIN[SN_LEN] = { 0x48, 0x89, 0x5C, 0x24, 0x18 };   /* mov [rsp+18h],rbx */
/* the game's own direct calls of just_die: the return address of each (call + 5) and its name (lane 64's READ) */
static const uint32_t SN_DIE_RET[] = { 0x4d2f110, 0x4d63ce8, 0x4d90270, 0x4da990c, 0x4dad11b, 0x4dad198, 0x4db9d9e, 0x4dc7c6a, 0x4e065d5, 0x4e1b5aa };
static const char *const SN_DIE_NAME[] = { "crush", "animal", "hunger", "merchant1", "combat1", "combat2", "accident", "charge40", "merchant2", "fire" };
#define SN_DIE_N ((int)(sizeof(SN_DIE_RET) / sizeof(SN_DIE_RET[0])))
#define SN_JOIN_KIT  0x4df90bcu
#define SN_JOIN_REFL 0x4afd683u
typedef struct { uint32_t rva; int32_t squad; unsigned n; } sn_cnt;
typedef struct { uint64_t ms, unit; uint32_t rva; int32_t squad, was; uint8_t kind, again; } sn_ev;   /* kind 0 death, 1 join */
typedef struct {
    const char *name; int sig; const uint8_t *orig; void *hook;
    int avail; char why[160];
    uint8_t *entry, *stub; uint8_t jmp[SN_LEN];
    volatile LONG on;
    unsigned long long calls, refl, kit, again, other, faults; unsigned bad, logged;
    int ncnt; sn_cnt cnt[SN_CNT];
} sn_watch;
static void sn_die_hook(uint8_t *unit, uint64_t *frame);
static void sn_join_hook(uint8_t *unit, uint64_t *frame);
static sn_watch SNW[2] = {
    { "DIESEEN", S_JUSTDIE, SN_ORIG_DIE, (void *)&sn_die_hook },
    { "JOINSEEN", S_JOINSQ, SN_ORIG_JOIN, (void *)&sn_join_hook },
};
static struct { sn_ev ring[SN_RING]; unsigned head, tail; struct { uint64_t unit, ms; int32_t squad; } kits[SN_KITS]; int ikit; } SNR;

static const char *sn_site(int k, uint32_t rva, char *tmp, size_t n)
{
    int i;
    if (k == 0) { for (i = 0; i < SN_DIE_N; i++) if (SN_DIE_RET[i] == rva) return SN_DIE_NAME[i]; return "refl"; }
    if (rva == SN_JOIN_KIT) return "kit";
    if (rva == SN_JOIN_REFL) return "refl";
    _snprintf(tmp, n, "%X", rva); return tmp;
}

static int seen82_status(char *buf, size_t len)
{
    int n = 0, k, i, j;
    if (g_off) return _snprintf(buf, len, "DIESEEN unavailable dll is off\r\nJOINSEEN unavailable dll is off\r\n");
    for (k = 0; k < 2; k++) {
        sn_watch *w = &SNW[k]; int top[12], nt = 0; char tmp[16];
        if (!w->avail) { n += _snprintf(buf + n, len - (size_t)n, "%s unavailable %s\r\n", w->name, w->why); continue; }
        if (k == 0) n += _snprintf(buf + n, len - (size_t)n, "DIESEEN %s calls=%llu refl=%llu other=%llu faults=%llu bad=%u logged=%u\r\nDSSEEN",
                                   w->on ? "count" : "off", w->calls, w->refl, w->other, w->faults, w->bad, w->logged);
        else n += _snprintf(buf + n, len - (size_t)n, "JOINSEEN %s calls=%llu kit=%llu refl=%llu again=%llu other=%llu faults=%llu bad=%u logged=%u\r\nJSSEEN",
                            w->on ? "count" : "off", w->calls, w->kit, w->refl, w->again, w->other, w->faults, w->bad, w->logged);
        for (i = 0; i < w->ncnt && nt < 12; i++) {
            int best = -1;
            for (j = 0; j < w->ncnt; j++) {
                int q, used = 0;
                for (q = 0; q < nt; q++) if (top[q] == j) used = 1;
                if (!used && (best < 0 || w->cnt[j].n > w->cnt[best].n)) best = j;
            }
            if (best < 0) break;
            top[nt++] = best;
            if (k == 0) n += _snprintf(buf + n, len - (size_t)n, " %sx%u", sn_site(0, w->cnt[best].rva, tmp, sizeof(tmp)), w->cnt[best].n);
            else n += _snprintf(buf + n, len - (size_t)n, " %s/%dx%u", sn_site(1, w->cnt[best].rva, tmp, sizeof(tmp)), w->cnt[best].squad, w->cnt[best].n);
        }
        n += _snprintf(buf + n, len - (size_t)n, "\r\n");
    }
    return n < 0 ? 0 : n;
}

static int seen82_scan(void)
{
    int known = g_stamp == KNOWN_TIMESTAMP && g_imgsize == KNOWN_IMAGESIZE, k, any = 0;
    for (k = 0; k < 2; k++) {
        sn_watch *w = &SNW[k];
        uint8_t *ks = w->stub, kj[SN_LEN];
        memcpy(kj, w->jmp, SN_LEN);
        w->avail = 0; w->why[0] = 0; w->entry = NULL; w->on = 0;
        w->calls = w->refl = w->kit = w->again = w->other = w->faults = 0; w->bad = w->logged = 0; w->ncnt = 0;
        w->stub = ks; memcpy(w->jmp, kj, SN_LEN);
        if (!known) _snprintf(w->why, sizeof(w->why), "another game build (timestamp %X)", g_stamp);
        else if (g_hit[w->sig].hits != 1) _snprintf(w->why, sizeof(w->why), "%s signature has %d hits (need exactly 1)", SIGS[w->sig].name, g_hit[w->sig].hits);
        else {
            w->entry = g_base + g_hit[w->sig].rva;
            if (memcmp(w->entry, w->orig, SN_LEN) != 0 && !(w->stub && w->entry[0] == 0xE9))
                _snprintf(w->why, sizeof(w->why), "the entry does not start with its known bytes");
            else if (((uintptr_t)w->entry & 7) + SN_LEN > 8)
                _snprintf(w->why, sizeof(w->why), "the entry's first bytes would cross an 8-byte block");
            else { w->avail = 1; any = 1; }
        }
        log_line("  %s %s %s", w->name, w->avail ? "available" : "unavailable", w->avail ? "" : w->why);
    }
    memset(&SNR, 0, sizeof(SNR));
    return any;
}

static void sn_count(sn_watch *w, uint32_t rva, int32_t squad)
{
    int i;
    for (i = 0; i < w->ncnt; i++) if (w->cnt[i].rva == rva && w->cnt[i].squad == squad) { w->cnt[i].n++; return; }
    if (w->ncnt < SN_CNT) { sn_cnt *c = &w->cnt[w->ncnt++]; c->rva = rva; c->squad = squad; c->n = 1; }
}
static uint64_t sn_ms(void)
{
    FILETIME ft; ULARGE_INTEGER u;
    GetSystemTimeAsFileTime(&ft); u.LowPart = ft.dwLowDateTime; u.HighPart = ft.dwHighDateTime;
    return (u.QuadPart - 116444736000000000ull) / 10000ull;
}
/* the hooks: unit = rcx, frame = { r9, r8, rdx, rcx, return address }; the call always runs */
static void sn_event(int k, uint8_t *unit, uint64_t *frame)
{
    sn_watch *w = &SNW[k]; sn_ev *v; uint32_t rva; int32_t squad = 0, was = 0; uint8_t again = 0;
    if (!w->on) return;
    if (!WD.tid || GetCurrentThreadId() != WD.tid) { InterlockedIncrement64((volatile LONG64 *)&w->other); return; }
    w->calls++; g_dirty = 1;
    rva = (uint32_t)(frame[4] - (uint64_t)(uintptr_t)g_base);
    if (unit) memcpy(&was, unit + 0x2B8, 4);                          /* SMUnit: the squad he stands in now */
    if (k == 0) { squad = was; if (strcmp(sn_site(0, rva, NULL, 0), "refl") == 0) w->refl++; sn_count(w, rva, 0); }
    else {
        int i;
        squad = (int32_t)(uint32_t)frame[2];                         /* edx: the squad he joins */
        if (rva == SN_JOIN_KIT) {
            uint64_t now = sn_ms();
            w->kit++;
            for (i = 0; i < SN_KITS; i++)
                if (SNR.kits[i].unit == (uint64_t)(uintptr_t)unit && SNR.kits[i].squad == squad && now - SNR.kits[i].ms < 60000ull) { again = 1; break; }
            if (again) w->again++;
            SNR.kits[SNR.ikit].unit = (uint64_t)(uintptr_t)unit; SNR.kits[SNR.ikit].squad = squad; SNR.kits[SNR.ikit].ms = now;
            SNR.ikit = (SNR.ikit + 1) % SN_KITS;
        } else if (rva == SN_JOIN_REFL) w->refl++;
        sn_count(w, rva, squad);
    }
    v = &SNR.ring[SNR.head % SN_RING];
    v->ms = sn_ms(); v->unit = (uint64_t)(uintptr_t)unit; v->rva = rva; v->squad = squad; v->was = was; v->kind = (uint8_t)k; v->again = again;
    SNR.head++;
    if (SNR.head - SNR.tail > SN_RING) SNR.tail = SNR.head - SN_RING;   /* the oldest not yet written are lost */
}
static void sn_die_hook(uint8_t *unit, uint64_t *frame)
{
    __try { sn_event(0, unit, frame); }
    __except (EXCEPTION_EXECUTE_HANDLER) { SNW[0].faults++; }
}
static void sn_join_hook(uint8_t *unit, uint64_t *frame)
{
    __try { sn_event(1, unit, frame); }
    __except (EXCEPTION_EXECUTE_HANDLER) { SNW[1].faults++; }
}

/* the tick (game thread): the new events to the log */
static void seen82_tick(void)
{
    char tmp[16];
    while (SNR.tail != SNR.head) {
        const sn_ev *v = &SNR.ring[SNR.tail % SN_RING];
        sn_watch *w = &SNW[v->kind];
        SNR.tail++;
        if (w->logged >= SN_LOGMAX) continue;
        w->logged++;
        if (v->kind == 0) log_line("DIESEEN death ms=%llu unit=%llX squad=%d site=%s rva=%X", v->ms, v->unit, v->squad, sn_site(0, v->rva, tmp, sizeof(tmp)), v->rva);
        else log_line("JOINSEEN join ms=%llu unit=%llX squad=%d was=%d site=%s again=%u", v->ms, v->unit, v->squad, v->was, sn_site(1, v->rva, tmp, sizeof(tmp)), (unsigned)v->again);
    }
}

/* stub: push rcx rdx r8 r9; sub rsp,28h; lea rdx,[rsp+28h]; mov rax,<hook>; call rax; add rsp,28h; pop r9 r8 rdx rcx;
 * the entry's own first instruction (5 bytes); jmp [rip+0] -> entry + 5 (no skip branch: count only) */
static int sn_make(sn_watch *w)
{
    static const uint8_t pre[]  = { 0x51, 0x52, 0x41, 0x50, 0x41, 0x51, 0x48, 0x83, 0xEC, 0x28, 0x48, 0x8D, 0x54, 0x24, 0x28, 0x48, 0xB8 };
    static const uint8_t post[] = { 0xFF, 0xD0, 0x48, 0x83, 0xC4, 0x28, 0x41, 0x59, 0x41, 0x58, 0x5A, 0x59 };
    uint8_t *p = alloc_near(g_base, g_imgsize), *resume = w->entry + SN_LEN;
    void *fn = w->hook;
    size_t n = 0; int32_t rel; DWORD old;
    if (!p) return 0;
    memcpy(p + n, pre, sizeof(pre)); n += sizeof(pre);
    memcpy(p + n, &fn, 8); n += 8;
    memcpy(p + n, post, sizeof(post)); n += sizeof(post);
    memcpy(p + n, w->orig, SN_LEN); n += SN_LEN;
    p[n++] = 0xFF; p[n++] = 0x25; p[n++] = 0; p[n++] = 0; p[n++] = 0; p[n++] = 0; memcpy(p + n, &resume, 8); n += 8;
    rel = (int32_t)((intptr_t)p - (intptr_t)(w->entry + 5));
    w->jmp[0] = 0xE9; memcpy(w->jmp + 1, &rel, 4);
    if (!VirtualProtect(p, 0x1000, PAGE_EXECUTE_READ, &old)) { VirtualFree(p, 0, MEM_RELEASE); return 0; }
    FlushInstructionCache(GetCurrentProcess(), p, 0x1000);
    w->stub = p;
    log_line("%s: stub at %p (entry %p)", w->name, (void *)p, (void *)w->entry);
    return 1;
}
static int sn_set(sn_watch *w, int on)
{
    char why[160]; int r = 1;
    if (on) {
        if (!w->stub && !sn_make(w)) { log_line("%s: no free memory near the game module for a stub", w->name); return 0; }
        if (memcmp(w->entry, w->jmp, SN_LEN) == 0) return 1;
        r = write_bytes(w->entry, w->orig, w->jmp, SN_LEN, why, sizeof(why));
    } else {
        if (!w->stub || memcmp(w->entry, w->jmp, SN_LEN) != 0) return 1;
        r = write_bytes(w->entry, w->jmp, w->orig, SN_LEN, why, sizeof(why));
    }
    if (r != 1) { log_line("%s: the entry not %s: %s", w->name, on ? "hooked" : "restored", why); if (r < 0) internal_failure("seen82 write failed"); return 0; }
    return 1;
}
static void sn_off(sn_watch *w, const char *why)
{
    if (!w->avail) return;
    InterlockedExchange(&w->on, 0);
    sn_set(w, 0);
    log_line("%s off (%s): calls %llu", w->name, why, w->calls);
    g_dirty = 1;
}
static void seen82_off(const char *why)
{
    __try { seen82_tick(); } __except (EXCEPTION_EXECUTE_HANDLER) { (void)0; }   /* what is in the ring still goes to the log */
    sn_off(&SNW[0], why); sn_off(&SNW[1], why);
}
static void seen82_cmd(int k, int argc, char **argv)
{
    sn_watch *w = &SNW[k]; int v;
    g_dirty = 1;
    if (!w->avail) { w->bad++; log_line("%s refused: unavailable (%s)", w->name, w->why); return; }
    if (argc == 2 && on_off(argv[1], &v)) {
        if (!v) { sn_off(w, "OFF"); return; }
        if (w->on && memcmp(w->entry, w->jmp, SN_LEN) == 0) return;
        if (!WD.tid || GetCurrentThreadId() != WD.tid) { w->bad++; log_line("%s ON refused: not on the game thread", w->name); return; }
        InterlockedExchange(&w->on, 1);
        if (!sn_set(w, 1)) { InterlockedExchange(&w->on, 0); w->avail = 0; _snprintf(w->why, sizeof(w->why), "the entry could not be written"); return; }
        log_line("%s on (count only)", w->name);
        return;
    }
    w->bad++; log_line("%s refused: needs ON | OFF", w->name);
}
