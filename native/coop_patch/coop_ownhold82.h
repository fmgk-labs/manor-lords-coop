/* coop_ownhold82.h - lane 82, task 82i: OWNHOLD, the player's own call-up and send-home made on a friend are held until
 * the host has the order (research/2026-11-10-game-probe/lanes/lane_s21_82/design_m82_click.txt). Included once by
 * coop_patch.c, after coop_sqjoin82.h (it uses sq_ms).
 *
 * R, the call-up: build() (4b2b3d0) calls RallySquads (4d79b40; rcx = the SquadComponent, rdx = &pawn.selectedSquads,
 * r8 = the rally tool marker's world transform: its place, 3 doubles, at +20h after the rotation) at 4b2b733 for the rally tool's click (type 53) and does not read
 * its result; after it setPlacedBuilding(0) and switchTab(2) close the tool. The player's click and the mod's helper lord
 * (the mirror's own call-up) both come this way: the pawn (rdx - 550h) tells them apart; the rival AI calls RallySquads
 * from elsewhere. ON writes the call's rel32 only (one aligned block) so that it reaches stub R:
 *   push rcx rdx r8 r9; sub rsp,28h; lea r9,[rsp+38h] (the saved rdx: the hook's 4th argument, task 82j); call
 *   oh_rally_hook; add rsp,28h; pop; test eax,eax; jz +1; ret (held: back after the call, the tool closes as after a
 *   real rally); jmp [rip] -> RallySquads (passed: the return address the game's).
 * (task 82j, design_m82_j.txt) A MIXED SELECTION (listed units with units the table does not hold: the player's
 *   retinue, a unit the host does not list) is held IN PART: the listed units go into the ring as one held call-up (the
 *   click's place), and the hook writes into the saved rdx the address of its own array header (a static buffer of
 *   the unlisted handles, count and max), so RallySquads, which reads the selection only as [rdx] and [rdx+8] (at its
 *   entry and again at 4d79f84, 4d7a200: never written, never passed on), calls up the unlisted ones here at the
 *   click as before; build() goes on as after any rally. Counted split=; a selection with no listed unit passes whole
 *   (mixed), as before.
 * H, the send-home: SquadComp::SetSkillActive (4d83ac0) sends a militia unit home (skill 0, no mercenary company) at
 * 4d83cba (its entry + 1FAh): mov edx,ebx; call RequestDisbandSquad (4d7f9b0); 4d83cc1 goes on. The call's rel32 crosses
 * an 8-byte block, so ON writes a 5-byte jmp at 4d83cba (inside one block) to stub H:
 *   mov edx,ebx; push rcx rdx r8 r9; sub rsp,20h; mov r8,[rsp+138h] (SetSkillActive's own return address: [rsp+0F8h] at
 *   the site); call oh_home_hook; add rsp,20h; pop; test eax,eax; jnz held; push [after]; jmp [RequestDisbandSquad]
 *   (passed: its return address the game's own, 4d83cc1); held: jmp [after].
 * The army panel's skill buttons reach SetSkillActive through MLBlueprintFunctionLibrary::SetSkillActive's loop
 * (4bfe912, returning to 4bfe917); its reflected thunk returns to 4b00ee2 (a blueprint's or the mod's own call).
 * The rule (game thread only; the table younger than its 2 s lease): R holds when the pawn is the player's lord the mod
 * named and every unit of the selection (1 to 16) is in the table; H holds when SetSkillActive's caller is the army
 * panel's library loop (with OWNHOLD THUNK ON also its reflected thunk) and the unit is in the table. A held event goes
 * into a ring of 32 for the mod (TAKE); each hold, and in WATCH mode each call, is written to the log at the tick.
 *   OWNHOLD ON | WATCH | OFF          ON: held by the rule; WATCH: nothing held, every call logged; OFF: the bytes back
 *   OWNHOLD SET <pawn> <h>,<h>,...|- [<m>,<m>,...|-]  the player's lord and his militia units the host lists (at most
 *                                     64): the lease; (task 82j) and all of his militia units this copy has (listed
 *                                     or not): a selection with an unlisted one of them is not split (see R)
 *   OWNHOLD <tok> TAKE (or TAKE <tok>) patch_reply.txt "R <tok> OWNHOLD ok n=<k> R/<ms>/<h>,<h>/<x>,<y>,<z> H/<ms>/<h> ..."
 *                                     (the ring emptied)
 *   OWNHOLD THUNK ON | OFF            the reflected thunk's calls count as the army panel's too (default off)
 * A fault in a hook stops holding for the session (every call then passes). ALLOFF and the DLL going off restore both
 * sites and empty the table and the ring. The sites are found by the lane's own patterns in one pass over .text (the
 * signature table is full): known build only; RallySquads, SetSkillActive, RequestDisbandSquad, build()'s call, the
 * library's call (and the thunk's) exactly one hit each; R's call reaches RallySquads (or stub R); at SetSkillActive's
 * entry + 0FEh skill 0's case with its js aimed at entry + 1FAh, where the bytes are the original call reaching
 * RequestDisbandSquad (or the jmp to stub H) followed by the jmp out of the case; the library's and the thunk's calls
 * reach SetSkillActive.
 * Status: "OWNHOLD off|on|watch|faulted listed= lease= pawn= thunk= rally=<calls>/<held>/<otherpawn>/<mixed>/<stale>
 *   home=<calls>/<held>/<notui>/<unlisted>/<stale> other= faults= bad= waiting= taken= lost= logged= split=" and
 *   "OWNRET <rva>x<n> ..." (SetSkillActive's callers seen at H, at most 8; "-" none). */
