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

; The Chisel mode of the macro window: the chosen charm and its current roll,
; the fewest pips wanted, one row per stat the charm can roll with how many of
; its pips must reach which rank, and the spending limit.

; A charm in the wiki has at most 4 pip slots.
global CHISEL_MAX_STAT_ROWS := 4
global CHISEL_ROWS_TOP := 172
global CHISEL_ROLL_HEIGHT := 34
global CHISEL_ROW_HEIGHT := 26
global CHISEL_TALENT_HEIGHT := 22
global CHISEL_BOTTOM_MARGIN := 33
; Index 1 is no target; index n + 1 is CHARM_RANKS[n] or better, so index 2
; (F, the lowest rank) only asks for the stat to be there.
global CHISEL_TARGET_CHOICES := ["No target", "Any rank", "D or better", "C or better", "B or better", "A or better", "S or better", "SS"]

AddChiselControls(window) {
    controls := {}
    controls.stats := window.AddText("x10 y108 w270 h16 cGray Hidden", FormatChiselStats({ count: 0, spent: 0 }))
    controls.charm := window.AddText("x10 y144 w206 h16 Hidden", "")
    controls.pick := window.AddButton("x222 y140 w58 h24 Hidden", "Pick")
    controls.pick.OnEvent("Click", (*) => StartCharmPick())
    controls.roll := window.AddText("x10 y" CHISEL_ROWS_TOP " w270 h30 Hidden", "")
    controls.pipCount := AddChiselRow(window)
    controls.pipCount.target.OnEvent("Change", (control, *) => OnPipCountTargetChanged(control))
    controls.rows := []
    Loop CHISEL_MAX_STAT_ROWS
        controls.rows.Push(AddStatRow(window, A_Index))
    controls.talents := window.AddText("x10 w270 h16 cGray Hidden", "")
    controls.budgetLabel := window.AddText("x10 w120 h16 Hidden", "Spending limit ($):")
    controls.budget := window.AddEdit("x134 w146 h23 Number Hidden")
    controls.budget.OnEvent("Change", (*) => OnChiselBudgetChanged())
    return controls
}

AddChiselRow(window) {
    return {
        label: window.AddText("x10 w100 h16 Hidden", ""),
        target: window.AddDropDownList("x168 w112 Hidden")
    }
}

AddStatRow(window, index) {
    row := AddChiselRow(window)
    row.target.Add(CHISEL_TARGET_CHOICES)
    row.target.OnEvent("Change", OnStatTargetChanged.Bind(index))
    row.count := window.AddDropDownList("x112 w52 Hidden")
    row.count.OnEvent("Change", OnStatCountChanged.Bind(index))
    return row
}

FormatChiselStats(run) {
    return Format("Chisels {}  ·  Spent $ {}", run.count, FormatMoney(run.spent))
}

; Lays the panel out for the chosen charm, or hides it outside Chisel mode.
ShowCharmInWindow() {
    if (!g_DigWindow)
        return
    controls := g_DigWindow.controls.chisel
    visible := g_DigWindow.mode = DIG_MODE_CHISEL
    for control in [controls.stats, controls.charm, controls.pick, controls.budgetLabel, controls.budget]
        control.Visible := visible
    charm := visible ? g_Charm : ""
    controls.roll.Visible := charm != ""
    PlaceChiselRows(controls, charm)
    if (!visible) {
        controls.talents.Visible := false
        return
    }
    SetShownText(controls.charm, charm ? charm.name " (" charm.rarity ")" : "Charm: none")
    if (charm)
        LabelChiselRows(controls, charm)
    ApplyChosenTargets(controls)
    rowsBottom := charm ? ChiselRowY(charm.possible.stats.Length + 2) : CHISEL_ROWS_TOP
    SetWindowHeight(LayOutChiselBottom(controls, rowsBottom))
}

; The pip count row, then one row per possible stat; how many pips of a stat is
; asked only where the charm can roll more than one of them.
PlaceChiselRows(controls, charm) {
    stats := charm ? charm.possible.stats : []
    PlaceChiselRow(controls.pipCount, 1, charm != "")
    for row in controls.rows {
        shown := A_Index <= stats.Length
        PlaceChiselRow(row, A_Index + 1, shown)
        row.count.Move(, ChiselRowY(A_Index + 1))
        row.count.Visible := shown && stats[A_Index].maxCount > 1
    }
}

