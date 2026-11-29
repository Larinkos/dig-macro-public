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

; Auto Totem: between digs, keeps up to three chosen totems standing at the
; centre of the dig area, or where the character stands without an area. A
; placed totem is a model in Workspace/Active/Totems named after it; when it
; runs out it leaves the folder and is placed again. Totems of one kind do not
; stack, and every totem after the first must stand in the first one's circle,
; so they are all placed from the same spot.

global TOTEMS_PATH := ["Active", "Totems"]
global TOTEM_MAX := 3
; The circle a Glistening Totem drew was 80 studs across. A placed totem
; farther than its radius from the macro's spot is someone else's.
global TOTEM_RADIUS_STUDS := 40
global TOTEM_RETRY_MS := 60000
; The game refuses a totem placed about 1.3 s after the one before (seen on one
; PC; its cooldown is under 2 s), so totems are spaced this far apart and a
; refused one is tried again before resting TOTEM_RETRY_MS.
global TOTEM_COOLDOWN_MS := 2500
global TOTEM_ATTEMPTS := 3

; The chosen totems' names, all different, at most TOTEM_MAX.
global g_AutoTotems := []

; Between digs only, with the shovel in hand.
AutoTotemIfDue() {
    if (!g_AutoTotems.Length || A_TickCount < DigRun.totemRetryAt)
        return
    spot := TotemSpot()
    missing := MissingTotems(ReadPlacedTotems(spot), ReadHotbar())
    if (!missing.Length)
        return
    if (g_Area && !WalkToTotemSpot(spot)) {
        DigRun.totemRetryAt := A_TickCount + TOTEM_RETRY_MS
        return
    }
    for name in missing {
        if (!PlaceTotem(name, spot)) {
            DigRun.totemRetryAt := A_TickCount + TOTEM_RETRY_MS
            return
        }
    }
}

; [x, z]: the area's centre, or the character's position without an area.
TotemSpot() {
    if (g_Area)
        return [g_Area.centreX, g_Area.centreZ]
    position := ReadRootFrame().position
    return [position[1], position[3]]
}

; Chosen totems not standing near the spot. One that is not in the hotbar is
; left out, so its absence does not walk the character to the centre each time.
MissingTotems(placed, hotbar) {
    missing := []
    for name in g_AutoTotems {
        if (!placed.Has(name) && FindHotbarItem(hotbar, name))
            missing.Push(name)
    }
    return missing
}

; The names of the totems standing within TOTEM_RADIUS_STUDS of spot. The
; circle around them is a model of its own, with no Totem part.
ReadPlacedTotems(spot) {
    folder := FindChildPath(GetWorkspaceRoot(), TOTEMS_PATH)
    if (!folder)
        throw Error("Cannot find the placed totems. Roblox may have updated.")
    placed := Map()
    for model in ReadChildren(folder) {
        base := FindChildByName(model, "Totem")
        frame := base ? ReadPartFrame(base) : ""
        if (frame && HorizontalDistanceTo(frame.position, spot) <= TOTEM_RADIUS_STUDS)
            placed[ReadInstanceName(model)] := true
    }
    return placed
}

WalkToTotemSpot(spot) {
    UpdateDigStatus("Walking to the centre of the area...")
    result := WalkToDigSpot(spot)
    LogDigEvent("walk", "", [result.ok, result.reason, (result.missStuds = "") ? "" : Round(result.missStuds, 3), result.ms])
    return result.ok
}

; True when the totem was placed. A totem used up that never shows in the folder
; stops the run, so a misread cannot spend the whole stack.
PlaceTotem(name, spot) {
    Loop TOTEM_ATTEMPTS {
        WaitForTotemCooldown()
        hotbar := ReadHotbar()
        slot := FindHotbarItem(hotbar, name)
        if (!slot)
            return false
        ShowDigStatus("Placing the " name "...")
        used := UseHotbarItem(slot, hotbar)
        DigRun.totemTriedAt := QpcMs()
        LogDigEvent(used ? "totem" : "totem_refused", "", [name, slot.count, A_Index])
        if (!used)
            continue
        if (!WaitForPlacedTotem(name, spot))
            throw Error("The " name " was used but does not show where it was placed. Roblox may have updated.")
        return true
    }
    return false
}

; Counted from the end of the last try, which is after its click.
WaitForTotemCooldown() {
    remaining := DigRun.totemTriedAt + TOTEM_COOLDOWN_MS - QpcMs()
    if (remaining > 0)
        SleepUnlessStopped(remaining)
}

WaitForPlacedTotem(name, spot) {
    deadline := QpcMs() + HOTBAR_USE_CONFIRM_MS
    while (QpcMs() < deadline) {
        if (ReadPlacedTotems(spot).Has(name))
            return true
        WaitUntilQpc(QpcMs() + HOTBAR_USE_POLL_MS)
    }
    return false
}

; Names as typed or picked in Settings: blanks and repeats dropped, at most
; TOTEM_MAX.
CleanTotemChoices(names) {
    chosen := []
    seen := Map()
    for name in names {
        name := Trim(name)
        if (name = "" || seen.Has(name) || chosen.Length >= TOTEM_MAX)
            continue
        seen[name] := true
        chosen.Push(name)
    }
    return chosen
}
