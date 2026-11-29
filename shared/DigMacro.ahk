; ============================================================================
;  dig-macro, based on OpenMacro XTernal
;  SPDX-License-Identifier: AGPL-3.0-only
;  SPDX-FileCopyrightText: (c) 2026 OpenMacro XTernal (@anorexc)
;
;  Licensed under the GNU Affero General Public License, version 3.0 ONLY.
;  Full terms: see the LICENSE file in the project root, or
;  https://www.gnu.org/licenses/agpl-3.0.txt
; ============================================================================
#Requires AutoHotkey v2.0

; Asked for every 10 ms; with the system timer at 1 ms (timeBeginPeriod) that is
; what AutoHotkey delivers, instead of the default ~15.6 ms.
global DIG_TICK_MS := 10
global DIG_CLICK_HOLD_MS := 25
; A click that has not moved the zones by then did not register (usually sent
; during a Haste wait). Registered clicks showed their result within 36 ms.
global DIG_RESULT_TIMEOUT_MS := 150
; Clicks 41 to 75 ms after a sweet spot result were ignored, though a sweet spot
; hit carries no Haste wait; from 97 ms on all registered (measured on one PC).
global DIG_RESULT_SETTLE_MS := 100
; The game ignores clicks for a while after the minigame opens: over 3,775 digs
; on one PC, every first click under 500 ms after the macro saw it open was
; lost, and every one from 700 ms on landed. A lost first click cost 1.6 s.
global DIG_OPEN_LOCKOUT_MS := 700
; The wait is learned during a run and never goes under DIG_OPEN_LOCKOUT_MS.
; With three totems placed the game ignored every first click until ~1.15 s
; (one PC). A lost first click raises the wait past it; after enough first
; clicks in a row land, it is lowered a step to find out whether it still has
; to be that long. Until a first click lands at the new wait, the run is
; adapting.
global DIG_LOCKOUT_RAISE_MARGIN_MS := 100
global DIG_LOCKOUT_LOWER_STEP_MS := 50
global DIG_LOCKOUT_LANDED_TO_LOWER := 30
global DIG_LOCKOUT_MAX_MS := 3000
; Pause between a dig closing and the click that opens the next one. It was 800
; ms with no measured reason; 300 ms is on trial, and refused opens in the log
; mean it is too short. The next spot is planned, turned to and walked to
; meanwhile: the character stays put while the minigame is open, even with W
; held, and walks within 30 ms of it closing (measured on one PC).
global DIG_REOPEN_DELAY_MS := 300
global DIG_OPEN_RETRY_MS := 1500
; Right after a cancel the shovel is still coming out: on one PC the game took
; the open click only 600 to 860 ms after the minigame closed. For a while the
; click is repeated often and not counted against the spot; a click that lands
; as the minigame opens falls in its lockout and does nothing.
global DIG_REOPEN_AFTER_CANCEL_MS := 3000
global DIG_OPEN_RETRY_AFTER_CANCEL_MS := 100
; A spot that refuses this many clicks is blocked by something the plan missed,
; so the camera turns a little further. After DIG_MAX_NUDGES the shovel is the
; likelier problem.
global DIG_OPEN_ATTEMPTS_PER_SPOT := 2
global DIG_BLOCKED_NUDGE_DEG := 12
global DIG_MAX_NUDGES := 6
; How often a full circle of holes is checked again for one that has expired.
global DIG_WAIT_FOR_SPOT_MS := 1000
; With an area, the character must start within, and never end a walk beyond,
; this many studs of it.
global DIG_AREA_LEASH_STUDS := 6
global DIG_RETRY_AFTER_FAILED_WALK_MS := 300
; Width assumed for the hole just dug until its hitbox shows up in memory, in
; studs; replaced by the real size once one has been read. The player's own
; spacing between neighbouring holes was 2.2 studs.
global DIG_ASSUMED_HOLE_STUDS := 2.2
global DIG_SAME_HOLE_STUDS := 0.5
; The Dig GUI is torn down over a few frames when it closes, so one unreadable
; read is not yet a broken offset.
global DIG_MAX_UNREADABLE_TICKS := 20
; A finished minigame closes about a second after the last click. Now and then
; the game leaves it open with the shovel stuck; taking the shovel out again
; closes it (seen once: closed 0.3 s after the shovel was back in hand).
; Shift Lock was off afterwards, so it is checked again.
global DIG_STUCK_FINISHED_MS := 4000
global DIG_MAX_UNSTICKS := 3
; A turn failed now and then right after a dig ended on a tester's PC (why is not
; known yet; turn_failed logs the target and the yaw reached). The spot is
; planned again after a pause, and only failures in a row stop the run.
global DIG_TURN_RETRY_MS := 1500
global DIG_MAX_TURN_FAILURES := 5
; Fast finish (off unless chosen in Settings): once the depth reaches this
; percent, the macro stops aiming and clicks wherever the bar is or only while
; it is inside the Hit zone.
global FAST_FINISH_OFF := ""
global FAST_FINISH_ANYWHERE := "anywhere"
global FAST_FINISH_IN_HIT := "hit"
global DIG_FAST_FINISH_DEPTH := 11
; A click that finishes the dig leaves the depth and zones as they were for about
; a second while the minigame closes (950 to 1050 ms, measured on two PCs), so
; after a fast click the next waits for them to change. One that went
; unregistered is sent again after this long.
global DIG_FAST_FINISH_RETRY_MS := 1500
; The game ignored clicks 45 to 70 ms after the one before and took them 135 to
; 175 ms after it (logs from two PCs), so a fast click waits this long.
global DIG_FAST_CLICK_GAP_MS := 150
global g_FastFinish := FAST_FINISH_OFF
; With rarities chosen in Settings, a dig whose cutscene is not one of
; them is cancelled by taking the shovel out again, as a player would. The
; cutscene showed 80 to 125 ms after the minigame opened on one PC, 166 to 223
; ms on another and once 430 ms there, after which a Divine was cancelled. A dig
; with no cutscene yet is cancelled after DIG_RARITY_DECIDE_MS, or twice the
; slowest cutscene seen this run if that is longer, up to the maximum.
global g_WantedRarities := []
; Skip just while: "" filters every dig; otherwise only digs that open while
; this weather or event (a name from WORLD_CONDITIONS) is active.
global g_SkipWhile := ""
global DIG_RARITY_DECIDE_MS := 300
global DIG_RARITY_DECIDE_FACTOR := 2
global DIG_RARITY_DECIDE_MAX_MS := 1000
global DIG_CANCEL_RETRY_MS := 2000
global DIG_MAX_CANCELS_PER_DIG := 3
global DIG_STATUS_INTERVAL_MS := 250
; Roblox usually shows Disconnected within several seconds of losing the
; connection; how long it takes on every PC and connection is not measured.
global DIG_DISCONNECT_PROMPT_WAIT_MS := 20000
global DIG_DISCONNECT_PROMPT_POLL_MS := 250
global DIG_DISCONNECT_CHECK_MS := 1000
global DIG_LOG_DIR := DIG_ROOT_DIR "\logs"
global DIG_LOG_HEADER := "time_ms,event,bar,strong_x,strong_w,hit_x,hit_w,health,depth,velocity,lead,effective_lead"

