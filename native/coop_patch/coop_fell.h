/* ------------------------------------------------------------------ FELL (lane 54): a tree being felled falls at the host's moment
 * (research/2026-11-10-game-probe/lanes/lane_s21_54/report.txt). Included by coop_patch.c.
 *
 * Why (READ in the game file): a felling does not end at a stroke count. The work-hit routine (4dc5270), felling
 * branch, finds the tree in a list of its target building's region (region +CD0h: records of 28h bytes, the count at
 * +CD8h; the lookup is 4c63c60, signature TREEFIND: a record's first three doubles are the tree's place, compared with
 * the task's place within 1 cm), takes 5.0 from the record's float at +18h at every stroke (4dc5a97, signature FELLHIT:
 * "movss xmm0,[rax+rdx*8+18h]; subss xmm0,5.0; movss [rax+rdx*8+18h],xmm0") and lets the tree fall only once that
 * float is no longer above 0 (4dc5c73 "comiss 0,[..+18h]; jb leave"). The record is made when a villager reaches the
 * tree. Each copy's villager reaches its tree at its own moment, so on a friend the tree is still standing when the
 * host's has fallen; the board's next task then ends the felling and the tree never falls there.
 *   FELL <region> <x> <y>     the record of the tree at that place (cm, within FELL_TOL on both axes) in that region's
 *                             list gets 0 at +18h when it is above 0: this copy's villager's next stroke fells it, by
 *                             the game's own code (the fall, the felled tree, the task's end). No record there (no
 *                             villager of this copy has reached the tree yet, or it has fallen): nothing is written.
 * The region address must look like an object of the game (committed, 8-aligned, its vtable in the module); the list
 * must be committed memory and hold at most FELL_MAXN records. Nothing is called, no code is patched: one float.
 * The offsets are the ones the two signatures hold (checked at the scan). Known build only.
 * Status: "FELL available fells= already= misses= bad= faults=" or "FELL unavailable <why>". */
#define FELL_LIST      0xCD0       /* region: the records' address; the count (int32) 8 bytes on (the game's array) */
#define FELL_REC       0x28
#define FELL_LEFT      0x18        /* record: what is left of the tree (float; 5.0 off at every stroke) */
#define FELL_MAXN      20000
#define FELL_TOL       1.5         /* cm: the board's line carries the place rounded to whole cm */
#define TF_COUNT_AT    7           /* TREEFIND: "movsxd rax,[rcx+CD8h]": its disp32 */
#define TF_LIST_AT     42          /* ... "mov rcx,[rcx+CD0h]" */
#define FH_LIST_AT     7           /* FELLHIT: "mov rax,[rax+CD0h]" */
#define FH_LEFT_AT     16          /* ... "movss xmm0,[rax+rdx*8+18h]": its disp8 */
#define FH_LEFT_AT2    30          /* ... "movss [rax+rdx*8+18h],xmm0" */
static struct { int avail; char why[160]; unsigned fells, already, misses, bad, faults; } FLL;
/* ---- lane 88, round 8: FELL HOLD (research\2026-11-10-game-probe\lanes\lane_s21_88\design_fell_hold.txt).
 * A friend's felling stroke takes 5.0 off the tree record at its own pace, so a friend's tree fell before the host's or
 * after it. FELL HOLD ON replaces the stroke's "subss xmm0,[5.0]" (FELLHIT + 17: F3 0F 5C 05 rel32, 8 bytes, one
 * aligned block in the known build) with an 8-byte no-op: the stroke stores the record's value back unchanged, so a tree
 * never wears down here and falls at the first stroke after FELL wrote 0 (the host's word). OFF puts the bytes kept at
 * ON back; ALLOFF and the DLL's own restore take it out. The state is always read from the bytes in memory.
 * A lease: the mod sends ON again every 30 s while it wants the hold; a hold with no ON for FH_LEASE_MS (90 s) goes off
 * by itself in the tick (a mod module that stopped must not leave a friend's trees standing for good).
 *   FELL HOLD ON|OFF            status: "... hold=on|off ons= offs= holdrefused= expired="
 *   FELL HOLD LEASE <ms>        the lease, 1000 to 600000 ms (for the desk test) */
