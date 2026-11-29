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

; Auto Horn: between digs, uses a horn from the hotbar whenever the chosen goal
; (a weather or an event) is not active. A horn is used with one click while it
; is held. Weather horns change the weather at once. Clear, Foggy and Cloudy
; have no horn: a Horizon Horn skips to the other half of the day, which rolls
; the weather again, until it comes up. Blue Moon and Meteor Shower are night
; events the game refuses by day, so by day a Horizon Horn skips to the night
; first. At night their horn restarts the night, so the event fills all of it.

global HORN_HORIZON := "Horizon Horn"
global WORLD_NIGHT := "Night"
global WORLD_NO_EVENT := "None"
global HORN_GOAL_WEATHER := "weather"
global HORN_GOAL_EVENT := "event"
global AUTO_HORN_PLANS := [
    { label: "Rainy (Tempest Horn)", goal: "Rainy", horn: "Tempest Horn", kind: HORN_GOAL_WEATHER },
    { label: "Stormy (Stormcaller Horn)", goal: "Stormy", horn: "Stormcaller Horn", kind: HORN_GOAL_WEATHER },
    { label: "Clear (Horizon Horn)", goal: "Clear", horn: HORN_HORIZON, kind: HORN_GOAL_WEATHER },
    { label: "Foggy (Horizon Horn)", goal: "Foggy", horn: HORN_HORIZON, kind: HORN_GOAL_WEATHER },
    { label: "Cloudy (Horizon Horn)", goal: "Cloudy", horn: HORN_HORIZON, kind: HORN_GOAL_WEATHER },
    { label: "Blue Moon (Blue Moon Horn)", goal: "Blue Moon", horn: "Blue Moon Horn", kind: HORN_GOAL_EVENT },
    { label: "Meteor Shower (Radiant Horn)", goal: "Meteor Shower", horn: "Radiant Horn", kind: HORN_GOAL_EVENT }
]
; After a refused horn, horns rest this long.
global HORN_RETRY_MS := 60000
global HORN_POLL_MS := 50
; The night began 15 s after the Horizon Horn was clicked (one server); twice
; that leaves room for a slower one.
global HORN_CYCLE_TIMEOUT_MS := 30000
; Enough for a Horizon Horn, the night horn and a combo's weather horn.
global HORN_MAX_PER_BREAK := 3

global AUTO_HORN_TEXT := "Auto Horn: uses a horn from the hotbar while its weather or event is not active. Combo adds one of the other kind."

; The chosen plan's goal, or "" when Auto Horn is off.
global g_AutoHorn := ""
; Combo: a second goal, chased only while the first is active, or "".
global g_AutoHornCombo := ""

AddAutoHornSettings(dialog) {
    dialog.AddText("Section w" DIG_SETTINGS_TEXT_WIDTH, AUTO_HORN_TEXT)
    dialog.AddText("xs y+8 w" DIG_SETTINGS_LABEL_WIDTH " Section", "Auto Horn:")
    fields := {}
    fields.horn := dialog.AddDropDownList("x+6 yp-3 w" DIG_SETTINGS_FIELD_WIDTH " Choose" ChoiceOfGoal(AUTO_HORN_PLANS, g_AutoHorn), PlanChoices(AUTO_HORN_PLANS))
    dialog.AddText("xs y+10 w" DIG_SETTINGS_LABEL_WIDTH, "Combo:")
    fields.combo := dialog.AddDropDownList("x+6 yp-3 w" DIG_SETTINGS_FIELD_WIDTH)
    FillComboChoices(fields.combo)
    fields.horn.OnEvent("Change", (*) => OnHornModeChanged(fields))
    fields.combo.OnEvent("Change", (*) => OnComboModeChanged(fields.combo))
}

PlanChoices(plans) {
    choices := ["Off"]
    for plan in plans
        choices.Push(plan.label)
    return choices
}

; The first choice is Off; the others follow the plans.
ChoiceOfGoal(plans, goal) {
    for plan in plans {
        if (plan.goal = goal)
            return A_Index + 1
    }
    return 1
}

; A goal without combos leaves the box off and greyed.
FillComboChoices(comboBox) {
    combos := ComboPlansFor(g_AutoHorn)
    comboBox.Delete()
    comboBox.Add(PlanChoices(combos))
    comboBox.Value := ChoiceOfGoal(combos, g_AutoHornCombo)
    comboBox.Enabled := combos.Length > 0
}

; Read between digs, so it can change while digging. A combo that does not go
; with the new goal is dropped.
OnHornModeChanged(fields) {
    global g_AutoHorn, g_AutoHornCombo

    choice := fields.horn.Value
    g_AutoHorn := (choice > 1) ? AUTO_HORN_PLANS[choice - 1].goal : ""
    if (!IsComboFor(g_AutoHorn, g_AutoHornCombo))
        g_AutoHornCombo := ""
    FillComboChoices(fields.combo)
    SaveDigSettings()
}

