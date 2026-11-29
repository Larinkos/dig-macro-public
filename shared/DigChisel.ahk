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

; Charm Chisel: rerolls the chosen charm until it meets the player's targets,
; within a spending limit.

global CHISEL_CONFIRM_TIMEOUT_MS := 1500
global CHISEL_PAID_TIMEOUT_MS := 4000
; After the money drops the card is redrawn with the new roll; a roll identical
; to the last one never shows a change, so the wait ends here.
global CHISEL_REDRAW_TIMEOUT_MS := 2000
; How long the chosen card may be missing from the list while it is rebuilt.
global CHISEL_CARD_TIMEOUT_MS := 3000
global CHISEL_POLL_MS := 50
; Left between a result and the next click on the pencil, which the game ignores
; while it is still redrawing the card.
global CHISEL_SETTLE_MS := 400
global CHISEL_DEFAULT_BUDGET := 100000
global CHISEL_LOG_HEADER := "time,count,price,money,redraw_ms,id_changed,pips"

global g_ChiselBudget := CHISEL_DEFAULT_BUDGET
; The chosen charm as last read, with its targets and possibilities.
global g_Charm := ""
global ChiselRun := ""
global g_CharmPicking := false

; Pick: the next click on the game picks the card under it instead of reaching
; the game.
StartCharmPick() {
    global g_CharmPicking

    if (ChiselRun || !AttachOrExplain())
        return
    if (!IsCharmListOpen(FindCharmList())) {
        ShowDigProblem("Open the backpack on the Charms tab.")
        return
    }
    g_CharmPicking := true
    ShowDigStatus("Click the Charm's card in the game. Esc cancels.")
}

CancelCharmPick() {
    global g_CharmPicking

    g_CharmPicking := false
    ShowDigStatus("Selection cancelled.")
}

PickCharmAtCursor() {
    global g_CharmPicking, g_Charm

    g_CharmPicking := false
    view := ReadCameraView()
    if (!view) {
        ShowDigProblem("Cannot read the Roblox window.")
        return
    }
    CoordMode("Mouse", "Screen")
    MouseGetPos(&mouseX, &mouseY)
    card := FindCardAt(FindCharmList(), ScreenToGui(view, mouseX, mouseY))
    charm := card ? ReadCharm(card) : ""
    if (!charm) {
        ShowDigProblem("There is no Charm there. Press Pick and click its card.")
        return
    }
    charm.targets := NewCharmTargets()
    charm.possible := CharmPossibilities(charm)
    g_Charm := charm
    if (!charm.chiselable)
        ShowDigProblem(charm.name " cannot be chiseled.")
    else
        ShowDigStatus("Choose how many pips and which rank you want, then press Start.")
    ShowCharmInWindow()
}

; The chosen charm read again from its card; idsBefore, when given, lets a card
; that came back under a new id be found.
ReadChosenCharm(idsBefore := "") {
    global g_Charm

    list := FindCharmList()
    if (!IsCharmListOpen(list))
        throw Error("Open the backpack on the Charms tab.")
    deadline := A_TickCount + CHISEL_CARD_TIMEOUT_MS
    while (!(charm := ReadChosenCard(list, idsBefore))) {
        if (A_TickCount > deadline)
            throw Error("Cannot find " g_Charm.name " in the Charms list.")
        Sleep(CHISEL_POLL_MS)
    }
    charm.targets := g_Charm.targets
    charm.possible := g_Charm.possible
    charm.list := list
    g_Charm := charm
    return charm
}

; The card is rebuilt after a chisel and can be found before its contents are
; back, so a card without them counts as not found yet.
ReadChosenCard(list, idsBefore) {
    card := FindChosenCard(list, g_Charm, idsBefore)
    return card ? ReadCharm(card) : ""
}

; The run goes on its own thread: one started inside the F1 or Start thread
; would keep that thread busy, and the next press would never get through to
; stop it.
ToggleChisel() {
    if (!ChiselRun) {
        SetTimer(StartChisel, -1)
        return
    }
    ChiselRun.stop := true
    ShowDigStatus("Stopping after this Chisel...")
}

StartChisel() {
    global ChiselRun

    if (ChiselRun || DigRun || !AttachOrExplain())
        return
    if (!g_Charm) {
        ShowDigProblem("Pick a Charm first.")
        return
    }
    if (!HasAnyTarget(g_Charm.targets)) {
        ShowDigProblem("Choose a minimum number of pips or a rank for a stat.")
        return
    }
    ChiselRun := { stop: false, count: 0, spent: 0, logPath: CreateChiselLog() }
    try {
        message := RunChisel()
    } catch as err {
        EndChiselRun()
        ShowDigProblem("Stopped: " err.Message)
        return
    }
    EndChiselRun()
    ShowDigStatus(message)
}

HasAnyTarget(targets) {
    if (targets.minPips)
        return true
    for key, target in targets.stats {
        if (target.rank)
            return true
    }
    return false
}

; Rerolls until the targets are met or the player stops it, and says which.
RunChisel() {
    charm := ReadChosenCharm()
    while (!ChiselRun.stop) {
        ShowCharmInWindow()
        if (MeetsTargets(charm, charm.targets))
            return "Target reached: " DescribePips(charm)
        if (!charm.chiselable)
            throw Error(charm.name " cannot be chiseled.")
        charm := ChiselOnce(charm)
        Sleep(CHISEL_SETTLE_MS)
    }
    return "Stopped."
}

