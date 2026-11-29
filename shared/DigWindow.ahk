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

; The macro's window: a switch between digging and the Charm Chisel, the state
; of each mode and what is switched on. Everything that is set lives in the
; Settings dialog. All of it, with the window's position, is kept in
; settings/dig.json.

global SETTINGS_FILE := DIG_ROOT_DIR "\settings\dig.json"
; The hotkeys and the area selection change state outside the window, so it is
; redrawn on a timer rather than only after its own controls.
global DIG_WINDOW_REFRESH_MS := 250
global DIG_WINDOW_DEFAULT_POS := { x: 10, y: 10 }
global DIG_WINDOW_WIDTH := 290
global DIG_WINDOW_HEIGHT := 278
; Extra height for the overlay's lines while the overlay is on.
global DIG_WINDOW_OVERLAY_HEIGHT := 82
global DIG_WINDOW_ADAPTING_COLOR := "c0067C0"
; Dig controls shown only when needed.
global DIG_WINDOW_OPTIONAL_CONTROLS := Map("overlayInfo", true, "adapting", true)
global DIG_WINDOW_PROBLEM_COLOR := "cB00000"
global DIG_WINDOW_RUNNING_COLOR := "c107C10"
global DIG_FOCUS_TIMEOUT_S := 1
global DIG_MODE_DIG := "dig"
global DIG_MODE_CHISEL := "chisel"
global DIG_HELP_TEXT := "
(
1. Open DIG and equip your shovel.
2. Optional: Mark a clear patch of ground to dig in.
3. Press Start. With Shift Lock on, F1 stops.

F1 start or stop · F2 calibration · F3 overlay
F4 mark the area · F5 clear it · F8 exit

Chisel: open the backpack on Charms with Shift Lock off, press Pick and click the Charm's card, choose the targets and press Start.

Keep the shovel and the items you use in the hotbar. Each session is logged in the logs folder.
)"

global DIG_SETTINGS_TABS := ["Dig", "Events", "Items", "Discord", "Misc", "Info"]
global DIG_ZIP_LOGS_TEXT := "Puts every log in one ZIP in the bin folder, to share."
global DIG_SHARE_DIR := DIG_ROOT_DIR "\bin"
global DIG_CALIBRATION_TEXT := "Calibration (F2): each dig tries a different click lead and logs it."
global DIG_TOTEMS_TEXT := "Auto Totem: places these totems (from the hotbar) at the centre of the area, or where you stand, and again when one runs out."
global DIG_SETTINGS_ICON := Chr(0x2699)
global DIG_SETTINGS_TEXT_WIDTH := 300
global DIG_SETTINGS_BUTTON_WIDTH := 80
global DIG_SHOWCASE_TEXT := "Showcase: covers your name, title, badges, the server region and the game version, and your name in the Equipment Bag, Journal and Bank."
global DIG_SETTINGS_LABEL_WIDTH := 90
global DIG_SETTINGS_FIELD_WIDTH := 204
global DIG_FAST_FINISH_TEXT := "Fast finish: at " DIG_FAST_FINISH_DEPTH "% depth or less, click as fast as possible."
global FAST_FINISH_CHOICES := [
    { label: "Off", mode: FAST_FINISH_OFF },
    { label: "Click anywhere", mode: FAST_FINISH_ANYWHERE },
    { label: "Click only inside the Hit zone", mode: FAST_FINISH_IN_HIT }
]
global DIG_RARITIES_TEXT := "Only dig these rarities (none ticked digs all):"
global DIG_SKIP_WHILE_TEXT := "Skip just while:"
global DIG_RARITY_BOX_WIDTH := 72

global g_DigWindow := ""
global g_DigWindowPos := DIG_WINDOW_DEFAULT_POS
global g_DigStatus := { text: "Ready.", problem: false }

