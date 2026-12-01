/* coop_keepcart.h - lane 88, round 13: KEEPCART, a friend's villager the host names as a hand-cart carrier keeps its
 * cart when its own game starts it on a task by itself (lane 74's unbuilt case, design_task30_drop.txt "way B").
 * Included once by coop_patch.c.
 *
 * Why (static read, research/2026-11-10-game-probe/lanes/lane_s21_88/amtread/handcart_read.txt): the cart is never
 * dropped by setTask; the routine that starts a task calls SMUnit::unequipAllTools (4e273d0, rcx = the unit) just
 * before it, and that unequips the Accessory slot (+948h, the hand cart) with the game's unequip (4e26b30): one
 * registered cart on the ground with the goods. A carrier never starts a conversation (30) itself, but a lazy
 * neighbour picks it as its partner (NewTask_Conversation 4dc22c0: unequipAllTools(partner) at 4dc2739, return
 * 4dc273e, then setTask(partner, 30)). On a friend the cart module gives the cart back 20 to 51 ms later; a reading in
 * that gap sees a loose cart (l64pin21 day 373).
 *   KEEPCART ON         the entry hooked (count only: every call by return address, with whether the unit holds the
 *                       hand cart); nothing is skipped
 *   KEEPCART SKIP ON|OFF  with the hook on: a call from a SELF-START site (the conversation partner's, CONVPART
 *                       4dc2739; the ox guide's, FOLLOW_OX 4e15b15 and FOLLOW_GUIDE 4e117e9; a retinue member's
 *                       conversation partner's, RETINUE_PARTNER 4e14fa2: l88K2's one drop, task 30) for a unit on the list
 *                       whose Accessory slot (+948h) holds the hand cart (218) returns at once (the unit keeps its cart,
 *                       goods and tools; the caller's setTask still ends its old task). Never the job chooser's
 *                       (4ddb8c7) or any other call; the flee path (17) unequips the cart itself and is not covered.
 *   KEEPCART SET <unit hex>,...|-   the list, whole (the host-named carriers' units on this copy, from the cart
 *                       module). Units are compared with rcx only; a listed address is never read.
 *   KEEPCART OFF        the entry as it was; the list kept (ALLOFF empties it).
 * The entry's first 6 bytes (push rbx; sub rsp,30h) move into the stub; the entry gets jmp rel32 + nop, written on
 * the game thread (the routine's only thread: nothing runs inside the six bytes then). A fault in the hook turns
 * skipping off and leaves counting. Known build only.
 * Status: "KEEPCART off|count|on|unavailable <why> skip=on|off (count: hooked, counting only; never the word "on" then, which the
 * host's everything-off rule looks for: the host counts too) listed= calls= cart= skipped= other= faults= bad=" and
 * "KCSEEN <return rva>/<holds the cart 0|1>x<n> ..." (8: the calls on a unit holding the cart first, then the most frequent). */
#define KC_LEN      6
#define KC_MAX      256
#define KC_SEEN_MAX 32
#define KC_SLOT     0x948       /* SMUnit Equipment.Accessory (int32 good id; 0 = empty): unequipAllTools tests it before unequip(unit, 4) */
#define KC_CART     218         /* the hand cart's good id (4ded390 compares +948h with 0DAh) */
#define KC_SITES    4           /* the self-start calls: the conversation partner, the ox's guide (2 sites), a retinue member's partner */
static const uint8_t KC_ORIG[KC_LEN] = { 0x40, 0x53, 0x48, 0x83, 0xEC, 0x30 };
typedef struct { uint32_t rva; uint8_t holds; unsigned n; } kc_seen;
#define KC_LOG 32
typedef struct { uint64_t ms, unit; uint32_t rva; char what; } kc_ev;   /* (round 14) the last qualifying calls */
static struct {
    int avail; char why[160];
    uint8_t *entry, *stub; uint8_t jmp[KC_LEN];
    uint64_t ret[KC_SITES];     /* the self-start calls' return addresses (0 = not found): CONVPART, FOLLOW_OX, FOLLOW_GUIDE, RETINUE_PARTNER */
    volatile LONG on, skip;
    int n; uint64_t unit[KC_MAX];
    unsigned long long calls, cart, skipped, would, other, faults;
    unsigned bad; int latchSaid;
    int nseen; kc_seen seen[KC_SEEN_MAX];
    int nlog, ilog; kc_ev log[KC_LOG];
} KC;

