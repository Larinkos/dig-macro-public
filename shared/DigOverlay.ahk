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

; A click-through window laid over the Roblox client area that draws what the
; macro reads from the world. Drawn with GDI+ into a 32-bit bitmap with real
; transparency (UpdateLayeredWindow). Zones look like the game's abundances: a
; faint fill, diagonal stripes laid on the ground and a solid edge.

; A frame every 16 ms (60 FPS) at most. The overlay shares its thread with the
; macro, so a frame that took long pushes the next one back to keep the
; overlay to about half of the thread; a frame drawn holds up the dig tick, and
; with it a click, until it ends. A full frame took 24 ms on one PC with a
; 35 x 31 stud area shown (a third of it the area's 218 grid dots and stripes),
; which held the overlay to 15 FPS while it kept to a third.
global OVERLAY_FRAME_MS := 16
global OVERLAY_THREAD_SHARE := 2
; A frame whose scene has not changed is still drawn this often, for what the
; scene key leaves out (the Sell Inventory button). Kept long, since each such
; frame holds up the dig tick while the minigame is open.
global OVERLAY_REPAINT_MS := 1000
global GDIP_SMOOTHING_NONE := 3
global GDIP_SMOOTHING_ANTIALIAS := 4
; Colours are ARGB: 0xAARRGGBB.
global OVERLAY_HOLE_STYLE := { fill: 0x38FF5050, stripe: 0xB0FF5050, edge: 0xFFFF7070, edgeWidth: 2, stripeStuds: 0.45 }
global OVERLAY_ZONE_STYLE := { fill: 0x30FFA030, stripe: 0xA0FFA030, edge: 0xFFFFBE5C, edgeWidth: 2, stripeStuds: 0.6 }
global OVERLAY_AREA_STYLE := { fill: 0, stripe: 0x5030D8C8, edge: 0xFF5CEADC, edgeWidth: 3, stripeStuds: 1 }
global OVERLAY_PREVIEW_STYLE := { fill: 0, stripe: 0x50FFFFFF, edge: 0xFFFFFFFF, edgeWidth: 3, stripeStuds: 1 }
global OVERLAY_SPOT_STYLE := { fill: 0xD040F070, stripe: 0, edge: 0xFFFFFFFF, edgeWidth: 2, stripeStuds: 0 }
global OVERLAY_MARKER_STYLE := { fill: 0x70FFFFFF, stripe: 0, edge: 0xFFFFFFFF, edgeWidth: 3, stripeStuds: 0 }
global OVERLAY_REACH_PEN := { color: 0x70FFFFFF, width: 1.5 }
global OVERLAY_GRID_DOT := { color: 0x60FFFFFF, radius: 2 }
; Stripes are as wide as this share of the gap between them. A fill of 0 leaves
; the ground clear between them: a faint fill over the whole area cost 5 ms.
global OVERLAY_STRIPE_SHARE := 0.35
; Shapes up to this half size, and at least this many times it away from the
; camera, are drawn through a flat (affine) map of their plane taken at their
; centre, which ignores perspective across them but costs a few GDI+ calls;
; projecting a hole point by point cost 0.5 ms. Other shapes are projected
; point by point.
global OVERLAY_AFFINE_MAX_STUDS := 4
global OVERLAY_AFFINE_MIN_DEPTH_RATIO := 6
; Stripe outlines of small shapes are kept per size, the last this many.
global OVERLAY_STRIPE_CACHE_SIZE := 64
global OVERLAY_TEXT_COLOR := 0xFFFFFFFF
global OVERLAY_TEXT_OUTLINE := { color: 0xD0000000, width: 4 }
global OVERLAY_TEXT_PIXELS := 15
global OVERLAY_LINE_PIXELS := 20
; Labels stand this many studs tall in the world, within these pixels.
global OVERLAY_LABEL_STUDS := 1.2
global OVERLAY_LABEL_PIXELS := [14, 40]
global OVERLAY_RANGE_STUDS := 40
global OVERLAY_CIRCLE_SIDES_PER_STUD := 8
global OVERLAY_CIRCLE_SIDES := [12, 40]
; Stroking text outlines cost 1.5 ms a line each frame, so text is drawn once
; into an image and the last few images are kept.
global OVERLAY_TEXT_CACHE_SIZE := 32
global OVERLAY_SPOT_RADIUS := 0.35
; Shapes are cut this close to the camera; nearer points project too far out.
global OVERLAY_NEAR_STUDS := 0.5
global OVERLAY_FLAT := [[1, 0, 0], [0, 0, 1]]
; The root part rides this far above the ground: measured 82.054 against holes
; at 79.004 on flat ground.
global DIG_ROOT_TO_GROUND := 3.05

global g_Overlay := ""
; A point to highlight and a line of text about it, set by whoever uses the overlay.
global g_OverlayMarker := ""
; Extra drawing functions, each called with the frame's painter, added by the
; script that includes the overlay.
global g_OverlayExtraLayers := []
; Where the overlay's lines of text go: a function handed the frame's lines, or ""
; to draw them over the game.
global g_OverlayTextSink := ""

ToggleOverlay() {
    if (g_Overlay)
        StopOverlay()
    else
        StartOverlay()
}

StartOverlay() {
    global g_Overlay

    g_Overlay := NewOverlayWindow()
    SetTimer(OverlayTick, -1)
}

StopOverlay() {
    global g_Overlay

    SetTimer(OverlayTick, 0)
    if (!g_Overlay)
        return
    CloseOverlayWindow(g_Overlay)
    g_Overlay := ""
}

OverlayTick() {
    startedAt := QpcMs()
    DrawOverlayFrame()
    if (!g_Overlay)
        return
    took := QpcMs() - startedAt
    wait := Max(OVERLAY_FRAME_MS - took, took * (OVERLAY_THREAD_SHARE - 1), 1)
    SetTimer(OverlayTick, -Round(wait))
}

DrawOverlayFrame() {
    o := g_Overlay
    if (!o)
        return
    o.drawing := true
    try
        PaintOverlayFrame(o)
    finally
        EndOverlayFrame(o)
}

PaintOverlayFrame(o) {
    view := ReadCameraView()
    if (!view) {
        HideOverlayWindow(o)
        return
    }
    key := OverlaySceneKey(view)
    if (key == o.sceneKey && A_TickCount - o.paintedAt < OVERLAY_REPAINT_MS)
        return
    o.sceneKey := key
    o.paintedAt := A_TickCount
    PlaceOverlay(o, view)
    painter := { g: o.canvas.graphics, view: view, lines: [] }
    ClearCanvas(o.canvas)
    try {
        DrawAreaLayer(painter)
        DrawDigScene(painter)
        DrawMarkerLayer(painter)
        for layer in g_OverlayExtraLayers
            layer(painter)
    } catch as err {
        DrawOverlayText(painter, "Overlay DIG: " err.Message)
    }
    ShowOverlayLines(painter)
    PresentOverlay(o, view)
}

; What the frame shows depends on: the camera (which follows the character),
; the holes, the area, the marker and an area being marked. While none moves, as
; when digging in place, the frame on screen is kept instead of drawn again.
; Values are rounded so the camera's float noise does not count as a move.
OverlaySceneKey(view) {
    if (g_Selection)
        return QpcMs()
    key := view.clientX "," view.clientY "," view.clientWidth "," view.clientHeight "," view.fov
    for value in view.rotation
        key .= "," Round(value, 4)
    for value in view.position
        key .= "," Round(value, 2)
    for zone in ReadNoDigZones()
        key .= "|" zone.addr
    key .= "|" ObjPtr(g_Area)
    if (g_OverlayMarker)
        key .= "|" g_OverlayMarker.text "," g_OverlayMarker.point[1] "," g_OverlayMarker.point[3]
    return key
}

; Overlay windows (this one and Showcase). Windows wakes timers every 15.6 ms
; unless asked for 1 ms, which held the overlay to 21 frames a second, so it is
; asked for while a window is open.
NewOverlayWindow() {
    StartGdiplus()
    DllCall("winmm\timeBeginPeriod", "UInt", 1)
    return { gui: Gui("+AlwaysOnTop -Caption +ToolWindow +E0x80020 -DPIScale"), canvas: "", shown: false, drawing: false, closing: false, sceneKey: "", paintedAt: 0 }
}

; A click or hotkey can close a window in the middle of its frame; it is then
; closed when that frame ends (EndOverlayFrame), not under it.
CloseOverlayWindow(o) {
    if (o.drawing) {
        o.closing := true
        return
    }
    if (o.canvas)
        FreeCanvas(o.canvas)
    o.gui.Destroy()
    DllCall("winmm\timeEndPeriod", "UInt", 1)
}

EndOverlayFrame(o) {
    o.drawing := false
    if (o.closing)
        CloseOverlayWindow(o)
}

HideOverlayWindow(o) {
    o.gui.Hide()
    o.shown := false
}

; Follows the Roblox client area, rebuilding the bitmap when its size changes.
PlaceOverlay(o, view) {
    if (!o.canvas || o.canvas.width != view.clientWidth || o.canvas.height != view.clientHeight) {
        if (o.canvas)
            FreeCanvas(o.canvas)
        o.canvas := CreateCanvas(view.clientWidth, view.clientHeight)
    }
    if (!o.shown) {
        o.gui.Show("NA")
        o.shown := true
    }
}

DrawDigScene(painter) {
    root := ReadRootFrame()
    ground := root.position[2] - DIG_ROOT_TO_GROUND
    holes := 0
    for zone in ReadNoDigZones() {
        if (Abs(zone.position[1] - root.position[1]) > OVERLAY_RANGE_STUDS || Abs(zone.position[3] - root.position[3]) > OVERLAY_RANGE_STUDS)
            continue
        isHole := InStr(zone.name, "_Crater_Hitbox") ? true : false
        holes += isHole
        DrawPatch(painter, ZonePatch(zone), isHole ? OVERLAY_HOLE_STYLE : OVERLAY_ZONE_STYLE)
    }
    DrawWorldRing(painter, CirclePoints([root.position[1], ground, root.position[3]], OVERLAY_FLAT, DIG_REACH_STUDS), OVERLAY_REACH_PEN)
    spot := DigSpotAt(root.position, YawFromRotation(root.rotation))
    DrawPatch(painter, DiscPatch([spot[1], ground, spot[2]], OVERLAY_SPOT_RADIUS, OVERLAY_FLAT), OVERLAY_SPOT_STYLE)
    DrawOverlayText(painter, "Holes nearby: " holes)
}

; The saved area with its grid of dig spots, and the one being dragged.
DrawAreaLayer(painter) {
    preview := SelectionPreviewArea()
    if (preview) {
        DrawPatch(painter, AreaPatch(preview), OVERLAY_PREVIEW_STYLE)
        DrawOverlayText(painter, DescribeArea("New area", preview))
    } else if (g_Selection && g_Selection.mode = "point") {
        DrawOverlayText(painter, "Click the ground. Esc: cancel")
    } else if (g_Selection) {
        DrawOverlayText(painter, "Drag over the ground to mark the area. Esc: cancel")
    }
    if (!g_Area)
        return
    DrawPatch(painter, AreaPatch(g_Area), OVERLAY_AREA_STYLE)
    DrawWorldDots(painter, KeptGridSpots(g_Area), OVERLAY_GRID_DOT)
    DrawWorldLabel(painter, "[Dig Area]", AreaPoint(g_Area, 0, 0), OVERLAY_AREA_STYLE.edge)
    if (!preview)
        DrawOverlayText(painter, DescribeArea("Area", g_Area))
}

DrawMarkerLayer(painter) {
    if (!g_OverlayMarker)
        return
    DrawPatch(painter, DiscPatch(g_OverlayMarker.point, OVERLAY_SPOT_RADIUS, OVERLAY_FLAT), OVERLAY_MARKER_STYLE)
    DrawOverlayText(painter, g_OverlayMarker.text)
}

DescribeArea(label, area) {
    return Format("{}: {:.1f} x {:.1f} studs, {} spots", label, area.halfWidth * 2, area.halfDepth * 2, KeptGridSpots(area).Length)
}

; The grid of the area last asked for: working it out cost 0.4 ms a frame.
KeptGridSpots(area) {
    static keptArea := "", spots := []
    if (area != keptArea) {
        keptArea := area
        spots := AreaGridSpots(area)
    }
    return spots
}

; A flat shape in the world: a box face of half sizes half, or a disc of radius,
; in the plane of two unit axes through centre.
BoxPatch(centre, axes, half) {
    return { centre: centre, axes: axes, half: half, radius: 0 }
}

DiscPatch(centre, radius, axes) {
    return { centre: centre, axes: axes, half: [radius, radius], radius: radius }
}

AreaPatch(area) {
    axes := [[area.rightX, 0, area.rightZ], [area.forwardX, 0, area.forwardZ]]
    return BoxPatch(AreaPoint(area, 0, 0), axes, [area.halfWidth, area.halfDepth])
}

; Cylinders (holes) as the disc across their axis; anything else as the face of
; its box that lies flattest, at the part's centre height.
ZonePatch(zone) {
    r := zone.rotation
    axes := [[r[1], r[4], r[7]], [r[2], r[5], r[8]], [r[3], r[6], r[9]]]
    if (zone.shape = DIG_SHAPE_CYLINDER)
        return DiscPatch(zone.position, Min(zone.size[2], zone.size[3]) / 2, [axes[2], axes[3]])

    upright := 1
    Loop 3 {
        if (Abs(axes[A_Index][2]) > Abs(axes[upright][2]))
            upright := A_Index
    }
    first := Mod(upright, 3) + 1
    second := Mod(upright + 1, 3) + 1
    return BoxPatch(zone.position, [axes[first], axes[second]], [zone.size[first] / 2, zone.size[second] / 2])
}

PatchOutline(patch) {
    if (patch.radius)
        return CirclePoints(patch.centre, patch.axes, patch.radius)
    corners := []
    for signs in [[1, 1], [-1, 1], [-1, -1], [1, -1]]
        corners.Push(OffsetPoint(patch.centre, patch.axes, [signs[1] * patch.half[1], signs[2] * patch.half[2]]))
    return corners
}

; A circle around centre in the plane of the two axes, with more sides the
; bigger it is.
CirclePoints(centre, axes, radius) {
    sides := Min(Max(Round(radius * OVERLAY_CIRCLE_SIDES_PER_STUD), OVERLAY_CIRCLE_SIDES[1]), OVERLAY_CIRCLE_SIDES[2])
    points := []
    Loop sides {
        angle := (A_Index - 1) * 6.283185307179586 / sides
        points.Push(OffsetPoint(centre, axes, [radius * Cos(angle), radius * Sin(angle)]))
    }
    return points
}

OffsetPoint(centre, axes, amounts) {
    point := []
    Loop 3
        point.Push(centre[A_Index] + axes[1][A_Index] * amounts[1] + axes[2][A_Index] * amounts[2])
    return point
}

; The k of each diagonal stripe across a patch, spacing studs apart. Stripes
; are the lines s + t = k in the patch's own axes.
StripeOffsets(patch, spacing) {
    step := spacing * 1.4142135623730951
    reach := patch.radius ? patch.radius * 1.4142135623730951 : patch.half[1] + patch.half[2]
    lines := []
    k := -reach + Mod(reach, step)
    while (k < reach) {
        lines.Push(k)
        k += step
    }
    return lines
}

; Where the line s + t = k crosses the patch, as two [s, t], or "".
PatchChord(patch, k) {
    return patch.radius ? DiscChord(patch.radius, k) : BoxChord(patch.half, k)
}

; Each stripe as a band of four [s, t] corners in the patch's own axes.
StripeBands(patch, spacing) {
    halfBand := spacing * OVERLAY_STRIPE_SHARE * 1.4142135623730951 / 2
    bands := []
    for k in StripeOffsets(patch, spacing) {
        lower := PatchChord(patch, k - halfBand)
        upper := PatchChord(patch, k + halfBand)
        if (lower && upper)
            bands.Push([lower[1], lower[2], upper[2], upper[1]])
    }
    return bands
}

; The stripes of a small patch as filled bands in its own axes, kept per size.
StripePath(patch, spacing) {
    static paths := Map()
    key := patch.radius "/" patch.half[1] "/" patch.half[2] "/" spacing
    if (paths.Has(key))
        return paths[key]
    if (paths.Count >= OVERLAY_STRIPE_CACHE_SIZE) {
        for , oldPath in paths
            DllCall(GdipProc("GdipDeletePath"), "Ptr", oldPath)
        paths.Clear()
    }
    DllCall(GdipProc("GdipCreatePath"), "Int", 0, "Ptr*", &path := 0)
    for band in StripeBands(patch, spacing)
        DllCall(GdipProc("GdipAddPathPolygon"), "Ptr", path, "Ptr", PointsBuffer(band), "Int", 4)
    paths[key] := path
    return path
}

BoxChord(half, k) {
    low := Max(-half[1], k - half[2])
    high := Min(half[1], k + half[2])
    return (low < high) ? [[low, k - low], [high, k - high]] : ""
}

DiscChord(radius, k) {
    across := radius ** 2 - k ** 2 / 2
    if (across <= 0)
        return ""
    offset := Sqrt(across / 2)
    return [[k / 2 - offset, k / 2 + offset], [k / 2 + offset, k / 2 - offset]]
}

DrawPatch(painter, patch, style) {
    if (IsFlatEnough(painter.view, patch))
        DrawSmallPatch(painter, patch, style)
    else
        DrawLargePatch(painter, patch, style)
}

; A flat map holds while the patch is small and far from the camera next to
; its size. A hole close to a low camera, mapped flat, covered half the screen.
IsFlatEnough(view, patch) {
    half := Max(patch.half[1], patch.half[2])
    if (half > OVERLAY_AFFINE_MAX_STUDS)
        return false
    return SeeFromCamera(ViewLens(view), [patch.centre])[1][3] >= half * OVERLAY_AFFINE_MIN_DEPTH_RATIO
}

; Drawn in the patch's own axes, one unit a stud.
DrawSmallPatch(painter, patch, style) {
    pixelsPerStud := SetPatchTransform(painter, patch)
    if (!pixelsPerStud)
        return
    shape := patch.radius ? "Ellipse" : "Rectangle"
    box := [-patch.half[1], -patch.half[2], patch.half[1] * 2, patch.half[2] * 2]
    DllCall(GdipProc("GdipFill" shape), "Ptr", painter.g, "Ptr", GdipBrush(style.fill), "Float", box[1], "Float", box[2], "Float", box[3], "Float", box[4])
    if (style.stripeStuds)
        DllCall(GdipProc("GdipFillPath"), "Ptr", painter.g, "Ptr", GdipBrush(style.stripe), "Ptr", StripePath(patch, style.stripeStuds))
    DllCall(GdipProc("GdipCreatePen1"), "UInt", style.edge, "Float", style.edgeWidth / pixelsPerStud, "Int", 0, "Ptr*", &pen := 0)
    DllCall(GdipProc("GdipDraw" shape), "Ptr", painter.g, "Ptr", pen, "Float", box[1], "Float", box[2], "Float", box[3], "Float", box[4])
    DllCall(GdipProc("GdipDeletePen"), "Ptr", pen)
    DllCall(GdipProc("GdipResetWorldTransform"), "Ptr", painter.g)
}

; Maps the patch's axes onto the screen as they look at its centre. The pixels
; one stud spans there, or 0 when the patch is behind the camera or off screen.
SetPatchTransform(painter, patch) {
    lens := ViewLens(painter.view)
    seen := SeeFromCamera(lens, [patch.centre, OffsetPoint(patch.centre, patch.axes, [1, 0]), OffsetPoint(patch.centre, patch.axes, [0, 1])])
    for point in seen {
        if (point[3] < OVERLAY_NEAR_STUDS)
            return 0
    }
    origin := SeenToClient(lens, seen[1])
    alongS := SeenToClient(lens, seen[2])
    alongT := SeenToClient(lens, seen[3])
    affine := [alongS[1] - origin[1], alongS[2] - origin[2], alongT[1] - origin[1], alongT[2] - origin[2]]
    reach := (Abs(affine[1]) + Abs(affine[2]) + Abs(affine[3]) + Abs(affine[4])) * Max(patch.half[1], patch.half[2])
    if (!IsNearClient(painter.view, origin, reach))
        return 0
    DllCall(GdipProc("GdipCreateMatrix2"), "Float", affine[1], "Float", affine[2], "Float", affine[3], "Float", affine[4], "Float", origin[1], "Float", origin[2], "Ptr*", &matrix := 0)
    DllCall(GdipProc("GdipSetWorldTransform"), "Ptr", painter.g, "Ptr", matrix)
    DllCall(GdipProc("GdipDeleteMatrix"), "Ptr", matrix)
    return Sqrt(Max(Abs(affine[1] * affine[4] - affine[2] * affine[3]), 0.0001))
}

; True when a client point lies within reach pixels of the client area.
IsNearClient(view, point, reach) {
    return point[1] > -reach && point[1] < view.clientWidth + reach && point[2] > -reach && point[2] < view.clientHeight + reach
}

DrawLargePatch(painter, patch, style) {
    outline := ClipToView(painter.view, PatchOutline(patch))
    if (outline.Length < 3)
        return
    points := PointsBuffer(outline)
    if (style.fill)
        DllCall(GdipProc("GdipFillPolygon"), "Ptr", painter.g, "Ptr", GdipBrush(style.fill), "Ptr", points, "Int", outline.Length, "Int", 0)
    if (style.stripeStuds)
        DrawProjectedStripes(painter, patch, style)
    DllCall(GdipProc("GdipDrawPolygon"), "Ptr", painter.g, "Ptr", GdipPen(style.edge, style.edgeWidth), "Ptr", points, "Int", outline.Length)
}

; Every band projected corner by corner and filled in one call. Filling a large
; area's bands with antialiasing cost 6.8 ms a frame against 2.8 ms without,
; and the faint stripes look the same either way.
DrawProjectedStripes(painter, patch, style) {
    lens := ViewLens(painter.view)
    seen := SeeFromCamera(lens, WorldStripeCorners(patch, style.stripeStuds))
    DllCall(GdipProc("GdipCreatePath"), "Int", 0, "Ptr*", &path := 0)
    index := 1
    while (index < seen.Length) {
        quad := ClipSeenLoop(lens, [seen[index], seen[index + 1], seen[index + 2], seen[index + 3]])
        if (quad.Length >= 3)
            DllCall(GdipProc("GdipAddPathPolygon"), "Ptr", path, "Ptr", PointsBuffer(quad), "Int", quad.Length)
        index += 4
    }
    DllCall(GdipProc("GdipSetSmoothingMode"), "Ptr", painter.g, "Int", GDIP_SMOOTHING_NONE)
    DllCall(GdipProc("GdipFillPath"), "Ptr", painter.g, "Ptr", GdipBrush(style.stripe), "Ptr", path)
    DllCall(GdipProc("GdipSetSmoothingMode"), "Ptr", painter.g, "Int", GDIP_SMOOTHING_ANTIALIAS)
    DllCall(GdipProc("GdipDeletePath"), "Ptr", path)
}

; The world corners of every band, four per band, kept per patch: the area does
; not move, and working them out each frame cost 1.5 ms.
WorldStripeCorners(patch, spacing) {
    static corners := Map()
    key := spacing "/" patch.half[1] "/" patch.half[2]
    for vector in [patch.centre, patch.axes[1], patch.axes[2]] {
        for value in vector
            key .= "/" value
    }
    if (corners.Has(key))
        return corners[key]
    if (corners.Count >= OVERLAY_STRIPE_CACHE_SIZE)
        corners.Clear()
    points := []
    for band in StripeBands(patch, spacing) {
        for corner in band
            points.Push(OffsetPoint(patch.centre, patch.axes, corner))
    }
    corners[key] := points
    return points
}

DrawWorldRing(painter, worldPoints, pen) {
    ring := ClipToView(painter.view, worldPoints)
    if (ring.Length >= 3)
        DllCall(GdipProc("GdipDrawPolygon"), "Ptr", painter.g, "Ptr", GdipPen(pen.color, pen.width), "Ptr", PointsBuffer(ring), "Int", ring.Length)
}

; Small squares, all in one call: drawn one by one as circles they cost 4 ms
; for an area's grid.
DrawWorldDots(painter, worldPoints, dot) {
    lens := ViewLens(painter.view)
    squares := Buffer(worldPoints.Length * 16)
    count := 0
    for seen in SeeFromCamera(lens, worldPoints) {
        if (seen[3] < OVERLAY_NEAR_STUDS)
            continue
        at := SeenToClient(lens, seen)
        NumPut("Float", at[1] - dot.radius, "Float", at[2] - dot.radius, "Float", dot.radius * 2, "Float", dot.radius * 2, squares, count * 16)
        count += 1
    }
    if (count)
        DllCall(GdipProc("GdipFillRectangles"), "Ptr", painter.g, "Ptr", GdipBrush(dot.color), "Ptr", squares, "Int", count)
}

; Text standing over a world point, sized by its distance like a name tag.
DrawWorldLabel(painter, text, point, color) {
    at := ProjectToClient(painter.view, point)
    if (!at)
        return
    pixels := ClientPixelsPerStud(painter.view, point) * OVERLAY_LABEL_STUDS
    image := TextImage(text, Round(Min(Max(pixels, OVERLAY_LABEL_PIXELS[1]), OVERLAY_LABEL_PIXELS[2])), color)
    DrawImageAt(painter, image, at[1] - image.width / 2, at[2] - image.height / 2)
}

; Lines on screen in client pixels, such as a GUI button's box.
DrawOverlayOutline(painter, points, pen) {
    DllCall(GdipProc("GdipDrawPolygon"), "Ptr", painter.g, "Ptr", GdipPen(pen.color, pen.width), "Ptr", PointsBuffer(points), "Int", points.Length)
}

; Text lines stack down from the top left corner, one per call in a frame.
DrawOverlayText(painter, text) {
    painter.lines.Push(text)
}

ShowOverlayLines(painter) {
    if (g_OverlayTextSink) {
        g_OverlayTextSink(painter.lines)
        return
    }
    for text in painter.lines
        DrawImageAt(painter, TextImage(text, OVERLAY_TEXT_PIXELS, OVERLAY_TEXT_COLOR), 12, 10 + (A_Index - 1) * OVERLAY_LINE_PIXELS)
}

DrawImageAt(painter, image, x, y) {
    DllCall(GdipProc("GdipDrawImageRect"), "Ptr", painter.g, "Ptr", image.bitmap, "Float", x, "Float", y, "Float", image.width, "Float", image.height)
}

; Bold text with a dark outline as { bitmap, width, height }, kept for reuse.
TextImage(text, pixels, color) {
    static images := Map()
    key := text "|" pixels "|" color
    if (images.Has(key))
        return images[key]
    if (images.Count >= OVERLAY_TEXT_CACHE_SIZE) {
        for , image in images
            DllCall(GdipProc("GdipDisposeImage"), "Ptr", image.bitmap)
        images.Clear()
    }
    DllCall(GdipProc("GdipCreatePath"), "Int", 0, "Ptr*", &path := 0)
    DllCall(GdipProc("GdipAddPathString"), "Ptr", path, "WStr", text, "Int", -1, "Ptr", OverlayFontFamily()
        , "Int", 1, "Float", pixels, "Ptr", Buffer(16, 0), "Ptr", 0)
    images[key] := PaintTextPath(path, color)
    DllCall(GdipProc("GdipDeletePath"), "Ptr", path)
    return images[key]
}

PaintTextPath(path, color) {
    bounds := Buffer(16)
    DllCall(GdipProc("GdipGetPathWorldBounds"), "Ptr", path, "Ptr", bounds, "Ptr", 0, "Ptr", 0)
    margin := OVERLAY_TEXT_OUTLINE.width
    width := Ceil(NumGet(bounds, 8, "Float")) + 2 * margin
    height := Ceil(NumGet(bounds, 12, "Float")) + 2 * margin
    graphics := NewImageGraphics(width, height, &bitmap)
    DllCall(GdipProc("GdipTranslateWorldTransform"), "Ptr", graphics, "Float", margin - NumGet(bounds, 0, "Float"), "Float", margin - NumGet(bounds, 4, "Float"), "Int", 0)
    DllCall(GdipProc("GdipDrawPath"), "Ptr", graphics, "Ptr", GdipPen(OVERLAY_TEXT_OUTLINE.color, OVERLAY_TEXT_OUTLINE.width), "Ptr", path)
    DllCall(GdipProc("GdipFillPath"), "Ptr", graphics, "Ptr", GdipBrush(color), "Ptr", path)
    DllCall(GdipProc("GdipDeleteGraphics"), "Ptr", graphics)
    return { bitmap: bitmap, width: width, height: height }
}

; A transparent 32-bit GDI+ image and an antialiased graphics drawing on it.
NewImageGraphics(width, height, &bitmap) {
    DllCall(GdipProc("GdipCreateBitmapFromScan0"), "Int", width, "Int", height, "Int", 0, "Int", 0xE200B, "Ptr", 0, "Ptr*", &bitmap := 0)
    DllCall(GdipProc("GdipGetImageGraphicsContext"), "Ptr", bitmap, "Ptr*", &graphics := 0)
    DllCall(GdipProc("GdipSetSmoothingMode"), "Ptr", graphics, "Int", GDIP_SMOOTHING_ANTIALIAS)
    return graphics
}


; A closed loop of world points as client pixels, with the part behind the
; camera cut away.
ClipToView(view, worldPoints) {
    lens := ViewLens(view)
    return ClipSeenLoop(lens, SeeFromCamera(lens, worldPoints))
}

; The same for points already in camera space.
ClipSeenLoop(lens, seen) {
    client := []
    previous := seen[seen.Length]
    for current in seen {
        if ((current[3] >= OVERLAY_NEAR_STUDS) != (previous[3] >= OVERLAY_NEAR_STUDS))
            client.Push(SeenToClient(lens, CutAtNear(previous, current)))
        if (current[3] >= OVERLAY_NEAR_STUDS)
            client.Push(SeenToClient(lens, current))
        previous := current
    }
    return client
}

; The point between two camera space points that lies at the near distance.
CutAtNear(from, to) {
    t := (OVERLAY_NEAR_STUDS - from[3]) / (to[3] - from[3])
    return [from[1] + (to[1] - from[1]) * t, from[2] + (to[2] - from[2]) * t, OVERLAY_NEAR_STUDS]
}

PointsBuffer(points) {
    packed := Buffer(points.Length * 8)
    for point in points {
        NumPut("Float", point[1], packed, (A_Index - 1) * 8)
        NumPut("Float", point[2], packed, (A_Index - 1) * 8 + 4)
    }
    return packed
}

StartGdiplus() {
    static token := 0
    if (token)
        return
    DllCall("LoadLibrary", "Str", "gdiplus", "Ptr")
    input := Buffer(24, 0)
    NumPut("UInt", 1, input)
    if (DllCall("gdiplus\GdiplusStartup", "Ptr*", &token, "Ptr", input, "Ptr", 0) != 0)
        throw Error("Cannot start GDI+ for the overlay.")
}

; GDI+ functions are called by address: a DllCall by name looks the function up
; every time, 10 us against 1 us, and a frame makes hundreds of calls.
GdipProc(name) {
    static procs := Map()
    if (!procs.Has(name))
        procs[name] := DllCall("GetProcAddress", "Ptr", DllCall("GetModuleHandle", "Str", "gdiplus", "Ptr"), "AStr", name, "Ptr")
    return procs[name]
}

; Brushes, pens and the font live for the whole session.
GdipBrush(color) {
    static brushes := Map()
    if (!brushes.Has(color)) {
        DllCall(GdipProc("GdipCreateSolidFill"), "UInt", color, "Ptr*", &brush := 0)
        brushes[color] := brush
    }
    return brushes[color]
}

GdipPen(color, width) {
    static pens := Map()
    key := color "/" width
    if (!pens.Has(key)) {
        DllCall(GdipProc("GdipCreatePen1"), "UInt", color, "Float", width, "Int", 2, "Ptr*", &pen := 0)
        DllCall(GdipProc("GdipSetPenLineJoin"), "Ptr", pen, "Int", 2)
        pens[key] := pen
    }
    return pens[key]
}

OverlayFontFamily() {
    static family := 0
    if (!family)
        DllCall(GdipProc("GdipCreateFontFamilyFromName"), "WStr", "Segoe UI", "Ptr", 0, "Ptr*", &family)
    return family
}

; A top-down 32-bit bitmap that GDI+ draws on with antialiasing.
CreateCanvas(width, height) {
    dc := DllCall("CreateCompatibleDC", "Ptr", 0, "Ptr")
    header := Buffer(40, 0)
    NumPut("UInt", 40, "Int", width, "Int", -height, "UShort", 1, "UShort", 32, header)
    bitmap := DllCall("CreateDIBSection", "Ptr", dc, "Ptr", header, "UInt", 0, "Ptr*", &bits := 0, "Ptr", 0, "UInt", 0, "Ptr")
    oldBitmap := DllCall("SelectObject", "Ptr", dc, "Ptr", bitmap, "Ptr")
    DllCall(GdipProc("GdipCreateFromHDC"), "Ptr", dc, "Ptr*", &graphics := 0)
    DllCall(GdipProc("GdipSetSmoothingMode"), "Ptr", graphics, "Int", GDIP_SMOOTHING_ANTIALIAS)
    return { width: width, height: height, dc: dc, bitmap: bitmap, oldBitmap: oldBitmap, graphics: graphics }
}

ClearCanvas(canvas) {
    DllCall(GdipProc("GdipGraphicsClear"), "Ptr", canvas.graphics, "UInt", 0)
}

FreeCanvas(canvas) {
    DllCall(GdipProc("GdipDeleteGraphics"), "Ptr", canvas.graphics)
    DllCall("SelectObject", "Ptr", canvas.dc, "Ptr", canvas.oldBitmap)
    DllCall("DeleteObject", "Ptr", canvas.bitmap)
    DllCall("DeleteDC", "Ptr", canvas.dc)
}

; 0x01FF0000 is BLENDFUNCTION { AC_SRC_OVER, 0, 255, AC_SRC_ALPHA }; 2 is ULW_ALPHA.
PresentOverlay(o, view) {
    position := Buffer(8)
    NumPut("Int", view.clientX, "Int", view.clientY, position)
    size := Buffer(8)
    NumPut("Int", o.canvas.width, "Int", o.canvas.height, size)
    DllCall("UpdateLayeredWindow", "Ptr", o.gui.Hwnd, "Ptr", 0, "Ptr", position, "Ptr", size, "Ptr", o.canvas.dc
        , "Ptr", Buffer(8, 0), "UInt", 0, "UInt*", 0x01FF0000, "UInt", 2)
}
