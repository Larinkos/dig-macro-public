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

; Choosing the next spot to dig inside the player's area. Candidates are every
; free spot of the area's grid, reached by walking, plus the first free spot on
; the circle the character can already reach by turning in place. The cheapest
; in seconds wins, so the circle is used up before the character walks.

; Fixed cost of a walk on top of its travel: the settle and the small taps at
; the end (the walk test took about this much more than its travel).
global DIG_WALK_OVERHEAD_S := 0.6
; The character may stand this far outside the area to dig a spot at its edge.
global DIG_AREA_STAND_MARGIN := 1
; A spot whose dig would not open, or whose walk failed, is skipped this long.
global DIG_BAD_SPOT_MS := 30000

; context: { position, yaw, zones, area, badSpots, speed, now }. Returns
; { spot: [x, z], yaw, walk, cost } or "" when the area has no free spot.
ChooseAreaTarget(context) {
    best := CircleCandidate(context)
    standArea := ExpandArea(context.area, DIG_AREA_STAND_MARGIN)
    for gridSpot in AreaGridSpots(context.area) {
        candidate := GridCandidate(context, [gridSpot[1], gridSpot[3]], standArea)
        if (candidate && (!best || candidate.cost < best.cost))
            best := candidate
    }
    return best
}

CircleCandidate(context) {
    Loop 360 // DIG_TURN_SEARCH_STEP_DEG {
        turn := (A_Index - 1) * DIG_TURN_SEARCH_STEP_DEG
        yaw := context.yaw + turn * DIG_TURN_DIRECTION
        spot := DigSpotAt(context.position, yaw)
        if (IsAreaSpotFree(context, spot))
            return { spot: spot, yaw: AngleDelta(yaw, 0), walk: false, cost: turn / DIG_TURN_DEG_PER_S }
    }
    return ""
}

; Reached by walking straight at the spot and stopping in reach of it, so the
; character stands on the line from where it is now to the spot.
GridCandidate(context, spot, standArea) {
    if (!IsAreaSpotFree(context, spot))
        return ""
    distance := HorizontalDistanceTo(context.position, spot)
    if (distance < 0.01)
        return ""
    stand := [spot[1] - (spot[1] - context.position[1]) * DIG_REACH_STUDS / distance
        , spot[2] - (spot[2] - context.position[3]) * DIG_REACH_STUDS / distance]
    if (!IsInArea(standArea, stand[1], stand[2]))
        return ""
    bearing := BearingTo(context.position, spot)
    cost := Abs(distance - DIG_REACH_STUDS) / context.speed + Abs(AngleDelta(bearing, context.yaw)) / DIG_TURN_DEG_PER_S + DIG_WALK_OVERHEAD_S
    return { spot: spot, yaw: bearing, walk: true, cost: cost }
}

IsAreaSpotFree(context, spot) {
    return IsInArea(context.area, spot[1], spot[2]) && !IsSpotBlocked(spot, context.zones, DIG_PLAN_MARGIN) && !IsBadSpot(context, spot)
}

IsBadSpot(context, spot) {
    key := SpotKey(spot)
    return context.badSpots.Has(key) && context.badSpots[key] > context.now
}

MarkBadSpot(badSpots, spot, now) {
    badSpots[SpotKey(spot)] := now + DIG_BAD_SPOT_MS
}

; Spots within a tenth of a stud are the same spot.
SpotKey(spot) {
    return Round(spot[1], 1) "," Round(spot[2], 1)
}

ExpandArea(area, margin) {
    expanded := area.Clone()
    expanded.halfWidth += margin
    expanded.halfDepth += margin
    return expanded
}
