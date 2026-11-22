/* coop_mkt.h - lane 83: MKTHOLD, a friend's foreign market supply is the host's alone. Included once by coop_patch.c
 * (after coop_trk.h). Design and reads: research/2026-11-10-game-probe/lanes/lane_s21_83/design_mkthold.txt.
 *
 * Why (trace run 30): a friend's own game changed its supply list (engine +1400h, ForeignMarketSupply, 18h an entry:
 * good +0, amount +4) in two ways, each a list the host never had until the stats module's next write (0 to 0.6 s):
 *   - the month block's drift: 4c9b4a0 (engine rcx, dl = 1) moves every entry toward 500, then recomputes the price
 *     factors (+1420h, read by getPriceOfGood); each copy drifts at its own day change, the friend after the host;
 *   - its own trades: 4c85900 (engine rcx, rdx -> { int good, int delta }) adds delta to the good's entry (or appends
 *     one), then marks the property changed; 7 callers (the trading post's sales and buys, the trader's task code,
 *     orderLivestock), none reads a register the call may change.
 *   MKTHOLD ON       friend: site MD (the month block's "mov dl,1" -> "mov dl,0": no drift; the factors are still
 *                    recomputed) and MKTADD's first 5 bytes ("mov [rsp+20h],rbx") into a stub: a call on the game
 *                    thread for a good already in the list returns at once (skipped); a good not in the list goes
 *                    through (newgood: the list keeps the host's length), as does a call from another thread (other).
 *   MKTHOLD OFF      both back.
 *   MKTHOLD FACTORS <engine hex>   the price factors recomputed from this copy's list now (4c9b4a0 with dl = 0): the
 *                    stats module asks it after a write that changed the list, so they follow the host's supply.
 * Signatures MKTADD (4c85900) and MKTDRIFT (4c9b4a0), site MD (4d7897b). Known build only. Status line:
 * "MKT off|on skipped= newgood= other= factors= bad=" or "MKT unavailable <why>". */
#define MKT_LEN 5
static const uint8_t MKT_ORIG[MKT_LEN] = { 0x48, 0x89, 0x5C, 0x24, 0x20 };
typedef void (*mkt_add_fn)(uint8_t *eng, const int32_t *rec);
typedef void (*mkt_drift_fn)(uint8_t *eng, int drift);
static struct {
    int avail; char why[160];
    uint8_t *entry, *stub, *tramp, *drift; uint8_t jmp[MKT_LEN];
    volatile LONG on;
    unsigned skipped, newgood, other, factors, bad;
} MKT;

static int mkt_status(char *buf, size_t len)
{
    if (g_off) return _snprintf(buf, len, "MKT unavailable dll is off\r\n");
    if (!MKT.avail) return _snprintf(buf, len, "MKT unavailable %s\r\n", MKT.why);
    return _snprintf(buf, len, "MKT %s skipped=%u newgood=%u other=%u factors=%u bad=%u\r\n",
                     MKT.on ? "on" : "off", MKT.skipped, MKT.newgood, MKT.other, MKT.factors, MKT.bad);
}

