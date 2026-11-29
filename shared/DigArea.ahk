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

; The area the player picks for digging: a rectangle on the ground, aligned with
; the camera at the moment it was drawn.

global AREA_PATH := DIG_ROOT_DIR "\settings\area.json"

; Dig spots are laid on a hexagonal grid this far apart. A spot only has to be
; outside every hole's hitbox, and the widest hole seen was 4.54 across, so a
; spot one radius plus the planning margin from its neighbour is clear.
global DIG_GRID_SPACING_STUDS := 2.4
global AREA_MIN_SIDE_STUDS := 1
; Points on an edge count as inside despite floating point rounding.
global AREA_EDGE_TOLERANCE := 0.000001

; start and finish are opposite corners on the ground; the sides run along the
; camera's right and forward directions, flattened onto the ground.
NewAreaFromCorners(start, finish, view) {
    r := view.rotation
    right := HorizontalUnit(r[1], r[7])
    forward := HorizontalUnit(-r[3], -r[9])
    dx := finish[1] - start[1]
    dz := finish[3] - start[3]
    return {
        centreX: (start[1] + finish[1]) / 2, centreZ: (start[3] + finish[3]) / 2, groundY: (start[2] + finish[2]) / 2,
        rightX: right[1], rightZ: right[2], forwardX: forward[1], forwardZ: forward[2],
        halfWidth: Abs(dx * right[1] + dz * right[2]) / 2,
        halfDepth: Abs(dx * forward[1] + dz * forward[2]) / 2
    }
}

HorizontalUnit(x, z) {
    length := Sqrt(x ** 2 + z ** 2)
    return length ? [x / length, z / length] : [1, 0]
}

IsAreaUsable(area) {
    return area.halfWidth * 2 >= AREA_MIN_SIDE_STUDS && area.halfDepth * 2 >= AREA_MIN_SIDE_STUDS
}

; The ground point u studs to the right of the centre and v studs forward.
AreaPoint(area, u, v) {
    return [area.centreX + area.rightX * u + area.forwardX * v, area.groundY
        , area.centreZ + area.rightZ * u + area.forwardZ * v]
}

AreaCorners(area) {
    w := area.halfWidth
    d := area.halfDepth
    return [AreaPoint(area, -w, -d), AreaPoint(area, w, -d), AreaPoint(area, w, d), AreaPoint(area, -w, d)]
}

; Every dig spot of the grid that falls inside the area. Rows alternate by half a
; spacing, which packs the most spots at the given distance apart.
AreaGridSpots(area) {
    spacing := DIG_GRID_SPACING_STUDS
    rowStep := spacing * 0.8660254037844386
    rows := Floor(2 * area.halfDepth / rowStep) + 1
    firstU := -(Floor(2 * area.halfWidth / spacing)) * spacing / 2
    spots := []
    v := -(rows - 1) * rowStep / 2
    Loop rows {
        u := firstU + (Mod(A_Index, 2) ? 0 : spacing / 2)
        while (u <= area.halfWidth + AREA_EDGE_TOLERANCE) {
            spots.Push(AreaPoint(area, u, v))
            u += spacing
        }
        v += rowStep
    }
    return spots
}

IsInArea(area, x, z) {
    dx := x - area.centreX
    dz := z - area.centreZ
    return Abs(dx * area.rightX + dz * area.rightZ) <= area.halfWidth + AREA_EDGE_TOLERANCE
        && Abs(dx * area.forwardX + dz * area.forwardZ) <= area.halfDepth + AREA_EDGE_TOLERANCE
}

SaveArea(area) {
    SplitPath(AREA_PATH, , &settingsDir)
    DirCreate(settingsDir)
    areaFile := FileOpen(AREA_PATH, "w", "UTF-8")
    areaFile.Write(JSON.stringify(area))
    areaFile.Close()
}

; The saved area, or "" when there is none or it cannot be read.
LoadArea() {
    if (!FileExist(AREA_PATH))
        return ""
    try {
        area := JSON.parse(FileRead(AREA_PATH, "UTF-8"), false, false)
    } catch {
        return ""
    }
    for key in ["centreX", "centreZ", "groundY", "rightX", "rightZ", "forwardX", "forwardZ", "halfWidth", "halfDepth"] {
        if (!area.HasOwnProp(key) || !IsNumber(area.%key%))
            return ""
    }
    return area
}