#ifndef COOP_OWNHOLD82_H
#define COOP_OWNHOLD82_H

#define OH_MAX        64
#define OH_SELMAX     16
#define OH_RING       32
#define OH_LOGN       64
#define OH_LOGLEN     240
#define OH_LOGMAX     6000
#define OH_RETN       8
#define OH_LEASE_MS   2000ull
#define OH_SEL_OFF    0x550      /* PawnCPP.selectedSquads: build() passes &pawn.selectedSquads */
#define OH_LOC_OFF    0x20       /* the place in the transform r8 points at (RallySquads reads [r8+20h], [r8+30h]: 4d7a1be) */
#define OH_H_OFF      0x1FA      /* the militia send-home in SetSkillActive, from its entry */
#define OH_HCASE_OFF  0xFE       /* skill 0's case (its mercenary test, then the js to the send-home) */
#define OH_PATMAX     80
#define OH_WATCH      2
#define OH_HOLD       1

enum { OHP_RSITE = 0, OHP_RALLY, OHP_SSA, OHP_DISB, OHP_LIB, OHP_THK, OHP_N };
static const char *const OH_PAT[OHP_N] = {
    /* build() 4b2b70b: cmp ecx,35h; jne; mov rcx,[rsi+340h]; lea rdx,[rsi+550h]; mov r8,[rsi+600h]; add r8,1D0h;
     * mov rcx,[rcx+2D0h]; call RallySquads; xor edx,edx; mov rcx,rsi; call setPlacedBuilding; lea rdx,[rsp+78h];
     * mov dword [rsp+78h],2; mov rcx,rsi; call (switchTab) */
    "83 F9 35 75 4E 48 8B 8E 40 03 00 00 48 8D 96 50 05 00 00 4C 8B 86 00 06 00 00 49 81 C0 D0 01 00 00 48 8B 89 D0 02 00 00 E8 ?? ?? ?? ?? 33 D2 48 8B CE E8 ?? ?? ?? ?? 48 8D 54 24 78 C7 44 24 78 02 00 00 00 48 8B CE E8",
    /* RallySquads 4d79b40 (entry) */
    "4C 8B DC 4D 89 43 18 49 89 53 10 55 56 41 54 41 55 41 56 41 57 49 8D AB 28 FD FF FF 48 81 EC A8 03 00 00 4C 8B 32 45 33 E4 48 63 42 08 4C 8B F9",
    /* SquadComp::SetSkillActive 4d83ac0 (entry: 7 pushes, sub rsp,0C0h: the frame H reads its return address from) */
    "48 89 5C 24 18 44 88 4C 24 20 89 54 24 10 48 89 4C 24 08 55 56 57 41 54 41 55 41 56 41 57 48 8D 6C 24 E1 48 81 EC C0 00 00 00 45 0F B6 F9 41 0F B6 F0 8B DA 48 8B F9 E8",
    /* SquadComp::RequestDisbandSquad 4d7f9b0 (entry) */
    "40 53 56 57 41 56 48 83 EC 48 48 8D B9 48 01 00 00 8B DA 4C 8B 07 48 8B F1 48 63 57 08 4C 8D 34 95 00 00 00 00",
    /* MLBlueprintFunctionLibrary::SetSkillActive's loop 4bfe900: mov edx,[rbx]; movzx r9d,sil; movzx r8d,bpl;
     * mov byte [rsp+20h],0; mov rcx,r14; call SetSkillActive; add rbx,4; cmp rbx,rdi; jne */
    "8B 13 44 0F B6 CE 44 0F B6 C5 C6 44 24 20 00 49 8B CE E8 ?? ?? ?? ?? 48 83 C3 04 48 3B DF 75 E0",
    /* SquadComponent::SetSkillActive's reflected thunk 4b00ecf: mov rcx,rbp; setne dil; add rdi,rax; mov [rbx+20h],rdi;
     * call SetSkillActive; mov [r14],al; add rsp,40h; pop r14 rdi rsi rbp rbx; ret */
    "48 8B CD 40 0F 95 C7 48 03 F8 48 89 7B 20 E8 ?? ?? ?? ?? 41 88 06 48 83 C4 40 41 5E 5F 5E 5D 5B C3",
};
static const int OH_E8[OHP_N] = { 40, -1, -1, -1, 18, 14 };
/* at SetSkillActive's entry + 0FEh: mov r8d,[r14+14Ch]; mov rcx,[rbp+5Fh]; test r8d,r8d; js <the send-home> */
static const uint8_t OH_HCASE[] = { 0x45, 0x8B, 0x86, 0x4C, 0x01, 0x00, 0x00, 0x48, 0x8B, 0x4D, 0x5F, 0x45, 0x85, 0xC0, 0x0F, 0x88 };
/* the send-home's tail at entry + 1FAh + 7: jmp <out>; then the next case: test r8,r8; je */
static const uint8_t OH_HTAIL0 = 0xE9;
static const uint8_t OH_HTAIL5[] = { 0x4D, 0x85, 0xC0, 0x0F, 0x84 };

static struct {
    uint8_t b[OHP_N][OH_PATMAX], m[OHP_N][OH_PATMAX];  /* m: 1 = the byte must match */
    int len[OHP_N], hits[OHP_N], parsed;
    uint32_t rva[OHP_N];
} OHF;