#define FH_LEASE_MS    90000ULL
#define FH_SUB_AT      17
static const uint8_t FH_NOP8[8] = { 0x0F, 0x1F, 0x84, 0x00, 0x00, 0x00, 0x00, 0x00 };
static const uint8_t FH_SUB4[4] = { 0xF3, 0x0F, 0x5C, 0x05 };
static struct { int saved; uint8_t orig[8]; unsigned ons, offs, refused, expired; unsigned long long on_t, lease; } FHD;
static uint8_t *fell_hold_at(void) { return g_base + g_hit[S_FELLHIT].rva + FH_SUB_AT; }
/* 1 = the no-op is in, 0 = the game's subss is there, -1 = neither */
static int fell_hold_state(void)
{
    const uint8_t *a;
    if (!FLL.avail) return -1;
    a = fell_hold_at();
    if (memcmp(a, FH_NOP8, 8) == 0) return 1;
    if (memcmp(a, FH_SUB4, 4) == 0) return 0;
    return -1;
}
static void fell_hold_set(int on)
{
    char why[160]; int r, st;
    uint8_t *a;
    g_dirty = 1;
    if (!FLL.avail) { FHD.refused++; log_line("FELL HOLD refused: unavailable (%s)", FLL.why); return; }
    a = fell_hold_at(); st = fell_hold_state();
    if (st == (on ? 1 : 0)) { log_line("FELL HOLD already %s", on ? "on" : "off"); return; }
    if (st < 0) { FHD.refused++; log_line("FELL HOLD %s refused: the stroke's bytes are neither the game's nor the no-op", on ? "ON" : "OFF"); return; }
    if (on) {
        memcpy(FHD.orig, a, 8); FHD.saved = 1;
        r = write_bytes(a, FHD.orig, FH_NOP8, 8, why, sizeof(why));
    } else {
        if (!FHD.saved) { FHD.refused++; log_line("FELL HOLD OFF refused: the game's bytes were not kept"); return; }
        r = write_bytes(a, FH_NOP8, FHD.orig, 8, why, sizeof(why));
    }
    if (r == 1) { if (on) FHD.ons++; else FHD.offs++; log_line("FELL HOLD %s at %p", on ? "on" : "off", (void *)a); }
    else { FHD.refused++; log_line("FELL HOLD %s FAILED: %s", on ? "ON" : "OFF", why); if (r < 0) internal_failure("fell hold write failed"); }
}
static void fell_hold_off(const char *why) { if (FLL.avail && fell_hold_state() == 1) { log_line("FELL HOLD off (%s)", why); fell_hold_set(0); } }
/* ---- lane 88, round 8: FELL NOW (research\2026-11-10-game-probe\lanes\lane_s21_88\design_fell_now.txt; the read of the
 * game's code: fallread\). A friend's tree at the host's felled tree's place has a record and no villager of this copy
 * strikes it, so FELL alone never makes it fall. FELL NOW calls the game's own fall of a tree, FELLTREE (4ceecf0:
 * engine, region, record index, unit -> 1 = fallen), with a unit of this copy as the feller: the foliage instance goes,
 * the felled tree is spawned (FallingTrees, the region's ground list), the record is removed, the forest mask painted.
 * Right after it, on the new felled tree (the one entry FallingTrees gained, its region the one given): the feller
 * (+2C8h) and the owner (+2D8h) are cleared (no early AI tick for a unit that did not fell; the mod sets the host's
 * owner), its type (+30Ch) and amount (+308h) are the host's. With <edge> 1 the game's forest-edge swap FORESTEDGE
 * (4c5a750) follows at the record's place, as the game runs it after a fall at its feller's place.
 *   FELL NOW <region> <x> <y> <unit> <engine> <type>:<amt>:<edge>      type or amt -1 = as the game set it
 * The unit must be an SMUnit of this build (its vtable ASMUnit's or ASMSiegeUnit's), not flagged by the game's own
 * validity bit, not dead, not on the animal path, its masterPtr the engine given. At most FN_PER_TICK calls a tick; a
 * place whose fall came back half done (0: the game found no foliage instance) is not tried again. Known build only;
 * FALLSITE's two calls must reach FELLTREE and FORESTEDGE. An exception makes FELL NOW unavailable for the session.
 * Status: "FELLNOW available now= miss= half= bad= faults= edges= nofix=" or "FELLNOW unavailable <why>". */
