/* coop_uneq.h - lane 88, round 16: UNEQSEEN, a count-only hook at SMUnit::unequip (4e26b30, rcx = the unit, dl = the
 * slot), to find the call that drops a friend's ox's timber cart (l88K4: 8 losses at a task-17 start, the host's ox
 * kept its cart in 7; the cart module gives it back 20 to 30 ms later). Nothing is skipped or changed.
 * Included once by coop_patch.c.
 *   UNEQSEEN ON | OFF   the entry hooked (its first 6 bytes moved into a stub; jmp + nop written on the game thread) /
 *                       restored. Off by default; ALLOFF restores it.
 * Per call, read under the hook's own exception guard (no readable check: this routine is hot): the unit's
 * Accessory (+948h) and Bonus (+950h) good ids. A call where either is a cart (218 hand cart, 345 timber cart) is
 * counted by return address, slot and the two ids, with the mod's own reflected unequip (return 4afd718) flagged,
 * and put in a ring of the last 32 (unix ms, unit, return rva, slot, accessory, bonus).
 * Status: "UNEQSEEN off|count calls= carts= faults= bad=" (never the word "on": the host's everything-off rule),
 * "UQSEEN <rva>/<slot>/<acc>/<bonus>x<n> ..." (the 8 most frequent) and "UQLOG <ms>/<unit>/<rva>/<slot>/<acc>/<bonus> ...". */
#define UQ_LEN      6
#define UQ_SEEN_MAX 48
#define UQ_LOG      32
static const uint8_t UQ_ORIG[UQ_LEN] = { 0x40, 0x55, 0x53, 0x57, 0x41, 0x57 };
typedef struct { uint32_t rva; uint8_t slot; int32_t acc, bonus; unsigned n; } uq_seen;
typedef struct { uint64_t ms, unit; uint32_t rva; uint8_t slot; int32_t acc, bonus; } uq_ev;
static struct {
    int avail; char why[160];
    uint8_t *entry, *stub; uint8_t jmp[UQ_LEN];
    volatile LONG on;
    unsigned long long calls, carts, faults; unsigned bad;
    int nseen; uq_seen seen[UQ_SEEN_MAX];
    int nlog, ilog; uq_ev log[UQ_LOG];
} UQ;

static int uneq_status(char *buf, size_t len)
{
    int n = 0, i, j, top[8], nt = 0;
    if (g_off) return _snprintf(buf, len, "UNEQSEEN unavailable dll is off\r\n");
    if (!UQ.avail) return _snprintf(buf, len, "UNEQSEEN unavailable %s\r\n", UQ.why);
    n += _snprintf(buf + n, len - (size_t)n, "UNEQSEEN %s calls=%llu carts=%llu faults=%llu bad=%u\r\nUQSEEN",
                   UQ.on ? "count" : "off", UQ.calls, UQ.carts, UQ.faults, UQ.bad);
    for (i = 0; i < UQ.nseen && nt < 8; i++) {
        int best = -1;
        for (j = 0; j < UQ.nseen; j++) {
            int k, used = 0;
            for (k = 0; k < nt; k++) if (top[k] == j) used = 1;
            if (!used && (best < 0 || UQ.seen[j].n > UQ.seen[best].n)) best = j;
        }
        if (best < 0) break;
        top[nt++] = best;
        n += _snprintf(buf + n, len - (size_t)n, " %X/%u/%d/%dx%u", UQ.seen[best].rva, UQ.seen[best].slot, UQ.seen[best].acc, UQ.seen[best].bonus, UQ.seen[best].n);
    }
    n += _snprintf(buf + n, len - (size_t)n, "\r\nUQLOG");
    for (i = 0; i < UQ.nlog; i++) {
        const uq_ev *v = &UQ.log[(UQ.ilog - UQ.nlog + i + UQ_LOG) % UQ_LOG];
        n += _snprintf(buf + n, len - (size_t)n, " %llu/%llX/%X/%u/%d/%d", v->ms, v->unit, v->rva, v->slot, v->acc, v->bonus);
    }
    n += _snprintf(buf + n, len - (size_t)n, "\r\n");
    return n < 0 ? 0 : n;
}