static int mkt_scan(void)
{
    int known = g_stamp == KNOWN_TIMESTAMP && g_imgsize == KNOWN_IMAGESIZE;
    uint8_t *ks = MKT.stub, *kt = MKT.tramp, kj[MKT_LEN];
    memcpy(kj, MKT.jmp, MKT_LEN);
    memset(&MKT, 0, sizeof(MKT)); MKT.stub = ks; MKT.tramp = kt; memcpy(MKT.jmp, kj, MKT_LEN);   /* a stub made once is kept */
    if (!known) _snprintf(MKT.why, sizeof(MKT.why), "another game build (timestamp %X)", g_stamp);
    else if (g_hit[S_MKTADD].hits != 1) _snprintf(MKT.why, sizeof(MKT.why), "MKTADD signature has %d hits (need exactly 1)", g_hit[S_MKTADD].hits);
    else if (g_hit[S_MKTDRIFT].hits != 1) _snprintf(MKT.why, sizeof(MKT.why), "MKTDRIFT signature has %d hits (need exactly 1)", g_hit[S_MKTDRIFT].hits);
    else if (g_site[S_MD].state == ST_UNAVAILABLE) _snprintf(MKT.why, sizeof(MKT.why), "site MD unavailable (%s)", g_site[S_MD].why);
    else {
        MKT.entry = g_base + g_hit[S_MKTADD].rva;
        MKT.drift = g_base + g_hit[S_MKTDRIFT].rva;
        if (memcmp(MKT.entry, MKT_ORIG, MKT_LEN) != 0 && !(MKT.stub && MKT.entry[0] == 0xE9))
            _snprintf(MKT.why, sizeof(MKT.why), "the entry does not start with its known bytes");
        else if (((uintptr_t)MKT.entry & 7) + MKT_LEN > 8)
            _snprintf(MKT.why, sizeof(MKT.why), "the entry's first bytes would cross an 8-byte block");
        else MKT.avail = 1;
    }
    log_line("  MKT %s %s", MKT.avail ? "available" : "unavailable", MKT.avail ? "" : MKT.why);
    return MKT.avail;
}

/* is the good already in this engine's supply list? (read under __try: the engine is the game's own pointer) */
static int mkt_has(uint8_t *eng, int32_t good)
{
    int found = 0;
    __try {
        uint8_t *a = *(uint8_t **)(eng + 0x1400); int32_t n = *(int32_t *)(eng + 0x1408), i;
        if (a && n > 0 && n <= 4096) for (i = 0; i < n; i++) if (*(int32_t *)(a + (size_t)i * 0x18) == good) { found = 1; break; }
    } __except (EXCEPTION_EXECUTE_HANDLER) { found = 0; }
    return found;
}

/* every call of the supply add while the stub is in */
static void mkt_wrap(uint8_t *eng, const int32_t *rec)
{
    if (MKT.on) {
        if (GetCurrentThreadId() != WD.tid) { MKT.other++; g_dirty = 1; }
        else if (rec && mkt_has(eng, rec[0])) { MKT.skipped++; g_dirty = 1; return; }   /* friend: the host's supply */
        else { MKT.newgood++; g_dirty = 1; }
    }
    ((mkt_add_fn)(void *)MKT.tramp)(eng, rec);
}

/* stub: mov rax,<wrapper>; jmp rax. Trampoline: the entry's 5 bytes; jmp [rip+0] -> entry + 5. */
static int mkt_make(void)
{
    uint8_t *p = alloc_near(g_base, g_imgsize), *resume = MKT.entry + MKT_LEN;
    void *fn = (void *)&mkt_wrap;
    size_t n = 0; int32_t rel; DWORD old;
    if (!p) return 0;
    p[n++] = 0x48; p[n++] = 0xB8; memcpy(p + n, &fn, 8); n += 8; p[n++] = 0xFF; p[n++] = 0xE0;
    n = (n + 15) & ~(size_t)15;
    MKT.tramp = p + n;
    memcpy(p + n, MKT_ORIG, MKT_LEN); n += MKT_LEN;
    p[n++] = 0xFF; p[n++] = 0x25; p[n++] = 0; p[n++] = 0; p[n++] = 0; p[n++] = 0; memcpy(p + n, &resume, 8); n += 8;
    rel = (int32_t)((intptr_t)p - (intptr_t)(MKT.entry + 5));
    MKT.jmp[0] = 0xE9; memcpy(MKT.jmp + 1, &rel, 4);
    if (!VirtualProtect(p, 0x1000, PAGE_EXECUTE_READ, &old)) { VirtualFree(p, 0, MEM_RELEASE); return 0; }
    FlushInstructionCache(GetCurrentProcess(), p, 0x1000);
    MKT.stub = p;
    return 1;
}
static int mkt_set(int on)
{
    char w[160]; int r = 1;
    if (on) {
        if (!MKT.stub && !mkt_make()) { log_line("MKT: no free memory near the game module for a stub"); return 0; }
        if (memcmp(MKT.entry, MKT.jmp, MKT_LEN) == 0) return 1;
        r = write_bytes(MKT.entry, MKT_ORIG, MKT.jmp, MKT_LEN, w, sizeof(w));
    } else {
        if (!MKT.stub || memcmp(MKT.entry, MKT.jmp, MKT_LEN) != 0) return 1;
        r = write_bytes(MKT.entry, MKT.jmp, MKT_ORIG, MKT_LEN, w, sizeof(w));
    }
    if (r != 1) { log_line("MKT: the entry not %s: %s", on ? "hooked" : "restored", w); if (r < 0) internal_failure("mkt write failed"); return 0; }
    return 1;
}