#define FN_VT_UNIT     0x7F5AFD0   /* ASMUnit's vtable (stored by its constructor, 4d9f031) */
#define FN_VT_SIEGE    0x7F5B728   /* ASMSiegeUnit's */
#define FN_U_BYTES     0xB00
#define FN_U_FLAGS     0x08        /* the game's validity test: bit 30 of this u32 (e.g. 4ca423d) */
#define FN_U_DEAD      0x30C       /* SMUnit.dead (reflected, bool) */
#define FN_U_MASTER    0x318       /* SMUnit.masterPtr (reflected): the engine */
#define FN_U_ANIMAL    0xAB2       /* getWorkplace's animal path (returns +338h unchecked) */
#define FN_E_FALLING   0x7E8       /* RTSMultiEngineCPP.FallingTrees (reflected): { data, num, max } */
#define FN_A_BYTES     0x410
#define FN_A_FELLER    0x2C8       /* the felled tree's feller (not reflected; read only at the fall's end) */
#define FN_A_REGION    0x2D0       /* Resource.region (reflected) */
#define FN_A_OWNER     0x2D8       /* Resource.belongsTo (reflected) */
#define FN_A_AMT       0x308       /* Resource.amt (reflected, int) */
#define FN_A_TYPE      0x30C       /* Resource.type (reflected, int) */
#define FS_TREE_CALL   72          /* FALLSITE: its E8 to FELLTREE */
#define FS_EDGE_CALL   122         /* ... and to FORESTEDGE */
#define FN_PER_TICK    4
#define FN_HALF_MAX    64
typedef uint8_t (*felltree_fn)(void *engine, void *region, int32_t idx, void *unit);
typedef void (*forestedge_fn)(void *region, const double *pos);
static struct { int avail, nhalf, edge_off; char why[160]; unsigned now, miss, half, bad, faults, edges, nofix, tick; double half_xy[FN_HALF_MAX][2]; uint8_t *tree, *edge; } FNW;
static void fell_now_scan(int known)
{
    memset(&FNW, 0, sizeof(FNW));
    if (!known) _snprintf(FNW.why, sizeof(FNW.why), "another game build (timestamp %X)", g_stamp);
    else if (!FLL.avail) _snprintf(FNW.why, sizeof(FNW.why), "FELL is unavailable (%s)", FLL.why);
    else if (g_hit[S_FELLTREE].hits != 1) _snprintf(FNW.why, sizeof(FNW.why), "FELLTREE signature has %d hits (need exactly 1)", g_hit[S_FELLTREE].hits);
    else if (g_hit[S_FORESTEDGE].hits != 1) _snprintf(FNW.why, sizeof(FNW.why), "FORESTEDGE signature has %d hits (need exactly 1)", g_hit[S_FORESTEDGE].hits);
    else if (g_hit[S_FALLSITE].hits != 1) _snprintf(FNW.why, sizeof(FNW.why), "FALLSITE signature has %d hits (need exactly 1)", g_hit[S_FALLSITE].hits);
    else {
        const uint8_t *fs = g_base + g_hit[S_FALLSITE].rva;
        uint8_t *tree = g_base + g_hit[S_FELLTREE].rva, *edge = g_base + g_hit[S_FORESTEDGE].rva;
        int32_t r1, r2;
        memcpy(&r1, fs + FS_TREE_CALL + 1, 4); memcpy(&r2, fs + FS_EDGE_CALL + 1, 4);
        if (fs[FS_TREE_CALL] != 0xE8 || fs + FS_TREE_CALL + 5 + r1 != tree) _snprintf(FNW.why, sizeof(FNW.why), "FALLSITE's call does not reach FELLTREE");
        else if (fs[FS_EDGE_CALL] != 0xE8 || fs + FS_EDGE_CALL + 5 + r2 != edge) _snprintf(FNW.why, sizeof(FNW.why), "FALLSITE's second call does not reach FORESTEDGE");
        else { FNW.tree = tree; FNW.edge = edge; FNW.avail = 1; }
    }
    log_line("  FELLNOW %s %s", FNW.avail ? "available" : "unavailable", FNW.avail ? "" : FNW.why);
}
static int fell_now_status(char *buf, size_t len)
{
    if (g_off) return _snprintf(buf, len, "FELLNOW unavailable dll is off\r\n");
    if (!FNW.avail) return _snprintf(buf, len, "FELLNOW unavailable %s\r\n", FNW.why);
    return _snprintf(buf, len, "FELLNOW available now=%u miss=%u half=%u bad=%u faults=%u edges=%u nofix=%u\r\n", FNW.now, FNW.miss, FNW.half, FNW.bad, FNW.faults, FNW.edges, FNW.nofix);
}
static void fell_now(int argc, char **argv)
{
    char why[200]; char *e1, *e2, *e3, *e4, *e5;
    unsigned long long reg, unit, eng; double x, y, pos[3]; long ty, am, edge;
    uint8_t *fa = NULL; int32_t fnum = 0, idx = -1, i; int got = 0; uint8_t ok = 0; DWORD code = 0;
    g_dirty = 1;
    if (!FNW.avail) { FNW.bad++; log_line("FELL NOW refused: unavailable (%s)", FNW.why); return; }
    if (argc != 8) { FNW.bad++; log_line("FELL NOW refused: needs <region> <x> <y> <unit> <engine> <type>:<amt>:<edge>"); return; }
    reg = _strtoui64(argv[2], &e1, 16); x = strtod(argv[3], &e2); y = strtod(argv[4], &e3); unit = _strtoui64(argv[5], &e4, 16); eng = _strtoui64(argv[6], &e5, 16);
    if (e1 == argv[2] || *e1 || e2 == argv[3] || *e2 || e3 == argv[4] || *e3 || e4 == argv[5] || *e4 || e5 == argv[6] || *e5 ||
        sscanf(argv[7], "%ld:%ld:%ld", &ty, &am, &edge) != 3) { FNW.bad++; log_line("FELL NOW refused: not <hex region> <x> <y> <hex unit> <hex engine> <type>:<amt>:<edge>"); return; }
    if (FNW.tick >= FN_PER_TICK) { FNW.bad++; log_line("FELL NOW refused: %d calls in this tick already", FN_PER_TICK); return; }
    for (i = 0; i < FNW.nhalf; i++)
        if (fabs(FNW.half_xy[i][0] - x) <= FELL_TOL && fabs(FNW.half_xy[i][1] - y) <= FELL_TOL) { FNW.bad++; log_line("FELL NOW refused: %.0f %.0f came back half done before", x, y); return; }
    if (!comp_sane(reg, FELL_LIST + 16, why, sizeof(why))) { FNW.bad++; log_line("FELL NOW refused: the region: %s", why); return; }
    if (!comp_sane(eng, FN_E_FALLING + 16, why, sizeof(why))) { FNW.bad++; log_line("FELL NOW refused: the engine: %s", why); return; }
    if (!comp_sane(unit, FN_U_BYTES, why, sizeof(why))) { FNW.bad++; log_line("FELL NOW refused: the unit: %s", why); return; }
    __try {
        const uint8_t *u = (const uint8_t *)(uintptr_t)unit, *r = (const uint8_t *)(uintptr_t)reg, *E = (const uint8_t *)(uintptr_t)eng;
        uintptr_t vt = *(const uintptr_t *)u;
        uint8_t *a = *(uint8_t *volatile *)(r + FELL_LIST);
        int32_t n = *(volatile int32_t *)(r + FELL_LIST + 8), fmax;
        if (vt != (uintptr_t)g_base + FN_VT_UNIT && vt != (uintptr_t)g_base + FN_VT_SIEGE) { _snprintf(why, sizeof(why), "not a unit of this build (vtable +%IX)", vt - (uintptr_t)g_base); goto refused; }
        if ((*(const uint32_t *)(u + FN_U_FLAGS) >> 30) & 1) { _snprintf(why, sizeof(why), "the unit fails the game's validity test"); goto refused; }
        if (*(const uint64_t *)(u + FN_U_MASTER) != eng) { _snprintf(why, sizeof(why), "the unit's engine is %llX, not %llX", *(const uint64_t *)(u + FN_U_MASTER), eng); goto refused; }
        if (u[FN_U_DEAD]) { _snprintf(why, sizeof(why), "the unit is dead"); goto refused; }
        if (u[FN_U_ANIMAL]) { _snprintf(why, sizeof(why), "the unit is on the animal path"); goto refused; }
        if (n < 0 || n > FELL_MAXN || (n > 0 && (a == NULL || ((uintptr_t)a & 7) || !range_readable(a, (size_t)n * FELL_REC)))) { _snprintf(why, sizeof(why), "the region's tree list does not look like one (%p, %d records)", (void *)a, (int)n); goto refused; }
        for (i = 0; i < n; i++) {
            const uint8_t *rec = a + (size_t)i * FELL_REC;
            double rx, ry;
            memcpy(&rx, rec, 8); memcpy(&ry, rec + 8, 8);
            if (rx - x > FELL_TOL || x - rx > FELL_TOL || ry - y > FELL_TOL || y - ry > FELL_TOL) continue;
            idx = i; memcpy(pos, rec, 24); break;
        }
        fa = *(uint8_t *volatile *)(E + FN_E_FALLING); fnum = *(volatile int32_t *)(E + FN_E_FALLING + 8); fmax = *(volatile int32_t *)(E + FN_E_FALLING + 12);
        if (fnum < 0 || fmax < fnum || fmax > 100000 || (fnum > 0 && (fa == NULL || !range_readable(fa, (size_t)fnum * 8)))) { _snprintf(why, sizeof(why), "the engine's FallingTrees does not look like a list (%p, %d of %d)", (void *)fa, (int)fnum, (int)fmax); goto refused; }
        got = 1;
    refused:;
    } __except (EXCEPTION_EXECUTE_HANDLER) { FNW.faults++; log_line("FELL NOW: exception %08lX reading the arguments", GetExceptionCode()); return; }
    if (!got) { FNW.bad++; log_line("FELL NOW refused: %s", why); return; }
    if (idx < 0) { FNW.miss++; return; }
    FNW.tick++;
    __try { ok = ((felltree_fn)FNW.tree)((void *)(uintptr_t)eng, (void *)(uintptr_t)reg, idx, (void *)(uintptr_t)unit); }
    __except (EXCEPTION_EXECUTE_HANDLER) { code = GetExceptionCode(); FNW.faults++; FNW.avail = 0; _snprintf(FNW.why, sizeof(FNW.why), "exception %08lX in an earlier call", code);
        log_line("FELL NOW %.0f %.0f: exception %08lX in the game's fall: FELL NOW is now unavailable", x, y, code); return; }
    if (!ok) {
        FNW.half++;
        if (FNW.nhalf < FN_HALF_MAX) { FNW.half_xy[FNW.nhalf][0] = x; FNW.half_xy[FNW.nhalf][1] = y; FNW.nhalf++; }
        log_line("FELL NOW %.0f %.0f: the game's fall came back half done (no foliage instance at the record): the place is not tried again", x, y);
        return;
    }
    FNW.now++;
    __try {
        const uint8_t *E = (const uint8_t *)(uintptr_t)eng;
        uint8_t *fa2 = *(uint8_t *volatile *)(E + FN_E_FALLING), *act = NULL; int32_t fn2 = *(volatile int32_t *)(E + FN_E_FALLING + 8);
        int fixed = 0;
        if (fn2 == fnum + 1 && fa2 && range_readable(fa2, (size_t)fn2 * 8)) act = *(uint8_t **)(fa2 + (size_t)fnum * 8);
        if (act && !((uintptr_t)act & 7) && range_readable(act, FN_A_BYTES)) {
            uintptr_t avt = *(const uintptr_t *)act;
            if (avt >= (uintptr_t)g_base && avt < (uintptr_t)g_base + g_imgsize && *(const uint64_t *)(act + FN_A_REGION) == reg) {
                *(volatile uint64_t *)(act + FN_A_FELLER) = 0; *(volatile uint64_t *)(act + FN_A_OWNER) = 0;
                if (ty >= 0) *(volatile int32_t *)(act + FN_A_TYPE) = (int32_t)ty;
                if (am >= 0) *(volatile int32_t *)(act + FN_A_AMT) = (int32_t)am;
                fixed = 1;
            }
        }
        if (!fixed) { FNW.nofix++; log_line("FELL NOW %.0f %.0f: the new felled tree was not found in FallingTrees (%d, then %d): its feller, owner, type and amount stay as the game set them", x, y, (int)fnum, (int)fn2); }
        else log_line("FELL NOW %.0f %.0f: fell (record %d), felled tree %p, type %ld amt %ld", x, y, (int)idx, (void *)act, ty, am);
    } __except (EXCEPTION_EXECUTE_HANDLER) { FNW.faults++; log_line("FELL NOW %.0f %.0f: exception %08lX after the fall", x, y, GetExceptionCode()); }
    if (edge && !FNW.edge_off) {
        __try { ((forestedge_fn)FNW.edge)((void *)(uintptr_t)reg, pos); FNW.edges++; }
        __except (EXCEPTION_EXECUTE_HANDLER) { FNW.faults++; FNW.edge_off = 1; log_line("FELL NOW %.0f %.0f: exception %08lX in the forest-edge swap: it is not called again", x, y, GetExceptionCode()); }
    }
}

