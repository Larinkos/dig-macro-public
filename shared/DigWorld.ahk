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

; Reads of the 3D world around the player: camera, character and parts.

GetCurrentCamera() {
    global OFFSETS

    workspace := GetWorkspaceRoot()
    if (!workspace || !OFFSETS.Has("CurrentCamera"))
        return 0
    camera := ReadPointer(workspace + (OFFSETS["CurrentCamera"] + 0))
    return IsValidUserPointer(camera) ? camera : 0
}

GetCharacter() {
    global OFFSETS

    player := GetLocalPlayer()
    if (!player || !OFFSETS.Has("Character"))
        return 0
    character := ReadPointer(player + (OFFSETS["Character"] + 0))
    return IsValidUserPointer(character) ? character : 0
}

GetRootPart(character) {
    return character ? FindChildByName(character, "HumanoidRootPart") : 0
}

; 1 or 0, or "" when it cannot be read.
ReadHumanoidAutoRotate(character) {
    global OFFSETS

    humanoid := character ? FindChildByClass(character, "Humanoid") : 0
    if (!humanoid || !OFFSETS.Has("HumanoidAutoRotate"))
        return ""
    return ReadByte(humanoid + (OFFSETS["HumanoidAutoRotate"] + 0)) ? 1 : 0
}

; Studs per second, or "" when it cannot be read.
ReadWalkSpeed(character) {
    global OFFSETS

    humanoid := character ? FindChildByClass(character, "Humanoid") : 0
    if (!humanoid || !OFFSETS.Has("HumanoidWalkSpeed"))
        return ""
    return ReadFloat(humanoid + (OFFSETS["HumanoidWalkSpeed"] + 0))
}

; Rotation matrix (9 floats) and position (3 floats) of the camera, or 0.
ReadCameraFrame(camera) {
    global OFFSETS

    if (!camera || !OFFSETS.Has("CameraRotation") || !OFFSETS.Has("CameraPosition"))
        return 0
    return ReadFrameAt(camera + (OFFSETS["CameraRotation"] + 0), camera + (OFFSETS["CameraPosition"] + 0))
}

; Rotation matrix and position of a BasePart, read through its Primitive, or 0.
ReadPartFrame(part) {
    global OFFSETS

    if (!part || !OFFSETS.Has("PartPrimitive"))
        return 0
    primitiveAddr := ReadPointer(part + (OFFSETS["PartPrimitive"] + 0))
    if (!IsValidUserPointer(primitiveAddr))
        return 0
    return ReadFrameAt(primitiveAddr + (OFFSETS["PrimitiveRotation"] + 0), primitiveAddr + (OFFSETS["PrimitivePosition"] + 0))
}

ReadFrameAt(rotationAddr, positionAddr) {
    try {
        return { rotation: ReadFloats(rotationAddr, 9), position: ReadFloats(positionAddr, 3) }
    } catch {
        return 0
    }
}

; Size of a BasePart in studs (x, y, z), or 0.
ReadPartSize(part) {
    global OFFSETS

    if (!part || !OFFSETS.Has("PartPrimitive") || !OFFSETS.Has("PrimitiveSize"))
        return 0
    primitiveAddr := ReadPointer(part + (OFFSETS["PartPrimitive"] + 0))
    if (!IsValidUserPointer(primitiveAddr))
        return 0
    try {
        return ReadFloats(primitiveAddr + (OFFSETS["PrimitiveSize"] + 0), 3)
    } catch {
        return 0
    }
}

; Enum.PartType value of a Part (Ball 0, Block 1, Cylinder 2...), or "".
ReadPartShape(part) {
    global OFFSETS

    if (!part || !OFFSETS.Has("PartShape"))
        return ""
    return ReadInt(part + (OFFSETS["PartShape"] + 0))
}

; Rotation matrices are stored row by row, and an object looks down -Z, so its
; look vector is minus the third column. The yaw is that vector's heading in
; degrees, measured so that an object at yaw Y sees +X as sin(Y) and +Z as cos(Y).
YawFromRotation(rotation) {
    return ArcTan2(-rotation[3], -rotation[9]) * 57.29577951308232
}

ArcTan2(y, x) {
    return DllCall("msvcrt\atan2", "Double", y, "Double", x, "CDecl Double")
}

; Signed shortest turn from one heading to another, in (-180, 180].
AngleDelta(toYaw, fromYaw) {
    delta := Mod(toYaw - fromYaw, 360)
    if (delta > 180)
        delta -= 360
    else if (delta <= -180)
        delta += 360
    return delta
}

ReadCameraYaw() {
    frame := ReadCameraFrame(GetCurrentCamera())
    if (!frame)
        throw Error("Cannot read the camera.")
    return YawFromRotation(frame.rotation)
}