global DigRun := ""
global g_DigCalibrating := false
global g_DigTickActive := false

; True when attached, after telling the player why not otherwise.
AttachOrExplain() {
    try {
        AttachForDig()
        return true
    } catch as err {
        ShowDigProblem(err.Message)
        return false
    }
}

ToggleMacroOverlay() {
    if (g_Overlay || AttachOrExplain())
        ToggleOverlay()
}

; The overlay shows the area while it is dragged. The area cannot change under
; a running macro.
SelectMacroArea() {
    if (DigRun) {
        ShowDigProblem("Stop the macro before changing the area.")
        return
    }
    if (!AttachOrExplain())
        return
    if (!g_Overlay)
        StartOverlay()
    try {
        StartAreaSelection()
        ShowDigStatus("Drag over the ground to mark the area. Esc cancels.")
    } catch as err {
        ShowDigProblem(err.Message)
    }
}

; Without an area the macro digs in place, turning between digs.
ClearMacroArea() {
    global g_Area

    if (DigRun) {
        ShowDigProblem("Stop the macro before clearing the area.")
        return
    }
    g_Area := ""
    if (FileExist(AREA_PATH))
        FileDelete(AREA_PATH)
    ShowDigStatus("No area: the macro will dig turning in place.")
}

ToggleDigCalibration() {
    global g_DigCalibrating

    g_DigCalibrating := !g_DigCalibrating
    ShowDigStatus(g_DigCalibrating ? "Calibration: each dig tries a different click lead." : "Calibration off.")
}

; Calibration varies the lead between aims so the log can show which one works.
NewDigAim() {
    if (!g_DigCalibrating)
        return NewAim()
    return NewAim(DIG_CALIBRATION_LEADS[Random(1, DIG_CALIBRATION_LEADS.Length)])
}

ToggleDigMacro() {
    if (DigRun)
        StopDigMacro()
    else
        StartDigMacro()
}

