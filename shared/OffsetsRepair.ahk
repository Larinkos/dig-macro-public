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

; Theo's feed gets two GUI offsets this macro reads wrong: AbsoluteSize comes as
; 0 and GuiObject.Visible points at another field (1840 against the real 837 on
; version-2c6fd5e09aaf4cfa). Both are checked against the running game and, when
; they fail, found again from how they behave. The fixes are written into the
; feed, so the saved copy carries them.

; AbsoluteSize is the Vector2 right after AbsolutePosition.
global OFFSETS_VECTOR2_BYTES := 8
global OFFSETS_MIN_SCREEN_PIXELS := 100
global OFFSETS_MAX_SCREEN_PIXELS := 20000
; Visible is a byte that is only ever 0 or 1, 1 on most GUI objects and 0 on
; some. Measured on 414 objects of DIG's PlayerGui, three bytes fit that; the one
; nearest the last good value is taken, or the value measured on that version
; when there is no earlier one.
global OFFSETS_KNOWN_VISIBLE := 837
global OFFSETS_VISIBLE_SCAN_BYTES := 2400
global OFFSETS_VISIBLE_SAMPLE := 400
global OFFSETS_VISIBLE_MIN_SAMPLE := 50
global OFFSETS_VISIBLE_MIN_HIDDEN := 0.02
global OFFSETS_GUI_OBJECT_CLASSES := "^(Frame|TextLabel|TextButton|ImageLabel|ImageButton|ScrollingFrame|TextBox|CanvasGroup)$"

; previous is the feed that last worked, or "" when there is none.
RepairOffsets(parsed, previous) {
    section := FeedSection(parsed)
    playerGui := FindPlayerGui()
    RepairAbsoluteSize(section, playerGui)
    RepairVisible(section, playerGui, previous ? FeedValue(FeedSection(previous), "GuiObject", "Visible") : 0)
    ApplyParsedOffsets(parsed)
}

RepairAbsoluteSize(section, playerGui) {
    guiBase := FeedCategory(section, "GuiBase2D")
    if (!guiBase.Get("AbsoluteSize", 0) && guiBase.Get("AbsolutePosition", 0))
        guiBase["AbsoluteSize"] := guiBase["AbsolutePosition"] + OFFSETS_VECTOR2_BYTES
    screenGui := playerGui ? FindChildByClass(playerGui, "ScreenGui") : 0
    if (screenGui && !IsScreenSizeAt(screenGui, guiBase.Get("AbsoluteSize", 0)))
        guiBase["AbsoluteSize"] := 0
}

; A ScreenGui covers the game's view, so its size is a screen's worth of pixels.
IsScreenSizeAt(screenGui, offset) {
    if (offset <= 0)
        return false
    try {
        size := ReadFloats(screenGui + offset, 2)
    } catch {
        return false
    }
    for pixels in size {
        if (pixels < OFFSETS_MIN_SCREEN_PIXELS || pixels > OFFSETS_MAX_SCREEN_PIXELS)
            return false
    }
    return true
}

; Without enough GUI on screen to tell, the last good value is kept.
RepairVisible(section, playerGui, previousVisible) {
    guiObject := FeedCategory(section, "GuiObject")
    snapshots := SnapshotGuiObjects(playerGui)
    if (snapshots.Length < OFFSETS_VISIBLE_MIN_SAMPLE) {
        if (previousVisible)
            guiObject["Visible"] := previousVisible
        return
    }
    if (LooksLikeVisible(snapshots, guiObject.Get("Visible", 0)))
        return
    guiObject["Visible"] := FindVisibleOffset(snapshots, previousVisible ? previousVisible : OFFSETS_KNOWN_VISIBLE)
}

FindVisibleOffset(snapshots, nearTo) {
    best := 0
    Loop OFFSETS_VISIBLE_SCAN_BYTES - 1 {
        offset := A_Index
        if (!LooksLikeVisible(snapshots, offset))
            continue
        if (!best || Abs(offset - nearTo) < Abs(best - nearTo))
            best := offset
    }
    return best
}

LooksLikeVisible(snapshots, offset) {
    if (offset <= 0 || offset >= OFFSETS_VISIBLE_SCAN_BYTES)
        return false
    shown := 0
    for snapshot in snapshots {
        value := NumGet(snapshot, offset, "UChar")
        if (value > 1)
            return false
        shown += value
    }
    hidden := snapshots.Length - shown
    return shown > snapshots.Length / 2 && hidden >= snapshots.Length * OFFSETS_VISIBLE_MIN_HIDDEN
}

; The first bytes of up to OFFSETS_VISIBLE_SAMPLE GUI objects under PlayerGui.
SnapshotGuiObjects(playerGui) {
    snapshots := []
    pending := playerGui ? [playerGui] : []
    while (pending.Length && snapshots.Length < OFFSETS_VISIBLE_SAMPLE) {
        for child in ReadChildren(pending.RemoveAt(1)) {
            pending.Push(child)
            if (!RegExMatch(ReadClassName(child), OFFSETS_GUI_OBJECT_CLASSES))
                continue
            snapshot := ReadBytes(child, OFFSETS_VISIBLE_SCAN_BYTES)
            if (snapshot)
                snapshots.Push(snapshot)
        }
    }
    return snapshots
}

FeedSection(parsed) {
    return parsed.Has("Offsets") ? parsed["Offsets"] : parsed["offsets"]
}

FeedValue(section, category, field) {
    return section.Has(category) ? section[category].Get(field, 0) : 0
}

FeedCategory(section, category) {
    if (!section.Has(category))
        section[category] := Map()
    return section[category]
}
