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

#Include ..\shared\DigCore.ahk
#Include ..\shared\DigGame.ahk
#Include ..\shared\DigWorld.ahk

EXPLORER_MAX_DEPTH := 14
EXPLORER_SAMPLE_GAP_MS := 120
EXPLORER_DUMP_DIR := A_ScriptDir "\dumps"
EXPLORER_GUI_CLASSES := Map(
    "Frame", 1, "ImageLabel", 1, "ImageButton", 1, "TextLabel", 1,
    "TextButton", 1, "TextBox", 1, "ScrollingFrame", 1, "CanvasGroup", 1,
    "ViewportFrame", 1
)

; AutoHotkey timers fire at most every ~15.6 ms (the Windows clock tick), so this
; asks for the fastest rate available; the CSV records the real time of each row.
EXPLORER_RECORD_INTERVAL_MS := 10
EXPLORER_RECORD_MAX_MS := 300000
EXPLORER_RECORD_HEADER := "ms,event,bar_x,hit_x,hit_w,strong_x,strong_w,heart_x,health_bar_w,depth,strong_visible,clock_visible,rarity"

; Parts whose raw memory is compared between samples, with how many bytes of
; each. The Haste clock is drawn without its Visible property, so whatever field
; animates it is found by watching which words change while it runs.
EXPLORER_RAW_TARGETS := Map("clock", 0xA00, "clockGradient", 0x200, "background", 0xA00)

; World recording (F9): camera and character every sample, and a scan of the
; Workspace tree every second that logs objects appearing or disappearing, so
; the holes a dig leaves can be found and timed.
EXPLORER_WORLD_SAMPLE_MS := 50
EXPLORER_WORLD_SCAN_MS := 1000
EXPLORER_WORLD_SCAN_DEPTH := 4
EXPLORER_WORLD_SCAN_MAX_NODES := 30000
EXPLORER_WORLD_MAX_MS := 600000
EXPLORER_WORLD_KEYS := ["Left", "Right", "Shift", "LButton"]
EXPLORER_WORLD_HEADER := "ms,kind,values (camera/root: 9 rotation floats then x,y,z; root ends with AutoRotate)"
; New parts are followed this long, logging each move. The item a dig brings up
; rises and then flies out of the ground, while the hole it leaves stays put.
EXPLORER_WORLD_FOLLOW_MS := 10000
EXPLORER_WORLD_MOVE_STUDS := 0.05
EXPLORER_PART_CLASSES := Map("Part", 1, "MeshPart", 1, "UnionOperation", 1, "WedgePart", 1, "CornerWedgePart", 1, "TrussPart", 1)

global g_Recording := ""
global g_World := ""

MsgBox("Abre DIG.`n`nF6: guardar toda la interfaz del juego`nF7: grabar el minijuego de excavar`nF9: grabar camara, personaje y objetos del mundo`nF8: salir`n`nLos archivos quedan en tools\dumps.", "DIG Explorer", DIG_MSGBOX_OPTIONS)

F6::DumpGameGui()
F7::ToggleDigRecording()
F9::ToggleWorldRecording()
F8::ExitApp()
~LButton::RecordClick()

ToggleWorldRecording() {
    global g_World

    if (g_World) {
        StopWorldRecording()
        return
    }
    try {
        AttachForDig()
    } catch as err {
        MsgBox(err.Message, "DIG Explorer", DIG_MSGBOX_OPTIONS)
        return
    }
    g_World := { startedAt: A_TickCount, rows: [], known: "", keys: Map(), nextScanAt: 0, followed: Map() }
    ToolTip("Leyendo el mundo por primera vez...")
    SetTimer(SampleWorld, EXPLORER_WORLD_SAMPLE_MS)
}

StopWorldRecording() {
    global g_World

    SetTimer(SampleWorld, 0)
    rows := g_World.rows
    g_World := ""
    ShowSavedTip(WriteRecording("world", EXPLORER_WORLD_HEADER, rows))
}