/* in the tick: a hold whose lease ran out goes off; FELL NOW's count of this tick starts again */
static void fell_hold_tick(void)
{
    FNW.tick = 0;
    if (!FLL.avail || fell_hold_state() != 1) return;
    if (GetTickCount64() - FHD.on_t >= (FHD.lease ? FHD.lease : FH_LEASE_MS)) { FHD.expired++; fell_hold_off("no ON within the lease"); }
}

static int fell_status(char *buf, size_t len)
{
    if (g_off) return _snprintf(buf, len, "FELL unavailable dll is off\r\n");
    if (!FLL.avail) return _snprintf(buf, len, "FELL unavailable %s\r\n", FLL.why);
    return _snprintf(buf, len, "FELL available fells=%u already=%u misses=%u bad=%u faults=%u hold=%s ons=%u offs=%u holdrefused=%u expired=%u\r\n", FLL.fells, FLL.already, FLL.misses, FLL.bad, FLL.faults,
                     fell_hold_state() == 1 ? "on" : "off", FHD.ons, FHD.offs, FHD.refused, FHD.expired);
}

static int fell_scan(void)
{
    int known = g_stamp == KNOWN_TIMESTAMP && g_imgsize == KNOWN_IMAGESIZE;
    memset(&FLL, 0, sizeof(FLL)); memset(&FHD, 0, sizeof(FHD));     /* lane 88: FELL HOLD's kept bytes too */
    if (!known) _snprintf(FLL.why, sizeof(FLL.why), "another game build (timestamp %X)", g_stamp);
    else if (g_hit[S_TREEFIND].hits != 1) _snprintf(FLL.why, sizeof(FLL.why), "TREEFIND signature has %d hits (need exactly 1)", g_hit[S_TREEFIND].hits);
    else if (g_hit[S_FELLHIT].hits != 1) _snprintf(FLL.why, sizeof(FLL.why), "FELLHIT signature has %d hits (need exactly 1)", g_hit[S_FELLHIT].hits);
    else {
        const uint8_t *t = g_base + g_hit[S_TREEFIND].rva, *h = g_base + g_hit[S_FELLHIT].rva;
        uint32_t c, l, l2;
        memcpy(&c, t + TF_COUNT_AT, 4); memcpy(&l, t + TF_LIST_AT, 4); memcpy(&l2, h + FH_LIST_AT, 4);
        if (l != FELL_LIST || l2 != FELL_LIST || c != FELL_LIST + 8) _snprintf(FLL.why, sizeof(FLL.why), "the tree list is at +%X / +%X (count +%X), not +%X", l, l2, c, FELL_LIST);
        else if (h[FH_LEFT_AT] != FELL_LEFT || h[FH_LEFT_AT2] != FELL_LEFT) _snprintf(FLL.why, sizeof(FLL.why), "a stroke writes +%X, not +%X", h[FH_LEFT_AT2], FELL_LEFT);
        else FLL.avail = 1;
    }
    log_line("  FELL %s %s", FLL.avail ? "available" : "unavailable", FLL.avail ? "" : FLL.why);
    fell_now_scan(known);           /* lane 88, round 8 */
    amt_scan(known);                /* lane 88, round 9 */
    return FLL.avail;
}