typedef struct { uint64_t ms; char kind; int n; int32_t h[OH_SELMAX]; double x, y, z; } oh_ev;
typedef struct { uint32_t rva; unsigned n; } oh_ret;
static struct {
    int avail; char why[200];
    uint8_t *rsite, *rally, *hsite, *disb, *ssa, *stub, *stubR, *stubH;
    uint8_t r_orig[4], r_new[4], h_orig[5], h_new[5];
    uint64_t retLib, retThk;
    volatile LONG on, hold; int mode, thunk;
    uint64_t pawn; int n; int32_t h[OH_MAX]; uint64_t setMs; unsigned sets;
    int nm; int32_t mh[OH_MAX];                        /* task 82j: all the player's militia units (listed or not) */
    unsigned long long rcalls, rheld, rpawn, rmixed, rstale, hcalls, hheld, hnotui, hunlisted, hstale, other, faults, taken, lost;
    unsigned long long rsplit;                         /* task 82j: mixed selections held in part */
    unsigned bad, logged;
    oh_ev ring[OH_RING]; unsigned ehead, etail;
    char logq[OH_LOGN][OH_LOGLEN]; unsigned lhead, ltail;
    oh_ret rets[OH_RETN]; int nrets;
} OH;

static int oh_hex(const char *s, uint8_t *b, uint8_t *m, int max)
{
    int n = 0;
    while (*s && n < max) {
        while (*s == ' ') s++;
        if (!*s) break;
        if (s[0] == '?' && s[1] == '?') { b[n] = 0; m[n] = 0; n++; s += 2; continue; }
        {   char hx[3]; hx[0] = s[0]; hx[1] = s[1]; hx[2] = 0;
            b[n] = (uint8_t)strtoul(hx, NULL, 16); m[n] = 1; n++; s += 2; }
    }
    return n;
}

/* the scan of .text (the scan's thread, or the first tick): every pattern in one pass */
static void ownhold_find(const uint8_t *text, uint32_t text_rva, size_t len)
{
    size_t i; int k, j;
    if (!OHF.parsed) { for (k = 0; k < OHP_N; k++) OHF.len[k] = oh_hex(OH_PAT[k], OHF.b[k], OHF.m[k], OH_PATMAX); OHF.parsed = 1; }
    for (k = 0; k < OHP_N; k++) { OHF.hits[k] = 0; OHF.rva[k] = 0; }
    for (i = 0; i + 1 < len; i++) {
        uint8_t c0 = text[i], c1 = text[i + 1];
        for (k = 0; k < OHP_N; k++) {
            if (c0 != OHF.b[k][0] || c1 != OHF.b[k][1] || i + (size_t)OHF.len[k] > len) continue;
            for (j = 2; j < OHF.len[k]; j++) if (OHF.m[k][j] && text[i + (size_t)j] != OHF.b[k][j]) break;
            if (j < OHF.len[k]) continue;
            if (OHF.hits[k] == 0) OHF.rva[k] = text_rva + (uint32_t)i;
            OHF.hits[k]++;
        }
    }
}

static uint8_t *oh_target(uint8_t *e8) { int32_t rel; memcpy(&rel, e8 + 1, 4); return e8 + 5 + rel; }

static int ownhold_scan(void)
{
    static const char *const NAMES[OHP_N] = { "build()'s rally call", "RallySquads", "SetSkillActive", "RequestDisbandSquad", "the army panel's library call", "the reflected thunk's call" };
    int known = g_stamp == KNOWN_TIMESTAMP && g_imgsize == KNOWN_IMAGESIZE, k;
    uint8_t *kstub = OH.stub, *kR = OH.stubR, *kH = OH.stubH, kr[4], kh[5];
    memcpy(kr, OH.r_new, 4); memcpy(kh, OH.h_new, 5);              /* a scan again (the stubs kept): their jumps kept too */
    memset(&OH, 0, sizeof(OH)); OH.stub = kstub; OH.stubR = kR; OH.stubH = kH; memcpy(OH.r_new, kr, 4); memcpy(OH.h_new, kh, 5);
    if (!known) { _snprintf(OH.why, sizeof(OH.why), "another game build (timestamp %X)", g_stamp); goto done; }
    for (k = 0; k < OHP_N; k++)
        if (OHF.hits[k] != 1) { _snprintf(OH.why, sizeof(OH.why), "%s has %d hits (need exactly 1)", NAMES[k], OHF.hits[k]); goto done; }
    OH.rally = g_base + OHF.rva[OHP_RALLY]; OH.ssa = g_base + OHF.rva[OHP_SSA]; OH.disb = g_base + OHF.rva[OHP_DISB];
    OH.rsite = g_base + OHF.rva[OHP_RSITE] + OH_E8[OHP_RSITE];
    if (OH.rsite[0] != 0xE8 || (oh_target(OH.rsite) != OH.rally && !(OH.stubR && oh_target(OH.rsite) == OH.stubR)))
        { _snprintf(OH.why, sizeof(OH.why), "build()'s rally call does not reach RallySquads"); goto done; }
    if (((uintptr_t)(OH.rsite + 1) & 7) + 4 > 8) { _snprintf(OH.why, sizeof(OH.why), "build()'s rally call's rel32 would cross an 8-byte block"); goto done; }
    {   int32_t ro = (int32_t)((intptr_t)OH.rally - (intptr_t)(OH.rsite + 5)); memcpy(OH.r_orig, &ro, 4); }
    {   uint8_t *hc = OH.ssa + OH_HCASE_OFF, *h = OH.ssa + OH_H_OFF; int32_t rel;
        if (memcmp(hc, OH_HCASE, sizeof(OH_HCASE)) != 0) { _snprintf(OH.why, sizeof(OH.why), "SetSkillActive's skill 0 case is not at its place"); goto done; }
        memcpy(&rel, hc + sizeof(OH_HCASE), 4);
        if (hc + sizeof(OH_HCASE) + 4 + rel != h) { _snprintf(OH.why, sizeof(OH.why), "skill 0's js does not reach the militia send-home"); goto done; }
        if (h[7] != OH_HTAIL0 || memcmp(h + 12, OH_HTAIL5, sizeof(OH_HTAIL5)) != 0) { _snprintf(OH.why, sizeof(OH.why), "the militia send-home's tail is not the known one"); goto done; }
        if (h[0] == 0x8B && h[1] == 0xD3 && h[2] == 0xE8) {
            memcpy(&rel, h + 3, 4);
            if (h + 7 + rel != OH.disb) { _snprintf(OH.why, sizeof(OH.why), "the militia send-home's call does not reach RequestDisbandSquad"); goto done; }
        } else if (!(h[0] == 0xE9 && OH.stubH && oh_target(h) == OH.stubH)) { _snprintf(OH.why, sizeof(OH.why), "the militia send-home's bytes are not the known ones"); goto done; }
        if (((uintptr_t)h & 7) + 5 > 8) { _snprintf(OH.why, sizeof(OH.why), "the send-home's 5 bytes would cross an 8-byte block"); goto done; }
        OH.hsite = h;
        OH.h_orig[0] = 0x8B; OH.h_orig[1] = 0xD3; OH.h_orig[2] = 0xE8;
        rel = (int32_t)((intptr_t)OH.disb - (intptr_t)(h + 7)); memcpy(OH.h_orig + 3, &rel, 2);
    }
    {   uint8_t *le8 = g_base + OHF.rva[OHP_LIB] + OH_E8[OHP_LIB], *te8 = g_base + OHF.rva[OHP_THK] + OH_E8[OHP_THK];
        if (le8[0] != 0xE8 || oh_target(le8) != OH.ssa) { _snprintf(OH.why, sizeof(OH.why), "the army panel's library call does not reach SetSkillActive"); goto done; }
        if (te8[0] != 0xE8 || oh_target(te8) != OH.ssa) { _snprintf(OH.why, sizeof(OH.why), "the reflected thunk's call does not reach SetSkillActive"); goto done; }
        OH.retLib = (uint64_t)(uintptr_t)(le8 + 5); OH.retThk = (uint64_t)(uintptr_t)(te8 + 5);
    }
    OH.avail = 1;
done:
    log_line("  OWNHOLD %s %s (rally call rva %X, SetSkillActive rva %X)", OH.avail ? "available" : "unavailable", OH.avail ? "" : OH.why,
             OHF.rva[OHP_RSITE] + OH_E8[OHP_RSITE], OHF.rva[OHP_SSA]);
    return OH.avail;
}

