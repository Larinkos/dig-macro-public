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

; Projection of world points onto the Roblox window, from the camera in memory.

; Camera.FieldOfView is vertical. The engine may keep it in radians or degrees;
; no real field of view is under this many degrees, so a smaller value is radians.
global VIEW_FOV_RADIANS_BELOW := 3.2

; Points closer to the camera plane than this (studs) are not drawn.
global VIEW_NEAR_STUDS := 0.1

; Everything needed to project for one frame, or 0 when the camera or the
; Roblox window cannot be read.
ReadCameraView() {
    global OFFSETS, ROBLOX_INSTANCE

    camera := GetCurrentCamera()
    frame := ReadCameraFrame(camera)
    hwnd := WinExist("ahk_exe " ROBLOX_INSTANCE)
    if (!frame || !hwnd || !OFFSETS.Has("CameraFieldOfView") || !OFFSETS.Has("CameraViewportSize"))
        return 0
    try {
        fov := ReadFloat(camera + (OFFSETS["CameraFieldOfView"] + 0))
        viewport := ReadFloats(camera + (OFFSETS["CameraViewportSize"] + 0), 2)
    } catch {
        return 0
    }
    WinGetClientPos(&clientX, &clientY, &clientWidth, &clientHeight, hwnd)
    if (fov <= 0 || viewport[1] <= 0 || viewport[2] <= 0 || clientWidth <= 0 || clientHeight <= 0)
        return 0

    radians := (fov < VIEW_FOV_RADIANS_BELOW) ? fov : fov / 57.29577951308232
    return {
        rotation: frame.rotation, position: frame.position, fov: fov,
        tanHalfFov: Tan(radians / 2), aspect: viewport[1] / viewport[2],
        viewportWidth: viewport[1], viewportHeight: viewport[2],
        clientX: clientX, clientY: clientY, clientWidth: clientWidth, clientHeight: clientHeight
    }
}

; GUI AbsolutePosition pixels are viewport pixels, which are physical, while the
; client rect is in this script's DPI context, which is also what the mouse uses.
GuiToScreen(view, x, y) {
    client := GuiToClient(view, x, y)
    return [view.clientX + client[1], view.clientY + client[2]]
}

GuiToClient(view, x, y) {
    return [x * view.clientWidth / view.viewportWidth, y * view.clientHeight / view.viewportHeight]
}

ScreenToGui(view, x, y) {
    return [(x - view.clientX) * view.viewportWidth / view.clientWidth, (y - view.clientY) * view.viewportHeight / view.clientHeight]
}

; [x, y] in the window's client area, or "" for a point behind the camera. The
; camera looks down its -Z axis with +X to the right and +Y up.
ProjectToClient(view, point) {
    lens := ViewLens(view)
    seen := SeeFromCamera(lens, [point])[1]
    if (seen[3] < VIEW_NEAR_STUDS)
        return ""
    return SeenToClient(lens, seen)
}

; A camera space point in front of the camera, as [x, y] in the client area.
SeenToClient(lens, seen) {
    return [lens.centreX + seen[1] / seen[3] * lens.scaleX, lens.centreY - seen[2] / seen[3] * lens.scaleY]
}

; How many client pixels one stud spans at a point facing the camera, or 0 for
; a point behind it.
ClientPixelsPerStud(view, point) {
    lens := ViewLens(view)
    depth := SeeFromCamera(lens, [point])[1][3]
    if (depth < VIEW_NEAR_STUDS)
        return 0
    return lens.scaleY / depth
}

; The view unpacked for projecting many points, made once per view.
ViewLens(view) {
    if (view.HasOwnProp("lens"))
        return view.lens
    view.lens := { rotation: view.rotation, position: view.position
        , scaleX: view.clientWidth / (2 * view.tanHalfFov * view.aspect), scaleY: view.clientHeight / (2 * view.tanHalfFov)
        , centreX: view.clientWidth / 2, centreY: view.clientHeight / 2 }
    return view.lens
}

; Each world point as [right, up, depth] from the camera.
SeeFromCamera(lens, points) {
    r := lens.rotation
    r1 := r[1], r2 := r[2], r3 := r[3], r4 := r[4], r5 := r[5], r6 := r[6], r7 := r[7], r8 := r[8], r9 := r[9]
    x := lens.position[1], y := lens.position[2], z := lens.position[3]
    seen := []
    for point in points {
        dx := point[1] - x, dy := point[2] - y, dz := point[3] - z
        seen.Push([dx * r1 + dy * r4 + dz * r7, dx * r2 + dy * r5 + dz * r8, -(dx * r3 + dy * r6 + dz * r9)])
    }
    return seen
}

; The point on the flat ground at height groundY seen at client pixel (x, y),
; or "" when that pixel looks at or above the horizon. Inverse of ProjectToClient.
ClientToGround(view, x, y, groundY) {
    r := view.rotation
    alongRight := (2 * x / view.clientWidth - 1) * view.tanHalfFov * view.aspect
    alongUp := (1 - 2 * y / view.clientHeight) * view.tanHalfFov
    direction := []
    Loop 3
        direction.Push(alongRight * r[3 * A_Index - 2] + alongUp * r[3 * A_Index - 1] - r[3 * A_Index])
    if (direction[2] >= 0)
        return ""
    distance := (groundY - view.position[2]) / direction[2]
    return [view.position[1] + direction[1] * distance, groundY, view.position[3] + direction[3] * distance]
}