StartDigMacro() {
    global DigRun

    if (!WinActive("ahk_exe " ROBLOX_INSTANCE)) {
        ShowDigProblem("Bring Roblox to the front and press Start (F1).")
        return
    }
    DllCall("winmm\timeBeginPeriod", "UInt", 1)
    try {
        AttachForDig()
        RequireNearArea()
        shovel := TakeShovelOut()
        ShowDigStatus("Checking Shift Lock...")
        EnsureShiftLock()
    } catch as err {
        DllCall("winmm\timeEndPeriod", "UInt", 1)
        ReleaseGameInputs()
        ShowDigProblem(err.Message)
        return
    }
    DigRun := {
        parts: 0, aim: NewDigAim(), pending: "", lastState: "", unreadableTicks: 0, aimFrom: 0, rarity: "", world: "", openedAt: 0, cancels: 0, cancelledAt: 0, skipped: 0, fastReopenUntil: 0, filterRarity: false, totemRetryAt: 0, totemTriedAt: 0, openLockout: DIG_OPEN_LOCKOUT_MS, firstClickSent: false, landedInARow: 0, adapting: false, slowestCutscene: 0, promptCheckAt: 0,
        openAttempts: 0, nextOpenAt: 0, reopenAt: 0, fastClick: "", lastClickAt: 0, statusAt: 0, planned: false, nudges: 0, seenHoles: Map(),
        digSpot: "", pendingHole: "", holeStuds: DIG_ASSUMED_HOLE_STUDS, badSpots: Map(),
        finishedAt: 0, unsticks: 0, completed: 0, lost: 0, sold: 0, hornRetryAt: 0, turnFailures: 0, shovel: shovel, logPath: CreateDigLog(),
        digRarity: "", startedAt: A_TickCount, discord: NewDiscordRun(), lastReadAt: 0, longestReadGap: 0, lastBar: "", perf: NewPerfWindow(), turnAhead: ""
    }
    LogPcDetails()
    StartDiscordStatus(DigRun)
    ShowDigStatus("Starting...")
    MoveCursorToRobloxCentre()
    SetTimer(DigTick, DIG_TICK_MS)
}

StopDigMacro() {
    global g_DigStopRequested

    if (g_DigTickActive)
        g_DigStopRequested := true
    if (DigRun)
        EditDiscordStatus(DigRun, "Stopped", DISCORD_COLOR_STOPPED)
    EndDigRun("Stopped.")
    ShowDigStatus("Stopped.")
}

FailDigMacro(reason) {
    if (DigRun)
        NotifyDiscordProblem(DigRun, reason)
    EndDigRun(reason)
    ShowDigProblem(reason)
}

EndDigRun(reason) {
    global DigRun

    SetTimer(DigTick, 0)
    ReleaseGameInputs()
    ShowDigTarget("")
    if (!DigRun)
        return
    LogDigEvent("stopped", "", [StrReplace(reason, ",", ";")])
    DllCall("winmm\timeEndPeriod", "UInt", 1)
    RefreshDigWindow()
    DigRun := ""
}

; With an area, digging starts only from inside it or close by, so the macro
; never sets off walking across the map.
RequireNearArea() {
    if (!g_Area)
        return
    position := ReadRootFrame().position
    if (!IsInArea(ExpandArea(g_Area, DIG_AREA_LEASH_STUDS), position[1], position[3]))
        throw Error("You are away from the dig area. Walk into it (the Overlay shows it) or clear it.")
}

; A Stop (F1) that lands while this tick waits makes the wait throw DigStopped
; (see ThrowIfDigStopped), so the turn, walk, sale or horn ends there.
DigTick() {
    global g_DigTickActive, g_DigStopRequested

    if (!DigRun)
        return
    g_DigTickActive := true
    tickStartedAt := QpcMs()
    try {
        RunDigTick()
    } catch TurnError as err {
        RecoverFromTurn(err)
    } catch as err {
        StopUnlessDisconnecting(err)
    } finally {
        if (DigRun)
            NotePerf(QpcMs() - tickStartedAt)
        if (g_DigStopRequested)
            ReleaseGameInputs()
        g_DigTickActive := false
        g_DigStopRequested := false
    }
}

; A step that fails as Roblox loses the connection fails before Roblox shows
; Disconnected, which takes some seconds; the next tick then reconnects.
StopUnlessDisconnecting(err) {
    if (!DigRun)
        return
    ReleaseGameInputs()
    UpdateDigStatus("Checking the connection to Roblox...")
    deadline := A_TickCount + DIG_DISCONNECT_PROMPT_WAIT_MS
    while (DigRun && !FindDisconnectPrompt()) {
        if (A_TickCount >= deadline) {
            FailDigMacro("Stopped: " err.Message)
            return
        }
        Sleep(DIG_DISCONNECT_PROMPT_POLL_MS)
    }
}

RecoverFromTurn(err) {
    if (!DigRun)
        return
    ReleaseGameInputs()
    DigRun.turnFailures += 1
    LogDigEvent("turn_failed", "", [DigRun.turnFailures, err.Extra, StrReplace(err.Message, ",", ";")])
    if (DigRun.turnFailures >= DIG_MAX_TURN_FAILURES) {
        FailDigMacro("Stopped: " err.Message)
        return
    }
    DigRun.planned := false
    DigRun.nextOpenAt := A_TickCount + DIG_TURN_RETRY_MS
    ShowDigStatus("The camera did not turn. Trying again...")
    try {
        EnsureShiftLock()
    } catch as shiftLockErr {
        if (DigRun)
            FailDigMacro("Stopped: " shiftLockErr.Message)
    }
}

