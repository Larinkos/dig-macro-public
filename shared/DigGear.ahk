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

; Gear swap: while the chosen weather or event is active, the Equipment Bag
; (opened from the hotbar) equips the chosen shovel and charm loadout; when it
; ends, the gear worn before goes back on. The shovel cards and the loadout title
; can be read with the bag closed. The bag misbehaves while the inventory (G) is
; open, so that is closed first. The gear worn before is saved with the
; settings, so a stop or a crash in between still puts it back.

global GEAR_BAG_NAME := "Equipment Bag"
global GEAR_BAG_PATH := ["HUD", "Frame", "Equipment"]
; The game has five charm loadouts.
global GEAR_LOADOUT_CHOICES := 5
; Each Right arrow click shows the next loadout, so the one asked for is missing
; once the first comes round again; this caps the clicks if it never does.
global GEAR_MAX_LOADOUT_STEPS := 20
global GEAR_TOGGLE_MS := 3000
global GEAR_STEP_MS := 2000
global GEAR_HOTBAR_MS := 3000
global GEAR_POLL_MS := 50
; The shovel list scrolls sideways. Which wheel moves it is found out with the
; first tick: the vertical wheel, or the horizontal one if that does nothing.
global GEAR_SCROLL_KEYS := [["WheelDown", "WheelUp"], ["WheelRight", "WheelLeft"]]
global GEAR_SCROLL_MOVED_MS := 500
global GEAR_SCROLL_SETTLE_MS := 1000
; 44 shovels are about 7,200 GUI pixels of list.
global GEAR_MAX_SCROLLS := 150
; A wheel tick can move the list further than the cards are wide, so a card is
; clicked once this much of its Equip button (144 GUI pixels wide) shows.
global GEAR_MIN_BUTTON_SHOWN := 40
global GEAR_SETTINGS_TEXT := "Gear swap: while this is active, wears this gear from the " GEAR_BAG_NAME " in the hotbar, then puts yours back. An empty shovel keeps yours."
global GEAR_FORGET_BUTTON_WIDTH := 70

; The weather or event (a name from WORLD_CONDITIONS) the gear is for, or "".
global g_GearWhile := ""
; The shovel and loadout to wear then; "" and 0 keep what is worn.
global g_GearShovel := ""
global g_GearLoadout := 0
; { shovel, loadout } worn before the swap, or "" when no swap is on.
global g_GearBefore := ""

; Between digs only, with the shovel in hand.
GearSwapIfDue() {
    if (g_GearWhile = "" && !g_GearBefore)
        return
    active := g_GearWhile != "" && IsWorldConditionActive(ReadWorldRules(), g_GearWhile)
    if (active && (g_GearShovel != "" || g_GearLoadout))
        PutOnEventGear()
    else if (!active && g_GearBefore)
        PutBackGear()
}

; Checked on every break of the event, so a swap that stopped halfway is
; finished on the next run.
PutOnEventGear() {
    global g_GearBefore

    bag := FindEquipmentBag()
    if (!g_GearBefore) {
        g_GearBefore := { shovel: ReadEquippedShovel(bag), loadout: ReadLoadoutNumber(bag) }
        SaveDigSettings()
        LogDigEvent("gear_on", "", [g_GearWhile, g_GearBefore.shovel, g_GearBefore.loadout])
    }
    WearGear(bag, { shovel: g_GearShovel, loadout: g_GearLoadout }, "Equipping the gear for " g_GearWhile "...")
}

PutBackGear() {
    global g_GearBefore

    LogDigEvent("gear_off", "", [g_GearBefore.shovel, g_GearBefore.loadout])
    WearGear(FindEquipmentBag(), g_GearBefore, "Putting the gear back on...")
    g_GearBefore := ""
    SaveDigSettings()
}

; Shift Lock is switched off for the clicks and checked back on after, as for
; Auto Sell.
WearGear(bag, gear, status) {
    if (IsGearWorn(bag, gear))
        return
    ShowDigStatus(status)
    bagSlot := FindHotbarItem(ReadHotbar(), GEAR_BAG_NAME)
    if (!bagSlot)
        throw Error("Put the " GEAR_BAG_NAME " in the hotbar.")
    if (gear.shovel != "" && !FindShovelCard(bag, gear.shovel))
        throw Error("There is no " gear.shovel " in the " GEAR_BAG_NAME ".")
    parts := ResolveInventoryParts()
    if (parts && !SetInventoryOpen(parts, false))
        throw Error("The inventory did not close on G.")
    LogGearStep("gear_start")
    Send("{LShift}")
    WaitUntilQpc(QpcMs() + DIG_TURN_SETTLE_MS)
    OpenEquipmentBag(bag, bagSlot)
    LogGearStep("gear_open")
    if (gear.shovel != "")
        EquipShovelCard(bag, gear.shovel)
    if (gear.loadout)
        ChooseLoadout(bag, gear.loadout)
    CloseBagWithShovel(bag, ReadEquippedShovel(bag))
    LogGearStep("gear_closed")
    EnsureShiftLock()
    LogGearStep("gear_done")
}