; Degrees above the horizon the camera looks (negative below), from the look
; vector's height as in YawFromRotation.
ReadCameraPitch() {
    frame := ReadCameraFrame(GetCurrentCamera())
    if (!frame)
        throw Error("Cannot read the camera.")
    return DllCall("msvcrt\asin", "Double", -frame.rotation[6], "CDecl Double") * 57.29577951308232
}

; The character's HumanoidRootPart frame; throws when it cannot be read.
ReadRootFrame() {
    frame := ReadPartFrame(GetRootPart(GetCharacter()))
    if (!frame)
        throw Error("Cannot read the character's position.")
    return frame
}

; Workspace/World/Zones/_NoDig holds a part for every place digging is refused,
; including the hitbox each finished dig leaves for 120 seconds.
ReadNoDigZones() {
    static folder := 0
    workspace := GetWorkspaceRoot()
    path := ["World", "Zones", "_NoDig"]
    if (!IsCachedPath(folder, workspace, path))
        folder := FindChildPath(workspace, path)
    zones := []
    if (!folder)
        return zones
    for part in ReadChildren(folder) {
        frame := ReadPartFrame(part)
        size := ReadPartSize(part)
        if (frame && size)
            zones.Push({ addr: part, name: ReadInstanceName(part), rotation: frame.rotation, position: frame.position
                , size: size, shape: ReadPartShape(part) })
    }
    return zones
}

; ReplicatedStorage/Rules holds the server's state as value objects: the
; weather, day or night, the weather event and whether a horn can be used now.
global WORLD_RULES_PATH := ["ReplicatedStorage", "Rules"]
global WORLD_RULE_NAMES := ["World_Weather", "World_Cycle", "World_Event", "Horn_CanUse"]
global WORLD_RULES_UNREADABLE := "Cannot read the weather. Roblox may have updated."
global g_CachedWorldRules := { dataModel: 0, values: "" }
; Every weather and event, by the name the game stores: the client's
; StarterPlayerScripts/CustomClientScripts/Atmosphere_Visualize has one module
; per name (Clear, the absence of weather, has none). Sparkling Rainbow is
; stored as Rainbow. Admin weathers and the limited Blood Moon are left out.
global WORLD_CONDITIONS := [
    { label: "Clear", name: "Clear" },
    { label: "Foggy", name: "Foggy" },
    { label: "Cloudy", name: "Cloudy" },
    { label: "Rainy", name: "Rainy" },
    { label: "Stormy", name: "Stormy" },
    { label: "Clover Storm", name: "Clover Storm" },
    { label: "Sparkling Rainbow", name: "Rainbow" },
    { label: "Blue Moon", name: "Blue Moon" },
    { label: "Meteor Shower", name: "Meteor Shower" }
]

IsKnownCondition(name) {
    for condition in WORLD_CONDITIONS {
        if (condition.name = name)
            return true
    }
    return false
}

; No weather shares a name with an event, so either field can match.
IsWorldConditionActive(world, name) {
    return world.weather = name || world.event = name
}

; { weather, cycle, event, hornCanUse }; throws when the rules cannot be read.
ReadWorldRules() {
    values := WorldRuleAddresses()
    world := { weather: ReadString(values["World_Weather"]), cycle: ReadString(values["World_Cycle"])
        , event: ReadString(values["World_Event"]), hornCanUse: ReadByte(values["Horn_CanUse"]) = 1 }
    if (world.weather = "" || world.cycle = "" || world.event = "") {
        g_CachedWorldRules.dataModel := 0
        throw Error(WORLD_RULES_UNREADABLE)
    }
    return world
}

; Where each rule's value lives, found once per game session: finding them took
; 9 ms on one PC, and the window reads the weather four times a second. A new
; DataModel (a reconnect) or an unreadable value finds them again.
WorldRuleAddresses() {
    dataModel := GetDataModel()
    if (dataModel && dataModel = g_CachedWorldRules.dataModel)
        return g_CachedWorldRules.values
    g_CachedWorldRules.dataModel := 0
    g_CachedWorldRules.values := FindWorldRuleAddresses(dataModel)
    g_CachedWorldRules.dataModel := dataModel
    return g_CachedWorldRules.values
}

FindWorldRuleAddresses(dataModel) {
    global OFFSETS

    rules := FindChildPath(dataModel, WORLD_RULES_PATH)
    if (!rules || !OFFSETS.Has("ValueBaseValue"))
        throw Error(WORLD_RULES_UNREADABLE)
    values := Map()
    for child in ReadChildren(rules)
        values[ReadInstanceName(child)] := child + (OFFSETS["ValueBaseValue"] + 0)
    for name in WORLD_RULE_NAMES {
        if (!values.Has(name))
            throw Error(WORLD_RULES_UNREADABLE)
    }
    return values
}