RunDigTick() {
    if (!IsSameRobloxAttached()) {
        FailDigMacro("Stopped: Roblox closed or restarted.")
        return
    }
    if (!WinActive("ahk_exe " ROBLOX_INSTANCE)) {
        StopTurnAhead()
        DigRun.aim := NewDigAim()
        UpdateDigStatus("Paused: bring Roblox to the front.")
        return
    }
    if (ResumedAfterDisconnect())
        return
    UpdateDiscordIfDue(DigRun)

    parts := ResolveDigParts(DigRun.parts)
    if (!parts) {
        HandleDigClosed()
        return
    }
    if (parts != DigRun.parts)
        BeginDig(parts)
    HandleDigOpen(parts)
}

BeginDig(parts) {
    DigRun.parts := parts
    DigRun.aim := NewDigAim()
    DigRun.pending := ""
    DigRun.openAttempts := 0
    DigRun.nudges := 0
    DigRun.unreadableTicks := 0
    DigRun.aimFrom := QpcMs() + DigRun.openLockout
    DigRun.firstClickSent := false
    DigRun.fastClick := ""
    DigRun.finishedAt := 0
    DigRun.unsticks := 0
    DigRun.turnFailures := 0
    DigRun.digSpot := CurrentDigSpot()
    DigRun.rarity := ""
    DigRun.digRarity := ""
    DigRun.openedAt := QpcMs()
    DigRun.cancels := 0
    DigRun.cancelledAt := 0
    DigRun.filterRarity := IsRarityFilterOn()
    DigRun.lastReadAt := 0
    DigRun.longestReadGap := 0
    DigRun.turnAhead := ""
    LogDigEvent("open")
}

; Looked for once a second: the lookup took 4 ms on one PC, and the macro waits
; a minute before pressing Reconnect anyway. True when it reconnected.
ResumedAfterDisconnect() {
    if (A_TickCount < DigRun.promptCheckAt)
        return false
    DigRun.promptCheckAt := A_TickCount + DIG_DISCONNECT_CHECK_MS
    prompt := FindDisconnectPrompt()
    if (!prompt)
        return false
    ResumeAfterDisconnect(prompt)
    return true
}

; The dig cut off by the disconnect counts as neither completed nor lost, and
; holes are read afresh from the new server. Its own errors stop the macro
; here, since DigTick lets errors pass while the prompt is up.
ResumeAfterDisconnect(prompt) {
    ReleaseGameInputs()
    ShowDigTarget("")
    NotifyDiscord("Disconnected from Roblox. Reconnecting...", DISCORD_COLOR_PROBLEM)
    try {
        if (!ReconnectToServer(prompt, DigRun.shovel))
            return
        NotifyDiscord("Reconnected. Digging again.", DISCORD_COLOR_RUNNING)
    } catch as err {
        if (DigRun)
            FailDigMacro("Stopped: " err.Message)
        return
    }
    DigRun.parts := 0
    DigRun.lastState := ""
    DigRun.pending := ""
    DigRun.planned := false
    DigRun.openAttempts := 0
    DigRun.nextOpenAt := 0
    DigRun.pendingHole := ""
    DigRun.seenHoles := Map()
    DigRun.aim := NewDigAim()
}

HandleDigClosed() {
    if (DigRun.parts) {
        StopTurnAhead()
        result := CountClosedDig()
        LogDigEvent(result, "", [Round(DigRun.longestReadGap)])
        NoteDigForDiscord(DigRun, result)
        DigRun.parts := 0
        DigRun.lastState := ""
        DigRun.planned := false
        DigRun.nextOpenAt := 0
        DigRun.reopenAt := A_TickCount + DIG_REOPEN_DELAY_MS
    }
    TryOpenDig()
}

; Depth 0 at close means the dig finished; a cancelled dig leaves no hole; any
; other close means Endurance ran out.
CountClosedDig() {
    if (DigRun.lastState && DigRun.lastState.depth = 0) {
        DigRun.completed += 1
        DigRun.pendingHole := DigRun.digSpot
        return "completed"
    }
    if (DigRun.cancels) {
        DigRun.skipped += 1
        DigRun.fastReopenUntil := A_TickCount + DIG_REOPEN_AFTER_CANCEL_MS
        return "skipped"
    }
    DigRun.lost += 1
    return "lost"
}

; The spot is planned once per dig; after that, refused clicks move it along.
TryOpenDig() {
    if (A_TickCount < DigRun.nextOpenAt)
        return
    if (DigRun.openAttempts >= DIG_OPEN_ATTEMPTS_PER_SPOT) {
        if (g_Area)
            SkipRefusedAreaSpot()
        else
            NudgePastBlockedSpot()
        return
    }
    if (!DigRun.planned) {
        AutoSellIfDue()
        AutoHornIfDue()
        GearSwapIfDue()
        AutoTotemIfDue()
    }
    if (!DigRun.planned && !(g_Area ? GoToAreaSpot() : FaceFreeDigSpot()))
        return
    WaitForReopen()
    ClickGame()
    LogDigEvent("open_click")
    if (A_TickCount < DigRun.fastReopenUntil) {
        DigRun.nextOpenAt := A_TickCount + DIG_OPEN_RETRY_AFTER_CANCEL_MS
    } else {
        DigRun.openAttempts += 1
        DigRun.nextOpenAt := A_TickCount + DIG_OPEN_RETRY_MS
    }
    UpdateDigStatus("Opening the minigame...")
}