static int oh_lease_ok(void) { return OH.setMs && sq_ms() - OH.setMs <= OH_LEASE_MS; }
static int oh_listed(int32_t h) { int i; for (i = 0; i < OH.n; i++) if (OH.h[i] == h) return 1; return 0; }
static int oh_militia(int32_t h) { int i; for (i = 0; i < OH.nm; i++) if (OH.mh[i] == h) return 1; return 0; }

static void oh_log(const char *fmt, ...)
{
    va_list ap;
    char *d = OH.logq[OH.lhead % OH_LOGN];
    va_start(ap, fmt); _vsnprintf(d, OH_LOGLEN - 1, fmt, ap); va_end(ap);
    d[OH_LOGLEN - 1] = 0;
    OH.lhead++;
    if (OH.lhead - OH.ltail > OH_LOGN) OH.ltail = OH.lhead - OH_LOGN;
    g_dirty = 1;
}
static void oh_push(char kind, int n, const int32_t *h, double x, double y, double z)
{
    oh_ev *e = &OH.ring[OH.ehead % OH_RING];
    if (OH.ehead - OH.etail >= OH_RING) { OH.etail++; OH.lost++; }
    e->ms = sq_ms(); e->kind = kind; e->n = n < 0 ? 0 : n > OH_SELMAX ? OH_SELMAX : n;
    if (e->n) memcpy(e->h, h, sizeof(int32_t) * (size_t)e->n);
    e->x = x; e->y = y; e->z = z;
    OH.ehead++;
}
static int oh_units(char *buf, size_t len, int n, const int32_t *h)
{
    int i, k = 0;
    if (n <= 0) return _snprintf(buf, len, "-");
    for (i = 0; i < n && k >= 0 && (size_t)k < len; i++) k += _snprintf(buf + k, len - (size_t)k, i ? ",%d" : "%d", h[i]);
    return k;
}

/* (task 82j) the array header RallySquads gets for the unlisted part of a mixed selection (TArray: data, count, max),
 * used during that one call on the game thread */
