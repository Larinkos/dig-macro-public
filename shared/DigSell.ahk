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

; Selling the whole inventory once it holds enough items. A full inventory stops
; digging. The item count ("64/100") can be read with the inventory closed; the
; Sell Inventory button is clicked with the inventory open (G), and sells at once.

global KEY_INVENTORY := "sc022"
; Selling a big inventory freezes the game: on a tester's PC a sale at 1,300 items
; showed no drop for 4 s, and a G pressed meanwhile landed late. Waits are long
; enough to ride that out, so G is never pressed twice for one toggle.
global DIG_INVENTORY_TOGGLE_MS := 6000
global DIG_SELL_HOVER_MS := 80
global DIG_SELL_NUDGE_MS := 30
global DIG_SELL_PRESS_MS := 50
global DIG_SELL_SETTLE_MS := 1000
global DIG_SELL_STEADY_POLL_MS := 50
global DIG_SELL_CONFIRM_MS := 15000
global DIG_SELL_ATTEMPTS := 2
global OVERLAY_SELL_PEN := { color: 0xFFFF60FF, width: 2 }
; Auto Sell limits: a number of items, AUTO_SELL_FULL to sell at capacity, or
; AUTO_SELL_OFF.
global AUTO_SELL_FULL := "full"
global AUTO_SELL_OFF := 0
global AUTO_SELL_CHOICES := ["When full", "When it reaches", "Off"]
global AUTO_SELL_LIMIT_CHOICE := 2
global DIG_DEFAULT_SELL_LIMIT := 100
global AUTO_SELL_MODE_WIDTH := 120

global g_AutoSellAt := AUTO_SELL_FULL

AddAutoSellSettings(dialog) {
    dialog.AddText("Section w" DIG_SETTINGS_LABEL_WIDTH, "Auto Sell:")
    fields := {}
    fields.mode := dialog.AddDropDownList("x+6 yp-3 w" AUTO_SELL_MODE_WIDTH " Choose" SellChoiceOf(g_AutoSellAt), AUTO_SELL_CHOICES)
    limit := IsInteger(g_AutoSellAt) && g_AutoSellAt > 0 ? g_AutoSellAt : DIG_DEFAULT_SELL_LIMIT
    fields.limit := dialog.AddEdit("x+6 w" (DIG_SETTINGS_FIELD_WIDTH - AUTO_SELL_MODE_WIDTH - 6) " h23 Number", limit)
    fields.limit.Enabled := fields.mode.Value = AUTO_SELL_LIMIT_CHOICE
    fields.mode.OnEvent("Change", (*) => OnSellModeChanged(fields))
    fields.limit.OnEvent("Change", (*) => OnSellLimitChanged(fields))
}

SellChoiceOf(sellAt) {
    if (sellAt = AUTO_SELL_FULL)
        return 1
    return (sellAt = AUTO_SELL_OFF) ? 3 : AUTO_SELL_LIMIT_CHOICE
}

; Read between digs, so it can change while digging.
OnSellModeChanged(fields) {
    global g_AutoSellAt

    fields.limit.Enabled := fields.mode.Value = AUTO_SELL_LIMIT_CHOICE
    if (fields.mode.Value = 1)
        g_AutoSellAt := AUTO_SELL_FULL
    else if (fields.mode.Value = 3)
        g_AutoSellAt := AUTO_SELL_OFF
    else
        g_AutoSellAt := ReadSellLimitField(fields.limit)
    SaveDigSettings()
}

; Called on every keystroke; an empty or zero field keeps the last limit.
OnSellLimitChanged(fields) {
    global g_AutoSellAt

    if (fields.mode.Value != AUTO_SELL_LIMIT_CHOICE || !IsInteger(fields.limit.Value) || fields.limit.Value <= 0)
        return
    g_AutoSellAt := Integer(fields.limit.Value)
    SaveDigSettings()
}

ReadSellLimitField(field) {
    if (IsInteger(field.Value) && field.Value > 0)
        return Integer(field.Value)
    field.Value := DIG_DEFAULT_SELL_LIMIT
    return DIG_DEFAULT_SELL_LIMIT
}

ResolveInventoryParts() {
    inventory := FindChildPath(FindPlayerGui(), ["Backpack", "Backpack", "Inventory"])
    if (!inventory)
        return 0
    return {
        inventory: inventory,
        count: FindChildPath(inventory, ["ItemCount", "AllCount"]),
        sellButton: FindChildPath(inventory, ["SellInventory"])
    }
}

; { count, capacity } from the "64/100" label, or "" when it cannot be read.
ReadInventoryCount(parts) {
    if (!parts || !parts.count)
        return ""
    if (!RegExMatch(StrReplace(ReadGuiText(parts.count), ","), "(\d+)\s*/\s*(\d+)", &match))
        return ""
    return { count: Integer(match[1]), capacity: Integer(match[2]) }
}

ShouldAutoSell(inventory) {
    if (!inventory || g_AutoSellAt = AUTO_SELL_OFF)
        return false
    limit := (g_AutoSellAt = AUTO_SELL_FULL) ? inventory.capacity : g_AutoSellAt
    return inventory.count >= limit
}