WaitForReopen() {
    waitMs := DigRun.reopenAt - A_TickCount
    if (waitMs > 0)
        SleepUnlessStopped(waitMs)
}

; Between digs only. Shift Lock holds the cursor in the middle of the screen, so
; it is switched off to reach the Sell Inventory button and checked back on after.
; A failed sale stops the run with its own reason; checking Shift Lock in the
; frozen game after it used to fail too and hide that reason. Start checks
; Shift Lock again.
AutoSellIfDue() {
    parts := ResolveInventoryParts()
    inventory := ReadInventoryCount(parts)
    if (!ShouldAutoSell(inventory))
        return
    ShowDigStatus("Selling the inventory (" inventory.count "/" inventory.capacity ")...")
    Send("{LShift}")
    WaitUntilQpc(QpcMs() + DIG_TURN_SETTLE_MS)
    sold := SellInventory(parts, (event, values) => LogDigEvent(event, "", values))
    EnsureShiftLock()
    DigRun.sold += sold
    LogDigEvent("sold", "", [inventory.count, sold])
}

; Turns to the nearest spot clear of every no-dig zone. False while the whole
; circle is taken, to be retried once a hole has had time to expire.
FaceFreeDigSpot() {
    root := ReadRootFrame()
    zones := ReadNoDigZones()
    LogNewHoles(zones)
    AddPendingHole(zones)
    fromYaw := YawFromRotation(root.rotation)
    target := FindFreeDigYaw(root.position, fromYaw, zones)
    if (target = "") {
        UpdateDigStatus("Every spot around you has a hole. Waiting for one to clear...")
        DigRun.nextOpenAt := A_TickCount + DIG_WAIT_FOR_SPOT_MS
        return false
    }
    if (Abs(AngleDelta(target, fromYaw)) > DIG_TURN_TOLERANCE_DEG) {
        UpdateDigStatus("Turning to the next spot...")
        TurnAndFace(target)
    }
    DigRun.planned := true
    LogDigEvent("spot", "", [Round(fromYaw, 1), Round(target, 1), Round(YawFromRotation(ReadRootFrame().rotation), 1)])
    return true
}

NudgePastBlockedSpot() {
    if (DigRun.nudges >= DIG_MAX_NUDGES) {
        FailDigMacro("Stopped: the minigame did not open, even after turning. Equip the shovel and start again.")
        return
    }
    DigRun.nudges += 1
    DigRun.openAttempts := 0
    target := ReadCameraYaw() + DIG_BLOCKED_NUDGE_DEG * DIG_TURN_DIRECTION
    UpdateDigStatus("Turning to the next spot...")
    TurnAndFace(AngleDelta(target, 0))
    LogDigEvent("nudge", "", [Round(target, 1)])
}

; Walks or turns to the cheapest free spot of the area, then checks the real
; landing spot before digging. False while there is none, or when this one fell
; through; the next tick plans again.
GoToAreaSpot() {
    root := ReadRootFrame()
    zones := ReadNoDigZones()
    LogNewHoles(zones)
    AddPendingHole(zones)
    target := ChooseAreaTarget(AreaPlanContext(root, zones))
    ShowDigTarget(target)
    if (!target) {
        UpdateDigStatus("No free spots in the area. Waiting for a hole to clear...")
        DigRun.nextOpenAt := A_TickCount + DIG_WAIT_FOR_SPOT_MS
        return false
    }
    UpdateDigStatus(target.walk ? "Walking to the next spot..." : "Turning to the next spot...")
    if (target.walk && !WalkToAreaSpot(target))
        return false
    if (!target.walk)
        TurnAndFace(target.yaw)
    if (IsSpotBlocked(CurrentDigSpot(), zones, DIG_LANDING_MARGIN)) {
        MarkBadSpot(DigRun.badSpots, target.spot, A_TickCount)
        LogDigEvent("landing_blocked", "", [Round(target.spot[1], 2), Round(target.spot[2], 2)])
        return false
    }
    DigRun.planned := true
    return true
}

AreaPlanContext(root, zones) {
    return { position: root.position, yaw: YawFromRotation(root.rotation), zones: zones
        , area: g_Area, badSpots: DigRun.badSpots, speed: CurrentWalkSpeed(), now: A_TickCount }
}

WalkToAreaSpot(target) {
    result := WalkToDigSpot(target.spot)
    LogDigEvent("walk", "", [result.ok, result.reason, (result.missStuds = "") ? "" : Round(result.missStuds, 3), result.ms])
    position := ReadRootFrame().position
    if (!IsInArea(ExpandArea(g_Area, DIG_AREA_LEASH_STUDS), position[1], position[3]))
        throw Error("The character left the dig area.")
    if (result.ok)
        return true
    MarkBadSpot(DigRun.badSpots, target.spot, A_TickCount)
    DigRun.nextOpenAt := A_TickCount + DIG_RETRY_AFTER_FAILED_WALK_MS
    return false
}