static int keepcart_status(char *buf, size_t len)
{
    int n = 0, i, j, top[8], nt = 0;
    if (g_off) return _snprintf(buf, len, "KEEPCART unavailable dll is off\r\n");
    if (!KC.avail) return _snprintf(buf, len, "KEEPCART unavailable %s\r\n", KC.why);
    n += _snprintf(buf + n, len - (size_t)n, "KEEPCART %s skip=%s sites=%d listed=%d calls=%llu cart=%llu skipped=%llu would=%llu other=%llu faults=%llu bad=%u\r\nKCSEEN",
                   !KC.on ? "off" : KC.skip ? "on" : "count", KC.skip ? "on" : "off", (KC.ret[0] != 0) + (KC.ret[1] != 0) + (KC.ret[2] != 0) + (KC.ret[3] != 0), KC.n,
                   KC.calls, KC.cart, KC.skipped, KC.would, KC.other, KC.faults, KC.bad);
    for (i = 0; i < KC.nseen && nt < 8; i++) {          /* the 8 most frequent, most first (a small selection) */
        int best = -1;
        for (j = 0; j < KC.nseen; j++) {
            int k, used = 0;
            for (k = 0; k < nt; k++) if (top[k] == j) used = 1;
            /* the calls on a unit holding the cart first (the ones that drop a cart), then the most frequent */
            if (!used && (best < 0 || KC.seen[j].holds > KC.seen[best].holds || (KC.seen[j].holds == KC.seen[best].holds && KC.seen[j].n > KC.seen[best].n))) best = j;
        }
        if (best < 0) break;
        top[nt++] = best;
        n += _snprintf(buf + n, len - (size_t)n, " %X/%ux%u", KC.seen[best].rva, KC.seen[best].holds, KC.seen[best].n);
    }
    /* (round 14) the last KC_LOG qualifying calls, oldest first: <unix ms>/<unit>/<return rva>/<S skipped|W would skip>
     * (the DLL's log file is capped and turns over: this line is what a probe reads) */
    n += _snprintf(buf + n, len - (size_t)n, "\r\nKCLOG");
    for (i = 0; i < KC.nlog; i++) {
        const kc_ev *v = &KC.log[(KC.ilog - KC.nlog + i + KC_LOG) % KC_LOG];
        n += _snprintf(buf + n, len - (size_t)n, " %llu/%llX/%X/%c", v->ms, v->unit, v->rva, v->what);
    }
    n += _snprintf(buf + n, len - (size_t)n, "\r\n");
    return n < 0 ? 0 : n;
}

static int keepcart_scan(void)
{
    int known = g_stamp == KNOWN_TIMESTAMP && g_imgsize == KNOWN_IMAGESIZE;
    uint8_t *ks = KC.stub, kj[KC_LEN];
    memcpy(kj, KC.jmp, KC_LEN);
    memset(&KC, 0, sizeof(KC)); KC.stub = ks; memcpy(KC.jmp, kj, KC_LEN);
    if (!known) _snprintf(KC.why, sizeof(KC.why), "another game build (timestamp %X)", g_stamp);
    else if (g_hit[S_UNEQALL].hits != 1) _snprintf(KC.why, sizeof(KC.why), "UNEQALL signature has %d hits (need exactly 1)", g_hit[S_UNEQALL].hits);
    else {
        KC.entry = g_base + g_hit[S_UNEQALL].rva;
        if (memcmp(KC.entry, KC_ORIG, KC_LEN) != 0 && !(KC.stub && KC.entry[0] == 0xE9))
            _snprintf(KC.why, sizeof(KC.why), "the entry does not start with its known bytes");
        else if (((uintptr_t)KC.entry & 7) + KC_LEN > 8)
            _snprintf(KC.why, sizeof(KC.why), "the entry's first bytes would cross an 8-byte block");
        else KC.avail = 1;
        /* the self-start calls: each signature's E8 must reach the entry (checked here as well as by the K_SITE rule) */
        if (KC.avail) {
            static const int sig[KC_SITES] = { S_CONVPART, S_FOLLOWOX, S_FOLLOWGD, S_RETPART };
            static const int off[KC_SITES] = { 3, 24, 19, 3 };
            int k;
            for (k = 0; k < KC_SITES; k++) if (g_hit[sig[k]].hits == 1) {
                const uint8_t *e8 = g_base + g_hit[sig[k]].rva + off[k];
                int32_t rel; memcpy(&rel, e8 + 1, 4);
                if (e8[0] == 0xE8 && e8 + 5 + rel == KC.entry) KC.ret[k] = (uint64_t)(uintptr_t)(e8 + 5);
            }
        }
    }
    log_line("  KEEPCART %s %s (self-start calls found: partner %d, ox guide %d, guide %d, retinue partner %d)", KC.avail ? "available" : "unavailable", KC.avail ? "" : KC.why, KC.ret[0] != 0, KC.ret[1] != 0, KC.ret[2] != 0, KC.ret[3] != 0);
    return KC.avail;
}

