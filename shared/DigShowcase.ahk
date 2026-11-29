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

; Showcase mode: black boxes over what identifies the player in a recording,
; the name tag over their character (name, title and badges), the server region
; and place version labels in the bottom corners, and the titles of the
; Equipment Bag, Journal and Bank.

; About one frame at 60 FPS, so the box keeps up with the name tag while the
; camera turns.
global SHOWCASE_FRAME_MS := 15
global SHOWCASE_ATTACH_RETRY_MS := 3000
; The name tag is a 4 x 2 stud BillboardGui centred 3.8 studs above the
; HumanoidRootPart, measured in the game.
global SHOWCASE_TAG_SIZE_STUDS := [4, 2]
global SHOWCASE_TAG_HEIGHT_STUDS := 3.8
; Extra on each side of a box, as a share of its size, for the text outlines and
; for a frame where the camera moved after the box was placed.
global SHOWCASE_TAG_MARGIN := 0.2
global SHOWCASE_LABEL_MARGIN_PIXELS := 3
global SHOWCASE_LABELS_PATH := ["PlaceVersion"]
global SHOWCASE_LABEL_NAMES := ["PlaceVersion", "ServerRegion"]
global SHOWCASE_WINDOWS_PATH := ["HUD", "Frame"]
global SHOWCASE_NAMED_WINDOWS := ["Equipment", "Journal", "Bank"]
global SHOWCASE_WINDOW_TITLE_NAME := "Username"
; A first guess at how far an opening window grows in one frame, as a share of
; its size, on each side.
global SHOWCASE_MOVING_GROWTH := 0.25
; Two reads 15 ms apart can land on the same game frame below ~65 FPS, so a
; window counts as still only after this long unchanged, a few frames even at
; 20 FPS.
global SHOWCASE_STILL_MS := 200
; A first guess at how far the title moves, as a share of its window's size, in
; the first frames of the closing animation.
global SHOWCASE_TITLE_REACH := 0.15
global SHOWCASE_BLACK := 0xFF000000

global g_Showcase := ""

StartShowcase() {
    global g_Showcase

    if (g_Showcase)
        return
    g_Showcase := NewOverlayWindow()
    g_Showcase.nextAttach := 0
    g_Showcase.attachProblem := ""
    SetTimer(DrawShowcaseFrame, SHOWCASE_FRAME_MS)
}

StopShowcase() {
    global g_Showcase

    SetTimer(DrawShowcaseFrame, 0)
    if (!g_Showcase)
        return
    CloseOverlayWindow(g_Showcase)
    g_Showcase := ""
}

DrawShowcaseFrame() {
    showcase := g_Showcase
    if (!showcase)
        return
    showcase.drawing := true
    try
        PaintShowcaseFrame(showcase)
    finally
        EndOverlayFrame(showcase)
}

PaintShowcaseFrame(showcase) {
    view := IsShowcaseAttached(showcase) ? ReadCameraView() : 0
    if (!view) {
        HideOverlayWindow(showcase)
        return
    }
    PlaceOverlay(showcase, view)
    ClearCanvas(showcase.canvas)
    for box in ShowcaseBoxes(view)
        FillCanvasBlack(showcase.canvas, box)
    PresentOverlay(showcase, view)
}

; Showcase can be on before anything else attached to Roblox, or while Roblox
; restarts, so it attaches by itself, retrying now and then.
IsShowcaseAttached(showcase) {
    if (IsSameRobloxAttached())
        return true
    if (!GetRobloxPID() || A_TickCount < showcase.nextAttach)
        return false
    showcase.nextAttach := A_TickCount + SHOWCASE_ATTACH_RETRY_MS
    try {
        AttachForDig()
    } catch as err {
        ReportShowcaseProblem(showcase, err.Message)
        return false
    }
    showcase.attachProblem := ""
    return true
}

; Said once rather than on every retry.
ReportShowcaseProblem(showcase, message) {
    if (showcase.attachProblem = message)
        return
    showcase.attachProblem := message
    ShowDigProblem("Showcase: " message)
}

; Rectangles in client pixels as { x, y, w, h }.
ShowcaseBoxes(view) {
    boxes := []
    tag := NameTagBox(view)
    if (tag)
        boxes.Push(tag)
    playerGui := FindPlayerGui()
    labels := FindChildPath(playerGui, SHOWCASE_LABELS_PATH)
    for name in SHOWCASE_LABEL_NAMES {
        rect := labels ? ReadGuiRect(FindChildByName(labels, name)) : 0
        if (rect)
            boxes.Push(LabelBox(view, rect))
    }
    for window in FindNamedWindows(FindChildPath(playerGui, SHOWCASE_WINDOWS_PATH)) {
        rect := NamedWindowCoverRect(window)
        if (rect)
            boxes.Push(LabelBox(view, rect))
    }
    return boxes
}

