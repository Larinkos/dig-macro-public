; ============================================================================
;  dig-macro, based on OpenMacro XTernal
;  SPDX-License-Identifier: AGPL-3.0-only
;  SPDX-FileCopyrightText: (c) 2026 OpenMacro XTernal (@anorexc)
;
;  Licensed under the GNU Affero General Public License, version 3.0 ONLY.
;  Full terms: see the LICENSE file in the project root, or
;  https://www.gnu.org/licenses/agpl-3.0.txt
; ============================================================================
; Draws over Roblox what the macro reads from the world, picks the area the
; macro will dig in, and tests walking to a spot.
#Requires AutoHotkey v2.0
#SingleInstance Force

#Include ..\shared\DigCore.ahk
#Include ..\shared\DigWorld.ahk
#Include ..\shared\DigTurn.ahk
#Include ..\shared\DigWalk.ahk
#Include ..\shared\DigView.ahk
#Include ..\shared\DigArea.ahk
#Include ..\shared\DigAreaSelect.ahk
#Include ..\shared\DigOverlay.ahk

g_Area := LoadArea()
global g_Walking := false

; An arrow or W must never be left held down if the script exits mid-walk.
OnExit((*) => ReleaseGameInputs())

MsgBox("Abre DIG.`n`nF3: mostrar u ocultar el overlay`nF4: marcar el area de excavacion (arrastra sobre el suelo; Esc cancela)`nF5: prueba de caminar (haz clic en el suelo y el personaje camina hasta tenerlo a su alcance)`nF8: salir`n`nRojo: hoyos`nNaranja: otras zonas donde no se puede excavar`nCirculo blanco: alcance (3.2 studs)`nVerde: donde caeria la proxima excavacion`nTurquesa: el area y sus lugares de excavacion`nBlanco: el punto de la prueba de caminar", "DIG Overlay", DIG_MSGBOX_OPTIONS)

F3::ToggleOverlayTool()
F4::SelectAreaTool()
F5::PickWalkTargetTool()
F8::ExitApp()

#HotIf g_Selection
Esc::CancelAreaSelection()
#HotIf

; True when attached, after telling the player why not otherwise.
AttachOverlayTool() {
    try {
        AttachForDig()
        return true
    } catch as err {
        MsgBox(err.Message, "DIG Overlay", DIG_MSGBOX_OPTIONS)
        return false
    }
}

ToggleOverlayTool() {
    if (g_Overlay || AttachOverlayTool())
        ToggleOverlay()
}

; The overlay is needed to see the area while it is dragged.
SelectAreaTool() {
    if (!AttachOverlayTool())
        return
    if (!g_Overlay)
        StartOverlay()
    try {
        StartAreaSelection()
    } catch as err {
        MsgBox(err.Message, "DIG Overlay", DIG_MSGBOX_OPTIONS)
    }
}

PickWalkTargetTool() {
    if (g_Walking || !AttachOverlayTool())
        return
    if (!g_Overlay)
        StartOverlay()
    try {
        StartPointPick(RunWalkTest)
    } catch as err {
        MsgBox(err.Message, "DIG Overlay", DIG_MSGBOX_OPTIONS)
    }
}

; Walks so that the next dig would land on the picked point, and reports how
; close it got. The point stays marked so the green dig spot can be compared.
RunWalkTest(point) {
    global g_Walking, g_OverlayMarker

    g_Walking := true
    g_OverlayMarker := { point: point, text: "Prueba de caminar: caminando..." }
    DllCall("winmm\timeBeginPeriod", "UInt", 1)
    try {
        WaitUntilQpc(QpcMs() + DIG_TURN_SETTLE_MS)
        EnsureShiftLock()
        result := WalkToDigSpot([point[1], point[3]])
        g_OverlayMarker.text := DescribeWalkResult(result)
    } catch as err {
        g_OverlayMarker.text := "Prueba de caminar: " err.Message
    } finally {
        ReleaseGameInputs()
        DllCall("winmm\timeEndPeriod", "UInt", 1)
        g_Walking := false
    }
}

DescribeWalkResult(result) {
    if (result.ok)
        return Format("Prueba de caminar: llego en {} ms; la excavacion caeria a {:.2f} studs del punto blanco", result.ms, result.missStuds)
    if (result.reason = "stuck")
        return "Prueba de caminar: algo bloquea el camino"
    return "Prueba de caminar: tardo demasiado y se detuvo"
}