static struct { int32_t *data; int32_t num, max; } g_oh_sel;
static int32_t g_oh_selbuf[OH_SELMAX];
/* R: 1 = held (the stub returns at once), 0 = RallySquads runs (with *slot, the saved rdx, maybe replaced: a split) */
static int oh_rally_ev(uint8_t *comp, uint8_t *sel, const double *loc, uint64_t *slot)
{
    uint8_t *pawn; int32_t *data = NULL, hs[OH_SELMAX], lh[OH_SELMAX], uh[OH_SELMAX]; int n = -1, i, all = 1, nl = 0, nu = 0, mine, haveLoc = 0;
    double x = 0, y = 0, z = 0; char us[OH_SELMAX * 12 + 4], ls[OH_SELMAX * 12 + 4], hr[OH_SELMAX * 12 + 4];
    (void)comp;
    if (!OH.on || !OH.hold) return 0;
    if (!WD.tid || GetCurrentThreadId() != WD.tid) { InterlockedIncrement64((volatile LONG64 *)&OH.other); return 0; }
    OH.rcalls++;
    pawn = sel - OH_SEL_OFF;
    mine = OH.pawn != 0 && (uint64_t)(uintptr_t)pawn == OH.pawn;
    if (range_readable(sel, 16)) { data = *(int32_t **)sel; n = *(const int32_t *)(sel + 8); }
    if (n > 0 && n <= OH_SELMAX && data && range_readable(data, (size_t)n * 4)) memcpy(hs, data, sizeof(int32_t) * (size_t)n);
    else n = n == 0 ? 0 : -1;
    for (i = 0; i < n; i++) { if (oh_listed(hs[i])) lh[nl++] = hs[i]; else { uh[nu++] = hs[i]; all = 0; } }
    if (loc && range_readable((const uint8_t *)loc + OH_LOC_OFF, 24)) {
        const double *pl = (const double *)((const uint8_t *)loc + OH_LOC_OFF);
        x = pl[0]; y = pl[1]; z = pl[2];
        haveLoc = x == x && y == y && z == z && x > -1e8 && x < 1e8 && y > -1e8 && y < 1e8 && z > -1e8 && z < 1e8;
    }
    oh_units(us, sizeof(us), n, hs);
    if (OH.mode == OH_WATCH) {
        oh_log("OWNHOLD watch rally ms=%llu pawn=%llX mine=%d units=%s n=%d listed=%d lease=%d at %.1f,%.1f,%.1f", sq_ms(), (unsigned long long)(uintptr_t)pawn, mine, us, n, n > 0 && all, oh_lease_ok(), x, y, z);
        return 0;
    }
    if (!mine) { OH.rpawn++; return 0; }
    if (!oh_lease_ok()) { OH.rstale++; oh_log("OWNHOLD rally passed (the table is older than its lease) units=%s", us); return 0; }
    if (n <= 0 || nl == 0 || !haveLoc) { OH.rmixed++; oh_log("OWNHOLD rally passed (%s) units=%s", n <= 0 ? "no unit selected" : nl == 0 ? "a unit not in the table" : "no place", us); return 0; }
    if (!all) {
        /* (task 82j) a mixed selection: the listed part held, RallySquads called with the unlisted part only. The saved
         * rdx is written last, once the event is in the ring and the header is filled. Not when an unlisted unit is one
         * of his militia units (the host does not list it yet): its own call-up here and the held ones' through the
         * host would deal the region's recruits in another order on each copy (mix82jb, mix82jd: the lists over 3 s);
         * the whole selection then acts here as before. */
        for (i = 0; i < nu; i++) if (oh_militia(uh[i])) {
            OH.rmixed++; oh_log("OWNHOLD rally passed (a militia unit not in the table: %d) units=%s", uh[i], us); return 0;
        }
        if (!slot || !range_readable((const uint8_t *)slot, 8) || *slot != (uint64_t)(uintptr_t)sel) {
            OH.rmixed++; oh_log("OWNHOLD rally passed (mixed, the saved selection not found) units=%s", us); return 0;
        }
        oh_push('R', nl, lh, x, y, z);
        OH.rsplit++;
        oh_units(ls, sizeof(ls), nl, lh); oh_units(hr, sizeof(hr), nu, uh);
        oh_log("OWNHOLD held rally (split: %d held, %d called up here) ms=%llu units=%s here=%s at %.1f,%.1f,%.1f", nl, nu, sq_ms(), ls, hr, x, y, z);
        memcpy(g_oh_selbuf, uh, sizeof(int32_t) * (size_t)nu);
        g_oh_sel.data = g_oh_selbuf; g_oh_sel.num = nu; g_oh_sel.max = nu;
        *slot = (uint64_t)(uintptr_t)&g_oh_sel;
        return 0;
    }
    oh_push('R', n, hs, x, y, z);
    OH.rheld++;
    oh_log("OWNHOLD held rally ms=%llu units=%s at %.1f,%.1f,%.1f", sq_ms(), us, x, y, z);
    return 1;
}
static int oh_rally_hook(uint8_t *comp, uint8_t *sel, const double *loc, uint64_t *slot)
{
    __try { return oh_rally_ev(comp, sel, loc, slot); }
    __except (EXCEPTION_EXECUTE_HANDLER) { OH.faults++; InterlockedExchange(&OH.hold, 0); return 0; }
}

static void oh_ret_note(uint64_t ret)
{
    uint32_t rva = (ret >= (uint64_t)(uintptr_t)g_base && ret < (uint64_t)(uintptr_t)g_base + g_imgsize) ? (uint32_t)(ret - (uint64_t)(uintptr_t)g_base) : 0xFFFFFFFFu;
    int i;
    for (i = 0; i < OH.nrets; i++) if (OH.rets[i].rva == rva) { OH.rets[i].n++; return; }
    if (OH.nrets < OH_RETN) { OH.rets[OH.nrets].rva = rva; OH.rets[OH.nrets].n = 1; OH.nrets++; }
}
/* H: 1 = held (the stub goes on after the call), 0 = RequestDisbandSquad runs */
static int oh_home_ev(uint8_t *comp, uint32_t h, uint64_t ret)
{
    int ui, listed; uint32_t rva;
    (void)comp;
    if (!OH.on || !OH.hold) return 0;
    if (!WD.tid || GetCurrentThreadId() != WD.tid) { InterlockedIncrement64((volatile LONG64 *)&OH.other); return 0; }
    OH.hcalls++;
    oh_ret_note(ret);
    rva = (ret >= (uint64_t)(uintptr_t)g_base && ret < (uint64_t)(uintptr_t)g_base + g_imgsize) ? (uint32_t)(ret - (uint64_t)(uintptr_t)g_base) : 0xFFFFFFFFu;
    ui = ret != 0 && (ret == OH.retLib || (OH.thunk && ret == OH.retThk));
    listed = oh_listed((int32_t)h);
    if (OH.mode == OH_WATCH) {
        oh_log("OWNHOLD watch home ms=%llu squad=%d ret=%X (%s) listed=%d lease=%d", sq_ms(), (int32_t)h, rva,
               ret == OH.retLib ? "the army panel's library loop" : ret == OH.retThk ? "the reflected thunk" : "another caller", listed, oh_lease_ok());
        return 0;
    }
    if (!ui) { OH.hnotui++; return 0; }
    if (!listed) { OH.hunlisted++; return 0; }
    if (!oh_lease_ok()) { OH.hstale++; oh_log("OWNHOLD home passed (the table is older than its lease) squad=%d", (int32_t)h); return 0; }
    {   int32_t one = (int32_t)h; oh_push('H', 1, &one, 0, 0, 0); }
    OH.hheld++;
    oh_log("OWNHOLD held home ms=%llu squad=%d ret=%X", sq_ms(), (int32_t)h, rva);
    return 1;
}
static int oh_home_hook(uint8_t *comp, uint32_t h, uint64_t ret)
{
    __try { return oh_home_ev(comp, h, ret); }
    __except (EXCEPTION_EXECUTE_HANDLER) { OH.faults++; InterlockedExchange(&OH.hold, 0); return 0; }
}