CreateDigWindow() {
    global g_DigWindow

    window := Gui("+AlwaysOnTop +ToolWindow", "DIG Macro " DIG_VERSION)
    window.SetFont("s9", "Segoe UI")
    window.OnEvent("Close", (*) => ExitApp())
    controls := AddCommonControls(window)
    controls.dig := AddDigControls(window)
    controls.chisel := AddChiselControls(window)
    g_DigWindow := { gui: window, controls: controls, mode: DIG_MODE_DIG, shown: Map("height", DIG_WINDOW_HEIGHT) }
    controls.chisel.budget.Value := g_ChiselBudget
    ShowWindowMode(DIG_MODE_DIG)
    window.Show(Format("x{} y{} w{} h{} NoActivate", g_DigWindowPos.x, g_DigWindowPos.y, DIG_WINDOW_WIDTH, g_DigWindow.shown["height"]))
    RefreshDigWindow()
    SetTimer(RefreshDigWindow, DIG_WINDOW_REFRESH_MS)
}

AddCommonControls(window) {
    controls := {}
    controls.modeDig := window.AddRadio("x10 y6 w118 h24 0x1000 Group Checked", "Dig")
    controls.modeDig.OnEvent("Click", (*) => ShowWindowMode(DIG_MODE_DIG))
    controls.modeChisel := window.AddRadio("x132 y6 w118 h24 0x1000", "Chisel")
    controls.modeChisel.OnEvent("Click", (*) => ShowWindowMode(DIG_MODE_CHISEL))
    ; Segoe UI has no gear; Segoe UI Symbol does.
    window.SetFont("s11", "Segoe UI Symbol")
    controls.settings := window.AddButton("x256 y6 w24 h24", DIG_SETTINGS_ICON)
    window.SetFont("s9", "Segoe UI")
    controls.settings.OnEvent("Click", (*) => ShowDigSettings())
    controls.start := window.AddButton("x10 y38 w96 h30", "Start")
    controls.start.OnEvent("Click", (*) => OnStartClicked())
    window.SetFont("s10 bold")
    controls.state := window.AddText("x116 y44 w164 h20", "")
    window.SetFont("s9 norm")
    controls.update := window.AddButton("x186 y40 w94 h26 Hidden", "")
    controls.update.OnEvent("Click", (*) => InstallUpdate())
    controls.status := window.AddText("x10 y74 w270 h32", "")
    window.AddText("x10 y130 w270 h2 0x10")
    return controls
}

AddDigControls(window) {
    controls := {}
    controls.stats := window.AddText("x10 y108 w270 h16 cGray", FormatDigStats({ completed: 0, lost: 0, skipped: 0, sold: 0 }))
    controls.area := window.AddText("x10 y144 w146 h16", "")
    controls.mark := window.AddButton("x160 y140 w58 h24", "Mark")
    controls.mark.OnEvent("Click", (*) => SelectMacroArea())
    controls.clear := window.AddButton("x222 y140 w58 h24", "Clear")
    controls.clear.OnEvent("Click", (*) => RunAndRefocus(ClearMacroArea))
    controls.world := window.AddText("x10 y176 w190 h16", "Weather: unknown")
    controls.elapsed := window.AddText("x200 y176 w80 h16 Right cGray", "")
    controls.automations := window.AddText("x10 y200 w270 h46 cGray", "")
    controls.overlay := window.AddCheckbox("x10 y250 w80 h20", "Overlay")
    controls.overlay.OnEvent("Click", (*) => RunAndRefocus(ToggleMacroOverlay))
    controls.adapting := window.AddText("x180 y253 w100 h16 Right Hidden " DIG_WINDOW_ADAPTING_COLOR, "Adapting")
    controls.overlayInfo := window.AddText("x10 y" DIG_WINDOW_HEIGHT " w270 h78 cGray Hidden", "")
    return controls
}

ShowDigStatus(text) {
    global g_DigStatus

    g_DigStatus := { text: text, problem: false }
    RefreshDigWindow()
}

ShowDigProblem(text) {
    global g_DigStatus

    g_DigStatus := { text: text, problem: true }
    RefreshDigWindow()
}

; Each mode shows its own controls; the window takes the height they need.
ShowWindowMode(mode) {
    g_DigWindow.mode := mode
    for name, control in g_DigWindow.controls.dig.OwnProps()
        control.Visible := mode = DIG_MODE_DIG && !DIG_WINDOW_OPTIONAL_CONTROLS.Has(name)
    g_DigWindow.shown["overlayPanel"] := false
    g_DigWindow.shown["adapting"] := false
    ShowCharmInWindow()
    RefreshDigWindow()
}

