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

; The hotbar as the game's Backpack GUI shows it. Items are found by name, so
; moving one to another slot does not matter.

global HOTBAR_PATH := ["Backpack", "Backpack", "Hotbar"]
; Number keys 1 to 9 and 0, by scan code so any keyboard layout sends them.
global HOTBAR_SLOT_KEYS := ["sc002", "sc003", "sc004", "sc005", "sc006", "sc007", "sc008", "sc009", "sc00A", "sc00B"]
global HOTBAR_EQUIP_TIMEOUT_MS := 1500
global HOTBAR_EQUIP_ATTEMPTS := 10
; A horn or a totem is clicked only once it has been in hand this long, so the
; click is not lost to the game's equip time. A click not answered by the stack
; going down in HOTBAR_USE_CONFIRM_MS was refused.
global HOTBAR_USE_SETTLE_MS := 600
global HOTBAR_USE_CONFIRM_MS := 4000
global HOTBAR_USE_POLL_MS := 50
; Shovels whose name does not end in "Shovel", from the Shovels page of the
; official DIG wiki (dig.miraheze.org/wiki/Shovels).
global SHOVELS_NOT_NAMED_SHOVEL := ["Spore Spade", "Pizza Roller", "Rock Splitter", "Blossom Shear", "Gold Digger", "Beast Slayer"]

; [{ slot, name, count }] for every filled slot.
ReadHotbar() {
    hotbar := FindChildPath(FindPlayerGui(), HOTBAR_PATH)
    if (!hotbar)
        throw Error("Cannot find the hotbar. Roblox may have updated.")
    slots := []
    for child in ReadChildren(hotbar) {
        slot := ReadInstanceName(child)
        if (!IsInteger(slot) || slot < 1 || slot > HOTBAR_SLOT_KEYS.Length)
            continue
        name := ReadGuiText(FindChildPath(child, ["Main", "ItemName"]))
        if (name != "")
            slots.Push({ slot: Integer(slot), name: name, count: ReadStackCount(child) })
    }
    return slots
}

; The stack label reads "x21"; items that do not stack leave it empty.
ReadStackCount(slotButton) {
    text := ReadGuiText(FindChildPath(slotButton, ["Main", "Stack"]))
    return RegExMatch(text, "x(\d+)", &match) ? Integer(match[1]) : 1
}

; The slot holding the tool named toolName, or "" when it is not in the hotbar.
; An exact label wins over one that only ends with the name.
FindHotbarItem(hotbar, toolName) {
    for slot in hotbar {
        if (slot.name = toolName)
            return slot
    }
    for slot in hotbar {
        if (IsSlotOf(slot, toolName))
            return slot
    }
    return ""
}

; The label puts an enchant before the tool's own name ("Secret Hunter
; Voidcrest Shovel" holds the tool "Voidcrest Shovel").
IsSlotOf(slot, toolName) {
    if (toolName = "")
        return false
    return slot.name = toolName || SubStr(slot.name, -StrLen(toolName) - 1) = " " toolName
}

; The tool in the character's hand, or "" when it holds none.
ReadEquippedToolName() {
    character := GetCharacter()
    if (!character)
        throw Error("Cannot find your character.")
    tool := FindChildByClass(character, "Tool")
    return tool ? ReadInstanceName(tool) : ""
}

; Pressing the key of the item already in hand would put it away, so it is only
; pressed while another one is equipped. The game ignores the keys while a horn
; plays, so the press is repeated. True once the character holds it.
EquipHotbarItem(slot) {
    Loop HOTBAR_EQUIP_ATTEMPTS {
        if (IsSlotOf(slot, ReadEquippedToolName()))
            return true
        Send("{" HOTBAR_SLOT_KEYS[slot.slot] "}")
        if (WaitForHeld((name) => IsSlotOf(slot, name)))
            return true
    }
    return false
}

; True once isWanted(name of the tool in hand) holds, false on timeout.
WaitForHeld(isWanted) {
    deadline := QpcMs() + HOTBAR_EQUIP_TIMEOUT_MS
    while (QpcMs() < deadline) {
        if (isWanted(ReadEquippedToolName()))
            return true
        WaitUntilQpc(QpcMs() + DIG_TURN_POLL_MS)
    }
    return false
}

; The name the shovel is found by in the hotbar. When the character holds no
; shovel, the hotbar item named like one is taken out.
TakeShovelOut() {
    held := ReadEquippedToolName()
    if (IsShovelName(held))
        return held
    slot := FindHotbarShovel(ReadHotbar())
    if (!slot)
        throw Error("Put your shovel in the hotbar.")
    if (!EquipHotbarItem(slot))
        throw Error("Could not take the " slot.name " out of the hotbar.")
    return slot.name
}

FindHotbarShovel(hotbar) {
    for slot in hotbar {
        if (IsShovelName(slot.name))
            return slot
    }
    return ""
}

; A label may carry an enchant before the name, as in IsSlotOf.
IsShovelName(name) {
    if (RegExMatch(name, "i)(^| )Shovel$"))
        return true
    for shovel in SHOVELS_NOT_NAMED_SHOVEL {
        if (IsSlotOf({ name: name }, shovel))
            return true
    }
    return false
}

; Puts the tool in hand away and takes it out again.
ReequipHeldTool() {
    slot := FindHotbarItem(ReadHotbar(), ReadEquippedToolName())
    if (!slot)
        throw Error("Put your shovel in the hotbar, so the macro can take it out again.")
    Send("{" HOTBAR_SLOT_KEYS[slot.slot] "}")
    if (!WaitForHeld((name) => name = "") || !EquipHotbarItem(slot))
        throw Error("Could not take the " slot.name " out again.")
}

; Equips a horn or a totem, clicks once and puts the shovel back in hand. True
; when the click used one up.
UseHotbarItem(item, hotbar) {
    shovel := FindHotbarItem(hotbar, ReadEquippedToolName())
    if (!shovel)
        throw Error("Keep your shovel equipped and in the hotbar.")
    used := false
    try {
        if (EquipHotbarItem(item)) {
            WaitUntilQpc(QpcMs() + HOTBAR_USE_SETTLE_MS)
            ClickGame()
            used := WaitForStackUsed(item)
        }
    } finally {
        if (!EquipHotbarItem(shovel))
            throw Error("Could not equip the " shovel.name " again.")
    }
    return used
}

; The stack goes down by one, or the slot empties with the last one.
WaitForStackUsed(item) {
    deadline := QpcMs() + HOTBAR_USE_CONFIRM_MS
    while (QpcMs() < deadline) {
        left := FindHotbarItem(ReadHotbar(), item.name)
        if (!left || left.count < item.count)
            return true
        WaitUntilQpc(QpcMs() + HOTBAR_USE_POLL_MS)
    }
    return false
}