/* the tick (game thread): the new lines to the log */
static void ownhold_tick(void)
{
    while (OH.ltail != OH.lhead) {
        const char *s = OH.logq[OH.ltail % OH_LOGN];
        OH.ltail++;
        if (OH.logged >= OH_LOGMAX) continue;
        OH.logged++;
        log_line("%s", s);
    }
}

static int ownhold_status(char *buf, size_t len)
{
    int n = 0, i;
    char lease[24];
    if (g_off) return _snprintf(buf, len, "OWNHOLD unavailable dll is off\r\n");
    if (!OH.avail) return _snprintf(buf, len, "OWNHOLD unavailable %s\r\n", OH.why);
    if (OH.setMs) _snprintf(lease, sizeof(lease), "%llu", sq_ms() - OH.setMs); else _snprintf(lease, sizeof(lease), "-");
    n += _snprintf(buf + n, len - (size_t)n, "OWNHOLD %s listed=%d lease=%s pawn=%d thunk=%d rally=%llu/%llu/%llu/%llu/%llu home=%llu/%llu/%llu/%llu/%llu other=%llu faults=%llu bad=%u waiting=%u taken=%llu lost=%llu logged=%u split=%llu\r\nOWNRET",
                   !OH.on ? "off" : !OH.hold ? "faulted" : OH.mode == OH_WATCH ? "watch" : "on", OH.n, lease, OH.pawn != 0, OH.thunk,
                   OH.rcalls, OH.rheld, OH.rpawn, OH.rmixed, OH.rstale, OH.hcalls, OH.hheld, OH.hnotui, OH.hunlisted, OH.hstale,
                   OH.other, OH.faults, OH.bad, OH.ehead - OH.etail, OH.taken, OH.lost, OH.logged, OH.rsplit);
    for (i = 0; i < OH.nrets && n >= 0 && (size_t)n < len; i++) n += _snprintf(buf + n, len - (size_t)n, " %Xx%u", OH.rets[i].rva, OH.rets[i].n);
    if (!OH.nrets && n >= 0 && (size_t)n < len) n += _snprintf(buf + n, len - (size_t)n, " -");
    if (n >= 0 && (size_t)n < len) n += _snprintf(buf + n, len - (size_t)n, "\r\n");
    return n < 0 ? 0 : n;
}