; Counters stay on screen after a session ends, so they are only rewritten while
; one runs.
RefreshDigWindow() {
    if (!g_DigWindow)
        return
    controls := g_DigWindow.controls
    running := DigRun != "" || ChiselRun != ""
    SetShownText(controls.start, running ? "Stop" : "Start")
    SetShownText(controls.state, running ? "Running" : "Stopped")
    SetShownColor(controls.state, running ? DIG_WINDOW_RUNNING_COLOR : "cDefault")
    SetShownText(controls.status, g_DigStatus.text)
    SetShownColor(controls.status, g_DigStatus.problem ? DIG_WINDOW_PROBLEM_COLOR : "cDefault")
    controls.modeDig.Enabled := !running
    controls.modeChisel.Enabled := !running
    controls.start.Enabled := !g_Updating
    ShowUpdateButton(controls.update, !running && !g_Updating && IsUpdateReady())
    if (g_DigWindow.mode = DIG_MODE_DIG)
        RefreshDigControls(controls.dig, running)
    else
        RefreshChiselControls(controls.chisel)
}

RefreshDigControls(controls, running) {
    if (DigRun) {
        SetShownText(controls.stats, FormatDigStats(DigRun))
        SetShownText(controls.world, FormatWorldLine())
        SetShownText(controls.elapsed, FormatDuration(A_TickCount - DigRun.startedAt))
    }
    SetShownText(controls.area, FormatAreaLabel(g_Area))
    SetShownText(controls.automations, FormatAutomations())
    for control in [controls.mark, controls.clear]
        control.Enabled := !running && !g_Selection
    controls.overlay.Value := g_Overlay ? 1 : 0
    ShowAdapting(controls, DigRun != "" && DigRun.adapting)
    ShowOverlayPanel(controls, g_Overlay != "")
    SetWindowHeight(DIG_WINDOW_HEIGHT + (g_Overlay != "" ? DIG_WINDOW_OVERLAY_HEIGHT : 0))
}

; "Meteor Shower · Stormy · Night" while a run is attached to the game.
FormatWorldLine() {
    try {
        world := ReadWorldRules()
    } catch {
        return "Weather: cannot be read"
    }
    event := (world.event != WORLD_NO_EVENT) ? world.event " · " : ""
    return event world.weather " · " world.cycle
}

; What is switched on in Settings, so it is in sight while digging.
FormatAutomations() {
    parts := []
    if (g_AutoSellAt != AUTO_SELL_OFF)
        parts.Push(g_AutoSellAt = AUTO_SELL_FULL ? "Sell when full" : "Sell at " g_AutoSellAt)
    if (g_AutoHorn != "")
        parts.Push("Horn " g_AutoHorn (g_AutoHornCombo != "" ? " + " g_AutoHornCombo : ""))
    if (g_GearWhile != "")
        parts.Push("Gear " g_GearWhile)
    if (g_AutoTotems.Length)
        parts.Push("Totems " g_AutoTotems.Length)
    if (g_WantedRarities.Length)
        parts.Push("Only " g_WantedRarities.Length (g_WantedRarities.Length = 1 ? " rarity" : " rarities"))
    if (g_FastFinish != FAST_FINISH_OFF)
        parts.Push("Fast finish")
    if (!parts.Length)
        return "On: nothing"
    text := "On: "
    for part in parts
        text .= (A_Index > 1 ? " · " : "") part
    return text
}

ShowUpdateButton(control, shown) {
    if (shown)
        SetShownText(control, "Update " g_NewerRelease.version)
    if (g_DigWindow.shown.Get("update", false) = shown)
        return
    g_DigWindow.shown["update"] := shown
    control.Visible := shown
}

; Shows while the run is learning how long to wait before the first click.
ShowAdapting(controls, adapting) {
    if (g_DigWindow.shown.Get("adapting", false) = adapting)
        return
    g_DigWindow.shown["adapting"] := adapting
    controls.adapting.Visible := adapting
}

