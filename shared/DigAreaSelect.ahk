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

; Picking the dig area by dragging over the game. A nearly invisible window
; (alpha 1 of 255) covers the Roblox client area to take the mouse, since the
; overlay's transparent pixels let clicks through to the game.

global WM_SETCURSOR := 0x20
global WM_MOUSEMOVE := 0x200
global WM_LBUTTONDOWN := 0x201
global WM_LBUTTONUP := 0x202
global IDC_CROSS := 32515

global g_Area := ""
global g_Selection := ""

StartAreaSelection() {
    StartGroundCapture("area", "")
}

; One click on the ground, handed to onPick as [x, y, z].
StartPointPick(onPick) {
    StartGroundCapture("point", onPick)
}

; The camera is read once: the game gets no mouse input while the window covers
; it, so the view stays put for the whole drag.
StartGroundCapture(mode, onPick) {
    global g_Selection

    if (g_Selection)
        return
    view := ReadCameraView()
    if (!view)
        throw Error("Cannot read the camera.")
    captureGui := Gui("+AlwaysOnTop -Caption +ToolWindow -DPIScale")
    captureGui.BackColor := "000000"
    g_Selection := { gui: captureGui, view: view, groundY: ReadRootFrame().position[2] - DIG_ROOT_TO_GROUND
        , start: "", current: "", mode: mode, onPick: onPick }
    captureGui.Show(Format("x{} y{} w{} h{}", view.clientX, view.clientY, view.clientWidth, view.clientHeight))
    WinSetTransparent(1, captureGui)
    for message, handler in SelectionHandlers()
        OnMessage(message, handler)
}

CancelAreaSelection() {
    global g_Selection

    if (!g_Selection)
        return
    for message, handler in SelectionHandlers()
        OnMessage(message, handler, 0)
    DllCall("ReleaseCapture")
    g_Selection.gui.Destroy()
    g_Selection := ""
    WinActivate("ahk_exe " ROBLOX_INSTANCE)
}

SelectionHandlers() {
    static handlers := Map(WM_SETCURSOR, SelectionSetCursor, WM_MOUSEMOVE, SelectionMouseMove
        , WM_LBUTTONDOWN, SelectionMouseDown, WM_LBUTTONUP, SelectionMouseUp)
    return handlers
}

; The area being dragged, or "" before the drag starts or when a corner is
; above the horizon.
SelectionPreviewArea() {
    if (!g_Selection || g_Selection.mode != "area" || !g_Selection.start || !g_Selection.current)
        return ""
    return NewAreaFromCorners(g_Selection.start, g_Selection.current, g_Selection.view)
}

IsSelectionWindow(hwnd) {
    return g_Selection && hwnd = g_Selection.gui.Hwnd
}

SelectionGroundPoint(lParam) {
    x := lParam & 0xFFFF
    y := (lParam >> 16) & 0xFFFF
    return ClientToGround(g_Selection.view, x, y, g_Selection.groundY)
}

SelectionSetCursor(wParam, lParam, msg, hwnd) {
    if (!IsSelectionWindow(wParam))
        return
    DllCall("SetCursor", "Ptr", DllCall("LoadCursor", "Ptr", 0, "Ptr", IDC_CROSS, "Ptr"))
    return true
}

SelectionMouseDown(wParam, lParam, msg, hwnd) {
    if (!IsSelectionWindow(hwnd))
        return
    g_Selection.start := SelectionGroundPoint(lParam)
    g_Selection.current := g_Selection.start
    DllCall("SetCapture", "Ptr", hwnd)
}

SelectionMouseMove(wParam, lParam, msg, hwnd) {
    if (!IsSelectionWindow(hwnd) || !g_Selection.start)
        return
    point := SelectionGroundPoint(lParam)
    if (point)
        g_Selection.current := point
}

; A drag too small to dig in is ignored, so the player can simply drag again.
; A picked point is handed over from a new thread, once the window is gone.
SelectionMouseUp(wParam, lParam, msg, hwnd) {
    global g_Area

    if (!IsSelectionWindow(hwnd))
        return
    DllCall("ReleaseCapture")
    if (g_Selection.mode = "point") {
        point := g_Selection.start
        onPick := g_Selection.onPick
        CancelAreaSelection()
        if (point)
            SetTimer(() => onPick(point), -1)
        return
    }
    area := SelectionPreviewArea()
    g_Selection.start := ""
    if (!area || !IsAreaUsable(area))
        return
    SaveArea(area)
    g_Area := area
    CancelAreaSelection()
}
