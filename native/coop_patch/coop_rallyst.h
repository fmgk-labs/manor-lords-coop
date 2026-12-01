/* coop_rallyst.h - RALLYST (lane 82, task 82d): a squad's rally status set to the host's on a friend's copy.
 * Included by coop_patch.c after coop_men.h (it uses the squad lookup the MEN module found: MV.p_find).
 * Design: research\2026-11-10-game-probe\lanes\lane_s21_82\design_m82_ready.txt.
 *
 * Squad.rallyingStatus (+369h of the squad record) is 0 at home, 1 rallying, 2 ready. The game writes 2 only in its
 * kit path (SMUnit::equipMilitaryEquipment, 4df8f70: a man who took his kit joins, and the unit's men count +20h
 * equals its equipped list's count +360h) and in SquadComp::RemoveUnitFromSquad (4d7f390, the same test). On a
 * friend's copy the host's men come into a unit by the mod's names step (the reflected turnToSoldierJoinSquad, which
 * runs no such test) and the equipped list drifts from the host's, so the friend's unit stays at 1 while the host's
 * is at 2 (or reaches 2 before the host's). The status is not open to the script layer (GetSquad returns a copy), so
 * the mod's mirror sends the host's value here.
 *
 *   RALLYST <token> <SquadComponent> <handle> <from> <to>   the record's status byte from -> to (both 1 or 2, unequal)
 *   RALLYST <token> <SquadComponent> <handle> day <from> <to>   (lane 82, task 82j) the record's ralliedOnDay (+344h,
 *                                                           int32) from -> to (both 0 to 1000000, unequal): the
 *                                                           host's stamp written on a friend (design_m82_j.txt)
 *   RALLYST <token> <SquadComponent> <handle> 0 2           (lane 82, task 82o, DLL 0.9.41) a unit the game called up at
 *                                                           status 0 (under 5 equipped men: RallySquads 4d79bb4 sets 1 only for
 *                                                           5 or more) set ready as the game's kit routine does (4df9151: the
 *                                                           byte alone, when men = equipped): only when the byte is 0, men > 0,
 *                                                           men = equipped and equipped < 5, all read in this call. On a friend
 *                                                           the join step puts a retinue's men in by the reflected join, which
 *                                                           runs no ready test (design_m82_o.txt). Status line: RALLYST0 available
 *   RALLYST <token> <SquadComponent> <handle> ?             read only
 * Answers in patch_reply.txt: "R <token> RALLYST ok was=<b> now=<b> n=<men> eq=<equipped> as=<assigned>",
 * "R <token> RALLYST ok day was=<d> now=<d> rs=<b>" (the day form),
 * "R <token> RALLYST ok rs=<b> n= eq= as= id= day=" (read), or "R <token> RALLYST refused <why>" (nothing written).
 * Squad.ralliedOnDay (task 82j, the game file): written by RallySquads (Engine::getDaysTotal at the call-up), a squad
 * maker and Engine::spawnCompleteUnit; read by no rule of the game's own code, only copied (the Squad copy routines)
 * and saved (4d81be0, from PawnCPP::requestSaveFile). Each copy stamps its own day: a friend whose day turns after the
 * host's stamped one day less for as long as the unit was up (82i's word82check).
 *
 * The record comes from the game's own squad lookup (4d63100, SquadComp::GetSquadMutable: a hash find of the handle,
 * the record or null, no side effect), which this DLL already calls: the MEN module takes it from PACE's two calls
 * (both must reach one routine in the module) and calls it in every pace call (coop_men.h). Refused unless: the known
 * build; the lookup found; the component sane over RS_COMP_BYTES (the lookup reads it up to +124h); handle not 0; a
 * record found; its own id (+64h) the handle; the byte now "from". Never to 0 and never 0 -> 1 (0 -> 2 only as above): a call-up and a send-home stay
 * with the game's own rally and disband (they move men). Exactly one byte is written. A fault in the call or the
 * write makes RALLYST unavailable for the session. Runs on the game thread (the command poll of coop_patch_tick). */