OnComboModeChanged(comboBox) {
    global g_AutoHornCombo

    choice := comboBox.Value
    g_AutoHornCombo := (choice > 1) ? ComboPlansFor(g_AutoHorn)[choice - 1].goal : ""
    SaveDigSettings()
}

; A combo is a horn of the other kind: a weather with an event, or an event
; with a weather. Clear, Foggy and Cloudy need Horizon Horns, which turn the
; night to day and end its event, so they neither are nor take a combo.
ComboPlansFor(goal) {
    main := AutoHornPlan(goal)
    combos := []
    if (!main || main.horn = HORN_HORIZON)
        return combos
    for plan in AUTO_HORN_PLANS {
        if (plan.kind != main.kind && plan.horn != HORN_HORIZON)
            combos.Push(plan)
    }
    return combos
}

IsComboFor(goal, comboGoal) {
    for plan in ComboPlansFor(goal) {
        if (plan.goal = comboGoal)
            return true
    }
    return false
}

; The combo once the main goal is active; the main goal otherwise.
PlanToChase(main, world) {
    if (!IsHornGoalActive(main, world) || !IsComboFor(main.goal, g_AutoHornCombo))
        return main
    return AutoHornPlan(g_AutoHornCombo)
}

AutoHornPlan(goal) {
    for plan in AUTO_HORN_PLANS {
        if (plan.goal = goal)
            return plan
    }
    return ""
}

; The goal a saved setting names, or "". Before Clear, Foggy and Cloudy the
; setting held the horn's name instead.
ReadSavedHornGoal(saved) {
    for plan in AUTO_HORN_PLANS {
        if (plan.goal = saved || (plan.horn = saved && plan.horn != HORN_HORIZON))
            return plan.goal
    }
    return ""
}

IsHornGoalActive(plan, world) {
    if (plan.kind = HORN_GOAL_WEATHER)
        return world.weather = plan.goal
    return world.event = plan.goal
}

; Between digs only, with the shovel in hand.
AutoHornIfDue() {
    main := AutoHornPlan(g_AutoHorn)
    if (!main || A_TickCount < DigRun.hornRetryAt)
        return
    Loop HORN_MAX_PER_BREAK {
        hotbar := ReadHotbar()
        world := ReadWorldRules()
        LogWorldChange(world)
        horn := NextHorn(PlanToChase(main, world), world, hotbar)
        if (!horn)
            return
        if (!UseHornAndSettle(horn, hotbar, world)) {
            DigRun.hornRetryAt := A_TickCount + HORN_RETRY_MS
            return
        }
    }
}

; The log names the weather and the event as the game stores them.
LogWorldChange(world) {
    shown := world.weather ";" world.cycle ";" world.event
    if (shown = DigRun.world)
        return
    DigRun.world := shown
    LogDigEvent("world", "", [world.weather, world.cycle, world.event])
}

; The hotbar slot of the horn to use now, or "".
NextHorn(plan, world, hotbar) {
    if (!world.hornCanUse || IsHornGoalActive(plan, world))
        return ""
    if (plan.kind = HORN_GOAL_WEATHER)
        return FindHotbarItem(hotbar, plan.horn)
    return NextEventHorn(plan, world, hotbar)
}

; An event horn never replaces another event, and a Horizon Horn is only spent
; by day with the night horn there to follow it.
NextEventHorn(plan, world, hotbar) {
    horn := FindHotbarItem(hotbar, plan.horn)
    if (!horn || world.event != WORLD_NO_EVENT)
        return ""
    if (world.cycle = WORLD_NIGHT)
        return horn
    return FindHotbarItem(hotbar, HORN_HORIZON)
}

; A Horizon Horn counts once the day or night has turned, so the next pass
; cannot spend a second one while the old half still shows.
UseHornAndSettle(horn, hotbar, world) {
    if (!UseHorn(horn, hotbar))
        return false
    return horn.name != HORN_HORIZON || WaitForCycleChange(world.cycle)
}

WaitForCycleChange(cycleBefore) {
    deadline := QpcMs() + HORN_CYCLE_TIMEOUT_MS
    while (QpcMs() < deadline) {
        if (ReadWorldRules().cycle != cycleBefore)
            return true
        WaitUntilQpc(QpcMs() + HORN_POLL_MS)
    }
    return false
}

; True when the horn was used.
UseHorn(horn, hotbar) {
    ShowDigStatus("Using the " horn.name "...")
    used := UseHotbarItem(horn, hotbar)
    LogDigEvent(used ? "horn" : "horn_refused", "", [horn.name, horn.count])
    return used
}