SetWindowHeight(height) {
    if (g_DigWindow.shown["height"] = height)
        return
    g_DigWindow.shown["height"] := height
    g_DigWindow.gui.Show(Format("w{} h{} NoActivate", DIG_WINDOW_WIDTH, height))
}

; Setting a control's text redraws it, so it is only set when it changed.
SetShownText(control, text) {
    if (g_DigWindow.shown.Get(control.Hwnd, "") == text)
        return
    g_DigWindow.shown[control.Hwnd] := text
    control.Text := text
}

SetShownColor(control, color) {
    key := "color" control.Hwnd
    if (g_DigWindow.shown.Get(key, "") == color)
        return
    g_DigWindow.shown[key] := color
    control.SetFont(color)
}

FormatDigStats(run) {
    return Format("Done {} · Lost {} · Skipped {} · Sold {}", run.completed, run.lost, run.skipped, run.sold)
}

FormatAreaLabel(area) {
    if (!area)
        return "Area: none"
    return Format("Area: {:.0f} × {:.0f} studs", area.halfWidth * 2, area.halfDepth * 2)
}

; Starting needs Roblox in front, and the click on the button has just taken it
; away.
OnStartClicked() {
    if (DigRun || ChiselRun) {
        ToggleActiveMode()
        return
    }
    if (FocusRoblox())
        ToggleActiveMode()
}

; F1 and the Start button act on the mode the window shows.
ToggleActiveMode() {
    if (g_Updating)
        return
    if (g_DigWindow.mode = DIG_MODE_CHISEL)
        ToggleChisel()
    else
        ToggleDigMacro()
}

FocusRoblox() {
    hwnd := WinExist("ahk_exe " ROBLOX_INSTANCE)
    if (!hwnd) {
        ShowDigProblem("Roblox is not open.")
        return false
    }
    WinActivate(hwnd)
    return WinWaitActive(hwnd, , DIG_FOCUS_TIMEOUT_S) != 0
}

; A click in the window pauses a running macro, so Roblox gets the focus back.
RunAndRefocus(action) {
    action()
    if (DigRun)
        FocusRoblox()
}

; The settings, and the instructions under Info. The macro window waits until it
; closes, so only one is open at a time.
ShowDigSettings() {
    owner := g_DigWindow.gui
    dialog := Gui("+AlwaysOnTop +ToolWindow +Owner" owner.Hwnd, "Settings")
    dialog.SetFont("s9", "Segoe UI")
    tabs := dialog.AddTab3("", DIG_SETTINGS_TABS)
    tabs.UseTab(1)
    AddDiggingSettings(dialog)
    tabs.UseTab(2)
    AddAutoHornSettings(dialog)
    AddGearSettings(dialog)
    tabs.UseTab(3)
    AddAutoSellSettings(dialog)
    AddTotemSettings(dialog)
    tabs.UseTab(4)
    AddDiscordSettings(dialog)
    tabs.UseTab(5)
    AddMiscSettings(dialog)
    tabs.UseTab(6)
    dialog.AddText("w" DIG_SETTINGS_TEXT_WIDTH, DIG_HELP_TEXT)
    AddVersionInfo(dialog)
    tabs.UseTab()
    closeSettings := (*) => CloseDigSettings(dialog)
    closeButton := dialog.AddButton("w" DIG_SETTINGS_BUTTON_WIDTH " Default", "Close")
    closeButton.OnEvent("Click", closeSettings)
    tabs.GetPos(&tabsX, , &tabsWidth)
    closeButton.Move(tabsX + tabsWidth - DIG_SETTINGS_BUTTON_WIDTH)
    dialog.OnEvent("Close", closeSettings)
    dialog.OnEvent("Escape", closeSettings)
    owner.Opt("+Disabled")
    dialog.Show()
}