; These windows are titled with the player's name ("<name>'s Charms"). Opening
; and closing animate them, and a box shows about a frame after the game drew
; the window, so one fitted to the title trails it. While the window moves, all
; of it is covered, grown on every side, together with where it last stood
; still. The title keeps its place while its window is closed, so only an open
; window counts.
NamedWindowCoverRect(window) {
    static seen := Map()
    rect := (ReadGuiVisible(window) = 1) ? ReadGuiRect(window) : 0
    if (!rect) {
        if (seen.Has(window))
            seen[window].rect := 0
        return 0
    }
    if (!seen.Has(window))
        seen[window] := { rect: 0, still: 0, movedAt: 0 }
    known := seen[window]
    if (!IsSameRect(rect, known.rect))
        known.movedAt := A_TickCount
    known.rect := rect
    if (A_TickCount - known.movedAt >= SHOWCASE_STILL_MS) {
        known.still := rect
        return StillTitleCoverRect(window, rect)
    }
    cover := GrowRect(rect, SHOWCASE_MOVING_GROWTH)
    return known.still ? UniteRects(cover, known.still) : cover
}

; A closing window has already shrunk by the time the box sees it move, so the
; title's box reaches a share of the window's size beyond it on every side.
StillTitleCoverRect(window, windowRect) {
    title := ReadGuiRect(FindChildByName(window, SHOWCASE_WINDOW_TITLE_NAME))
    if (!title)
        return 0
    marginX := windowRect.w * SHOWCASE_TITLE_REACH
    marginY := windowRect.h * SHOWCASE_TITLE_REACH
    return { x: title.x - marginX, y: title.y - marginY, w: title.w + 2 * marginX, h: title.h + 2 * marginY }
}

IsSameRect(first, second) {
    return second && first.x = second.x && first.y = second.y && first.w = second.w && first.h = second.h
}

; growth: the share of the size added on each side.
GrowRect(rect, growth) {
    return { x: rect.x - rect.w * growth, y: rect.y - rect.h * growth, w: rect.w * (1 + 2 * growth), h: rect.h * (1 + 2 * growth) }
}

UniteRects(first, second) {
    left := Min(first.x, second.x)
    top := Min(first.y, second.y)
    right := Max(first.x + first.w, second.x + second.w)
    bottom := Max(first.y + first.h, second.y + second.h)
    return { x: left, y: top, w: right - left, h: bottom - top }
}

; HUD/Frame has many children, too many to name every frame, so they are named
; again only when it or the number of its children changes.
FindNamedWindows(hudFrame) {
    static last := { hudFrame: 0, count: -1, windows: [] }
    if (!hudFrame)
        return []
    count := ReadChildCount(hudFrame)
    if (hudFrame = last.hudFrame && count = last.count)
        return last.windows
    windows := []
    for child in ReadChildren(hudFrame) {
        if (HasName(SHOWCASE_NAMED_WINDOWS, ReadInstanceName(child)))
            windows.Push(child)
    }
    last.hudFrame := hudFrame
    last.count := count
    last.windows := windows
    return windows
}

NameTagBox(view) {
    root := ReadPartFrame(GetRootPart(GetCharacter()))
    if (!root)
        return 0
    position := root.position
    centre := [position[1], position[2] + SHOWCASE_TAG_HEIGHT_STUDS, position[3]]
    at := ProjectToClient(view, centre)
    pixels := ClientPixelsPerStud(view, centre)
    if (!at || !pixels)
        return 0
    scale := pixels * (1 + 2 * SHOWCASE_TAG_MARGIN)
    width := SHOWCASE_TAG_SIZE_STUDS[1] * scale
    height := SHOWCASE_TAG_SIZE_STUDS[2] * scale
    return { x: at[1] - width / 2, y: at[2] - height / 2, w: width, h: height }
}

LabelBox(view, rect) {
    topLeft := GuiToClient(view, rect.x, rect.y)
    size := GuiToClient(view, rect.w, rect.h)
    margin := SHOWCASE_LABEL_MARGIN_PIXELS
    return { x: topLeft[1] - margin, y: topLeft[2] - margin, w: size[1] + 2 * margin, h: size[2] + 2 * margin }
}

FillCanvasBlack(canvas, box) {
    left := Floor(box.x)
    top := Floor(box.y)
    DllCall(GdipProc("GdipFillRectangle"), "Ptr", canvas.graphics, "Ptr", GdipBrush(SHOWCASE_BLACK)
        , "Float", left, "Float", top, "Float", Ceil(box.x + box.w) - left, "Float", Ceil(box.y + box.h) - top)
}