; Each step logs the camera's pitch first, to trace what tilts the camera.
LogGearStep(event, values := []) {
    LogDigEvent(event, "", [Round(ReadCameraPitch(), 1), values*])
}

IsGearWorn(bag, gear) {
    if (gear.shovel != "" && gear.shovel != ReadEquippedShovel(bag))
        return false
    return !gear.loadout || gear.loadout = ReadLoadoutNumber(bag)
}

FindEquipmentBag() {
    bag := FindChildPath(FindPlayerGui(), GEAR_BAG_PATH)
    if (!bag)
        throw Error("Cannot find the " GEAR_BAG_NAME " window. Roblox may have updated.")
    return bag
}

ShovelList(bag) {
    list := FindChildPath(bag, ["Shovels", "Shovels"])
    if (!list)
        throw Error("Cannot find the shovels in the " GEAR_BAG_NAME ". Roblox may have updated.")
    return list
}

; The shovel cards are named after their shovel.
FindShovelCard(bag, name) {
    return FindChildByName(ShovelList(bag), name)
}

ShovelCards(bag) {
    list := ShovelList(bag)
    cards := []
    for child in ReadChildren(list) {
        if (ReadClassName(child) = "Frame")
            cards.Push(child)
    }
    return cards
}

ShovelCardLabel(card) {
    return ReadGuiText(FindChildPath(card, ["Main", "EquipButton", "TextLabel"]))
}

ReadEquippedShovel(bag) {
    for card in ShovelCards(bag) {
        if (ShovelCardLabel(card) = "Equipped")
            return ReadInstanceName(card)
    }
    throw Error("Cannot tell which shovel is equipped.")
}

; The number in the "Loadout 5" title.
ReadLoadoutNumber(bag) {
    title := ReadGuiText(FindChildPath(bag, ["Charms", "Equipped", "LoadoutTop", "Title"]))
    if (!RegExMatch(title, "(\d+)", &match))
        throw Error("Cannot read the charm loadout.")
    return Integer(match[1])
}

OpenEquipmentBag(bag, bagSlot) {
    if (ReadGuiVisible(bag) = 1)
        return
    Send("{" HOTBAR_SLOT_KEYS[bagSlot.slot] "}")
    if (!WaitUntilTrue(() => ReadGuiVisible(bag) = 1, GEAR_TOGGLE_MS))
        throw Error("The " GEAR_BAG_NAME " did not open.")
}

; The tab ("Shovels" or "Charms") once it shows.
ShowBagTab(bag, name) {
    tab := FindChildByName(bag, name)
    if (ReadGuiVisible(tab) = 1)
        return tab
    rect := WaitForSteadyRect(FindChildPath(bag, ["Categories", name]))
    if (!rect)
        throw Error("Cannot find the " name " tab of the " GEAR_BAG_NAME ".")
    ClickGuiRect(rect)
    if (!WaitUntilTrue(() => ReadGuiVisible(tab) = 1, GEAR_STEP_MS))
        throw Error("The " name " tab of the " GEAR_BAG_NAME " did not open.")
    return tab
}

; The list shows about three cards at a time.
EquipShovelCard(bag, name) {
    list := FindChildByName(ShowBagTab(bag, "Shovels"), "Shovels")
    card := FindShovelCard(bag, name)
    if (ShovelCardLabel(card) = "Equipped")
        return
    ClickGuiRect(ScrollCardIntoView(list, card, name))
    equipped := WaitUntilTrue(() => ShovelCardLabel(card) = "Equipped", GEAR_STEP_MS)
    LogGearStep("gear_shovel", [name, equipped ? 1 : 0])
    if (!equipped)
        throw Error("The " name " did not equip.")
}

; The part of the card's Equip button inside the list, or 0 when too little of it
; shows. The button keeps a stale position while its card is out of view, so
; its place across is worked out from the card, which is always up to date.
ShownEquipButton(list, card) {
    listRect := ReadGuiRect(list)
    cardRect := ReadGuiRect(card)
    button := ReadGuiRect(FindChildPath(card, ["Main", "EquipButton"]))
    if (!listRect || !cardRect || !button)
        throw Error("Cannot read the shovel cards in the " GEAR_BAG_NAME ".")
    buttonX := cardRect.x + (cardRect.w - button.w) / 2
    left := Max(buttonX, listRect.x)
    right := Min(buttonX + button.w, listRect.x + listRect.w)
    if (right - left < GEAR_MIN_BUTTON_SHOWN)
        return 0
    return { x: left, y: button.y, w: right - left, h: button.h }
}

