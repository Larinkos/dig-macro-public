; ============================================================================
;  dig-macro, based on OpenMacro XTernal
;  SPDX-License-Identifier: AGPL-3.0-only
;  SPDX-FileCopyrightText: (c) 2026 OpenMacro XTernal (@anorexc)
;
;  Licensed under the GNU Affero General Public License, version 3.0 ONLY.
;  Full terms: see the LICENSE file in the project root, or
;  https://www.gnu.org/licenses/agpl-3.0.txt
; ============================================================================
; Replays an Explorer F7 recording through the macro's aiming and reports where
; the bar really was at each moment the macro would have clicked.
; Usage: AutoHotkey64.exe /ErrorStdOut ReplayAim.ahk <dig-*.csv>
#Requires AutoHotkey v2.0
#NoTrayIcon

#Include ..\shared\DigCore.ahk
#Include ..\shared\DigGame.ahk
#Include ..\shared\DigAim.ahk

if (A_Args.Length < 1) {
    FileAppend("Usage: ReplayAim.ahk <recording.csv>`n", "*")
    ExitApp(1)
}
ReplayRecording(A_Args[1])
ExitApp(0)

ReplayRecording(path) {
    segments := SplitIntoZoneSegments(ReadRecordedSamples(path))
    strong := 0, inHit := 0, missed := 0, noShot := 0
    for segment in segments {
        shot := FindReplayShot(segment)
        if (!shot) {
            noShot += 1
            continue
        }
        FileAppend(Format("t={:6} zone={:.4f} half={:.4f} bar_at_click={:.4f} off_by={:.4f} ({})`n"
            , Round(shot.at), shot.zoneX, shot.halfWidth, shot.bar, shot.offBy, shot.verdict), "*")
        if (shot.verdict = "STRONG")
            strong += 1
        else if (shot.verdict = "hit")
            inHit += 1
        else
            missed += 1
    }
    FileAppend(Format("`nSweet spot: {}  Normal spot: {}  Miss: {}  No shot in window: {}`n", strong, inHit, missed, noShot), "*")
}

ReadRecordedSamples(path) {
    samples := []
    for line in StrSplit(FileRead(path, "UTF-8"), "`n", "`r") {
        fields := StrSplit(line, ",")
        if (fields.Length < 10 || fields[2] != "sample")
            continue
        samples.Push({ at: fields[1] + 0, bar: fields[3] + 0, hitX: fields[4] + 0, hitW: fields[5] + 0
            , strongX: fields[6] + 0, strongW: fields[7] + 0, health: 1.0, depth: ParseDepthPercent(fields[10]) })
    }
    return samples
}

; Runs of samples with the same real zones: one per click the player made.
SplitIntoZoneSegments(samples) {
    segments := []
    current := []
    for sample in samples {
        if (!AreDigZonesReady(sample) || sample.depth = 0)
            continue
        if (current.Length && (current[1].strongX != sample.strongX || sample.at - current[current.Length].at > 100)) {
            segments.Push(current)
            current := []
        }
        current.Push(sample)
    }
    if (current.Length)
        segments.Push(current)
    return segments
}

; The first click the macro would send in this segment, judged by the recorded
; bar position at the moment it predicted the crossing.
FindReplayShot(segment) {
    aim := NewAim()
    for sample in segment {
        AddBarSample(aim.history, sample.at, sample.bar)
        plan := ChooseClick(sample, aim, sample.at)
        if (!plan)
            continue
        bar := InterpolateBar(segment, plan.at + aim.lead)
        if (bar = "")
            return 0
        offBy := Abs(bar - sample.strongX)
        verdict := (offBy <= sample.strongW / 2) ? "STRONG" : (offBy <= sample.hitW / 2) ? "hit" : "MISS"
        return { at: plan.at, zoneX: sample.strongX, halfWidth: sample.strongW / 2, bar: bar, offBy: offBy, verdict: verdict }
    }
    return 0
}

InterpolateBar(segment, at) {
    Loop segment.Length - 1 {
        before := segment[A_Index]
        after := segment[A_Index + 1]
        if (before.at <= at && at <= after.at) {
            span := after.at - before.at
            return span ? before.bar + (after.bar - before.bar) * (at - before.at) / span : before.bar
        }
    }
    return ""
}