static void kc_note(uint32_t rva, uint8_t holds)
{
    int i;
    for (i = 0; i < KC.nseen; i++) if (KC.seen[i].rva == rva && KC.seen[i].holds == holds) { KC.seen[i].n++; return; }
    if (KC.nseen < KC_SEEN_MAX) { kc_seen *s = &KC.seen[KC.nseen++]; s->rva = rva; s->holds = holds; s->n = 1; }
}
/* the hook: unit = rcx at the entry; frame = { r9, r8, rdx, rcx, return address }. Returns 1 = return at once. */
static int kc_event(uint8_t *unit, uint64_t *frame)
{
    uint8_t holds = 0; int i, listed = 0, site = 0;
    if (!KC.on) return 0;
    if (!WD.tid || GetCurrentThreadId() != WD.tid) { KC.other++; return 0; }
    KC.calls++;
    if (unit && range_readable(unit + KC_SLOT, 4)) { int32_t v; memcpy(&v, unit + KC_SLOT, 4); holds = v == KC_CART; }
    if (holds) KC.cart++;
    kc_note((uint32_t)(frame[4] - (uint64_t)(uintptr_t)g_base), holds);
    for (i = 0; i < KC_SITES; i++) if (KC.ret[i] && frame[4] == KC.ret[i]) site = 1;
    if (!holds || !site) return 0;
    for (i = 0; i < KC.n; i++) if (KC.unit[i] == (uint64_t)(uintptr_t)unit) { listed = 1; break; }
    if (!listed) return 0;
    /* (round 14) every qualifying call is logged in both modes (the per-event proof: "would skip" must be followed by
     * the cart module's loss of that carrier, "skipped" by none) */
    g_dirty = 1;
    {   FILETIME ft; ULARGE_INTEGER u; kc_ev *v = &KC.log[KC.ilog];
        GetSystemTimeAsFileTime(&ft); u.LowPart = ft.dwLowDateTime; u.HighPart = ft.dwHighDateTime;
        v->ms = (u.QuadPart - 116444736000000000ull) / 10000ull; v->unit = (uint64_t)(uintptr_t)unit;
        v->rva = (uint32_t)(frame[4] - (uint64_t)(uintptr_t)g_base); v->what = KC.skip ? 'S' : 'W';
        KC.ilog = (KC.ilog + 1) % KC_LOG; if (KC.nlog < KC_LOG) KC.nlog++; }
    if (!KC.skip) { KC.would++; log_line("KEEPCART would skip unit %llX site %X", (unsigned long long)(uintptr_t)unit, (unsigned)(frame[4] - (uint64_t)(uintptr_t)g_base)); return 0; }
    KC.skipped++;
    log_line("KEEPCART skipped unit %llX site %X", (unsigned long long)(uintptr_t)unit, (unsigned)(frame[4] - (uint64_t)(uintptr_t)g_base));
    return 1;
}
static int kc_hook(uint8_t *unit, uint64_t *frame)
{
    __try { return kc_event(unit, frame); }
    __except (EXCEPTION_EXECUTE_HANDLER) { KC.faults++; InterlockedExchange(&KC.skip, 0); return 0; }
}

/* stub: push rcx rdx r8 r9; sub rsp,28h; lea rdx,[rsp+28h]; mov rax,<hook>; call rax; add rsp,28h; pop r9 r8 rdx rcx;
 * test eax,eax; jz +1; ret; push rbx; sub rsp,30h; jmp [rip+0] -> entry + 6 */