SampleWorld() {
    if (!g_World)
        return
    elapsed := A_TickCount - g_World.startedAt
    if (elapsed > EXPLORER_WORLD_MAX_MS) {
        StopWorldRecording()
        return
    }

    RecordKeyChanges(elapsed)
    RecordFrame(elapsed, "camera", ReadCameraFrame(GetCurrentCamera()), "")
    character := GetCharacter()
    RecordFrame(elapsed, "root", ReadPartFrame(GetRootPart(character)), ReadHumanoidAutoRotate(character))
    RecordFollowedMoves(elapsed)
    if (A_TickCount >= g_World.nextScanAt) {
        RecordWorkspaceChanges(elapsed)
        g_World.nextScanAt := A_TickCount + EXPLORER_WORLD_SCAN_MS
    }
}

; Logical state, so keys the macro sends are recorded too.
RecordKeyChanges(elapsed) {
    for key in EXPLORER_WORLD_KEYS {
        down := GetKeyState(key) ? 1 : 0
        if (g_World.keys.Has(key) && g_World.keys[key] = down)
            continue
        g_World.rows.Push(Format("{},key,{},{}", elapsed, key, down))
        g_World.keys[key] := down
    }
}

RecordFrame(elapsed, label, frame, extra) {
    if (!frame)
        return
    line := elapsed "," label
    for value in frame.rotation
        line .= "," Round(value, 5)
    for value in frame.position
        line .= "," Round(value, 3)
    g_World.rows.Push(line "," extra)
}

RecordWorkspaceChanges(elapsed) {
    isFirstScan := !g_World.known
    current := ScanWorkspace(g_World.known)
    if (isFirstScan) {
        g_World.rows.Push(Format("{},scan,{} objects", elapsed, current.Count))
        ToolTip("Grabando camara y mundo (" current.Count " objetos). F9 para detener.")
    } else {
        for addr, node in current {
            if (!g_World.known.Has(addr))
                g_World.rows.Push(DescribeAddedNode(elapsed, addr, node))
        }
        for addr, node in g_World.known {
            if (!current.Has(addr))
                g_World.rows.Push(Format("{},removed,{},{}", elapsed, node.path, node.className))
        }
    }
    g_World.known := current
}

; Breadth first down to EXPLORER_WORLD_SCAN_DEPTH. Names are read only for
; objects not seen in the previous scan.
ScanWorkspace(known) {
    nodes := Map()
    workspace := GetWorkspaceRoot()
    if (!workspace)
        return nodes

    queue := [{ addr: workspace, path: "Workspace", depth: 0 }]
    index := 1
    while (index <= queue.Length && nodes.Count < EXPLORER_WORLD_SCAN_MAX_NODES) {
        parent := queue[index]
        index += 1
        if (parent.depth >= EXPLORER_WORLD_SCAN_DEPTH)
            continue
        for child in ReadChildren(parent.addr) {
            node := (known && known.Has(child)) ? known[child] : DescribeWorldNode(child, parent.path)
            nodes[child] := node
            queue.Push({ addr: child, path: node.path, depth: parent.depth + 1 })
        }
    }
    return nodes
}

DescribeWorldNode(addr, parentPath) {
    return { path: parentPath "/" ReadInstanceName(addr), className: ReadClassName(addr) }
}

DescribeAddedNode(elapsed, addr, node) {
    line := Format("{},added,{},{}", elapsed, node.path, node.className)
    frame := EXPLORER_PART_CLASSES.Has(node.className) ? ReadPartFrame(addr) : 0
    if (!frame)
        return line
    g_World.followed[addr] := { path: node.path, until: A_TickCount + EXPLORER_WORLD_FOLLOW_MS, position: frame.position }
    return line FormatPosition(frame.position)
}

RecordFollowedMoves(elapsed) {
    for addr, followed in g_World.followed.Clone() {
        frame := (A_TickCount < followed.until) ? ReadPartFrame(addr) : 0
        if (!frame) {
            g_World.followed.Delete(addr)
            continue
        }
        if (DistanceBetween(frame.position, followed.position) < EXPLORER_WORLD_MOVE_STUDS)
            continue
        g_World.rows.Push(Format("{},moved,{}", elapsed, followed.path) FormatPosition(frame.position))
        followed.position := frame.position
    }
}

FormatPosition(position) {
    return Format(",{:.3f},{:.3f},{:.3f}", position[1], position[2], position[3])
}

DistanceBetween(a, b) {
    return Sqrt((a[1] - b[1]) ** 2 + (a[2] - b[2]) ** 2 + (a[3] - b[3]) ** 2)
}

