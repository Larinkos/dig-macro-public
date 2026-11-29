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

; The bar's speed drifts while it travels (it is fastest right after a hit), so
; only the last few frames are used to measure it.
global DIG_VELOCITY_WINDOW_MS := 80

; Holder widths per millisecond. Below this the bar is paused (it stops for a
; frame or two after every click) and no crossing can be predicted.
global DIG_MIN_BAR_SPEED := 0.00005

; A click is planned when the sweet spot crossing is at most this far ahead, then
; timed with a busy wait. Roblox reads the GUI once per frame, so a plan made
; further ahead would act on a stale speed.
global DIG_LOOKAHEAD_MS := 30

; Clicks go out this much before the predicted crossing, because the game takes
; the click a little after it is sent. Calibrated on one PC over 223 clicks: a
; 0 ms lead landed the sweet spot 76% of the time, 8 to 24 ms 95-96%; 16 sits in
; the middle of that plateau.
global DIG_CLICK_LEAD_MS := 16

; Leads tried at random, one per aim, while calibrating (F2). The run log then
; shows which one lands the sweet spot most often at each bar speed.
global DIG_CALIBRATION_LEADS := [0, 8, 16, 24]

; Share of the time the bar spends past the sweet spot centre in which a late
; click is still sent rather than waiting for the next pass.
global DIG_LATE_ALLOWANCE := 0.6

; Endurance (a share of the full bar) below which the next pass through the
; normal spot is taken instead of waiting for the sweet spot. Endurance drains
; about 0.32 a second once digging starts, so this leaves roughly a second.
global DIG_LOW_HEALTH := 0.35

; Kept away from the normal spot's edges, as a share of the Holder's width.
global DIG_HIT_MARGIN := 0.03

; One aim at the current zones: the bar readings since they appeared and the lead
; to click with.
NewAim(lead := DIG_CLICK_LEAD_MS) {
    return { history: [], lead: lead }
}

; When to click and when the bar was predicted over the sweet spot centre
; (crossingAt, "" for a low Endurance click), or "" to keep waiting: on the next
; sweet spot pass, or now when Endurance is low and the bar is in the normal spot.
ChooseClick(state, aim, now) {
    crossing := PredictZoneCrossing(aim.history, state.strongX, state.strongW)
    if (crossing) {
        clickAt := crossing.at - aim.lead
        if (clickAt - now <= DIG_LOOKAHEAD_MS && now - clickAt <= crossing.halfSpan * DIG_LATE_ALLOWANCE)
            return { at: Max(clickAt, now), crossingAt: crossing.at }
    }
    if (state.health < DIG_LOW_HEALTH && IsBarInZone(state.bar, state.hitX, state.hitW - 2 * DIG_HIT_MARGIN))
        return { at: now, crossingAt: "" }
    return ""
}

IsBarInZone(barX, zoneX, zoneWidth) {
    return Abs(barX - zoneX) <= zoneWidth / 2
}

; Adds a reading to the bar history. Only changes are kept, stamped with when
; they were first seen: the GUI updates once per frame, and repeat reads of one
; frame would make the bar look stopped. A bounce off either end restarts it.
AddBarSample(history, at, x) {
    if (history.Length && history[history.Length].x = x)
        return
    if (history.Length >= 2 && IsDirectionReversed(history, x))
        history.RemoveAt(1, history.Length - 1)
    history.Push({ at: at, x: x })
    while (history.Length > 2 && at - history[1].at > DIG_VELOCITY_WINDOW_MS)
        history.RemoveAt(1)
}

IsDirectionReversed(history, x) {
    last := history[history.Length]
    previous := history[history.Length - 1]
    return (last.x - previous.x) * (x - last.x) < 0
}

; Signed Holder widths per millisecond, or "" with too little history.
EstimateBarVelocity(history) {
    if (history.Length < 2)
        return ""
    first := history[1]
    last := history[history.Length]
    elapsed := last.at - first.at
    return (elapsed > 0) ? (last.x - first.x) / elapsed : ""
}

; When the bar centre will be over the centre of a zone at its current speed, and
; how long it stays inside the zone either side of that moment. "" when the bar
; is paused or the history is too short. A crossing in the past means the bar is
; heading away from the zone.
PredictZoneCrossing(history, zoneX, zoneWidth) {
    velocity := EstimateBarVelocity(history)
    if (velocity = "" || Abs(velocity) < DIG_MIN_BAR_SPEED)
        return ""

    last := history[history.Length]
    return {
        at: last.at + (zoneX - last.x) / velocity,
        halfSpan: (zoneWidth / 2) / Abs(velocity)
    }
}