; Turns the wheel over the list until enough of the card's Equip button shows,
; and returns that part of it.
ScrollCardIntoView(list, card, name) {
    HoverGuiRect(ReadGuiRect(list))
    keys := 1
    Loop GEAR_MAX_SCROLLS {
        shown := ShownEquipButton(list, card)
        if (shown)
            return shown
        if (ScrollTowardCard(list, card, GEAR_SCROLL_KEYS[keys]))
            continue
        if (keys = GEAR_SCROLL_KEYS.Length)
            throw Error("The shovel list in the " GEAR_BAG_NAME " does not scroll.")
        keys += 1
    }
    throw Error("Cannot bring the " name " into view in the " GEAR_BAG_NAME ".")
}

; One tick toward the card, then a wait for the list to stop gliding, so the
; next tick is chosen from where it came to rest. True when the list moved.
ScrollTowardCard(list, card, keys) {
    listRect := ReadGuiRect(list)
    before := ReadGuiRect(card)
    towardEnd := before.x + before.w / 2 > listRect.x + listRect.w / 2
    Send("{" (towardEnd ? keys[1] : keys[2]) "}")
    if (!WaitUntilTrue(() => Abs(ReadGuiRect(card).x - before.x) > 1, GEAR_SCROLL_MOVED_MS))
        return false
    LogGearStep("gear_scroll", [Round(before.x), Round(WaitForCardAtRest(card))])
    return true
}

; The card's x once two reads in a row agree.
WaitForCardAtRest(card) {
    deadline := QpcMs() + GEAR_SCROLL_SETTLE_MS
    previous := ReadGuiRect(card).x
    while (QpcMs() < deadline) {
        WaitUntilQpc(QpcMs() + GEAR_POLL_MS)
        now := ReadGuiRect(card).x
        if (Abs(now - previous) < 0.5)
            return now
        previous := now
    }
    return previous
}

ChooseLoadout(bag, number) {
    top := FindChildPath(ShowBagTab(bag, "Charms"), ["Equipped", "LoadoutTop"])
    first := ReadLoadoutNumber(bag)
    Loop GEAR_MAX_LOADOUT_STEPS {
        shown := ReadLoadoutNumber(bag)
        if (shown = number) {
            LogGearStep("gear_loadout", [number])
            return
        }
        if (A_Index > 1 && shown = first)
            break
        ClickGuiRect(ReadGuiRect(FindChildByName(top, "Right")))
        if (!WaitUntilTrue(() => ReadLoadoutNumber(bag) != shown, GEAR_STEP_MS))
            throw Error("The charm loadout did not change.")
    }
    throw Error("There is no charm Loadout " number ".")
}

; Taking another item out of the hotbar closes the bag. A shovel that was not in
; the hotbar goes to slot 1 once equipped.
CloseBagWithShovel(bag, shovelName) {
    global DigRun

    if (!WaitUntilTrue(() => FindHotbarItem(ReadHotbar(), shovelName) != "", GEAR_HOTBAR_MS))
        throw Error("The " shovelName " did not show up in the hotbar.")
    slot := FindHotbarItem(ReadHotbar(), shovelName)
    if (ReadGuiVisible(bag) = 1)
        Send("{" HOTBAR_SLOT_KEYS[slot.slot] "}")
    if (!WaitUntilTrue(() => ReadGuiVisible(bag) != 1, GEAR_TOGGLE_MS))
        throw Error("The " GEAR_BAG_NAME " did not close.")
    if (!EquipHotbarItem(slot))
        throw Error("Could not take the " slot.name " out of the hotbar.")
    DigRun.shovel := slot.name
}

WaitUntilTrue(isDone, timeoutMs) {
    deadline := QpcMs() + timeoutMs
    while (QpcMs() < deadline) {
        if (isDone())
            return true
        WaitUntilQpc(QpcMs() + GEAR_POLL_MS)
    }
    return false
}