DumpGameGui() {
    try {
        AttachForDig()
        playerGui := FindPlayerGui()
        if (!playerGui)
            throw Error("No se encontro PlayerGui. Entra a DIG primero.")
        first := SnapshotTree(playerGui)
        Sleep(EXPLORER_SAMPLE_GAP_MS)
        second := SnapshotTree(playerGui)
        ShowSavedTip(WriteDump(first, second))
    } catch as err {
        MsgBox(err.Message, "DIG Explorer", DIG_MSGBOX_OPTIONS)
    }
}

ShowSavedTip(path) {
    ToolTip("Guardado: " path)
    SetTimer(() => ToolTip(), -3000)
}

ToggleDigRecording() {
    global g_Recording

    if (g_Recording) {
        StopDigRecording()
        return
    }
    try {
        AttachForDig()
    } catch as err {
        MsgBox(err.Message, "DIG Explorer", DIG_MSGBOX_OPTIONS)
        return
    }
    g_Recording := { startedAt: A_TickCount, rows: [], parts: 0, hadDig: false, raw: Map() }
    SetTimer(SampleDigGui, EXPLORER_RECORD_INTERVAL_MS)
    ToolTip("Grabando el minijuego. F7 para detener.")
}

StopDigRecording() {
    global g_Recording

    SetTimer(SampleDigGui, 0)
    rows := g_Recording.rows
    g_Recording := ""
    ShowSavedTip(WriteRecording("dig", EXPLORER_RECORD_HEADER, rows))
}

RecordClick() {
    if (g_Recording)
        g_Recording.rows.Push((A_TickCount - g_Recording.startedAt) ",click")
}

SampleDigGui() {
    global g_Recording

    if (!g_Recording)
        return
    elapsed := A_TickCount - g_Recording.startedAt
    if (elapsed > EXPLORER_RECORD_MAX_MS) {
        StopDigRecording()
        return
    }

    parts := ResolveDigParts(g_Recording.parts)
    if (parts != g_Recording.parts)
        g_Recording.raw := Map()
    g_Recording.parts := parts
    if (parts) {
        g_Recording.rows.Push(FormatDigSample(elapsed, parts))
        RecordRawChanges(elapsed, parts)
    } else if (g_Recording.hadDig) {
        g_Recording.rows.Push(elapsed ",closed")
    }
    g_Recording.hadDig := parts ? true : false
}

RecordRawChanges(elapsed, parts) {
    for name, size in EXPLORER_RAW_TARGETS {
        addr := parts.%name%
        current := addr ? ReadBytes(addr, size) : 0
        if (!current)
            continue
        if (g_Recording.raw.Has(name))
            AppendRawDiff(elapsed, name, g_Recording.raw[name], current)
        g_Recording.raw[name] := current
    }
}

; One row per 4-byte word that changed, shown as both an integer and a float
; since the field's type is not known yet.
AppendRawDiff(elapsed, name, before, after) {
    offset := 0
    while (offset + 4 <= after.Size) {
        oldWord := NumGet(before, offset, "UInt")
        newWord := NumGet(after, offset, "UInt")
        if (oldWord != newWord)
            g_Recording.rows.Push(Format("{},raw,{},0x{:X},{},{},{:.4f},{:.4f}"
                , elapsed, name, offset, oldWord, newWord, NumGet(before, offset, "Float"), NumGet(after, offset, "Float")))
        offset += 4
    }
}

FormatDigSample(elapsed, parts) {
    depthText := parts.depth ? ReadGuiText(parts.depth) : ""
    return Format("{},sample,{},{},{},{},{},{},{},{},{},{},{}"
        , elapsed
        , ReadScaleX(parts.playerBar, "FramePositionX")
        , ReadScaleX(parts.hit, "FramePositionX"), ReadScaleX(parts.hit, "FrameSizeX")
        , ReadScaleX(parts.strong, "FramePositionX"), ReadScaleX(parts.strong, "FrameSizeX")
        , ReadScaleX(parts.heart, "FramePositionX"), ReadScaleX(parts.healthBar, "FrameSizeX")
        , depthText, ReadGuiVisible(parts.strength), ReadGuiVisible(parts.clock), ReadDigRarity(parts))
}