; One box per totem: pick a totem from the hotbar or type its name.
AddTotemSettings(dialog) {
    dialog.AddText("xs y+16 w" DIG_SETTINGS_TEXT_WIDTH, DIG_TOTEMS_TEXT)
    offered := TotemNamesToOffer()
    boxes := []
    Loop TOTEM_MAX {
        box := dialog.AddComboBox("xp y+6 w" DIG_SETTINGS_FIELD_WIDTH, offered)
        box.Text := (A_Index <= g_AutoTotems.Length) ? g_AutoTotems[A_Index] : ""
        boxes.Push(box)
    }
    for box in boxes
        box.OnEvent("Change", (*) => OnTotemChanged(boxes))
}

; The chosen totems and, when Roblox can be read, the totems in the hotbar.
TotemNamesToOffer() {
    offered := g_AutoTotems.Clone()
    for name in HotbarTotemNames() {
        if (!HasName(offered, name))
            offered.Push(name)
    }
    return offered
}

HotbarTotemNames() {
    names := []
    try {
        AttachForDig()
        hotbar := ReadHotbar()
    } catch {
        return names
    }
    for slot in hotbar {
        if (SubStr(slot.name, -6) = " Totem")
            names.Push(slot.name)
    }
    return names
}

; Read between digs, so it can change while digging.
OnTotemChanged(boxes) {
    global g_AutoTotems

    names := []
    for box in boxes
        names.Push(box.Text)
    g_AutoTotems := CleanTotemChoices(names)
    SaveDigSettings()
}

AddMiscSettings(dialog) {
    showcase := dialog.AddCheckbox("Section w" DIG_SETTINGS_TEXT_WIDTH (g_Showcase ? " Checked" : ""), DIG_SHOWCASE_TEXT)
    showcase.OnEvent("Click", (control, *) => OnShowcaseClicked(control))
    calibration := dialog.AddCheckbox("xs y+8 w" DIG_SETTINGS_TEXT_WIDTH (g_DigCalibrating ? " Checked" : ""), DIG_CALIBRATION_TEXT)
    calibration.OnEvent("Click", (*) => ToggleDigCalibration())
    zipButton := dialog.AddButton("xs y+12 w" DIG_SETTINGS_BUTTON_WIDTH, "Zip logs")
    zipButton.OnEvent("Click", (*) => ZipLogs())
    dialog.AddText("x+8 yp-2 w" (DIG_SETTINGS_TEXT_WIDTH - DIG_SETTINGS_BUTTON_WIDTH - 8), DIG_ZIP_LOGS_TEXT)
}

AddDiggingSettings(dialog) {
    dialog.AddText("Section w" DIG_SETTINGS_TEXT_WIDTH, DIG_FAST_FINISH_TEXT)
    labels := []
    chosen := 1
    for choice in FAST_FINISH_CHOICES {
        labels.Push(choice.label)
        if (choice.mode = g_FastFinish)
            chosen := A_Index
    }
    fastFinish := dialog.AddDropDownList("xp y+4 w" DIG_SETTINGS_FIELD_WIDTH " Choose" chosen, labels)
    fastFinish.OnEvent("Change", (control, *) => OnFastFinishChanged(control))
    AddRarityChoices(dialog)
}

; Shows the ZIP in Explorer, ready to drag into a chat.
ZipLogs() {
    if (!FileExist(DIG_LOG_DIR "\*")) {
        ShowDigProblem("There are no logs yet.")
        return
    }
    ShowDigStatus("Zipping the logs...")
    zipPath := DIG_SHARE_DIR "\logs-" FormatTime(, "yyyyMMdd-HHmmss") ".zip"
    command := Format("Get-ChildItem -LiteralPath {} -File | Compress-Archive -DestinationPath {}", QuoteForPowerShell(DIG_LOG_DIR), QuoteForPowerShell(zipPath))
    try {
        DirCreate(DIG_SHARE_DIR)
        zipped := RunPowerShell(command) = 0
    } catch as err {
        ShowDigProblem("Could not zip the logs: " err.Message)
        return
    }
    if (!zipped) {
        ShowDigProblem("Could not zip the logs.")
        return
    }
    ShowDigStatus("Logs zipped in the bin folder.")
    Run('explorer.exe /select,"' zipPath '"')
}