static int kc_make(void)
{
    static const uint8_t pre[]  = { 0x51, 0x52, 0x41, 0x50, 0x41, 0x51, 0x48, 0x83, 0xEC, 0x28, 0x48, 0x8D, 0x54, 0x24, 0x28, 0x48, 0xB8 };
    static const uint8_t post[] = { 0xFF, 0xD0, 0x48, 0x83, 0xC4, 0x28, 0x41, 0x59, 0x41, 0x58, 0x5A, 0x59, 0x85, 0xC0, 0x74, 0x01, 0xC3 };
    uint8_t *p = alloc_near(g_base, g_imgsize), *resume = KC.entry + KC_LEN;
    void *fn = (void *)&kc_hook;
    size_t n = 0; int32_t rel; DWORD old;
    if (!p) return 0;
    memcpy(p + n, pre, sizeof(pre)); n += sizeof(pre);
    memcpy(p + n, &fn, 8); n += 8;
    memcpy(p + n, post, sizeof(post)); n += sizeof(post);
    memcpy(p + n, KC_ORIG, KC_LEN); n += KC_LEN;
    p[n++] = 0xFF; p[n++] = 0x25; p[n++] = 0; p[n++] = 0; p[n++] = 0; p[n++] = 0; memcpy(p + n, &resume, 8); n += 8;
    rel = (int32_t)((intptr_t)p - (intptr_t)(KC.entry + 5));
    KC.jmp[0] = 0xE9; memcpy(KC.jmp + 1, &rel, 4); KC.jmp[5] = 0x90;
    if (!VirtualProtect(p, 0x1000, PAGE_EXECUTE_READ, &old)) { VirtualFree(p, 0, MEM_RELEASE); return 0; }
    FlushInstructionCache(GetCurrentProcess(), p, 0x1000);
    KC.stub = p;
    log_line("KEEPCART: stub at %p (unequipAllTools %p)", (void *)p, (void *)KC.entry);
    return 1;
}
static int kc_set(int on)
{
    char w[160]; int r = 1;
    if (on) {
        if (!KC.stub && !kc_make()) { log_line("KEEPCART: no free memory near the game module for a stub"); return 0; }
        if (memcmp(KC.entry, KC.jmp, KC_LEN) == 0) return 1;
        r = write_bytes(KC.entry, KC_ORIG, KC.jmp, KC_LEN, w, sizeof(w));
    } else {
        if (!KC.stub || memcmp(KC.entry, KC.jmp, KC_LEN) != 0) return 1;
        r = write_bytes(KC.entry, KC.jmp, KC_ORIG, KC_LEN, w, sizeof(w));
    }
    if (r != 1) { log_line("KEEPCART: the entry not %s: %s", on ? "hooked" : "restored", w); if (r < 0) internal_failure("keepcart write failed"); return 0; }
    return 1;
}
static void keepcart_off(const char *why, int clear)
{
    if (!KC.avail) return;
    InterlockedExchange(&KC.skip, 0);
    InterlockedExchange(&KC.on, 0);
    kc_set(0);
    if (clear) KC.n = 0;
    log_line("KEEPCART off (%s): calls %llu, holding %llu, skipped %llu", why, KC.calls, KC.cart, KC.skipped);
    g_dirty = 1;
}
static void keepcart_cmd(int argc, char **argv)
{
    int v;
    g_dirty = 1;
    if (!KC.avail) { KC.bad++; log_line("KEEPCART refused: unavailable (%s)", KC.why); return; }
    if (argc == 2 && on_off(argv[1], &v)) {
        if (!v) { keepcart_off("KEEPCART OFF", 0); return; }
        if (KC.on && memcmp(KC.entry, KC.jmp, KC_LEN) == 0) return;
        if (!WD.tid || GetCurrentThreadId() != WD.tid) { KC.bad++; log_line("KEEPCART ON refused: not on the game thread"); return; }
        InterlockedExchange(&KC.on, 1);
        if (!kc_set(1)) { InterlockedExchange(&KC.on, 0); KC.avail = 0; _snprintf(KC.why, sizeof(KC.why), "the entry could not be written"); return; }
        log_line("KEEPCART on (count only until SKIP ON)");
        return;
    }
    if (argc == 3 && _stricmp(argv[1], "SKIP") == 0 && on_off(argv[2], &v)) {
        if (v && !KC.ret[0] && !KC.ret[1] && !KC.ret[2] && !KC.ret[3]) { KC.bad++; log_line("KEEPCART SKIP ON refused: no self-start call was found"); return; }
        /* (round 14) a fault in the hook turned skipping off for good: a resent SKIP ON does not turn it on again */
        if (v && KC.faults) { if (KC.skip == 0 && !KC.latchSaid) { KC.latchSaid = 1; log_line("KEEPCART SKIP ON refused: the hook faulted (%llu), skipping stays off", KC.faults); } return; }
        if ((KC.skip != 0) != (v != 0)) log_line("KEEPCART SKIP %s", v ? "on" : "off");     /* only a change is logged */
        InterlockedExchange(&KC.skip, v ? 1 : 0);
        return;
    }
    if (argc == 3 && _stricmp(argv[1], "SET") == 0) {
        uint64_t u[KC_MAX]; int n = 0;
        if (strcmp(argv[2], "-") != 0) {
            char *s = argv[2];
            while (*s) {
                char *e; unsigned long long a = _strtoui64(s, &e, 16);
                if (e == s || (*e != ',' && *e != 0) || a == 0 || (a & 7) != 0 || n >= KC_MAX) { KC.bad++; log_line("KEEPCART SET refused: '%.40s' is not a unit list (hex,...)", argv[2]); return; }
                u[n++] = a; s = *e ? e + 1 : e;
            }
        }
        memcpy(KC.unit, u, sizeof(u[0]) * (size_t)n); KC.n = n;
        return;
    }
    KC.bad++; log_line("KEEPCART refused: needs ON | OFF | SKIP ON|OFF | SET <unit hex>,...|-");
}