; A spot that would not open is skipped for a while. Many in a row point to the
; shovel rather than the spots.
SkipRefusedAreaSpot() {
    if (DigRun.nudges >= DIG_MAX_NUDGES) {
        FailDigMacro("Stopped: the minigame did not open at several spots. Equip the shovel and start again.")
        return
    }
    DigRun.nudges += 1
    DigRun.openAttempts := 0
    DigRun.planned := false
    spot := CurrentDigSpot()
    MarkBadSpot(DigRun.badSpots, spot, A_TickCount)
    LogDigEvent("refused", "", [Round(spot[1], 2), Round(spot[2], 2)])
}

; Marks the chosen spot in the overlay, or clears the mark.
ShowDigTarget(target) {
    global g_OverlayMarker

    if (!target) {
        g_OverlayMarker := ""
        return
    }
    groundY := ReadRootFrame().position[2] - DIG_ROOT_TO_GROUND
    g_OverlayMarker := { point: [target.spot[1], groundY, target.spot[2]], text: target.walk ? "Next spot: walking" : "Next spot: turning" }
}

; The hole of the dig that just finished may not be in memory yet when the next
; spot is planned. Until its hitbox appears, it is stood in for by a square of
; the last hole size read, centred where that dig landed. Used for one plan.
AddPendingHole(zones) {
    pending := DigRun.pendingHole
    DigRun.pendingHole := ""
    if (!pending)
        return
    for zone in zones {
        if (InStr(zone.name, "_Crater_Hitbox")
            && Abs(zone.position[1] - pending[1]) < DIG_SAME_HOLE_STUDS && Abs(zone.position[3] - pending[2]) < DIG_SAME_HOLE_STUDS)
            return
    }
    zones.Push(HoleStandIn(pending, DigRun.holeStuds))
}

HoleStandIn(spot, holeStuds) {
    return { addr: 0, name: "pending", rotation: [1, 0, 0, 0, 1, 0, 0, 0, 1]
        , position: [spot[1], 0, spot[2]], size: [holeStuds, 1, holeStuds], shape: DIG_SHAPE_BLOCK }
}

; The hole lands where the character faced as the minigame opened, and with
; Shift Lock the camera turns the character while the minigame is open (both
; checked in the game). So the next spot is planned and turned to during the
; dig, leaving little or no turn once it closes, where the plan runs again.
; With a rarity filter this waits for the first click: a cancelled dig leaves
; no hole.
TurnAheadDuringDig() {
    if (DigRun.filterRarity && !DigRun.firstClickSent)
        return
    if (!DigRun.turnAhead) {
        fromYaw := ReadCameraYaw()
        targetYaw := PlanNextYaw()
        DigRun.turnAhead := NewStepTurn(targetYaw)
        LogDigEvent("turn_ahead", "", [Round(fromYaw, 1), (targetYaw = "") ? "" : Round(targetYaw, 1)])
    }
    StepTurn(DigRun.turnAhead)
}

; The yaw that faces the spot planned for the next dig, or "" when there is none.
; This dig's hole is not in memory until the minigame closes, so it is stood in for.
PlanNextYaw() {
    root := ReadRootFrame()
    zones := ReadNoDigZones()
    zones.Push(HoleStandIn(DigRun.digSpot, DigRun.holeStuds))
    if (!g_Area)
        return FindFreeDigYaw(root.position, YawFromRotation(root.rotation), zones)
    target := ChooseAreaTarget(AreaPlanContext(root, zones))
    return target ? target.yaw : ""
}

StopTurnAhead() {
    if (DigRun.turnAhead)
        EndStepTurn(DigRun.turnAhead)
}

; Each hole's size is logged once, to tune DIG_PLAN_MARGIN.
LogNewHoles(zones) {
    for zone in zones {
        if (DigRun.seenHoles.Has(zone.addr) || !InStr(zone.name, "_Crater_Hitbox"))
            continue
        DigRun.seenHoles[zone.addr] := true
        DigRun.holeStuds := Max(zone.size[1], zone.size[3])
        LogDigEvent("hole", "", [Round(zone.size[1], 2), Round(zone.size[2], 2), Round(zone.size[3], 2)
            , Round(zone.position[1], 2), Round(zone.position[3], 2), zone.shape])
    }
}