; Opens the inventory, clicks Sell Inventory and waits for the count to drop.
; Returns how many items were sold; throws when selling keeps failing. Every
; step goes to logStep(event, values) so a failed sale can be traced.
SellInventory(parts, logStep) {
    before := ReadInventoryCount(parts).count
    opened := false
    Loop DIG_SELL_ATTEMPTS {
        opened := SetInventoryOpen(parts, true)
        logStep("sell_open", [A_Index, opened ? 1 : 0])
        if (!opened)
            continue
        rect := WaitForSteadyRect(parts.sellButton)
        if (!rect)
            throw Error("Cannot find the Sell Inventory button on screen.")
        clickedAt := ClickGuiRect(rect)
        logStep("sell_click", [Round(clickedAt[1]), Round(clickedAt[2]), Round(rect.x, 1), Round(rect.y, 1), Round(rect.w, 1), Round(rect.h, 1)])
        after := WaitForCountBelow(parts, before)
        SetInventoryOpen(parts, false)
        logStep("sell_result", [before, after])
        if (after != "")
            return before - after
    }
    SetInventoryOpen(parts, false)
    throw Error(opened
        ? "Sell Inventory was clicked but nothing sold (still " before " items)."
        : "The inventory did not open on G.")
}

; A window slides in when it opens, so a button is clicked only once it has held
; still between two reads. 0 when it cannot be read at all.
WaitForSteadyRect(button) {
    deadline := QpcMs() + DIG_SELL_SETTLE_MS
    previous := ""
    while (QpcMs() < deadline) {
        rect := ReadGuiRect(button)
        if (rect && previous && Abs(rect.x - previous.x) < 0.5 && Abs(rect.y - previous.y) < 0.5)
            return rect
        previous := rect
        WaitUntilQpc(QpcMs() + DIG_SELL_STEADY_POLL_MS)
    }
    return previous
}

; G toggles the inventory; the press is skipped when it already is as wanted.
SetInventoryOpen(parts, open) {
    if (ReadGuiVisible(parts.inventory) = open)
        return true
    Send("{" KEY_INVENTORY "}")
    deadline := QpcMs() + DIG_INVENTORY_TOGGLE_MS
    while (QpcMs() < deadline) {
        if (ReadGuiVisible(parts.inventory) = open)
            return true
        WaitUntilQpc(QpcMs() + DIG_TURN_POLL_MS)
    }
    return false
}

; The count after the sale, or "" when it did not drop in time.
WaitForCountBelow(parts, before) {
    deadline := QpcMs() + DIG_SELL_CONFIRM_MS
    while (QpcMs() < deadline) {
        inventory := ReadInventoryCount(parts)
        if (inventory && inventory.count < before)
            return inventory.count
        WaitUntilQpc(QpcMs() + DIG_TURN_POLL_MS)
    }
    return ""
}

; Clicks the centre of a GUI rect and returns that screen point, with a press
; held for a moment.
ClickGuiRect(rect) {
    centre := HoverGuiRect(rect)
    Send("{LButton down}")
    WaitUntilQpc(QpcMs() + DIG_SELL_PRESS_MS)
    Send("{LButton up}")
    WaitUntilQpc(QpcMs() + DIG_SELL_PRESS_MS)
    MoveCursorToRobloxCentre()
    return centre
}

; Puts the cursor on the centre of a GUI rect and returns that screen point.
; Roblox only tracks the cursor over its GUI after it has seen it move, and a
; jump straight onto a button can be missed, so the cursor lands, nudges a pixel
; and comes back.
HoverGuiRect(rect) {
    view := ReadCameraView()
    if (!view)
        throw Error("Cannot read the Roblox window.")
    centre := GuiToScreen(view, rect.x + rect.w / 2, rect.y + rect.h / 2)
    x := Round(centre[1])
    y := Round(centre[2])
    CoordMode("Mouse", "Screen")
    MouseMove(x, y, 0)
    WaitUntilQpc(QpcMs() + DIG_SELL_HOVER_MS)
    MouseMove(x + 1, y, 0)
    WaitUntilQpc(QpcMs() + DIG_SELL_NUDGE_MS)
    MouseMove(x, y, 0)
    WaitUntilQpc(QpcMs() + DIG_SELL_NUDGE_MS)
    return centre
}

; Outlines the Sell Inventory button in the overlay while the inventory is open,
; to check that the click lands on it.
DrawSellButtonLayer(painter) {
    parts := ResolveInventoryParts()
    if (!parts || ReadGuiVisible(parts.inventory) != 1)
        return
    rect := ReadGuiRect(parts.sellButton)
    if (!rect)
        return
    corners := []
    for corner in [[rect.x, rect.y], [rect.x + rect.w, rect.y], [rect.x + rect.w, rect.y + rect.h], [rect.x, rect.y + rect.h]]
        corners.Push(GuiToClient(painter.view, corner[1], corner[2]))
    DrawOverlayOutline(painter, corners, OVERLAY_SELL_PEN)
    DrawOverlayText(painter, "Auto Sell: the click lands inside the pink box")
}

; AbsolutePosition and AbsoluteSize in GUI pixels, or 0.
ReadGuiRect(addr) {
    global OFFSETS

    if (!addr || !OFFSETS.Has("AbsolutePosition") || !OFFSETS.Has("AbsoluteSize"))
        return 0
    try {
        position := ReadFloats(addr + (OFFSETS["AbsolutePosition"] + 0), 2)
        size := ReadFloats(addr + (OFFSETS["AbsoluteSize"] + 0), 2)
    } catch {
        return 0
    }
    return (size[1] > 0 && size[2] > 0) ? { x: position[1], y: position[2], w: size[1], h: size[2] } : 0
}

; Clicks land wherever the cursor is, so it is parked over the game world rather
; than over a button of the game's UI.
MoveCursorToRobloxCentre() {
    hwnd := WinExist("ahk_exe " ROBLOX_INSTANCE)
    if (!hwnd)
        return
    WinGetClientPos(&clientX, &clientY, &clientWidth, &clientHeight, hwnd)
    CoordMode("Mouse", "Screen")
    MouseMove(clientX + clientWidth // 2, clientY + clientHeight // 2, 0)
}