; The counters of the last run stay on screen.
EndChiselRun() {
    global ChiselRun

    RefreshDigWindow()
    ChiselRun := ""
}

; Pencil, read the price off Yes, then Yes. Returns the charm with its new roll.
ChiselOnce(charm) {
    confirm := OpenChiselConfirmation(charm)
    price := ParseMoney(ReadGuiText(FindChildPath(confirm, ["Yes", "TextLabel"])))
    money := ReadMoney()
    refusal := ChiselRefusal(price, money)
    if (refusal) {
        ClickGuiRect(ReadGuiRect(FindChildByName(confirm, "No")))
        throw Error(refusal)
    }
    idsBefore := CardIds(charm.list)
    ShowDigStatus(Format("Chisel {} ($ {})...", ChiselRun.count + 1, FormatMoney(price)))
    ClickGuiRect(ReadGuiRect(FindChildByName(confirm, "Yes")))
    WaitForPayment(charm, money)
    ChiselRun.count += 1
    ChiselRun.spent += price
    return ReadNewRoll(charm, idsBefore, { price: price, money: money })
}

OpenChiselConfirmation(charm) {
    button := ReadGuiRect(FindChildByName(charm.main, "Chisel"))
    if (!IsRectInside(button, ReadGuiRect(charm.list)))
        throw Error("Scroll the list until " charm.name " is fully visible.")
    ClickGuiRect(button)
    confirm := FindChildByName(charm.main, "ChiselConfirmation")
    deadline := A_TickCount + CHISEL_CONFIRM_TIMEOUT_MS
    while (A_TickCount < deadline) {
        if (ReadGuiVisible(confirm) = 1)
            return confirm
        Sleep(CHISEL_POLL_MS)
    }
    throw Error("The Chisel confirmation did not appear. Turn off Shift Lock and keep Roblox in front.")
}

; Why this chisel must not be paid, or "".
ChiselRefusal(price, money) {
    if (price = "")
        return "Could not read the Chisel price."
    if (money != "" && money < price)
        return "Not enough money for another Chisel ($ " FormatMoney(price) ")."
    if (ChiselRun.spent + price > g_ChiselBudget)
        return "Spending limit reached ($ " FormatMoney(g_ChiselBudget) ")."
    return ""
}

; The money dropping is the sign the chisel went through; when the money label
; cannot be read, the card changing is taken instead.
WaitForPayment(charm, money) {
    before := CharmFingerprint(charm)
    deadline := A_TickCount + CHISEL_PAID_TIMEOUT_MS
    while (A_TickCount < deadline) {
        Sleep(CHISEL_POLL_MS)
        now := ReadMoney()
        if (money != "" && now != "" && now < money)
            return
        if (money = "" && CardFingerprint(charm.list, charm.id) != before)
            return
    }
    throw Error("The Chisel did not go through.")
}

; Waits for the card to show the new roll, read the same twice in a row so a
; card caught halfway through its rebuild is not judged, and logs it.
ReadNewRoll(charm, idsBefore, payment) {
    before := CharmFingerprint(charm)
    previous := ""
    started := A_TickCount
    Loop {
        rolled := ReadChosenCharm(idsBefore)
        fingerprint := CharmFingerprint(rolled)
        if ((fingerprint != before && fingerprint = previous) || A_TickCount - started > CHISEL_REDRAW_TIMEOUT_MS)
            break
        previous := fingerprint
        Sleep(CHISEL_POLL_MS)
    }
    LogChisel(payment, A_TickCount - started, rolled.id != charm.id, rolled)
    return rolled
}

; Changes when the card is rebuilt (new pip frames) or any pip changes.
CharmFingerprint(charm) {
    text := charm.id "|"
    for pip in charm.pips
        text .= pip.frame ":" pip.stat pip.rank pip.value "|"
    return text
}

CardFingerprint(list, id) {
    card := FindChildByName(list, id)
    charm := card ? ReadCharm(card) : ""
    return charm ? CharmFingerprint(charm) : ""
}

; The money in the top bar ("$ 12,242,645"), or "" when it cannot be read.
ReadMoney() {
    return ParseMoney(ReadGuiText(FindChildPath(FindPlayerGui(), ["HUD", "Frame", "TopFrame", "Currency"])))
}

; The amount in "$ 12,242,645" or "Yes ($ 2350)", or "" for anything else, such
; as an abbreviated "1.2M".
ParseMoney(text) {
    if (!RegExMatch(text, "\$\s*([\d,]+)\)?\s*$", &match))
        return ""
    return Integer(StrReplace(match[1], ","))
}

FormatMoney(amount) {
    return RegExReplace(amount, "\B(?=(\d{3})+$)", ",")
}

CreateChiselLog() {
    DirCreate(DIG_LOG_DIR)
    path := DIG_LOG_DIR "\chisel-" FormatTime(, "yyyyMMdd-HHmmss") ".csv"
    FileAppend(CHISEL_LOG_HEADER "`n", path, "UTF-8")
    return path
}

LogChisel(payment, redrawMs, idChanged, charm) {
    line := Format("{},{},{},{},{},{},`"{}`"`n", FormatTime(, "HH:mm:ss"), ChiselRun.count, payment.price, payment.money
        , redrawMs, idChanged ? 1 : 0, DescribePips(charm))
    FileAppend(line, ChiselRun.logPath, "UTF-8")
}