static int uneq_scan(void)
{
    int known = g_stamp == KNOWN_TIMESTAMP && g_imgsize == KNOWN_IMAGESIZE;
    uint8_t *ks = UQ.stub, kj[UQ_LEN];
    memcpy(kj, UQ.jmp, UQ_LEN);
    memset(&UQ, 0, sizeof(UQ)); UQ.stub = ks; memcpy(UQ.jmp, kj, UQ_LEN);
    if (!known) _snprintf(UQ.why, sizeof(UQ.why), "another game build (timestamp %X)", g_stamp);
    else if (g_hit[S_UNEQUIP].hits != 1) _snprintf(UQ.why, sizeof(UQ.why), "UNEQUIP signature has %d hits (need exactly 1)", g_hit[S_UNEQUIP].hits);
    else {
        UQ.entry = g_base + g_hit[S_UNEQUIP].rva;
        if (memcmp(UQ.entry, UQ_ORIG, UQ_LEN) != 0 && !(UQ.stub && UQ.entry[0] == 0xE9))
            _snprintf(UQ.why, sizeof(UQ.why), "the entry does not start with its known bytes");
        else if (((uintptr_t)UQ.entry & 7) + UQ_LEN > 8)
            _snprintf(UQ.why, sizeof(UQ.why), "the entry's first bytes would cross an 8-byte block");
        else UQ.avail = 1;
    }
    log_line("  UNEQSEEN %s %s", UQ.avail ? "available" : "unavailable", UQ.avail ? "" : UQ.why);
    return UQ.avail;
}

static int is_cart(int32_t g) { return g == 218 || g == 345; }
/* the hook: unit = rcx, frame = { r9, r8, rdx, rcx, return address }; always lets the call run */
static void uq_event(uint8_t *unit, uint64_t *frame)
{
    int32_t acc, bonus; uint8_t slot = (uint8_t)frame[2]; uint32_t rva; int i;
    if (!UQ.on) return;
    if (!WD.tid || GetCurrentThreadId() != WD.tid) return;
    UQ.calls++;
    if (!unit) return;
    memcpy(&acc, unit + 0x948, 4); memcpy(&bonus, unit + 0x950, 4);      /* SMUnit Equipment: Accessory, Bonus */
    if (!is_cart(acc) && !is_cart(bonus)) return;
    UQ.carts++; g_dirty = 1;
    rva = (uint32_t)(frame[4] - (uint64_t)(uintptr_t)g_base);
    for (i = 0; i < UQ.nseen; i++) if (UQ.seen[i].rva == rva && UQ.seen[i].slot == slot && UQ.seen[i].acc == acc && UQ.seen[i].bonus == bonus) { UQ.seen[i].n++; break; }
    if (i == UQ.nseen && UQ.nseen < UQ_SEEN_MAX) { uq_seen *s = &UQ.seen[UQ.nseen++]; s->rva = rva; s->slot = slot; s->acc = acc; s->bonus = bonus; s->n = 1; }
    {   FILETIME ft; ULARGE_INTEGER u; uq_ev *v = &UQ.log[UQ.ilog];
        GetSystemTimeAsFileTime(&ft); u.LowPart = ft.dwLowDateTime; u.HighPart = ft.dwHighDateTime;
        v->ms = (u.QuadPart - 116444736000000000ull) / 10000ull; v->unit = (uint64_t)(uintptr_t)unit; v->rva = rva; v->slot = slot; v->acc = acc; v->bonus = bonus;
        UQ.ilog = (UQ.ilog + 1) % UQ_LOG; if (UQ.nlog < UQ_LOG) UQ.nlog++; }
}
static void uq_hook(uint8_t *unit, uint64_t *frame)
{
    __try { uq_event(unit, frame); }
    __except (EXCEPTION_EXECUTE_HANDLER) { UQ.faults++; }
}

/* stub: push rcx rdx r8 r9; sub rsp,28h; lea rdx,[rsp+28h]; mov rax,<hook>; call rax; add rsp,28h; pop r9 r8 rdx rcx;
 * push rbp; push rbx; push rdi; push r15; jmp [rip+0] -> entry + 6 (no skip branch: count only) */