#ifndef COOP_RALLYST_H
#define COOP_RALLYST_H

#define RS_OFF_STATUS  0x369       /* Squad.rallyingStatus (lane 38; the routines above) */
#define RS_OFF_DAY     0x344       /* Squad.ralliedOnDay, int32 (task 82j; RST82's dump of the record: ralliedOnDay@344) */
#define RS_DAY_MAX     1000000
#define RS_OFF_ID      0x64        /* the record's own handle (getSquadStatus hands it to GetSquadLeader) */
#define RS_OFF_MEN     0x20        /* unitArr's count (lane 52: men at +18h, their count at +20h) */
#define RS_OFF_ASG     0x350       /* assignedRecruits' count (the array at +348h) */
#define RS_OFF_EQ      0x360       /* equippedRecruits' count (the array at +358h) */
#define RS_SMALL       5           /* (task 82o) RallySquads leaves a unit with under 5 equipped men at status 0 (4d79bb4) */
#define RS_COMP_BYTES  0x128       /* the lookup reads the component up to +124h */

typedef uint8_t *(*rs_find_fn)(void *comp, uint32_t handle);
static int  g_rs_dead;
static char g_rs_why[120];
static unsigned long long g_rs_sets, g_rs_reads, g_rs_refused, g_rs_days;

/* (task 82o) the capability line the Lua side reads before it lets the join step rule a retinue: "RALLYST0 available" */
static int rallyst0_status(char *buf, size_t len)
{
    int n;
    if (len < 40) return 0;
    n = _snprintf(buf, len - 1, "RALLYST0 %s\r\n", (g_stamp == KNOWN_TIMESTAMP && g_imgsize == KNOWN_IMAGESIZE && MV.pace_avail && MV.p_find && !g_rs_dead) ? "available" : "unavailable");
    return n > 0 ? n : 0;
}

static void rallyst_refuse(const char *tok, const char *fmt, ...)
{
    char b[300];
    va_list ap;
    va_start(ap, fmt); _vsnprintf(b, sizeof(b) - 1, fmt, ap); va_end(ap); b[sizeof(b) - 1] = 0;
    g_calls_failed++; g_rs_refused++;
    l28_reply("R %s RALLYST refused %s", tok, b);
}

