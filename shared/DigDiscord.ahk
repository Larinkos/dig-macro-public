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

; Discord webhook: each dig run posts a status message and edits it every
; minute, so one that stops updating shows the macro is no longer working. A
; report goes out on a set interval, and a Secret dug, a reconnect and a stop
; with a problem each get a message of their own. Discord is best effort: a
; failed message never holds up or stops the macro.

global DISCORD_WEBHOOK_PATTERN := "i)^https://(?:ptb\.|canary\.)?discord(?:app)?\.com/api/webhooks/\d+/[\w-]+$"
global DISCORD_STATUS_MS := 60000
global DISCORD_DEFAULT_REPORT_MINUTES := 30
global DISCORD_MONEY_WINDOW_MS := 3600000
global DISCORD_COLOR_RUNNING := 0x107C10
global DISCORD_COLOR_STOPPED := 0x808080
global DISCORD_COLOR_PROBLEM := 0xB00000
global DISCORD_COLOR_INFO := 0x0067C0
global DISCORD_COLOR_SECRET := 0xF1C40F

global g_DiscordWebhook := ""
; 0 sends no reports.
global g_DiscordReportMinutes := DISCORD_DEFAULT_REPORT_MINUTES

global DISCORD_SETTINGS_TEXT := "Discord: a status message that updates every minute, a report on the interval below, each Secret, reconnects and problems. Paste a channel webhook URL (channel settings, Integrations):"
global DISCORD_URL_PROBLEM := "This is not a Discord webhook URL."
global DISCORD_REPORT_FIELD_WIDTH := 60

IsDiscordWebhook(url) {
    return RegExMatch(url, DISCORD_WEBHOOK_PATTERN) > 0
}

AddDiscordSettings(dialog) {
    dialog.AddText("w" DIG_SETTINGS_TEXT_WIDTH, DISCORD_SETTINGS_TEXT)
    url := dialog.AddEdit("xp y+6 w" DIG_SETTINGS_TEXT_WIDTH " r1", g_DiscordWebhook)
    problem := dialog.AddText("xp y+4 w" DIG_SETTINGS_TEXT_WIDTH " Hidden " DIG_WINDOW_PROBLEM_COLOR, DISCORD_URL_PROBLEM)
    url.OnEvent("Change", (control, *) => OnDiscordUrlChanged(control, problem))
    dialog.AddText("xp y+10 Section", "Report every")
    minutes := dialog.AddEdit("x+6 yp-3 w" DISCORD_REPORT_FIELD_WIDTH " Number", g_DiscordReportMinutes)
    minutes.OnEvent("Change", (control, *) => OnDiscordReportChanged(control))
    dialog.AddText("x+6 ys", "minutes (0: no reports)")
    sendButton := dialog.AddButton("xs y+12", "Send status")
    sendButton.OnEvent("Click", (*) => OnSendStatusClicked())
}

; An address that is not a webhook is not kept, so nothing is sent to it.
OnDiscordUrlChanged(control, problem) {
    global g_DiscordWebhook

    url := Trim(control.Text)
    valid := url = "" || IsDiscordWebhook(url)
    problem.Visible := !valid
    g_DiscordWebhook := valid ? url : ""
    SaveDigSettings()
}

OnDiscordReportChanged(control) {
    global g_DiscordReportMinutes

    if (!IsInteger(control.Text))
        return
    g_DiscordReportMinutes := Integer(control.Text)
    SaveDigSettings()
}

OnSendStatusClicked() {
    if (g_DiscordWebhook = "") {
        ShowDigProblem("Paste a Discord webhook URL in Settings first.")
        return
    }
    SendDiscordStatusNow()
}

; Kept in DigRun.discord for the length of a run.
NewDiscordRun() {
    return { messageId: "", startedAt: A_TickCount, statusAt: A_TickCount, reportAt: A_TickCount + g_DiscordReportMinutes * 60000
        , reportedCompleted: 0, lastDigUnix: 0, money: [] }
}

StartDiscordStatus(run) {
    if (g_DiscordWebhook = "")
        return
    SampleMoney(run.discord)
    discord := run.discord
    PostDiscord(StatusEmbed(run, "Running", DISCORD_COLOR_RUNNING), (request) => KeepStatusMessage(request, discord))
}

KeepStatusMessage(request, discord) {
    try {
        if (request.Status = 200)
            discord.messageId := JSON.parse(request.ResponseText)["id"]
    } catch {
        return
    }
}

; From the dig tick, so it never cuts into a click timed to the millisecond.
UpdateDiscordIfDue(run) {
    discord := run.discord
    if (g_DiscordWebhook = "" || A_TickCount - discord.statusAt < DISCORD_STATUS_MS)
        return
    discord.statusAt := A_TickCount
    SampleMoney(discord)
    EditDiscordStatus(run, "Running", DISCORD_COLOR_RUNNING)
    if (g_DiscordReportMinutes > 0 && A_TickCount >= discord.reportAt)
        SendDiscordReport(run)
}

