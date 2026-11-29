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

; Once per start, asks GitHub for the latest release of the releases
; repository. A release is tagged like v0.2.0 and carries the macro as
; UPDATE_ZIP_NAME. The answer is awaited on a timer, so a slow or blocked
; connection never holds the window up.

; An update checks this line in the downloaded copy (see CheckStagedVersion),
; so it keeps this form.
global DIG_VERSION := "0.4.3"
global UPDATE_RELEASES_PAGE := "https://github.com/Larinkos/dig-macro-public/releases/latest"
global UPDATE_RELEASE_API := "https://api.github.com/repos/Larinkos/dig-macro-public/releases/latest"
global UPDATE_ZIP_NAME := "dig-macro.zip"

; { version, zipUrl } of a newer release once one is found; zipUrl is "" when
; the release carries no UPDATE_ZIP_NAME.
global g_NewerRelease := ""

StartUpdateCheck() {
    SendHttpAsync("GET", UPDATE_RELEASE_API, { headers: Map("Accept", "application/vnd.github+json"), onDone: TakeLatestRelease })
}

TakeLatestRelease(request) {
    global g_NewerRelease

    try {
        if (request.Status != 200)
            return
        release := JSON.parse(request.ResponseText)
        version := RegExReplace(release["tag_name"], "^v")
        zipUrl := FindReleaseZip(release["assets"])
    } catch {
        return
    }
    if (!IsNewerVersion(version, DIG_VERSION))
        return
    g_NewerRelease := { version: version, zipUrl: zipUrl }
    if (DigRun = "" && ChiselRun = "")
        ShowDigStatus("Version " version " is available.")
}

FindReleaseZip(assets) {
    for asset in assets {
        if (asset["name"] = UPDATE_ZIP_NAME)
            return asset["browser_download_url"]
    }
    return ""
}

; Versions are major.minor.patch; one in any other form is never newer.
IsNewerVersion(version, current) {
    if (!RegExMatch(version, "^(\d+)\.(\d+)\.(\d+)$", &newer) || !RegExMatch(current, "^(\d+)\.(\d+)\.(\d+)$", &now))
        return false
    Loop 3 {
        if (Integer(newer[A_Index]) != Integer(now[A_Index]))
            return Integer(newer[A_Index]) > Integer(now[A_Index])
    }
    return false
}

AddVersionInfo(dialog) {
    dialog.AddText("w" DIG_SETTINGS_TEXT_WIDTH " y+12", "Version " DIG_VERSION)
    if (g_NewerRelease)
        dialog.AddLink("w" DIG_SETTINGS_TEXT_WIDTH, 'Version ' g_NewerRelease.version ' is available: <a href="' UPDATE_RELEASES_PAGE '">download it</a>.')
}