HandleDigOpen(parts) {
    LogRarityChange(parts)
    state := ReadDigState(parts)
    NoteMinigameRead(state)
    if (!AcceptDigState(state))
        return
    TurnAheadDuringDig()
    if (state.depth = 0) {
        UnstickFinishedDig()
        return
    }
    if (IsSkippingRarity())
        return
    if (g_FastFinish != FAST_FINISH_OFF && state.depth <= DIG_FAST_FINISH_DEPTH) {
        ClickToFinish(state)
        return
    }
    if (!AreDigZonesReady(state) || IsAwaitingClickResult(state))
        return

    AddBarSample(DigRun.aim.history, state.at, state.bar)
    if (state.at < DigRun.aimFrom)
        return
    plan := ChooseClick(state, DigRun.aim, QpcMs())
    if (!plan) {
        UpdateDigStatus("Digging: " state.depth "%")
        return
    }
    ; The overlay draws from a timer too; it must not land in the middle of a
    ; click timed to the millisecond.
    wasCritical := Critical("On")
    WaitUntilQpc(plan.at)
    sentAt := QpcMs()
    ClickGame()
    Critical(wasCritical)
    RememberDigClick(state, plan, sentAt)
}

; The longest time between two minigame reads is logged when the dig closes: a
; slow PC that stalls for longer than a sweet spot pass misses it.
NoteMinigameRead(state) {
    if (DigRun.lastReadAt) {
        gapMs := state.at - DigRun.lastReadAt
        DigRun.longestReadGap := Max(DigRun.longestReadGap, gapMs)
        NoteBarRead(DigRun.perf, gapMs, state.bar != DigRun.lastBar)
    }
    DigRun.lastReadAt := state.at
    DigRun.lastBar := state.bar
}

; How long a rarity cutscene lasts, and whether clicks land during it, is not
; known yet; the log records when one starts and ends.
LogRarityChange(parts) {
    rarity := ReadDigRarity(parts)
    if (rarity = DigRun.rarity)
        return
    sinceOpen := Round(QpcMs() - DigRun.openedAt)
    if (rarity != "" && DigRun.rarity = "")
        DigRun.slowestCutscene := Max(DigRun.slowestCutscene, sinceOpen)
    LogDigEvent("rarity", "", [(rarity = "") ? "none" : rarity, sinceOpen])
    DigRun.rarity := rarity
    ; The cutscene can end just before the dig closes.
    if (rarity != "")
        DigRun.digRarity := rarity
}

; Decided once, as the minigame opens: a weather that ends mid-dig changes
; nothing.
IsRarityFilterOn() {
    if (!g_WantedRarities.Length)
        return false
    if (g_SkipWhile = "")
        return true
    world := ReadWorldRules()
    LogWorldChange(world)
    return IsWorldConditionActive(world, g_SkipWhile)
}

; True while the dig waits for its cutscene or is being cancelled. A dig already
; clicked is kept: its cutscene was seen to vanish mid-dig as Roblox lost the
; connection. A cutscene of an unwanted rarity is cancelled at once.
IsSkippingRarity() {
    if (!DigRun.filterRarity || DigRun.firstClickSent || IsWantedRarity(DigRun.rarity))
        return false
    if (DigRun.rarity != "" || QpcMs() - DigRun.openedAt >= RarityDecideMs())
        CancelDig()
    return true
}

; A cutscene that came late once may come as late again on this PC.
RarityDecideMs() {
    learned := DigRun.slowestCutscene * DIG_RARITY_DECIDE_FACTOR
    return Min(DIG_RARITY_DECIDE_MAX_MS, Max(DIG_RARITY_DECIDE_MS, learned))
}

IsWantedRarity(rarity) {
    return HasName(g_WantedRarities, rarity)
}

; Taking the shovel out again closes the minigame; it is tried again while the
; minigame stays open.
CancelDig() {
    if (DigRun.cancels && QpcMs() - DigRun.cancelledAt < DIG_CANCEL_RETRY_MS)
        return
    if (DigRun.cancels >= DIG_MAX_CANCELS_PER_DIG) {
        FailDigMacro("Stopped: the minigame stays open after taking the shovel out again.")
        return
    }
    DigRun.cancels += 1
    DigRun.cancelledAt := QpcMs()
    LogDigEvent("cancel", "", [(DigRun.rarity = "") ? "none" : DigRun.rarity])
    UpdateDigStatus("Not a chosen rarity. Digging again...")
    ReequipHeldTool()
}

; Positions are the centre of each zone, so the bar is inside within half a width.
; The aimed click that brought the depth this low is let settle like any other:
; a fast click sent before its result settled was ignored, and the next try
; came too late to save the dig.
ClickToFinish(state) {
    if (IsAwaitingClickResult(state) || state.at < DigRun.aimFrom)
        return
    if (QpcMs() - DigRun.lastClickAt < DIG_FAST_CLICK_GAP_MS || IsAwaitingFastClick(state))
        return
    if (g_FastFinish = FAST_FINISH_IN_HIT && Abs(state.bar - state.hitX) > state.hitW / 2)
        return
    ClickGame()
    DigRun.lastClickAt := QpcMs()
    DigRun.fastClick := { at: DigRun.lastClickAt, depth: state.depth, hitX: state.hitX }
    LogDigEvent("fast_click", state)
    UpdateDigStatus("Digging: " state.depth "%")
}

IsAwaitingFastClick(state) {
    last := DigRun.fastClick
    if (!last || state.depth != last.depth || state.hitX != last.hitX)
        return false
    return QpcMs() - last.at < DIG_FAST_FINISH_RETRY_MS
}

