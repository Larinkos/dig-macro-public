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

; Every finished dig leaves a hole that blocks digging there for 120 seconds. A
; dig always lands this far in front of the character, horizontally, in the
; direction it faces when the minigame opens (measured: 3.20 on five digs).
global DIG_REACH_STUDS := 3.2

; Clearance from every no-dig zone, in studs. Spots are planned with room for
; the turn's ~2 degree error (0.11 studs) and a walk's miss (up to 0.2 seen), and
; checked again once reached against the zones themselves. Planning and checking
; with the same margin refused 25 of 62 reached spots that were in fact clear.
global DIG_PLAN_MARGIN := 0.2
global DIG_LANDING_MARGIN := 0

; Spots are searched in this direction (+1: the Left arrow, which raises the
; yaw), so holes pile up behind and free ground stays ahead.
global DIG_TURN_DIRECTION := 1
global DIG_TURN_SEARCH_STEP_DEG := 1

; The arrows turn the camera at a steady ~120 degrees a second. The key is let go
; this short of the target to absorb input lag, then small errors are tapped out.
global DIG_TURN_DEG_PER_S := 120
global DIG_TURN_TOLERANCE_DEG := 3
global DIG_TURN_STOP_EARLY_DEG := 2
global DIG_TURN_SETTLE_MS := 80
global DIG_TURN_POLL_MS := 4
global DIG_TURN_MAX_CORRECTIONS := 3
global DIG_TURN_TIMEOUT_MS := 4000

; With Shift Lock on the character turns with the camera, at most ~2 degrees
; behind it. The check turns the camera a little and sees whether it follows.
global DIG_FACING_TOLERANCE_DEG := 4
global DIG_FACING_TIMEOUT_MS := 600
global DIG_SHIFTLOCK_TEST_MS := 80
global DIG_SHIFTLOCK_MIN_TURN_DEG := 2
; The game can freeze and swallow a tap whole, after a big sale for one (over
; 4 s at 1,300 items on a tester's PC), so the tap is tried again for several
; seconds before deciding the arrows do not work.
global DIG_SHIFTLOCK_TEST_ATTEMPTS := 12
global DIG_SHIFTLOCK_RETRY_MS := 400

; Where a dig would land from rootPosition facing yaw, as horizontal [x, z].
DigSpotAt(rootPosition, yaw) {
    radians := yaw / 57.29577951308232
    return [rootPosition[1] + DIG_REACH_STUDS * Sin(radians), rootPosition[3] + DIG_REACH_STUDS * Cos(radians)]
}

; Roblox PartType values.
global DIG_SHAPE_BLOCK := 1
global DIG_SHAPE_CYLINDER := 2

; A zone is a part: the spot is taken at the part's own height and expressed
; along each of the part's axes, so tilted parts work too. Holes are cylinders
; standing on their X axis (0.2 thick, ~4.3 across), so a box test would also
; block their corners.
IsSpotInZone(spot, zone, margin) {
    dx := spot[1] - zone.position[1]
    dz := spot[2] - zone.position[3]
    r := zone.rotation
    along := []
    Loop 3
        along.Push(dx * r[A_Index] + dz * r[6 + A_Index])

    if (Abs(along[1]) > zone.size[1] / 2 + margin)
        return false
    if (zone.shape = DIG_SHAPE_CYLINDER) {
        radius := Min(zone.size[2], zone.size[3]) / 2 + margin
        return along[2] ** 2 + along[3] ** 2 <= radius ** 2
    }
    return Abs(along[2]) <= zone.size[2] / 2 + margin
        && Abs(along[3]) <= zone.size[3] / 2 + margin
}

IsDigSpotBlocked(rootPosition, yaw, zones) {
    return IsSpotBlocked(DigSpotAt(rootPosition, yaw), zones, DIG_PLAN_MARGIN)
}

; spot is horizontal [x, z].
IsSpotBlocked(spot, zones, margin) {
    for zone in zones {
        if (IsSpotInZone(spot, zone, margin))
            return true
    }
    return false
}

; The first free heading from fromYaw on, turning in DIG_TURN_DIRECTION, or ""
; when the whole circle is blocked.
FindFreeDigYaw(rootPosition, fromYaw, zones) {
    Loop 360 // DIG_TURN_SEARCH_STEP_DEG {
        yaw := fromYaw + (A_Index - 1) * DIG_TURN_SEARCH_STEP_DEG * DIG_TURN_DIRECTION
        if (!IsDigSpotBlocked(rootPosition, yaw, zones))
            return AngleDelta(yaw, 0)
    }
    return ""
}