CloseDigSettings(dialog) {
    g_DigWindow.gui.Opt("-Disabled")
    dialog.Destroy()
    RefreshDigWindow()
    if (DigRun)
        FocusRoblox()
}

OnShowcaseClicked(control) {
    if (control.Value)
        StartShowcase()
    else
        StopShowcase()
    SaveDigSettings()
}

OnFastFinishChanged(control) {
    global g_FastFinish

    g_FastFinish := FAST_FINISH_CHOICES[control.Value].mode
    SaveDigSettings()
}

; Saved as 1 before it had modes; that was clicking anywhere.
ReadSavedFastFinish(saved) {
    if (!saved.HasOwnProp("fastFinish"))
        return FAST_FINISH_OFF
    if (saved.fastFinish = 1)
        return FAST_FINISH_ANYWHERE
    for choice in FAST_FINISH_CHOICES {
        if (choice.mode = saved.fastFinish)
            return choice.mode
    }
    return FAST_FINISH_OFF
}

AddRarityChoices(dialog) {
    dialog.AddText("xs y+12 w" DIG_SETTINGS_TEXT_WIDTH, DIG_RARITIES_TEXT)
    choices := Map()
    for rarity in DIG_CUTSCENE_RARITIES {
        position := (A_Index = 1) ? "xs y+6 Section" : "x+2 yp"
        checked := IsWantedRarity(rarity) ? " Checked" : ""
        choices[rarity] := dialog.AddCheckbox(position " w" DIG_RARITY_BOX_WIDTH checked, rarity)
        choices[rarity].OnEvent("Click", (*) => OnRarityClicked(choices))
    }
    AddSkipWhileChoice(dialog)
}

; Always, or one of the weathers and events.
AddSkipWhileChoice(dialog) {
    labels := ["Always"]
    chosen := 1
    for condition in WORLD_CONDITIONS {
        labels.Push(condition.label)
        if (condition.name = g_SkipWhile)
            chosen := A_Index + 1
    }
    dialog.AddText("xs y+12 w" DIG_SETTINGS_LABEL_WIDTH, DIG_SKIP_WHILE_TEXT)
    skipWhile := dialog.AddDropDownList("x+6 yp-3 w" DIG_SETTINGS_FIELD_WIDTH " Choose" chosen, labels)
    skipWhile.OnEvent("Change", (control, *) => OnSkipWhileChanged(control))
}

; Read as each dig opens, so it can change while digging.
OnSkipWhileChanged(control) {
    global g_SkipWhile

    g_SkipWhile := (control.Value > 1) ? WORLD_CONDITIONS[control.Value - 1].name : ""
    SaveDigSettings()
}

; Read on every dig, so it can change while digging.
OnRarityClicked(choices) {
    global g_WantedRarities

    wanted := []
    for rarity, choice in choices {
        if (choice.Value)
            wanted.Push(rarity)
    }
    g_WantedRarities := wanted
    SaveDigSettings()
}

; Only names the game has a cutscene for are kept.
ReadSavedRarities(saved) {
    wanted := []
    if (!saved.HasOwnProp("rarities") || !(saved.rarities is Array))
        return wanted
    for name in DIG_CUTSCENE_RARITIES {
        for savedName in saved.rarities {
            if (savedName = name)
                wanted.Push(name)
        }
    }
    return wanted
}