PlaceChiselRow(row, index, visible) {
    y := ChiselRowY(index)
    row.label.Move(, y + 4)
    row.target.Move(, y)
    row.label.Visible := visible
    row.target.Visible := visible
}

; Rows sit under the line with the current roll.
ChiselRowY(index) {
    return CHISEL_ROWS_TOP + CHISEL_ROLL_HEIGHT + (index - 1) * CHISEL_ROW_HEIGHT
}

LabelChiselRows(controls, charm) {
    SetShownText(controls.roll, "Now: " DescribePips(charm))
    SetShownText(controls.pipCount.label, Format("Pips (max {})", charm.possible.maxPips))
    for possible in charm.possible.stats
        if (A_Index <= controls.rows.Length)
            SetShownText(controls.rows[A_Index].label, DescribeStat(possible.stat, possible.kind))
}

; The drop-downs take the targets only when another charm is chosen, so a run
; rereading the card does not undo what the player is picking.
ApplyChosenTargets(controls) {
    id := g_Charm ? ObjPtr(g_Charm.targets) : ""
    if (g_DigWindow.shown.Get("charmTargets", "") == id)
        return
    g_DigWindow.shown["charmTargets"] := id
    if (!g_Charm)
        return
    controls.pipCount.target.Delete()
    controls.pipCount.target.Add(PipCountChoices(g_Charm.possible.maxPips))
    controls.pipCount.target.Value := g_Charm.targets.minPips + 1
    for possible in g_Charm.possible.stats
        if (A_Index <= controls.rows.Length)
            ApplyStatTarget(controls.rows[A_Index], possible, StatTarget(A_Index))
}

ApplyStatTarget(row, possible, target) {
    row.target.Value := target.rank + 1
    row.count.Delete()
    Loop possible.maxCount
        row.count.Add([A_Index = 1 ? "1 pip" : A_Index " pips"])
    row.count.Value := target.count
}

PipCountChoices(maxPips) {
    choices := ["Any"]
    Loop maxPips
        choices.Push(A_Index = maxPips ? A_Index : A_Index " or more")
    return choices
}

; Places the abilities line and the spending limit under the rows and returns
; the window height they leave.
LayOutChiselBottom(controls, y) {
    hasTalents := g_Charm && g_Charm.talents.Length
    controls.talents.Visible := hasTalents
    if (hasTalents) {
        SetShownText(controls.talents, "Ability: " JoinWords(g_Charm.talents))
        controls.talents.Move(, y + 2)
        y += CHISEL_TALENT_HEIGHT
    }
    controls.budgetLabel.Move(, y + 4)
    controls.budget.Move(, y)
    return y + CHISEL_BOTTOM_MARGIN
}

JoinWords(words) {
    text := ""
    for word in words
        text .= (A_Index > 1 ? ", " : "") word
    return text
}

RefreshChiselControls(controls) {
    if (ChiselRun)
        SetShownText(controls.stats, FormatChiselStats(ChiselRun))
    controls.pick.Enabled := !ChiselRun && !g_CharmPicking
}

; The target for the stat in row index of the chosen charm, added the first time.
StatTarget(index) {
    key := g_Charm.possible.stats[index].key
    if (!g_Charm.targets.stats.Has(key))
        g_Charm.targets.stats[key] := { rank: 0, count: 1 }
    return g_Charm.targets.stats[key]
}

; Targets can change while a run is going: each reroll reads them.
OnPipCountTargetChanged(control) {
    if (g_Charm)
        g_Charm.targets.minPips := control.Value - 1
}

OnStatTargetChanged(index, control, *) {
    if (g_Charm && index <= g_Charm.possible.stats.Length)
        StatTarget(index).rank := control.Value - 1
}

OnStatCountChanged(index, control, *) {
    if (g_Charm && index <= g_Charm.possible.stats.Length)
        StatTarget(index).count := control.Value
}

; Called on every keystroke; an empty or zero field keeps the last limit.
OnChiselBudgetChanged() {
    global g_ChiselBudget

    value := g_DigWindow.controls.chisel.budget.Value
    if (!IsInteger(value) || value <= 0)
        return
    g_ChiselBudget := Integer(value)
    SaveDigSettings()
}