static int oh_make(void)
{
    /* push rcx rdx r8 r9; sub rsp,28h; lea r9,[rsp+38h] (task 82j: the saved rdx, the hook's 4th argument); mov rax,imm64 */
    static const uint8_t rpre[]  = { 0x51, 0x52, 0x41, 0x50, 0x41, 0x51, 0x48, 0x83, 0xEC, 0x28, 0x4C, 0x8D, 0x4C, 0x24, 0x38, 0x48, 0xB8 };
    static const uint8_t rpost[] = { 0xFF, 0xD0, 0x48, 0x83, 0xC4, 0x28, 0x41, 0x59, 0x41, 0x58, 0x5A, 0x59, 0x85, 0xC0, 0x74, 0x01, 0xC3,
                                     0xFF, 0x25, 0x00, 0x00, 0x00, 0x00 };
    static const uint8_t hpre[]  = { 0x8B, 0xD3, 0x51, 0x52, 0x41, 0x50, 0x41, 0x51, 0x48, 0x83, 0xEC, 0x20,
                                     0x4C, 0x8B, 0x84, 0x24, 0x38, 0x01, 0x00, 0x00, 0x48, 0xB8 };
    static const uint8_t hpost[] = { 0xFF, 0xD0, 0x48, 0x83, 0xC4, 0x20, 0x41, 0x59, 0x41, 0x58, 0x5A, 0x59, 0x85, 0xC0, 0x75, 0x0C };
    uint8_t *p = alloc_near(g_base, g_imgsize), *q;
    void *fr = (void *)&oh_rally_hook, *fh = (void *)&oh_home_hook, *to = (void *)OH.rally, *after = (void *)(OH.hsite + 7), *disb = (void *)OH.disb;
    size_t n = 0; int32_t rel, d; DWORD old;
    if (!p) return 0;
    memcpy(p + n, rpre, sizeof(rpre)); n += sizeof(rpre); memcpy(p + n, &fr, 8); n += 8;
    memcpy(p + n, rpost, sizeof(rpost)); n += sizeof(rpost); memcpy(p + n, &to, 8); n += 8;
    q = p + 0x80; n = 0;                                                   /* stub H */
    memcpy(q + n, hpre, sizeof(hpre)); n += sizeof(hpre); memcpy(q + n, &fh, 8); n += 8;
    memcpy(q + n, hpost, sizeof(hpost)); n += sizeof(hpost);
    /* passed: push [after]; jmp [disb]; held: jmp [after]; then the two addresses (after at +A, disb at +A+8) */
    {   size_t at = n + 18, adr = (at + 7) & ~(size_t)7;
        q[n] = 0xFF; q[n + 1] = 0x35; d = (int32_t)(adr - (n + 6)); memcpy(q + n + 2, &d, 4);
        q[n + 6] = 0xFF; q[n + 7] = 0x25; d = (int32_t)(adr + 8 - (n + 12)); memcpy(q + n + 8, &d, 4);
        q[n + 12] = 0xFF; q[n + 13] = 0x25; d = (int32_t)(adr - (n + 18)); memcpy(q + n + 14, &d, 4);
        memcpy(q + adr, &after, 8); memcpy(q + adr + 8, &disb, 8); }
    rel = (int32_t)((intptr_t)p - (intptr_t)(OH.rsite + 5)); memcpy(OH.r_new, &rel, 4);
    OH.h_new[0] = 0xE9; rel = (int32_t)((intptr_t)q - (intptr_t)(OH.hsite + 5)); memcpy(OH.h_new + 1, &rel, 4);
    if (!VirtualProtect(p, 0x1000, PAGE_EXECUTE_READ, &old)) { VirtualFree(p, 0, MEM_RELEASE); return 0; }
    FlushInstructionCache(GetCurrentProcess(), p, 0x1000);
    OH.stub = p; OH.stubR = p; OH.stubH = q;
    log_line("OWNHOLD: stubs at %p and %p (the rally call %p, the send-home %p)", (void *)p, (void *)q, (void *)OH.rsite, (void *)OH.hsite);
    return 1;
}
/* both sites on (1) or off (0); 1 = done */
static int oh_set(int on)
{
    char why[160]; int r1 = 1, r2 = 1;
    if (on) {
        if (!OH.stub && !oh_make()) { log_line("OWNHOLD: no free memory near the game module for the stubs"); return 0; }
        if (memcmp(OH.rsite + 1, OH.r_new, 4) != 0) r1 = write_bytes(OH.rsite + 1, OH.r_orig, OH.r_new, 4, why, sizeof(why));
        if (r1 != 1) { log_line("OWNHOLD: the rally call not redirected: %s", why); if (r1 < 0) internal_failure("ownhold write failed"); return 0; }
        if (memcmp(OH.hsite, OH.h_new, 5) != 0) r2 = write_bytes(OH.hsite, OH.h_orig, OH.h_new, 5, why, sizeof(why));
        if (r2 != 1) {
            log_line("OWNHOLD: the send-home not redirected: %s", why);
            if (write_bytes(OH.rsite + 1, OH.r_new, OH.r_orig, 4, why, sizeof(why)) != 1) log_line("OWNHOLD: the rally call not restored: %s", why);
            if (r2 < 0) internal_failure("ownhold write failed");
            return 0;
        }
        return 1;
    }
    if (OH.stub && memcmp(OH.rsite + 1, OH.r_new, 4) == 0) r1 = write_bytes(OH.rsite + 1, OH.r_new, OH.r_orig, 4, why, sizeof(why));
    if (r1 != 1) { log_line("OWNHOLD: the rally call not restored: %s", why); if (r1 < 0) internal_failure("ownhold restore failed"); }
    if (OH.stub && memcmp(OH.hsite, OH.h_new, 5) == 0) r2 = write_bytes(OH.hsite, OH.h_new, OH.h_orig, 5, why, sizeof(why));
    if (r2 != 1) { log_line("OWNHOLD: the send-home not restored: %s", why); if (r2 < 0) internal_failure("ownhold restore failed"); }
    return r1 == 1 && r2 == 1;
}
static void ownhold_off(const char *why)
{
    if (!OH.avail) return;
    __try { ownhold_tick(); } __except (EXCEPTION_EXECUTE_HANDLER) { (void)0; }
    InterlockedExchange(&OH.on, 0);
    oh_set(0);
    OH.n = 0; OH.nm = 0; OH.pawn = 0; OH.setMs = 0; OH.etail = OH.ehead;
    log_line("OWNHOLD off (%s): rally %llu calls, %llu held; home %llu calls, %llu held", why, OH.rcalls, OH.rheld, OH.hcalls, OH.hheld);
    g_dirty = 1;
}
/* patch_reply.txt as l28_reply writes it; the line logged only when something was held (a TAKE comes every second) */
static void oh_reply(int quiet, const char *fmt, ...)
{
    static char buf[L28_REPLY_MAX];
    wchar_t path[MAX_PATH], tmp[MAX_PATH];
    va_list ap; HANDLE fh; DWORD wr; int n;
    va_start(ap, fmt); n = _vsnprintf(buf, sizeof(buf) - 3, fmt, ap); va_end(ap);
    if (n < 0 || n > (int)sizeof(buf) - 3) n = (int)sizeof(buf) - 3;
    buf[n++] = '\r'; buf[n++] = '\n';
    join_path(path, g_dir, L"patch_reply.txt"); join_path(tmp, g_dir, L"patch_reply.tmp");
    fh = CreateFileW(tmp, GENERIC_WRITE, FILE_SHARE_READ, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
    if (fh == INVALID_HANDLE_VALUE) { log_line("cannot write %ls (error %lu)", tmp, GetLastError()); return; }
    WriteFile(fh, buf, (DWORD)n, &wr, NULL);
    CloseHandle(fh);
    if (!MoveFileExW(tmp, path, MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)) log_line("cannot replace patch_reply.txt (error %lu)", GetLastError());
    if (!quiet) log_line("reply: %.200s", buf);
}
static void ownhold_take(const char *tok)
{
    static char buf[L28_REPLY_MAX];
    int n = 0, k = 0;
    unsigned i;
    char us[OH_SELMAX * 12 + 4];
    for (i = OH.etail; i != OH.ehead && n >= 0 && n < (int)sizeof(buf) - 200; i++) {
        const oh_ev *e = &OH.ring[i % OH_RING];
        oh_units(us, sizeof(us), e->n, e->h);
        if (e->kind == 'R') n += _snprintf(buf + n, sizeof(buf) - (size_t)n, " R/%llu/%s/%.1f,%.1f,%.1f", e->ms, us, e->x, e->y, e->z);
        else n += _snprintf(buf + n, sizeof(buf) - (size_t)n, " H/%llu/%s", e->ms, us);
        k++;
    }
    if (n < 0) n = 0;
    buf[n < (int)sizeof(buf) ? n : (int)sizeof(buf) - 1] = 0;
    OH.etail = i; OH.taken += (unsigned long long)k;
    oh_reply(k == 0, "R %s OWNHOLD ok n=%d%s", tok, k, buf);
}
static void ownhold_cmd(int argc, char **argv)
{
    int v;
    g_dirty = 1;
    if (argc == 3 && (_stricmp(argv[1], "TAKE") == 0 || _stricmp(argv[2], "TAKE") == 0)) {   /* the mod's P.ask: OWNHOLD <tok> TAKE */
        const char *tok = _stricmp(argv[1], "TAKE") == 0 ? argv[2] : argv[1];
        if (!OH.avail) { l28_reply("R %s OWNHOLD refused unavailable (%s)", tok, OH.why); return; }
        ownhold_take(tok);
        return;
    }
    if (!OH.avail) { OH.bad++; log_line("OWNHOLD refused: unavailable (%s)", OH.why); return; }
    if (argc == 2 && (_stricmp(argv[1], "WATCH") == 0 || (on_off(argv[1], &v) && v))) {
        int mode = _stricmp(argv[1], "WATCH") == 0 ? OH_WATCH : OH_HOLD;
        if (OH.on && memcmp(OH.rsite + 1, OH.r_new, 4) == 0 && memcmp(OH.hsite, OH.h_new, 5) == 0) {
            if (OH.mode != mode) { OH.mode = mode; log_line("OWNHOLD now %s", mode == OH_WATCH ? "watch (nothing held, every call logged)" : "on"); }
            return;
        }
        if (!WD.tid || GetCurrentThreadId() != WD.tid) { OH.bad++; log_line("OWNHOLD %s refused: not on the game thread", argv[1]); return; }
        if (OH.faults) { OH.bad++; log_line("OWNHOLD %s refused: a hook faulted (%llu)", argv[1], OH.faults); return; }
        OH.mode = mode;
        InterlockedExchange(&OH.hold, 1);
        InterlockedExchange(&OH.on, 1);
        if (!oh_set(1)) { InterlockedExchange(&OH.on, 0); OH.avail = 0; _snprintf(OH.why, sizeof(OH.why), "the calls could not be written"); return; }
        log_line("OWNHOLD %s (the player's own call-up and send-home on this copy %s)", mode == OH_WATCH ? "watch" : "on", mode == OH_WATCH ? "logged, nothing held" : "held for the host");
        return;
    }
    if (argc == 2 && on_off(argv[1], &v) && !v) { ownhold_off("OWNHOLD OFF"); return; }
    if (argc == 3 && _stricmp(argv[1], "THUNK") == 0 && on_off(argv[2], &v)) { OH.thunk = v; log_line("OWNHOLD THUNK %s", v ? "on" : "off"); return; }
    if ((argc == 4 || argc == 5) && _stricmp(argv[1], "SET") == 0) {
        unsigned long long pawn; int32_t t[OH_MAX], tm[OH_MAX]; int n = 0, nm = 0, k;
        if (!parse_u64(argv[2], &pawn) || pawn == 0) { OH.bad++; log_line("OWNHOLD SET refused: '%.40s' is no pawn", argv[2]); return; }
        for (k = 3; k < argc; k++) {                      /* argv[3]: listed; argv[4] (task 82j): all his militia */
            int32_t *dst = k == 3 ? t : tm; int *cnt = k == 3 ? &n : &nm;
            if (strcmp(argv[k], "-") == 0) continue;
            {   char *s = argv[k];
                while (*s) {
                    char *e; long h = strtol(s, &e, 10);
                    if (e == s || (*e != ',' && *e != 0) || h == 0 || *cnt >= OH_MAX) { OH.bad++; log_line("OWNHOLD SET refused: '%.60s' is not <h>,<h>,...", argv[k]); return; }
                    dst[(*cnt)++] = (int32_t)h;
                    s = *e ? e + 1 : e;
                }
            }
        }
        memcpy(OH.h, t, sizeof(t[0]) * (size_t)n); OH.n = n; memcpy(OH.mh, tm, sizeof(tm[0]) * (size_t)nm); OH.nm = nm;
        OH.pawn = pawn; OH.setMs = sq_ms(); OH.sets++;
        return;
    }
    OH.bad++; log_line("OWNHOLD refused: needs ON | WATCH | OFF | SET <pawn> <h>,...|- [<m>,...|-] | TAKE <token> | THUNK ON|OFF");
}

#endif
