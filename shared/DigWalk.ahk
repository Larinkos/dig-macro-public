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

; Walking with Shift Lock on: the character faces the camera, W walks forward
; and S backs up without turning. To dig a spot, the character walks straight at
; it and stops DIG_REACH_STUDS short, which leaves it facing the spot.

; Scan codes, so the keys are the same on every keyboard layout.
global KEY_FORWARD := "sc011"
global KEY_BACK := "sc01F"

global DIG_WALK_POLL_MS := 8
global DIG_WALK_TIMEOUT_MS := 15000
; Used when the Humanoid's WalkSpeed cannot be read (Roblox's default).
global DIG_WALK_DEFAULT_SPEED := 16
; W is let go this many seconds of travel before the stop point, for input lag
; and the last physics step. A first guess; each walk reports its overshoot.
global DIG_WALK_STOP_LEAD_S := 0.05
; Close enough to the stop point, in studs. Neighbouring dig spots leave about
; 0.2 studs of clearance from each other's holes.
global DIG_WALK_TOLERANCE_STUDS := 0.12
global DIG_WALK_MAX_CORRECTIONS := 4
global DIG_WALK_TAP_MIN_MS := 20
global DIG_WALK_TAP_MAX_MS := 200
global DIG_WALK_SETTLE_MS := 150
; While walking, the heading is corrected once it drifts this far off.
global DIG_WALK_STEER_DEG := 8
; No closer than this to the target the heading is left alone: near it the
; bearing swings with every small step.
global DIG_WALK_STEER_MIN_STUDS := 1.5
; Holding W and covering less than this in this long means something blocks the way.
global DIG_WALK_STUCK_MS := 1000
global DIG_WALK_STUCK_STUDS := 0.5

; Walks until the dig spot in front of the character lands on target ([x, z]).
; Returns { ok, reason, missStuds, ms }, reason "stuck" or "timeout" on failure.
WalkToDigSpot(target) {
    startedAt := QpcMs()
    deadline := startedAt + DIG_WALK_TIMEOUT_MS
    FaceTowards(target)
    if (DistanceToStop(target) > DIG_WALK_TOLERANCE_STUDS) {
        reason := HoldForwardUntilStop(target, deadline)
        if (reason)
            return { ok: false, reason: reason, missStuds: "", ms: Round(QpcMs() - startedAt) }
    }
    Loop DIG_WALK_MAX_CORRECTIONS {
        WaitUntilQpc(QpcMs() + DIG_WALK_SETTLE_MS)
        remaining := DistanceToStop(target)
        if (Abs(remaining) <= DIG_WALK_TOLERANCE_STUDS)
            break
        FaceTowards(target)
        TapTowardsStop(remaining)
    }
    FaceTowards(target)
    return { ok: true, reason: "", missStuds: DigSpotMiss(target), ms: Round(QpcMs() - startedAt) }
}

; Signed studs still to walk before the target is exactly in reach; negative
; when the character is already too close.
DistanceToStop(target) {
    root := ReadRootFrame()
    return HorizontalDistanceTo(root.position, target) - DIG_REACH_STUDS
}

; How far the real dig spot, from where the character now stands and faces,
; lands from the target.
DigSpotMiss(target) {
    spot := CurrentDigSpot()
    return Sqrt((spot[1] - target[1]) ** 2 + (spot[2] - target[2]) ** 2)
}

; Where a dig opened now would land.
CurrentDigSpot() {
    root := ReadRootFrame()
    return DigSpotAt(root.position, YawFromRotation(root.rotation))
}

HorizontalDistanceTo(position, target) {
    return Sqrt((target[1] - position[1]) ** 2 + (target[2] - position[3]) ** 2)
}

BearingTo(position, target) {
    return ArcTan2(target[1] - position[1], target[2] - position[3]) * 57.29577951308232
}

FaceTowards(target) {
    TurnAndFace(BearingTo(ReadRootFrame().position, target))
}

; Holds W, steering as it goes, until the stop point is one stop lead away.
; Returns "" on arrival, or why it gave up.
CurrentWalkSpeed() {
    speed := ReadWalkSpeed(GetCharacter())
    return (speed > 0) ? speed : DIG_WALK_DEFAULT_SPEED
}

HoldForwardUntilStop(target, deadline) {
    stopEarly := CurrentWalkSpeed() * DIG_WALK_STOP_LEAD_S
    progress := { at: QpcMs(), position: ReadRootFrame().position }
    Send("{" KEY_FORWARD " down}")
    try {
        while (QpcMs() < deadline) {
            root := ReadRootFrame()
            if (HorizontalDistanceTo(root.position, target) - DIG_REACH_STUDS <= stopEarly)
                return ""
            if (IsWalkStuck(progress, root.position))
                return "stuck"
            SteerTowards(root.position, target)
            WaitUntilQpc(QpcMs() + DIG_WALK_POLL_MS)
        }
        return "timeout"
    } finally {
        Send("{" KEY_FORWARD " up}")
    }
}

SteerTowards(position, target) {
    if (HorizontalDistanceTo(position, target) < DIG_REACH_STUDS + DIG_WALK_STEER_MIN_STUDS)
        return
    bearing := BearingTo(position, target)
    if (Abs(AngleDelta(bearing, ReadCameraYaw())) > DIG_WALK_STEER_DEG)
        TurnCameraTo(bearing)
}

; Updates progress whenever the character has moved far enough, and reports
; being stuck when it has not for too long.
IsWalkStuck(progress, position) {
    moved := Sqrt((position[1] - progress.position[1]) ** 2 + (position[3] - progress.position[3]) ** 2)
    if (moved >= DIG_WALK_STUCK_STUDS) {
        progress.at := QpcMs()
        progress.position := position
        return false
    }
    return QpcMs() - progress.at > DIG_WALK_STUCK_MS
}

; A short press of W (positive) or S (negative), sized to the distance left.
TapTowardsStop(remaining) {
    holdMs := Min(DIG_WALK_TAP_MAX_MS, Max(DIG_WALK_TAP_MIN_MS, Abs(remaining) / CurrentWalkSpeed() * 1000))
    key := (remaining > 0) ? KEY_FORWARD : KEY_BACK
    Send("{" key " down}")
    WaitUntilQpc(QpcMs() + holdMs)
    Send("{" key " up}")
}