AddGearSettings(dialog) {
    dialog.AddText("xs y+16 w" DIG_SETTINGS_TEXT_WIDTH, GEAR_SETTINGS_TEXT)
    labels := ["Off"]
    chosen := 1
    for condition in WORLD_CONDITIONS {
        labels.Push(condition.label)
        if (condition.name = g_GearWhile)
            chosen := A_Index + 1
    }
    dialog.AddText("xp y+12 w" DIG_SETTINGS_LABEL_WIDTH " Section", "While:")
    gearWhile := dialog.AddDropDownList("x+6 yp-3 w" DIG_SETTINGS_FIELD_WIDTH " Choose" chosen, labels)
    gearWhile.OnEvent("Change", (control, *) => OnGearWhileChanged(control))
    dialog.AddText("xs y+12 w" DIG_SETTINGS_LABEL_WIDTH, "Shovel:")
    shovel := dialog.AddComboBox("x+6 yp-3 w" DIG_SETTINGS_FIELD_WIDTH, ShovelNamesToOffer())
    shovel.Text := g_GearShovel
    shovel.OnEvent("Change", (control, *) => OnGearShovelChanged(control))
    dialog.AddText("xs y+12 w" DIG_SETTINGS_LABEL_WIDTH, "Charm loadout:")
    loadout := dialog.AddDropDownList("x+6 yp-3 w" DIG_SETTINGS_FIELD_WIDTH " Choose" (g_GearLoadout + 1), LoadoutChoices())
    loadout.OnEvent("Change", (control, *) => OnGearLoadoutChanged(control))
    AddGearBeforeRow(dialog)
}

; The gear to put back when the swap ends, and a button to forget it, so gear
; saved by an earlier swap is not put back over what is worn now.
AddGearBeforeRow(dialog) {
    dialog.AddText("xs y+12 w" DIG_SETTINGS_LABEL_WIDTH, "Puts back:")
    saved := dialog.AddText("x+6 yp w" (DIG_SETTINGS_FIELD_WIDTH - GEAR_FORGET_BUTTON_WIDTH - 6), DescribeGearBefore())
    forget := dialog.AddButton("x+6 yp-4 w" GEAR_FORGET_BUTTON_WIDTH, "Forget")
    forget.Enabled := g_GearBefore != ""
    forget.OnEvent("Click", (*) => ForgetGearBefore(saved, forget))
}

DescribeGearBefore() {
    if (!g_GearBefore)
        return "Nothing"
    return g_GearBefore.shovel ", Loadout " g_GearBefore.loadout
}

ForgetGearBefore(saved, forget) {
    global g_GearBefore

    g_GearBefore := ""
    SaveDigSettings()
    saved.Text := DescribeGearBefore()
    forget.Enabled := false
}

LoadoutChoices() {
    labels := ["Keep"]
    Loop GEAR_LOADOUT_CHOICES
        labels.Push("Loadout " A_Index)
    return labels
}

; Read between digs, so these can change while digging.
OnGearWhileChanged(control) {
    global g_GearWhile

    g_GearWhile := (control.Value > 1) ? WORLD_CONDITIONS[control.Value - 1].name : ""
    SaveDigSettings()
}

OnGearShovelChanged(control) {
    global g_GearShovel

    g_GearShovel := Trim(control.Text)
    SaveDigSettings()
}

OnGearLoadoutChanged(control) {
    global g_GearLoadout

    g_GearLoadout := control.Value - 1
    SaveDigSettings()
}

ShovelNamesToOffer() {
    offered := OwnedShovelNames()
    if (g_GearShovel != "" && !HasName(offered, g_GearShovel))
        offered.InsertAt(1, g_GearShovel)
    return offered
}

; The shovels in the Equipment Bag when Roblox can be read.
OwnedShovelNames() {
    names := []
    try {
        AttachForDig()
        cards := ShovelCards(FindEquipmentBag())
    } catch {
        return names
    }
    for card in cards
        names.Push(ReadInstanceName(card))
    return names
}

LoadGearSettings(saved) {
    global g_GearWhile, g_GearShovel, g_GearLoadout, g_GearBefore

    if (saved.HasOwnProp("gearWhile") && IsKnownCondition(saved.gearWhile))
        g_GearWhile := saved.gearWhile
    if (saved.HasOwnProp("gearShovel"))
        g_GearShovel := Trim(String(saved.gearShovel))
    if (saved.HasOwnProp("gearLoadout") && IsInteger(saved.gearLoadout) && saved.gearLoadout >= 0 && saved.gearLoadout <= GEAR_LOADOUT_CHOICES)
        g_GearLoadout := Integer(saved.gearLoadout)
    if (saved.HasOwnProp("gearBefore"))
        g_GearBefore := ReadSavedGear(saved.gearBefore)
}

; The gear a saved setting holds, or "".
ReadSavedGear(saved) {
    if (!IsObject(saved) || !saved.HasOwnProp("shovel") || !saved.HasOwnProp("loadout"))
        return ""
    if (saved.shovel = "" || !IsInteger(saved.loadout) || saved.loadout < 1)
        return ""
    return { shovel: String(saved.shovel), loadout: Integer(saved.loadout) }
}
