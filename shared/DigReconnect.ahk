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

; Auto-reconnect: Roblox's Disconnected prompt is answered with its Reconnect
; button, which returns to the same server (private ones too) inside the same
; Roblox process. DIG puts the character back where it left.

global RECONNECT_PROMPT_PATH := ["RobloxPromptGui", "promptOverlay", "ErrorPrompt"]
global RECONNECT_BUTTON_PATH := ["MessageArea", "ErrorFrame", "ButtonArea", "ReconnectButton"]
global RECONNECT_MESSAGE_PATH := ["MessageArea", "ErrorFrame", "ErrorMessage"]
; Reconnecting at once got the player kicked 6 s later with "Data folder
; corrupted" (error 267), a prompt with no Reconnect button. DIG needs time to
; let go of the old session first; this wait is a guess, not yet measured.
global RECONNECT_WAIT_MS := 60000
global RECONNECT_COUNTDOWN_MS := 1000
; A rejoin that has not loaded the character by then is clicked again.
global RECONNECT_LOAD_TIMEOUT_MS := 90000
global RECONNECT_MAX_ATTEMPTS := 5
global RECONNECT_POLL_MS := 500
; The hotbar fills in after the character appears (it was still empty when the
; character loaded), and the game refused the shovel for a while after that.
global RECONNECT_HOTBAR_TIMEOUT_MS := 60000
global RECONNECT_SETTLE_MS := 8000

; The Disconnected prompt, or 0 while connected.
FindDisconnectPrompt() {
    dataModel := GetDataModel()
    if (!dataModel)
        return 0
    coreGui := FindChildByClass(dataModel, "CoreGui")
    prompt := coreGui ? FindChildPath(coreGui, RECONNECT_PROMPT_PATH) : 0
    return (prompt && ReadGuiVisible(prompt) = 1) ? prompt : 0
}

; Clicks Reconnect until the character is back, then takes the shovel out
; again. Throws when it does not come back or the prompt offers no Reconnect.
; False when the macro was stopped while waiting.
ReconnectToServer(prompt, shovelName) {
    Loop RECONNECT_MAX_ATTEMPTS {
        message := ReadPromptMessage(prompt)
        LogDigEvent("disconnected", "", [StrReplace(message, ",", ";")])
        button := FindChildPath(prompt, RECONNECT_BUTTON_PATH)
        if (!button)
            throw Error("Roblox cannot reconnect: " message)
        if (!WaitBeforeReconnect(A_Index))
            return false
        rect := ReadGuiRect(button)
        if (!rect)
            throw Error("Cannot find the Reconnect button. Roblox may have updated.")
        ClickGuiRect(rect)
        if (WaitForRejoin()) {
            LogDigEvent("reconnected", "", [A_Index])
            TakeShovelOutAfterRejoin(shovelName)
            return true
        }
        prompt := FindDisconnectPrompt()
        if (!prompt)
            throw Error("Could not reconnect: the game did not load.")
    }
    throw Error("Could not reconnect after " RECONNECT_MAX_ATTEMPTS " attempts.")
}

ReadPromptMessage(prompt) {
    return Trim(RegExReplace(ReadGuiText(FindChildPath(prompt, RECONNECT_MESSAGE_PATH)), "\s+", " "))
}

; False when the macro is stopped during the wait.
WaitBeforeReconnect(attempt) {
    deadline := A_TickCount + RECONNECT_WAIT_MS
    while (A_TickCount < deadline) {
        if (!DigRun)
            return false
        ShowDigStatus("Disconnected. Reconnecting in " Ceil((deadline - A_TickCount) / 1000) " s (attempt " attempt ")...")
        SleepUnlessStopped(RECONNECT_COUNTDOWN_MS)
    }
    return DigRun != ""
}

; True once the prompt is gone and the character and hotbar of the new server
; are in memory; false when the prompt comes back or the load runs out of time.
WaitForRejoin() {
    deadline := A_TickCount + RECONNECT_LOAD_TIMEOUT_MS
    left := false
    while (A_TickCount < deadline) {
        SleepUnlessStopped(RECONNECT_POLL_MS)
        if (FindDisconnectPrompt()) {
            if (left)
                return false
            continue
        }
        left := true
        if (GetCharacter() && FindChildPath(FindPlayerGui(), HOTBAR_PATH))
            return true
    }
    return false
}

TakeShovelOutAfterRejoin(shovelName) {
    slot := WaitForHotbarItem(shovelName)
    if (!slot)
        throw Error("Reconnected, but the shovel did not show up in the hotbar.")
    ShowDigStatus("Reconnected. Waiting for the game to finish loading...")
    SleepUnlessStopped(RECONNECT_SETTLE_MS)
    if (!EquipHotbarItem(slot))
        throw Error("Reconnected, but could not take the shovel out of the hotbar.")
    MoveCursorToRobloxCentre()
    EnsureShiftLock()
    RequireNearArea()
}

; The hotbar slot holding toolName once it shows up, or "" on timeout.
WaitForHotbarItem(toolName) {
    deadline := A_TickCount + RECONNECT_HOTBAR_TIMEOUT_MS
    while (A_TickCount < deadline) {
        slot := FindHotbarItem(ReadHotbar(), toolName)
        if (slot)
            return slot
        SleepUnlessStopped(RECONNECT_POLL_MS)
    }
    return ""
}