UnstickFinishedDig() {
    if (!DigRun.finishedAt)
        DigRun.finishedAt := A_TickCount
    if (A_TickCount - DigRun.finishedAt < DIG_STUCK_FINISHED_MS)
        return
    if (DigRun.unsticks >= DIG_MAX_UNSTICKS) {
        FailDigMacro("Stopped: the minigame stays open after taking the shovel out again.")
        return
    }
    DigRun.unsticks += 1
    DigRun.finishedAt := A_TickCount
    LogDigEvent("stuck", "", [DigRun.unsticks])
    ShowDigStatus("The minigame did not close. Taking the shovel out again...")
    ReequipHeldTool()
    EnsureShiftLock()
}

AcceptDigState(state) {
    if (IsDigStateReadable(state)) {
        DigRun.unreadableTicks := 0
        DigRun.lastState := state
        return true
    }
    DigRun.unreadableTicks += 1
    if (DigRun.unreadableTicks >= DIG_MAX_UNREADABLE_TICKS)
        FailDigMacro("Stopped: cannot read the minigame. Roblox may have updated.")
    return false
}

; After a click the zones jump to a new place; until they do, the bar is paused
; and the old zones are about to vanish, so nothing is aimed.
IsAwaitingClickResult(state) {
    pending := DigRun.pending
    if (!pending)
        return false
    zonesMoved := state.strongX != pending.strongX || state.strongW != pending.strongW
    if (!zonesMoved && state.at - pending.at < DIG_RESULT_TIMEOUT_MS)
        return true

    LogDigEvent(zonesMoved ? "result" : "no_result", state)
    if (pending.first)
        LearnOpenLockout(zonesMoved, pending.at - DigRun.openedAt)
    DigRun.pending := ""
    DigRun.aim := NewDigAim()
    DigRun.aimFrom := state.at + DIG_RESULT_SETTLE_MS
    return false
}

; sentAfterMs: how long after the minigame opened the first click went out.
LearnOpenLockout(landed, sentAfterMs) {
    if (!landed) {
        DigRun.landedInARow := 0
        raised := Max(DigRun.openLockout, sentAfterMs + DIG_LOCKOUT_RAISE_MARGIN_MS)
        SetOpenLockout(Min(raised, DIG_LOCKOUT_MAX_MS))
        return
    }
    DigRun.adapting := false
    DigRun.landedInARow += 1
    if (DigRun.landedInARow < DIG_LOCKOUT_LANDED_TO_LOWER || DigRun.openLockout <= DIG_OPEN_LOCKOUT_MS)
        return
    DigRun.landedInARow := 0
    SetOpenLockout(Max(DigRun.openLockout - DIG_LOCKOUT_LOWER_STEP_MS, DIG_OPEN_LOCKOUT_MS))
}

SetOpenLockout(lockoutMs) {
    DigRun.adapting := true
    if (lockoutMs = DigRun.openLockout)
        return
    DigRun.openLockout := lockoutMs
    LogDigEvent("lockout", "", [Round(lockoutMs)])
}

; effective_lead is how long before the predicted crossing the click really went
; out, which differs from the planned lead when the plan was made late.
RememberDigClick(state, plan, sentAt) {
    DigRun.pending := { at: sentAt, strongX: state.strongX, strongW: state.strongW, first: !DigRun.firstClickSent }
    DigRun.firstClickSent := true
    DigRun.lastClickAt := sentAt
    velocity := EstimateBarVelocity(DigRun.aim.history)
    effectiveLead := (plan.crossingAt = "") ? "" : Round(plan.crossingAt - sentAt, 1)
    LogDigEvent("click", state, [velocity = "" ? "" : Round(velocity * 1000, 3), DigRun.aim.lead, effectiveLead])
}

ClickGame() {
    Send("{LButton down}")
    WaitUntilQpc(QpcMs() + DIG_CLICK_HOLD_MS)
    Send("{LButton up}")
}

UpdateDigStatus(text) {
    if (A_TickCount - DigRun.statusAt < DIG_STATUS_INTERVAL_MS)
        return
    DigRun.statusAt := A_TickCount
    ShowDigStatus(text)
}

CreateDigLog() {
    DirCreate(DIG_LOG_DIR)
    path := DIG_LOG_DIR "\run-" FormatTime(, "yyyyMMdd-HHmmss") ".csv"
    FileAppend(DIG_LOG_HEADER "`n", path, "UTF-8")
    return path
}

; extras fills the columns after depth: velocity, lead and effective_lead.
LogDigEvent(event, state := "", extras := "") {
    fields := [Round(QpcMs()), event]
    if (state)
        fields.Push(state.bar, state.strongX, state.strongW, state.hitX, state.hitW, state.health, state.depth)
    if (extras)
        fields.Push(extras*)
    line := ""
    for value in fields
        line .= (A_Index > 1 ? "," : "") value
    try FileAppend(line "`n", DigRun.logPath, "UTF-8")
}
