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

; Shared state of the memory reader (Process, Read, OffsetsRemote, Memory).
global DIG_ROOT_DIR := RegExReplace(A_LineFile, "\\shared\\[^\\]+$")
; Message boxes stay above Roblox (MB_TOPMOST), which otherwise hides them.
global DIG_MSGBOX_OPTIONS := "0x40000"
global ROBLOX_INSTANCE := "RobloxPlayerBeta.exe"
global STILL_ACTIVE := 259
; Offsets for each Roblox build come from Theo's Offsets (offsets.imtheo.lol,
; dumped with RbxDumperV2); the second address is its mirror.
global OFFSETS_API_BASES := ["https://offsets.imtheo.lol", "https://offsets.femboythighs.org"]
global OFFSETS_PATH := DIG_ROOT_DIR "\settings\offsets.json"
global HTTP_USER_AGENT := "dig-macro"
global H_PROCESS := 0, RBLX_PID := 0, RBLX_BASE := 0, OFFSETS := Map()
global g_CachedPlayers := 0, g_CachedPlayerGui := 0, g_CachedWorkspaceRoot := 0

#Include %A_LineFile%\..\..\library\JSON.ahk
#Include %A_LineFile%\..\Http.ahk
#Include %A_LineFile%\..\Process.ahk
#Include %A_LineFile%\..\Read.ahk
#Include %A_LineFile%\..\OffsetsRemote.ahk
#Include %A_LineFile%\..\Memory.ahk
#Include %A_LineFile%\..\OffsetsRepair.ahk

; Opens Roblox for reading and loads offsets for the running build. Does nothing
; when already attached to the same process.
AttachForDig() {
    global RBLX_PID, RBLX_BASE

    pid := GetRobloxPID()
    if (!pid)
        throw Error("Roblox is not open.")
    if (pid = RBLX_PID && AreOffsetsLoaded())
        return

    ResetRobloxAttachmentState()
    try {
        RBLX_BASE := GetProcessBase(pid)
        RBLX_PID := pid
        LoadOffsetsForDig(GetRunningRobloxVersionHash(pid))
    } catch as err {
        ResetRobloxAttachmentState()
        throw err
    }
}

; The saved copy is used while Roblox stays on its build, so the feed is only
; downloaded, checked and repaired once per Roblox update.
LoadOffsetsForDig(versionHash) {
    saved := ReadSavedOffsets()
    if (saved && OffsetsFeedVersion(saved) = versionHash) {
        ApplyParsedOffsets(saved)
        if (TestOffsetsInMemory() && OFFSETS.Has("FrameVisible") && OFFSETS.Has("AbsoluteSize"))
            return
    }

    fetched := BuildOffsets.Get(versionHash)
    if (!fetched.parsed)
        throw Error("No offsets yet for Roblox version " versionHash ". Try again in a few minutes.")
    ApplyParsedOffsets(fetched.parsed)
    if (!TestOffsetsInMemory())
        throw Error("The offsets do not match this Roblox version.")
    RepairOffsets(fetched.parsed, saved)
    SaveOffsetsFile(fetched.parsed)
}

HasName(names, name) {
    for each in names {
        if (each = name)
            return true
    }
    return false
}

; Runs one PowerShell command out of sight and returns its exit code. Paths in
; it go between single quotes, through QuoteForPowerShell.
RunPowerShell(command) {
    return RunWait('powershell.exe -NoProfile -NonInteractive -Command "' command '"', , "Hide")
}

QuoteForPowerShell(text) {
    return "'" StrReplace(text, "'", "''") "'"
}

IsSameRobloxAttached() {
    return IsAttachedRobloxRunning() && AreOffsetsLoaded()
}

; Asked of the open handle: looking Roblox up by name lists every process, which
; took 12 ms on one PC, longer than a whole dig tick.
IsAttachedRobloxRunning() {
    if (!H_PROCESS || !DllCall("GetExitCodeProcess", "Ptr", H_PROCESS, "UInt*", &exitCode := 0))
        return false
    return exitCode = STILL_ACTIVE
}

; Milliseconds from the high resolution counter, as a float. A_TickCount only
; moves every ~15.6 ms, which is about the time the bar takes to cross the sweet spot.
QpcMs() {
    static frequency := 0
    if (!frequency)
        DllCall("QueryPerformanceFrequency", "Int64*", &frequency)
    DllCall("QueryPerformanceCounter", "Int64*", &counter := 0)
    return counter * 1000.0 / frequency
}

; Every key the scripts hold down, released if still held: on stop, on exit and
; after an error, so none is ever left pressed. sc011 and sc01F are W and S.
ReleaseGameInputs() {
    for key in ["LButton", "Left", "Right", "sc011", "sc01F"] {
        if (GetKeyState(key))
            Send("{" key " up}")
    }
}

; F1 can stop the dig run while a tick is in the middle of a turn, a walk, a
; sale or a horn; the tick would then carry on with the run gone. Every wait
; checks for that and throws DigStopped, which the tick swallows. Only set
; while a tick runs, so other users of these waits are unaffected.
global g_DigStopRequested := false
; With the system timer at 1 ms during a run, Windows' Sleep wakes within about
; 2 ms.
global WAIT_SPIN_MS := 3
global WAIT_SLEEP_PIECE_MS := 10

class DigStopped extends Error {
}

ThrowIfDigStopped() {
    if (g_DigStopRequested)
        throw DigStopped("Stopped.")
}

; Sleeps most of the wait and busy waits only the last WAIT_SPIN_MS. A wait spun
; whole held a CPU core at full load for as long as it lasted (up to 30 s for a
; horn), which slowed the game on weaker PCs. AutoHotkey's Sleep wakes up to 15
; ms late, so Windows' Sleep is used, in short pieces between which hotkeys and
; timers still run.
WaitUntilQpc(targetMs) {
    ThrowIfDigStopped()
    while ((remaining := targetMs - QpcMs()) > WAIT_SPIN_MS) {
        DllCall("Sleep", "UInt", Floor(Min(remaining - WAIT_SPIN_MS, WAIT_SLEEP_PIECE_MS)))
        ThrowIfDigStopped()
    }
    while (QpcMs() < targetMs)
        continue
}

; Sleep for waits too long to busy wait.
SleepUnlessStopped(ms) {
    ThrowIfDigStopped()
    Sleep(ms)
    ThrowIfDigStopped()
}