WriteRecording(prefix, header, rows) {
    DirCreate(EXPLORER_DUMP_DIR)
    path := EXPLORER_DUMP_DIR "\" prefix "-" FormatTime(, "yyyyMMdd-HHmmss") ".csv"

    recordFile := FileOpen(path, "w", "UTF-8")
    recordFile.Write(header "`n")
    for row in rows
        recordFile.Write(row "`n")
    recordFile.Close()
    return path
}

SnapshotTree(root) {
    entries := []
    CollectNode({ addr: root, name: ReadInstanceName(root), path: "PlayerGui", depth: 0 }, entries)
    return entries
}

CollectNode(node, entries) {
    entries.Push(DescribeNode(node))
    if (node.depth >= EXPLORER_MAX_DEPTH)
        return

    for child in ReadChildren(node.addr) {
        name := ReadInstanceName(child)
        CollectNode({ addr: child, name: name, path: node.path "/" name, depth: node.depth + 1 }, entries)
    }
}

DescribeNode(node) {
    global OFFSETS

    className := ReadClassName(node.addr)
    detail := ""
    if (EXPLORER_GUI_CLASSES.Has(className))
        detail := DescribeGuiObject(node.addr, className)
    else if (className = "ScreenGui" && OFFSETS.Has("ScreenGuiEnabled"))
        detail := "enabled=" ReadByte(node.addr + (OFFSETS["ScreenGuiEnabled"] + 0))

    return { path: node.path, name: node.name, depth: node.depth, className: className, detail: detail }
}

DescribeGuiObject(addr, className) {
    global OFFSETS

    visible := OFFSETS.Has("FrameVisible") ? ReadByte(addr + (OFFSETS["FrameVisible"] + 0)) : "?"
    detail := Format("vis={} pos=({}) size=({}) abs={}"
        , visible, ReadUDim2(addr, "FramePositionX"), ReadUDim2(addr, "FrameSizeX"), ReadAbsoluteRect(addr))

    if (InStr(className, "Text")) {
        text := StrReplace(StrReplace(ReadGuiText(addr), "`r"), "`n", "\n")
        detail .= ' text="' text '"'
    }
    return detail
}

; UDim2 is laid out as X.Scale (float), X.Offset (int), Y.Scale, Y.Offset.
ReadUDim2(addr, offsetKey) {
    global OFFSETS

    if (!OFFSETS.Has(offsetKey))
        return "?"
    buf := ReadBytes(addr + (OFFSETS[offsetKey] + 0), 16)
    if (!buf)
        return "?"

    return Format("{:.4f},{},{:.4f},{}"
        , NumGet(buf, 0, "Float"), NumGet(buf, 4, "Int"), NumGet(buf, 8, "Float"), NumGet(buf, 12, "Int"))
}

ReadAbsoluteRect(addr) {
    global OFFSETS

    if (!OFFSETS.Has("AbsolutePosition") || !OFFSETS.Has("AbsoluteSize"))
        return "?"
    try {
        position := ReadFloats(addr + (OFFSETS["AbsolutePosition"] + 0), 2)
        size := ReadFloats(addr + (OFFSETS["AbsoluteSize"] + 0), 2)
    } catch {
        return "?"
    }
    return Format("{:.1f},{:.1f} {:.1f}x{:.1f}", position[1], position[2], size[1], size[2])
}

WriteDump(first, second) {
    DirCreate(EXPLORER_DUMP_DIR)
    path := EXPLORER_DUMP_DIR "\gui-" FormatTime(, "yyyyMMdd-HHmmss") ".txt"

    dumpFile := FileOpen(path, "w", "UTF-8")
    dumpFile.Write(FormatChanges(first, second))
    dumpFile.Write("`n=== Arbol completo ===`n")
    for entry in second
        dumpFile.Write(Format("{:" (entry.depth * 2 + 1) "}", "") entry.name " [" entry.className "] " entry.detail "`n")
    dumpFile.Close()
    return path
}

; Elements whose position, size or text moved between two walks of the tree. A walk
; of the whole PlayerGui takes seconds, so this is not a precise time window.
FormatChanges(first, second) {
    text := "=== Cambios entre dos lecturas ===`n"
    Loop Min(first.Length, second.Length) {
        before := first[A_Index]
        after := second[A_Index]
        if (before.path = after.path && before.detail != after.detail)
            text .= after.path "`n    antes:   " before.detail "`n    despues: " after.detail "`n"
    }
    return text
}