LoadDigSettings() {
    global g_AutoSellAt, g_DigWindowPos, g_ChiselBudget, g_AutoHorn, g_AutoHornCombo, g_FastFinish, g_WantedRarities, g_SkipWhile, g_AutoTotems, g_DiscordWebhook, g_DiscordReportMinutes

    if (!FileExist(SETTINGS_FILE))
        return
    try {
        saved := JSON.parse(FileRead(SETTINGS_FILE, "UTF-8"), false, false)
    } catch {
        return
    }
    if (saved.HasOwnProp("autoSellAt") && (saved.autoSellAt = AUTO_SELL_FULL || IsInteger(saved.autoSellAt)))
        g_AutoSellAt := saved.autoSellAt
    if (saved.HasOwnProp("windowX") && saved.HasOwnProp("windowY") && IsOnAnyMonitor(saved.windowX, saved.windowY))
        g_DigWindowPos := { x: saved.windowX, y: saved.windowY }
    if (saved.HasOwnProp("chiselBudget") && IsInteger(saved.chiselBudget) && saved.chiselBudget > 0)
        g_ChiselBudget := saved.chiselBudget
    if (saved.HasOwnProp("autoHorn"))
        g_AutoHorn := ReadSavedHornGoal(saved.autoHorn)
    if (saved.HasOwnProp("autoHornCombo") && IsComboFor(g_AutoHorn, saved.autoHornCombo))
        g_AutoHornCombo := saved.autoHornCombo
    g_FastFinish := ReadSavedFastFinish(saved)
    g_WantedRarities := ReadSavedRarities(saved)
    if (saved.HasOwnProp("skipWhile") && IsKnownCondition(saved.skipWhile))
        g_SkipWhile := saved.skipWhile
    if (saved.HasOwnProp("autoTotems") && saved.autoTotems is Array)
        g_AutoTotems := CleanTotemChoices(saved.autoTotems)
    LoadGearSettings(saved)
    if (saved.HasOwnProp("discordWebhook") && IsDiscordWebhook(saved.discordWebhook))
        g_DiscordWebhook := saved.discordWebhook
    if (saved.HasOwnProp("discordReportMinutes") && IsInteger(saved.discordReportMinutes) && saved.discordReportMinutes >= 0)
        g_DiscordReportMinutes := saved.discordReportMinutes
    if (saved.HasOwnProp("showcase") && saved.showcase = 1)
        StartShowcase()
}

SaveDigSettings() {
    global g_DigWindowPos

    if (g_DigWindow && WinExist(g_DigWindow.gui)) {
        WinGetPos(&windowX, &windowY, , , g_DigWindow.gui)
        g_DigWindowPos := { x: windowX, y: windowY }
    }
    SplitPath(SETTINGS_FILE, , &settingsDir)
    DirCreate(settingsDir)
    settingsFile := FileOpen(SETTINGS_FILE, "w", "UTF-8")
    settingsFile.Write(JSON.stringify({
        autoSellAt: g_AutoSellAt, autoHorn: g_AutoHorn, autoHornCombo: g_AutoHornCombo, chiselBudget: g_ChiselBudget, showcase: g_Showcase ? 1 : 0, fastFinish: g_FastFinish,
        rarities: g_WantedRarities, skipWhile: g_SkipWhile, autoTotems: g_AutoTotems,
        gearWhile: g_GearWhile, gearShovel: g_GearShovel, gearLoadout: g_GearLoadout, gearBefore: g_GearBefore,
        discordWebhook: g_DiscordWebhook, discordReportMinutes: g_DiscordReportMinutes, windowX: g_DigWindowPos.x, windowY: g_DigWindowPos.y
    }))
    settingsFile.Close()
}

; A saved position from a monitor that is no longer connected would put the
; window out of reach.
IsOnAnyMonitor(x, y) {
    if (!IsInteger(x) || !IsInteger(y))
        return false
    Loop MonitorGetCount() {
        MonitorGetWorkArea(A_Index, &left, &top, &right, &bottom)
        if (x >= left && x < right && y >= top && y < bottom)
            return true
    }
    return false
}

; The overlay's lines of text (holes nearby, the area, the next spot) go in the
; window instead of over the game.
PutOverlayLinesInWindow(lines) {
    if (!g_DigWindow)
        return
    text := ""
    for line in lines
        text .= (A_Index > 1 ? "`n" : "") line
    SetShownText(g_DigWindow.controls.dig.overlayInfo, text)
}

ShowOverlayPanel(controls, visible) {
    if (g_DigWindow.shown.Get("overlayPanel", false) != visible) {
        g_DigWindow.shown["overlayPanel"] := visible
        controls.overlayInfo.Visible := visible
    }
}

IsMouseOverDigWindow() {
    MouseGetPos(, , &windowUnderMouse)
    return g_DigWindow && windowUnderMouse = g_DigWindow.gui.Hwnd
}
