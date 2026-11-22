/* coop_tlhold.h - lane 83: TLHOLD, a friend's own trades no longer enter its trade screen's log; the host's log is
 * carried (coop_x_people.lua: "V T" lines, the friend's log rebuilt as the host's). Included once by coop_patch.c.
 *
 * Why (READ): 4cd4080 (engine rcx, ... six arguments and more on the stack) appends one record to the engine's trade
 * log (+1440h, 30h a record; the oldest goes at 1000): from and to buildings, regions, good, amount, price, day, the
 * trader's name. It writes nothing else and calls nothing that broadcasts; its 9 callers (the trading post's sales and
 * buys, the trader's task steps) do not read its result. Each copy's own trades enter its own log; on a friend that
 * record stood until the next rebuild (l83r20a: a count the host never had, 0.32 s).
 *   TLHOLD ON    friend: the routine's first 5 bytes ("mov [rsp+8],rbx") into a stub of plain code (no C call, the
 *                arguments untouched): a call on the game thread returns at once (skipped, counted); a call from
 *                another thread runs the routine (the moved instruction, then a jump back).
 *   TLHOLD OFF   the entry as it was.
 * The carry's rebuild writes the array itself (UE4SS), not through the routine: it is not held. Signature TLADD
 * (4cd4080). Known build only. Status "TLHOLD off|on skipped=" or "TLHOLD unavailable <why>". */
#define TLH_LEN 5
static const uint8_t TLH_ORIG[TLH_LEN] = { 0x48, 0x89, 0x5C, 0x24, 0x08 };
static struct {
    int avail; char why[160];
    uint8_t *entry, *stub; uint8_t jmp[TLH_LEN];
    volatile LONG on, skipped;
    unsigned bad;
} TLH;

static int tlhold_status(char *buf, size_t len)
{
    if (g_off) return _snprintf(buf, len, "TLHOLD unavailable dll is off\r\n");
    if (!TLH.avail) return _snprintf(buf, len, "TLHOLD unavailable %s\r\n", TLH.why);
    return _snprintf(buf, len, "TLHOLD %s skipped=%ld bad=%u\r\n", TLH.on ? "on" : "off", (long)TLH.skipped, TLH.bad);
}

static int tlhold_scan(void)
{
    int known = g_stamp == KNOWN_TIMESTAMP && g_imgsize == KNOWN_IMAGESIZE;
    uint8_t *ks = TLH.stub, kj[TLH_LEN];
    memcpy(kj, TLH.jmp, TLH_LEN);
    memset(&TLH, 0, sizeof(TLH)); TLH.stub = ks; memcpy(TLH.jmp, kj, TLH_LEN);
    if (!known) _snprintf(TLH.why, sizeof(TLH.why), "another game build (timestamp %X)", g_stamp);
    else if (g_hit[S_TLADD].hits != 1) _snprintf(TLH.why, sizeof(TLH.why), "TLADD signature has %d hits (need exactly 1)", g_hit[S_TLADD].hits);
    else {
        TLH.entry = g_base + g_hit[S_TLADD].rva;
        if (memcmp(TLH.entry, TLH_ORIG, TLH_LEN) != 0 && !(TLH.stub && TLH.entry[0] == 0xE9))
            _snprintf(TLH.why, sizeof(TLH.why), "the entry does not start with its known bytes");
        else if (((uintptr_t)TLH.entry & 7) + TLH_LEN > 8)
            _snprintf(TLH.why, sizeof(TLH.why), "the entry's first bytes would cross an 8-byte block");
        else TLH.avail = 1;
    }
    log_line("  TLHOLD %s %s", TLH.avail ? "available" : "unavailable", TLH.avail ? "" : TLH.why);
    return TLH.avail;
}

/* the stub (plain code; rax and r10 only, which a callee may change):
 *    mov rax,&TLH.on ; cmp dword [rax],0 ; je pass
 *    mov eax,gs:[48h] (this thread's id) ; mov r10,&WD.tid ; cmp eax,[r10] ; jne pass
 *    mov r10,&TLH.skipped ; lock inc dword [r10] ; ret
 *  pass: mov [rsp+8],rbx ; jmp [rip+0] -> entry + 5 */