static void rallyst_cmd(int argc, char **argv)
{
    unsigned long long addr = 0;
    int handle = 0, from = -1, to = -1, ro, dayf, res = -1;
    int was = -1, n = -1, eq = -1, as = -1, id = 0, day = -1;
    char why[200];
    DWORD code = 0;
    uint8_t *sq = NULL;
    const char *tok = argc > 1 ? argv[1] : "-";
    g_dirty = 1;
    if (g_stamp != KNOWN_TIMESTAMP || g_imgsize != KNOWN_IMAGESIZE) { rallyst_refuse(tok, "unavailable (not the known build: the record's offsets are this build's)"); return; }
    if (!MV.pace_avail || !MV.p_find) { rallyst_refuse(tok, "unavailable (the squad lookup was not found: %s)", MV.avail ? MV.pace_why : MV.why); return; }
    if (g_rs_dead) { rallyst_refuse(tok, "unavailable (%s)", g_rs_why); return; }
    ro = argc == 5 && strcmp(argv[4], "?") == 0;
    dayf = argc == 7 && _stricmp(argv[4], "day") == 0;
    if (!(ro || argc == 6 || dayf) || !parse_u64(argv[2], &addr) || !parse_i32(argv[3], &handle) || handle == 0) {
        rallyst_refuse(tok, "needs <token> <SquadComponent> <handle> <from> <to>, <token> <SquadComponent> <handle> day <from> <to> or <token> <SquadComponent> <handle> ?"); return;
    }
    if (dayf && (!parse_i32(argv[5], &from) || !parse_i32(argv[6], &to) || from < 0 || from > RS_DAY_MAX || to < 0 || to > RS_DAY_MAX || from == to)) {
        rallyst_refuse(tok, "day: from and to must be 0 to %d and differ (got %s %s)", RS_DAY_MAX, argv[5], argv[6]); return;
    }
    if (!ro && !dayf && (!parse_i32(argv[4], &from) || !parse_i32(argv[5], &to) || !(from == 0 && to == 2) && ((from != 1 && from != 2) || (to != 1 && to != 2) || from == to))) {
        rallyst_refuse(tok, "from and to must be 1 or 2 and differ, or 0 2 (got %s %s)", argv[4], argv[5]); return;
    }
    if (!comp_sane(addr, RS_COMP_BYTES, why, sizeof(why))) { rallyst_refuse(tok, "%s", why); return; }
    __try {
        sq = ((rs_find_fn)MV.p_find)((void *)(uintptr_t)addr, (uint32_t)handle);
        if (!sq) res = 1;
        else if (!range_readable(sq, RS_OFF_STATUS + 1)) res = 2;
        else {
            id = *(const int32_t *)(sq + RS_OFF_ID); was = sq[RS_OFF_STATUS]; day = *(const int32_t *)(sq + RS_OFF_DAY);
            n = *(const int32_t *)(sq + RS_OFF_MEN); as = *(const int32_t *)(sq + RS_OFF_ASG); eq = *(const int32_t *)(sq + RS_OFF_EQ);
            if (id != handle) res = 3;
            else if (ro) res = 0;
            else if (dayf) { if (day != from) res = 5; else { *(int32_t *)(sq + RS_OFF_DAY) = (int32_t)to; res = 0; } }
            else if (was != from) res = 4;
            else if (from == 0 && !(n > 0 && n == eq && eq < RS_SMALL)) res = 6;   /* (task 82o) 0 -> 2: the game's own ready test, a unit under 5 only */
            else { sq[RS_OFF_STATUS] = (uint8_t)to; res = 0; }
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) { code = GetExceptionCode(); }
    if (code) {
        g_calls_failed++; g_rs_dead = 1;
        _snprintf(g_rs_why, sizeof(g_rs_why), "exception %08lX in an earlier call", code);
        log_line("RALLYST(%llX, %d) raised exception %08lX: RALLYST is now unavailable", addr, handle, code);
        l28_reply("R %s RALLYST exception %08lX", tok, code);
        return;
    }
    if (res == 1) { rallyst_refuse(tok, "no squad %d in this component", handle); return; }
    if (res == 2) { rallyst_refuse(tok, "the record of squad %d is not readable memory", handle); return; }
    if (res == 3) { rallyst_refuse(tok, "the record's own id %d is not the handle %d", id, handle); return; }
    if (res == 4) { rallyst_refuse(tok, "status is %d, not %d (n=%d eq=%d as=%d)", was, from, n, eq, as); return; }
    if (res == 6) { rallyst_refuse(tok, "0 -> 2 only for a unit under %d whose men equal its equipped list (n=%d eq=%d as=%d)", RS_SMALL, n, eq, as); return; }
    if (res == 5) { rallyst_refuse(tok, "day is %d, not %d (rs=%d)", day, from, was); return; }
    if (ro) { g_rs_reads++; l28_reply("R %s RALLYST ok rs=%d n=%d eq=%d as=%d id=%d day=%d", tok, was, n, eq, as, id, day); return; }
    if (dayf) {
        g_rs_days++;
        log_line("RALLYST(%llX, %d): rallied-on day %d -> %d (rally status %d)", addr, handle, from, to, was);
        l28_reply("R %s RALLYST ok day was=%d now=%d rs=%d", tok, from, to, was);
        return;
    }
    g_rs_sets++;
    log_line("RALLYST(%llX, %d): rally status %d -> %d (men %d, equipped %d, assigned %d)", addr, handle, was, to, n, eq, as);
    l28_reply("R %s RALLYST ok was=%d now=%d n=%d eq=%d as=%d", tok, was, to, n, eq, as);
}

#endif