static void mkt_off(const char *why)
{
    if (!MKT.avail) return;
    InterlockedExchange(&MKT.on, 0);
    mkt_set(0);
    if (g_site[S_MD].state == ST_ON) set_site(S_MD, 0);
    log_line("MKT off (%s): skipped %u newgood %u other %u factors %u", why, MKT.skipped, MKT.newgood, MKT.other, MKT.factors);
    g_dirty = 1;
}

static void mkt_on(void)
{
    g_dirty = 1;
    if (!MKT.avail) { MKT.bad++; log_line("MKTHOLD ON refused: unavailable (%s)", MKT.why); return; }
    if (MKT.on && g_site[S_MD].state == ST_ON) return;          /* already on (a repeated ON) */
    InterlockedExchange(&MKT.on, 1);
    if (!mkt_set(1)) { mkt_off("the hook could not be set"); MKT.avail = 0; _snprintf(MKT.why, sizeof(MKT.why), "the entry could not be written"); return; }
    set_site(S_MD, 1);
    if (g_site[S_MD].state != ST_ON) { mkt_off("site MD could not be set"); return; }
    log_line("MKT on (friend: the foreign market's supply is the host's: no own drift, no own trade change)");
}

/* the price factors from this copy's list now: 4c9b4a0 (engine, 0) on the game thread */
static void mkt_factors(const char *hex)
{
    unsigned long long a = 0; uint8_t *eng;
    g_dirty = 1;
    if (!hex || sscanf(hex, "%llx", &a) != 1 || a < 0x10000) { MKT.bad++; log_line("MKTHOLD FACTORS refused: needs the engine's address"); return; }
    if (GetCurrentThreadId() != WD.tid) { MKT.bad++; log_line("MKTHOLD FACTORS refused: not the game thread"); return; }
    eng = (uint8_t *)(uintptr_t)a;
    __try {
        int32_t n = *(int32_t *)(eng + 0x1408), goods = *(int32_t *)(eng + 0x6D8);
        if (n < 0 || n > 4096 || goods < 0 || goods > 4096) { MKT.bad++; log_line("MKTHOLD FACTORS refused: %llX does not look like the engine (%d, %d)", a, n, goods); return; }
        ((mkt_drift_fn)(void *)MKT.drift)(eng, 0);
        MKT.factors++;
    } __except (EXCEPTION_EXECUTE_HANDLER) { MKT.bad++; log_line("MKTHOLD FACTORS raised exception %08lX", GetExceptionCode()); }
}

static void mkt_cmd(int argc, char **argv)
{
    int v;
    g_dirty = 1;
    if (!MKT.avail) { MKT.bad++; log_line("MKTHOLD refused: unavailable (%s)", MKT.why); return; }
    if (argc == 2 && on_off(argv[1], &v)) { if (v) mkt_on(); else mkt_off("MKTHOLD OFF"); return; }
    if (argc == 3 && _stricmp(argv[1], "FACTORS") == 0) { mkt_factors(argv[2]); return; }
    MKT.bad++; log_line("MKTHOLD refused: needs ON | OFF | FACTORS <engine>");
}