static int uq_make(void)
{
    static const uint8_t pre[]  = { 0x51, 0x52, 0x41, 0x50, 0x41, 0x51, 0x48, 0x83, 0xEC, 0x28, 0x48, 0x8D, 0x54, 0x24, 0x28, 0x48, 0xB8 };
    static const uint8_t post[] = { 0xFF, 0xD0, 0x48, 0x83, 0xC4, 0x28, 0x41, 0x59, 0x41, 0x58, 0x5A, 0x59 };
    uint8_t *p = alloc_near(g_base, g_imgsize), *resume = UQ.entry + UQ_LEN;
    void *fn = (void *)&uq_hook;
    size_t n = 0; int32_t rel; DWORD old;
    if (!p) return 0;
    memcpy(p + n, pre, sizeof(pre)); n += sizeof(pre);
    memcpy(p + n, &fn, 8); n += 8;
    memcpy(p + n, post, sizeof(post)); n += sizeof(post);
    memcpy(p + n, UQ_ORIG, UQ_LEN); n += UQ_LEN;
    p[n++] = 0xFF; p[n++] = 0x25; p[n++] = 0; p[n++] = 0; p[n++] = 0; p[n++] = 0; memcpy(p + n, &resume, 8); n += 8;
    rel = (int32_t)((intptr_t)p - (intptr_t)(UQ.entry + 5));
    UQ.jmp[0] = 0xE9; memcpy(UQ.jmp + 1, &rel, 4); UQ.jmp[5] = 0x90;
    if (!VirtualProtect(p, 0x1000, PAGE_EXECUTE_READ, &old)) { VirtualFree(p, 0, MEM_RELEASE); return 0; }
    FlushInstructionCache(GetCurrentProcess(), p, 0x1000);
    UQ.stub = p;
    log_line("UNEQSEEN: stub at %p (unequip %p)", (void *)p, (void *)UQ.entry);
    return 1;
}
static int uq_set(int on)
{
    char w[160]; int r = 1;
    if (on) {
        if (!UQ.stub && !uq_make()) { log_line("UNEQSEEN: no free memory near the game module for a stub"); return 0; }
        if (memcmp(UQ.entry, UQ.jmp, UQ_LEN) == 0) return 1;
        r = write_bytes(UQ.entry, UQ_ORIG, UQ.jmp, UQ_LEN, w, sizeof(w));
    } else {
        if (!UQ.stub || memcmp(UQ.entry, UQ.jmp, UQ_LEN) != 0) return 1;
        r = write_bytes(UQ.entry, UQ.jmp, UQ_ORIG, UQ_LEN, w, sizeof(w));
    }
    if (r != 1) { log_line("UNEQSEEN: the entry not %s: %s", on ? "hooked" : "restored", w); if (r < 0) internal_failure("uneqseen write failed"); return 0; }
    return 1;
}
static void uneq_off(const char *why)
{
    if (!UQ.avail) return;
    InterlockedExchange(&UQ.on, 0);
    uq_set(0);
    log_line("UNEQSEEN off (%s): calls %llu, on carts %llu", why, UQ.calls, UQ.carts);
    g_dirty = 1;
}
static void uneq_cmd(int argc, char **argv)
{
    int v;
    g_dirty = 1;
    if (!UQ.avail) { UQ.bad++; log_line("UNEQSEEN refused: unavailable (%s)", UQ.why); return; }
    if (argc == 2 && on_off(argv[1], &v)) {
        if (!v) { uneq_off("UNEQSEEN OFF"); return; }
        if (UQ.on && memcmp(UQ.entry, UQ.jmp, UQ_LEN) == 0) return;
        if (!WD.tid || GetCurrentThreadId() != WD.tid) { UQ.bad++; log_line("UNEQSEEN ON refused: not on the game thread"); return; }
        InterlockedExchange(&UQ.on, 1);
        if (!uq_set(1)) { InterlockedExchange(&UQ.on, 0); UQ.avail = 0; _snprintf(UQ.why, sizeof(UQ.why), "the entry could not be written"); return; }
        log_line("UNEQSEEN on (count only)");
        return;
    }
    UQ.bad++; log_line("UNEQSEEN refused: needs ON | OFF");
}
