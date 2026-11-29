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

; The Update button: downloads the newer release into UPDATE_DIR, checks that it
; is the version announced and that it loads, puts each of its top-level files
; and folders in place of the current one (kept in UPDATE_BACKUP_DIR), then
; starts it. The running macro stays in memory and waits for the new one to
; report it started; if it does not, the old files go back. settings/ is the
; user's and is only filled in, never replaced.
;
; A new version must keep ReportUpdateStarted, or every update to it is rolled
; back. UPDATE_DIR, with the previous version's files, stays until the next
; update clears it.

global UPDATE_DIR := DIG_ROOT_DIR "\update"
global UPDATE_STAGE_DIR := UPDATE_DIR "\staged"
global UPDATE_BACKUP_DIR := UPDATE_DIR "\backup"
global UPDATE_STARTED_FILE := UPDATE_DIR "\started"
; The folder at the top of the release ZIP.
global UPDATE_ZIP_ROOT := "dig-macro"
global UPDATE_USER_DIR := "settings"
global UPDATE_STARTED_ARG := "--updated"
global UPDATE_START_TIMEOUT_MS := 30000
global UPDATE_START_POLL_MS := 250

global g_Updating := false

IsUpdateReady() {
    return g_NewerRelease && g_NewerRelease.zipUrl != ""
}

InstallUpdate() {
    global g_Updating

    if (g_Updating || DigRun || ChiselRun || !IsUpdateReady())
        return
    g_Updating := true
    RefreshDigWindow()
    release := g_NewerRelease
    try {
        swap := SwapInUpdate(StageUpdate(release), release.version)
    } catch as err {
        EndFailedUpdate("Could not update: " err.Message)
        return
    }
    if (StartUpdatedMacro(release.version))
        ExitApp()
    try {
        RollBackSwap(swap)
    } catch as err {
        EndFailedUpdate("Version " release.version " did not start, and the files of " DIG_VERSION " could not be put back (" err.Message "). They are in " UPDATE_BACKUP_DIR ".")
        return
    }
    EndFailedUpdate("Version " release.version " did not start, so " DIG_VERSION " was kept.")
}

EndFailedUpdate(reason) {
    global g_Updating

    g_Updating := false
    ShowDigProblem(reason " It can be downloaded under Info in Settings.")
}

; The folder holding the new version, downloaded, unpacked and checked.
StageUpdate(release) {
    ShowDigStatus("Downloading version " release.version "...")
    if (DirExist(UPDATE_DIR))
        DirDelete(UPDATE_DIR, true)
    DirCreate(UPDATE_STAGE_DIR)
    zipPath := UPDATE_DIR "\" UPDATE_ZIP_NAME
    DownloadToFile(release.zipUrl, zipPath)
    ShowDigStatus("Checking version " release.version "...")
    UnpackZip(zipPath, UPDATE_STAGE_DIR)
    programDir := UPDATE_STAGE_DIR "\" UPDATE_ZIP_ROOT
    CheckStagedVersion(programDir, release.version)
    CheckStagedLoads(programDir, release.version)
    return programDir
}

DownloadToFile(url, path) {
    request := SendHttpRequest("GET", url)
    if (request.Status != 200)
        throw Error("the download failed (HTTP " request.Status ").")
    stream := ComObject("ADODB.Stream")
    stream.Type := 1
    stream.Open()
    stream.Write(request.ResponseBody)
    stream.SaveToFile(path, 2)
    stream.Close()
}

UnpackZip(zipPath, destination) {
    command := Format("Expand-Archive -LiteralPath {} -DestinationPath {} -Force", QuoteForPowerShell(zipPath), QuoteForPowerShell(destination))
    if (RunPowerShell(command) != 0)
        throw Error("the download could not be unpacked.")
}

CheckStagedVersion(programDir, version) {
    path := programDir "\shared\DigUpdate.ahk"
    if (!FileExist(programDir "\" A_ScriptName) || !FileExist(path))
        throw Error("the download is not a complete copy of the macro.")
    if (!RegExMatch(FileRead(path, "UTF-8"), 'm)^global DIG_VERSION := "([^"]+)"', &staged) || staged[1] != version)
        throw Error("the download is not version " version ".")
}

CheckStagedLoads(programDir, version) {
    script := programDir "\" A_ScriptName
    exitCode := RunWait('"' A_AhkPath '" /ErrorStdOut /validate "' script '"', programDir, "Hide")
    if (exitCode != 0)
        throw Error("version " version " does not load on this PC.")
}

; { backedUp, installed }: the top-level names moved, for RollBackSwap. A failed
; move puts everything back before the error goes on.
SwapInUpdate(programDir, version) {
    ShowDigStatus("Installing version " version "...")
    DirCreate(UPDATE_BACKUP_DIR)
    swap := { backedUp: [], installed: [] }
    try {
        Loop Files, programDir "\*", "FD" {
            if (A_LoopFileName = UPDATE_USER_DIR) {
                AddMissingFiles(A_LoopFileFullPath, DIG_ROOT_DIR "\" A_LoopFileName)
                continue
            }
            SwapInItem(A_LoopFileName, A_LoopFileFullPath, swap)
        }
    } catch as err {
        RollBackSwap(swap)
        throw Error("the macro's folder cannot be changed (" err.Message ").")
    }
    return swap
}

SwapInItem(name, stagedPath, swap) {
    target := DIG_ROOT_DIR "\" name
    if (FileExist(target)) {
        MovePath(target, UPDATE_BACKUP_DIR "\" name)
        swap.backedUp.Push(name)
    }
    MovePath(stagedPath, target)
    swap.installed.Push(name)
}

RollBackSwap(swap) {
    for name in swap.installed
        DeletePath(DIG_ROOT_DIR "\" name)
    for name in swap.backedUp
        MovePath(UPDATE_BACKUP_DIR "\" name, DIG_ROOT_DIR "\" name)
}

AddMissingFiles(stagedDir, targetDir) {
    Loop Files, stagedDir "\*", "FR" {
        target := targetDir SubStr(A_LoopFileFullPath, StrLen(stagedDir) + 1)
        if (FileExist(target))
            continue
        SplitPath(target, , &parentDir)
        DirCreate(parentDir)
        FileCopy(A_LoopFileFullPath, target)
    }
}

MovePath(source, target) {
    if (InStr(FileExist(source), "D"))
        DirMove(source, target)
    else
        FileMove(source, target)
}

DeletePath(path) {
    if (InStr(FileExist(path), "D"))
        DirDelete(path, true)
    else if (FileExist(path))
        FileDelete(path)
}

; True once the new version reports it started; it is closed when it does not.
StartUpdatedMacro(version) {
    ShowDigStatus("Starting version " version "...")
    try {
        Run('"' A_AhkPath '" /force "' A_ScriptFullPath '" ' UPDATE_STARTED_ARG, A_ScriptDir, , &pid)
    } catch {
        return false
    }
    deadline := A_TickCount + UPDATE_START_TIMEOUT_MS
    while (A_TickCount < deadline && ProcessExist(pid)) {
        if (FileExist(UPDATE_STARTED_FILE))
            return true
        Sleep(UPDATE_START_POLL_MS)
    }
    ProcessClose(pid)
    return false
}

; Called once the window is up. Started by StartUpdatedMacro, the macro tells
; the old copy waiting on it that it loaded.
ReportUpdateStarted() {
    if (A_Args.Length && A_Args[1] = UPDATE_STARTED_ARG)
        FileAppend("", UPDATE_STARTED_FILE)
}