static int tlh_make(void)
{
    uint8_t *p = alloc_near(g_base, g_imgsize), *resume = TLH.entry + TLH_LEN;
    void *aon = (void *)&TLH.on, *atid = (void *)&WD.tid, *askip = (void *)&TLH.skipped;
    size_t n = 0; int32_t rel; DWORD old;
    if (!p) return 0;
    p[n++] = 0x48; p[n++] = 0xB8; memcpy(p + n, &aon, 8); n += 8;              /* 0: mov rax,imm64 */
    p[n++] = 0x83; p[n++] = 0x38; p[n++] = 0x00;                                /* 10: cmp dword [rax],0 */
    p[n++] = 0x74; p[n++] = 0x26;                                               /* 13: je pass (53) */
    p[n++] = 0x65; p[n++] = 0x8B; p[n++] = 0x04; p[n++] = 0x25; p[n++] = 0x48; p[n++] = 0; p[n++] = 0; p[n++] = 0;   /* 15: mov eax,gs:[48h] */
    p[n++] = 0x49; p[n++] = 0xBA; memcpy(p + n, &atid, 8); n += 8;             /* 23: mov r10,imm64 */
    p[n++] = 0x41; p[n++] = 0x3B; p[n++] = 0x02;                                /* 33: cmp eax,[r10] */
    p[n++] = 0x75; p[n++] = 0x0F;                                               /* 36: jne pass (53) */
    p[n++] = 0x49; p[n++] = 0xBA; memcpy(p + n, &askip, 8); n += 8;            /* 38: mov r10,imm64 */
    p[n++] = 0xF0; p[n++] = 0x41; p[n++] = 0xFF; p[n++] = 0x02;                 /* 48: lock inc dword [r10] */
    p[n++] = 0xC3;                                                              /* 52: ret */
    memcpy(p + n, TLH_ORIG, TLH_LEN); n += TLH_LEN;                             /* 53: pass: the moved instruction */
    p[n++] = 0xFF; p[n++] = 0x25; p[n++] = 0; p[n++] = 0; p[n++] = 0; p[n++] = 0; memcpy(p + n, &resume, 8); n += 8;
    rel = (int32_t)((intptr_t)p - (intptr_t)(TLH.entry + 5));
    TLH.jmp[0] = 0xE9; memcpy(TLH.jmp + 1, &rel, 4);
    if (!VirtualProtect(p, 0x1000, PAGE_EXECUTE_READ, &old)) { VirtualFree(p, 0, MEM_RELEASE); return 0; }
    FlushInstructionCache(GetCurrentProcess(), p, 0x1000);
    TLH.stub = p;
    return 1;
}
static int tlh_set(int on)
{
    char w[160]; int r = 1;
    if (on) {
        if (!TLH.stub && !tlh_make()) { log_line("TLHOLD: no free memory near the game module for a stub"); return 0; }
        if (memcmp(TLH.entry, TLH.jmp, TLH_LEN) == 0) return 1;
        r = write_bytes(TLH.entry, TLH_ORIG, TLH.jmp, TLH_LEN, w, sizeof(w));
    } else {
        if (!TLH.stub || memcmp(TLH.entry, TLH.jmp, TLH_LEN) != 0) return 1;
        r = write_bytes(TLH.entry, TLH.jmp, TLH_ORIG, TLH_LEN, w, sizeof(w));
    }
    if (r != 1) { log_line("TLHOLD: the entry not %s: %s", on ? "hooked" : "restored", w); if (r < 0) internal_failure("tlhold write failed"); return 0; }
    return 1;
}
static void tlhold_off(const char *why)
{
    if (!TLH.avail) return;
    InterlockedExchange(&TLH.on, 0);
    tlh_set(0);
    log_line("TLHOLD off (%s): skipped %ld", why, (long)TLH.skipped);
    g_dirty = 1;
}
static void tlhold_on(void)
{
    g_dirty = 1;
    if (!TLH.avail) { TLH.bad++; log_line("TLHOLD ON refused: unavailable (%s)", TLH.why); return; }
    if (TLH.on && TLH.stub && memcmp(TLH.entry, TLH.jmp, TLH_LEN) == 0) return;
    InterlockedExchange(&TLH.on, 1);
    if (!tlh_set(1)) { tlhold_off("the hook could not be set"); TLH.avail = 0; _snprintf(TLH.why, sizeof(TLH.why), "the entry could not be written"); return; }
    log_line("TLHOLD on (friend: this copy's own trades no longer enter its trade log; the host's is carried)");
}
static void tlhold_cmd(int argc, char **argv)
{
    int v;
    g_dirty = 1;
    if (!TLH.avail) { TLH.bad++; log_line("TLHOLD refused: unavailable (%s)", TLH.why); return; }
    if (argc == 2 && on_off(argv[1], &v)) { if (v) tlhold_on(); else tlhold_off("TLHOLD OFF"); return; }
    TLH.bad++; log_line("TLHOLD refused: needs ON | OFF");
}