; Turns the camera to targetYaw with the arrow keys, checking the real angle as
; it goes. True when it ends within tolerance.
TurnCameraTo(targetYaw) {
    deadline := QpcMs() + DIG_TURN_TIMEOUT_MS
    Loop DIG_TURN_MAX_CORRECTIONS + 1 {
        if (Abs(AngleDelta(targetYaw, ReadCameraYaw())) <= DIG_TURN_TOLERANCE_DEG)
            return true
        if (QpcMs() > deadline)
            return false
        HoldTurnKey(targetYaw, deadline)
        WaitUntilQpc(QpcMs() + DIG_TURN_SETTLE_MS)
    }
    return Abs(AngleDelta(targetYaw, ReadCameraYaw())) <= DIG_TURN_TOLERANCE_DEG
}

HoldTurnKey(targetYaw, deadline) {
    direction := (AngleDelta(targetYaw, ReadCameraYaw()) > 0) ? 1 : -1
    key := (direction > 0) ? "Left" : "Right"
    Send("{" key " down}")
    try {
        while (QpcMs() < deadline) {
            if (AngleDelta(targetYaw, ReadCameraYaw()) * direction <= DIG_TURN_STOP_EARLY_DEG)
                break
            WaitUntilQpc(QpcMs() + DIG_TURN_POLL_MS)
        }
    } finally {
        Send("{" key " up}")
    }
}

; A turn taken a step per tick while other work goes on: the arrow is held until
; the camera is DIG_TURN_STOP_EARLY_DEG short of targetYaw, then let go for good.
; What is left is tapped out by the next blocking turn. targetYaw "" turns nowhere.
NewStepTurn(targetYaw) {
    return { yaw: targetYaw, key: "", direction: 0, done: targetYaw = "" }
}

StepTurn(turn) {
    if (turn.done)
        return
    delta := AngleDelta(turn.yaw, ReadCameraYaw())
    if (turn.key != "") {
        if (delta * turn.direction <= DIG_TURN_STOP_EARLY_DEG)
            EndStepTurn(turn)
        return
    }
    if (Abs(delta) <= DIG_TURN_TOLERANCE_DEG) {
        turn.done := true
        return
    }
    turn.direction := (delta > 0) ? 1 : -1
    turn.key := (turn.direction > 0) ? "Left" : "Right"
    Send("{" turn.key " down}")
}

EndStepTurn(turn) {
    if (turn.key != "" && !turn.done)
        Send("{" turn.key " up}")
    turn.done := true
}

; A turn that failed; Extra holds the target and the yaw reached, for the log.
class TurnError extends Error {
}

TurnAndFace(targetYaw) {
    if (!TurnCameraTo(targetYaw))
        throw TurnError("Could not turn the camera.", , Round(targetYaw, 1) ";" Round(ReadCameraYaw(), 1))
    if (!WaitForFacingCamera())
        throw TurnError("The character does not turn with the camera. Turn on Shift Lock and start again.", , Round(ReadCameraYaw(), 1) ";" Round(YawFromRotation(ReadRootFrame().rotation), 1))
}

; Waits for the character to face where the camera looks. False on timeout,
; which means Shift Lock is off.
WaitForFacingCamera() {
    deadline := QpcMs() + DIG_FACING_TIMEOUT_MS
    while (QpcMs() < deadline) {
        if (Abs(AngleDelta(ReadCameraYaw(), YawFromRotation(ReadRootFrame().rotation))) <= DIG_FACING_TOLERANCE_DEG)
            return true
        WaitUntilQpc(QpcMs() + DIG_TURN_POLL_MS)
    }
    return false
}

; Shift Lock has no readable flag, so it is tested: a short Left tap turns the
; camera, and with Shift Lock on the character turns with it.
IsShiftLockOn() {
    Loop DIG_SHIFTLOCK_TEST_ATTEMPTS {
        if (TapTurnsCamera())
            return WaitForFacingCamera()
        WaitUntilQpc(QpcMs() + DIG_SHIFTLOCK_RETRY_MS)
    }
    if (!WinActive("ahk_exe " ROBLOX_INSTANCE))
        throw Error("Roblox is no longer in front. Go back to Roblox and press F1.")
    throw Error("The arrow keys do not turn the camera. Keep Roblox in front and start again.")
}

TapTurnsCamera() {
    before := ReadCameraYaw()
    Send("{Left down}")
    WaitUntilQpc(QpcMs() + DIG_SHIFTLOCK_TEST_MS)
    Send("{Left up}")
    WaitUntilQpc(QpcMs() + DIG_TURN_SETTLE_MS)
    return Abs(AngleDelta(ReadCameraYaw(), before)) >= DIG_SHIFTLOCK_MIN_TURN_DEG
}

EnsureShiftLock() {
    if (IsShiftLockOn())
        return
    Send("{LShift}")
    WaitUntilQpc(QpcMs() + DIG_TURN_SETTLE_MS)
    if (!IsShiftLockOn())
        throw Error("Could not turn on Shift Lock. Enable 'Shift Lock Switch' in the Roblox settings.")
}