static void fell_cmd(int argc, char **argv)
{
    char why[200]; char *e1, *e2, *e3;
    unsigned long long reg; double x, y;
    g_dirty = 1;
    if (argc == 4 && _stricmp(argv[1], "HOLD") == 0 && _stricmp(argv[2], "LEASE") == 0) {    /* FELL HOLD LEASE <ms> */
        unsigned long ms = strtoul(argv[3], &e1, 10);
        if (*e1 || ms < 1000 || ms > 600000) { FHD.refused++; log_line("FELL HOLD LEASE refused: 1000 to 600000 ms"); }
        else { FHD.lease = ms; log_line("FELL HOLD LEASE %lu ms", ms); }
        return;
    }
    if (argc >= 2 && _stricmp(argv[1], "NOW") == 0) { fell_now(argc, argv); return; }     /* lane 88, round 8 */
    if (argc == 3 && _stricmp(argv[1], "HOLD") == 0) {               /* lane 88: FELL HOLD ON|OFF */
        int v;
        if (on_off(argv[2], &v)) { if (v) FHD.on_t = GetTickCount64(); fell_hold_set(v); } else { FHD.refused++; log_line("FELL HOLD refused: ON or OFF"); }
        return;
    }
    if (!FLL.avail) { FLL.bad++; log_line("FELL refused: unavailable (%s)", FLL.why); return; }
    if (argc != 4) { FLL.bad++; log_line("FELL refused: needs <region> <x> <y>"); return; }
    reg = _strtoui64(argv[1], &e1, 16); x = strtod(argv[2], &e2); y = strtod(argv[3], &e3);
    if (e1 == argv[1] || *e1 || e2 == argv[2] || *e2 || e3 == argv[3] || *e3) { FLL.bad++; log_line("FELL refused: '%.40s %.20s %.20s' is not <hex address> <x> <y>", argv[1], argv[2], argv[3]); return; }
    if (!comp_sane(reg, FELL_LIST + 16, why, sizeof(why))) { FLL.bad++; log_line("FELL refused: %s", why); return; }
    __try {
        const uint8_t *r = (const uint8_t *)(uintptr_t)reg;
        uint8_t *a = *(uint8_t *volatile *)(r + FELL_LIST);
        int32_t n = *(volatile int32_t *)(r + FELL_LIST + 8), i;
        if (n == 0) { FLL.misses++; return; }
        if (n < 0 || n > FELL_MAXN || a == NULL || ((uintptr_t)a & 7) || !range_readable(a, (size_t)n * FELL_REC)) {
            FLL.bad++; log_line("FELL refused: the region's tree list does not look like one (%p, %d records)", (void *)a, (int)n); return;
        }
        for (i = 0; i < n; i++) {
            uint8_t *rec = a + (size_t)i * FELL_REC;
            double rx, ry; float left;
            memcpy(&rx, rec, 8); memcpy(&ry, rec + 8, 8);
            if (rx - x > FELL_TOL || x - rx > FELL_TOL || ry - y > FELL_TOL || y - ry > FELL_TOL) continue;
            memcpy(&left, rec + FELL_LEFT, 4);
            if (left > 0.0f) { *(volatile float *)(rec + FELL_LEFT) = 0.0f; FLL.fells++; } else FLL.already++;
            return;
        }
        FLL.misses++;
    }
    __except (EXCEPTION_EXECUTE_HANDLER) { FLL.faults++; log_line("FELL: exception %08lX", GetExceptionCode()); }
}