EditDiscordStatus(run, state, color) {
    if (g_DiscordWebhook = "" || run.discord.messageId = "")
        return
    SendDiscord("PATCH", g_DiscordWebhook "/messages/" run.discord.messageId, StatusEmbed(run, state, color), "")
}

; A stop with a problem gets a message of its own, since an edit does not notify.
NotifyDiscordProblem(run, reason) {
    EditDiscordStatus(run, "Stopped", DISCORD_COLOR_PROBLEM)
    PostDiscord({ title: "DIG Macro stopped", description: reason, color: DISCORD_COLOR_PROBLEM }, "")
}

NoteDigForDiscord(run, result) {
    if (result != "completed")
        return
    run.discord.lastDigUnix := UnixNow()
    if (run.digRarity = "Secret")
        PostDiscord({ title: "Secret dug!", description: "Dig " run.completed " of this run was a Secret.", color: DISCORD_COLOR_SECRET }, "")
}

NotifyDiscord(title, color) {
    if (g_DiscordWebhook != "")
        PostDiscord({ title: title, color: color }, "")
}

SendDiscordReport(run) {
    discord := run.discord
    minutes := g_DiscordReportMinutes
    text := Format("{} digs in the last {} min, {} in this run.", run.completed - discord.reportedCompleted, minutes, run.completed)
    PostDiscord({ title: "Report", description: text "`n" FormatMoneyGain(discord.money), color: DISCORD_COLOR_INFO }, "")
    discord.reportedCompleted := run.completed
    discord.reportAt := A_TickCount + minutes * 60000
}

; From Settings: the current run's status, or that the macro is not digging.
SendDiscordStatusNow() {
    if (DigRun) {
        SampleMoney(DigRun.discord)
        PostDiscord(StatusEmbed(DigRun, "Running", DISCORD_COLOR_RUNNING), ConfirmDiscordSent)
        return
    }
    PostDiscord({ title: "DIG Macro: not digging", description: "The macro is open and stopped.", color: DISCORD_COLOR_STOPPED }, ConfirmDiscordSent)
}

ConfirmDiscordSent(request) {
    if (request.Status >= 200 && request.Status < 300) {
        ShowDigStatus("Status sent to Discord.")
        return
    }
    ShowDigProblem("Discord refused the message (HTTP " request.Status "). Check the webhook URL in Settings.")
}

StatusEmbed(run, state, color) {
    discord := run.discord
    lastDig := discord.lastDigUnix ? "<t:" discord.lastDigUnix ":R>" : "None yet"
    fields := [StatusField("Done", run.completed), StatusField("Lost", run.lost), StatusField("Skipped", run.skipped)
        , StatusField("Sold", run.sold), StatusField("Running for", FormatDuration(A_TickCount - discord.startedAt)), StatusField("Last dig", lastDig)]
    description := "Updated <t:" UnixNow() ":R>`n" FormatMoneyGain(discord.money)
    return { title: "DIG Macro: " state, description: description, color: color, fields: fields }
}

StatusField(name, value) {
    return { name: name, value: String(value), inline: JSON.true }
}

; Money gained over the last hour of samples, or since the run began.
FormatMoneyGain(samples) {
    if (samples.Length < 2)
        return ""
    first := samples[1]
    last := samples[samples.Length]
    gain := last.money - first.money
    sign := (gain < 0) ? "-" : "+"
    return Format("Money: $ {} ({}$ {} in the last {} min)", FormatMoney(last.money), sign, FormatMoney(Abs(gain)), Round((last.at - first.at) / 60000))
}

SampleMoney(discord) {
    try {
        money := ReadMoney()
    } catch {
        money := ""
    }
    if (money = "")
        return
    discord.money.Push({ at: A_TickCount, money: money })
    while (A_TickCount - discord.money[1].at > DISCORD_MONEY_WINDOW_MS)
        discord.money.RemoveAt(1)
}

; onDone gets the request once Discord answers; "" when nothing waits on it.
PostDiscord(embed, onDone) {
    SendDiscord("POST", g_DiscordWebhook "?wait=true", embed, onDone)
}

SendDiscord(method, url, embed, onDone) {
    if (g_DiscordWebhook = "")
        return
    options := { headers: Map("Content-Type", "application/json; charset=utf-8"), body: JSON.stringify({ embeds: [embed] }) }
    if (onDone)
        options.onDone := onDone
    SendHttpAsync(method, url, options)
}

UnixNow() {
    return DateDiff(A_NowUTC, "19700101", "Seconds")
}

FormatDuration(ms) {
    minutes := ms // 60000
    if (minutes < 60)
        return minutes " min"
    return Format("{} h {:02} min", minutes // 60, Mod(minutes, 60))
}
