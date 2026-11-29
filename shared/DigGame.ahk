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

; For the first ~100 ms after the minigame opens it shows template zones with the
; sweet spot off centre; real zones always share a centre.
global DIG_ZONE_CENTRE_TOLERANCE := 0.0005
global DIG_GUI_RESCAN_MS := 500
; Each entry of an instance's children list is 16 bytes, as Read.ahk reads it.
global DIG_CHILD_ENTRY_SIZE := 0x10

; The Dig ScreenGui is created when the minigame opens and destroyed when it
; closes, so its parts are looked up again whenever a new one appears.
ResolveDigParts(cached) {
    playerGui := FindPlayerGui()
    dig := playerGui ? FindDigGui(playerGui) : 0
    if (!dig || ReadClassName(dig) != "ScreenGui")
        return 0
    if (cached && cached.dig = dig)
        return cached

    holder := FindChildPath(dig, ["Safezone", "Holder"])
    health := FindChildPath(dig, ["Safezone", "Health"])
    return {
        dig: dig,
        playerBar: FindChildPath(holder, ["PlayerBar"]),
        hit: FindChildPath(holder, ["Area_Hit"]),
        strong: FindChildPath(holder, ["Area_Strong"]),
        strength: FindChildPath(holder, ["Strength"]),
        clock: FindChildPath(holder, ["Clock"]),
        clockGradient: FindChildPath(holder, ["Clock", "UIGradient"]),
        background: FindChildPath(holder, ["Background"]),
        heart: FindChildPath(health, ["img"]),
        healthBar: FindChildPath(health, ["Bar"]),
        depth: FindChildPath(dig, ["Safezone", "Progress", "Depth"]),
        cutscenes: FindChildPath(dig, ["Safezone", "Cutscenes"]),
        cutsceneCount: -1,
        rarityCutscenes: []
    }
}

; Reading the name of every PlayerGui child took 2 to 3 ms on one PC, every tick.
; The children are only named again when their number changes, the Dig found
; last time has been destroyed (it has no parent), or DIG_GUI_RESCAN_MS passed.
FindDigGui(playerGui) {
    static last := { playerGui: 0, count: -1, dig: 0, at: 0 }
    count := ReadChildCount(playerGui)
    if (playerGui = last.playerGui && count = last.count && A_TickCount - last.at < DIG_GUI_RESCAN_MS
        && (!last.dig || ReadParent(last.dig) = playerGui))
        return last.dig
    last.dig := FindChildByName(playerGui, "Dig")
    last.playerGui := playerGui
    last.count := count
    last.at := A_TickCount
    return last.dig
}

; From the bounds of the children list, without reading any child.
ReadChildCount(instanceAddr) {
    global OFFSETS

    listPtr := ReadPointer(instanceAddr + (OFFSETS["Children"] + 0))
    if (!listPtr)
        return 0
    return (ReadPointer(listPtr + 8) - ReadPointer(listPtr)) // DIG_CHILD_ENTRY_SIZE
}

; A rare dig plays its rarity's cutscene from the moment the minigame opens,
; before any click: Safezone/Cutscenes/Rarity_<name> turns visible (seen on a
; Prismatic at depth 100%). Cutscenes is missing from some minigames, so it is
; looked up again until it shows up.
global DIG_CUTSCENE_RARITIES := ["Primordial", "Prismatic", "Divine", "Secret"]

; The rarity whose cutscene is showing, or "".
ReadDigRarity(parts) {
    for cutscene in RarityCutscenes(parts) {
        if (ReadGuiVisible(cutscene.frame) = 1)
            return cutscene.rarity
    }
    return ""
}

; Naming every Cutscenes child once per rarity cost hundreds of memory reads a
; tick, so the frames are named again only when the number of children changes.
RarityCutscenes(parts) {
    if (!parts.cutscenes)
        parts.cutscenes := FindChildPath(parts.dig, ["Safezone", "Cutscenes"])
    if (!parts.cutscenes)
        return []
    count := ReadChildCount(parts.cutscenes)
    if (count != parts.cutsceneCount) {
        parts.rarityCutscenes := FindRarityCutscenes(parts.cutscenes)
        parts.cutsceneCount := count
    }
    return parts.rarityCutscenes
}

; [{ rarity, frame }] in the order of DIG_CUTSCENE_RARITIES.
FindRarityCutscenes(cutscenes) {
    named := Map()
    named.CaseSense := "Off"
    for child in ReadChildren(cutscenes)
        named[ReadInstanceName(child)] := child
    found := []
    for rarity in DIG_CUTSCENE_RARITIES {
        if (named.Has("Rarity_" rarity))
            found.Push({ rarity: rarity, frame: named["Rarity_" rarity] })
    }
    return found
}

; X.Scale of a UDim2 property: the share of the parent's width.
ReadScaleX(addr, offsetKey) {
    global OFFSETS

    if (!addr || !OFFSETS.Has(offsetKey))
        return ""
    return Round(ReadFloat(addr + (OFFSETS[offsetKey] + 0)), 4)
}

; Positions are the centre of each part as a share of the Holder's width, which
; makes them independent of resolution and window size.
ReadDigState(parts) {
    return {
        at: QpcMs(),
        bar: ReadScaleX(parts.playerBar, "FramePositionX"),
        hitX: ReadScaleX(parts.hit, "FramePositionX"),
        hitW: ReadScaleX(parts.hit, "FrameSizeX"),
        strongX: ReadScaleX(parts.strong, "FramePositionX"),
        strongW: ReadScaleX(parts.strong, "FrameSizeX"),
        health: ReadScaleX(parts.healthBar, "FrameSizeX"),
        depth: ParseDepthPercent(parts.depth ? ReadGuiText(parts.depth) : "")
    }
}

; 1 or 0, or "" when the part or the offset is missing.
ReadGuiVisible(addr) {
    global OFFSETS

    if (!addr || !OFFSETS.Has("FrameVisible"))
        return ""
    return ReadByte(addr + (OFFSETS["FrameVisible"] + 0)) ? 1 : 0
}

; "52%" -> 52, or "" when the label is missing or unreadable.
ParseDepthPercent(text) {
    return RegExMatch(text, "^\s*(\d+)\s*%", &match) ? Integer(match[1]) : ""
}

; Every value a decision needs read as a number in a sane range. False after a
; Roblox update moves the offsets, which must stop the macro, not drive clicks.
IsDigStateReadable(state) {
    for value in [state.bar, state.hitX, state.hitW, state.strongX, state.strongW, state.health] {
        if (!IsNumber(value) || value < -0.5 || value > 1.5)
            return false
    }
    return true
}

AreDigZonesReady(state) {
    return state.strongW > 0 && state.hitW > 0
        && Abs(state.strongX - state.hitX) <= DIG_ZONE_CENTRE_TOLERANCE
}
