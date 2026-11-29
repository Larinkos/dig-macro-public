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
#SingleInstance Force

#Include shared\DigCore.ahk
#Include shared\DigGame.ahk
#Include shared\DigAim.ahk
#Include shared\DigWorld.ahk
#Include shared\DigTurn.ahk
#Include shared\DigWalk.ahk
#Include shared\DigView.ahk
#Include shared\DigArea.ahk
#Include shared\DigAreaPlan.ahk
#Include shared\DigAreaSelect.ahk
#Include shared\DigOverlay.ahk
#Include shared\DigShowcase.ahk
#Include shared\DigSell.ahk
#Include shared\DigHotbar.ahk
#Include shared\DigHorn.ahk
#Include shared\DigTotem.ahk
#Include shared\DigGear.ahk
#Include shared\DigReconnect.ahk
#Include shared\DigDiscord.ahk
#Include shared\DigCharm.ahk
#Include shared\DigChisel.ahk
#Include shared\DigPerf.ahk
#Include shared\DigMacro.ahk
#Include shared\DigWindow.ahk
#Include shared\DigChiselPanel.ahk
#Include shared\DigUpdate.ahk
#Include shared\DigUpdateInstall.ahk

; A click, an arrow or W/S must never be left held down if the script exits.
OnExit((*) => ReleaseGameInputs())
OnExit((*) => SaveDigSettings())

g_Area := LoadArea()
LoadDigSettings()
g_OverlayExtraLayers.Push(DrawSellButtonLayer)
g_OverlayTextSink := PutOverlayLinesInWindow

CreateDigWindow()
ReportUpdateStarted()
StartUpdateCheck()

F1::ToggleActiveMode()
F2::ToggleDigCalibration()
F3::ToggleMacroOverlay()
F4::SelectMacroArea()
F5::ClearMacroArea()
F8::ExitApp()

#HotIf g_Selection
Esc::CancelAreaSelection()
#HotIf

; While a charm is being chosen, a click on the game picks the card under it
; instead of reaching the game.
#HotIf g_CharmPicking && !IsMouseOverDigWindow()
LButton::PickCharmAtCursor()
#HotIf g_CharmPicking
Esc::CancelCharmPick()
#HotIf
