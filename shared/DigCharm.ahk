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

; Charms as the backpack shows them, and what a player can ask a chisel for.
; Each card in the Charms list is named by the charm's unique id; its pips are
; Pip_<n>_<Stat>_<Kind> frames with the rank as text, and its abilities are
; ZZ_Passive_<n> frames without one. A chisel rerolls how many pips there are
; and the rank of each, and <n> does not follow the card's order (one Hikers Bag
; pip is Pip_2), so targets go by stat rather than by position. <Kind> is
; Percent or Add (a flat amount), and one charm can roll a stat as both.

global CHARM_LIST_PATH := ["HUD", "Frame", "Equipment", "Charms", "Charms"]
global CHARM_RANKS := ["F", "D", "C", "B", "A", "S", "SS"]
; From the Charms page of the official DIG wiki: for each charm, how many pips
; it can roll ("1-3") and the stat of each.
global CHARM_WIKI_PATH := DIG_ROOT_DIR "\data\charms.json"
; Used for a charm the wiki does not list, when its card shows fewer.
global CHARM_DEFAULT_MAX_PIPS := 3

FindCharmList() {
    return FindChildPath(FindPlayerGui(), CHARM_LIST_PATH)
}

; The list is only clickable while the backpack is open on its Charms tab.
IsCharmListOpen(list) {
    if (!list)
        return false
    charmsTab := ReadParent(list)
    return ReadGuiVisible(charmsTab) = 1 && ReadGuiVisible(ReadParent(charmsTab)) = 1
}

ReadCharm(card) {
    main := FindChildByName(card, "Main")
    if (!main)
        return ""
    charm := {
        id: ReadInstanceName(card), main: main, pips: [], talents: [],
        name: ReadGuiText(FindChildByName(main, "CharmName")),
        rarity: ReadGuiText(FindChildByName(main, "CharmRarity")),
        chiselable: ReadGuiVisible(FindChildByName(main, "UnchiselableLabel")) != 1
    }
    if (charm.name = "")
        return ""
    for child in ReadChildren(FindChildByName(main, "Pips")) {
        name := ReadInstanceName(child)
        if (RegExMatch(name, "^Pip_(\d+)_[A-Za-z]+_([A-Za-z]+)$", &match))
            InsertPip(charm.pips, ReadPip(child, Integer(match[1]), match[2]))
        else if (InStr(name, "ZZ_Passive_") = 1)
            charm.talents.Push(ReadGuiText(FindChildByName(child, "TalentName")))
    }
    return charm
}

ReadPip(frame, order, kind) {
    stat := RTrim(ReadGuiText(FindChildByName(frame, "PipName")), ": ")
    return {
        frame: frame, order: order, stat: stat, kind: kind, key: PipKey(stat, kind),
        rank: ReadGuiText(FindChildByName(frame, "Rank")),
        value: ReadGuiText(FindChildByName(frame, "PipValue"))
    }
}

; "Jump Power" rolled as a percent and as a flat amount are two different keys.
PipKey(stat, kind) {
    return StatKey(stat) "_" StrLower(kind)
}

; "Luck (%)" or "Carry Load (+)".
DescribeStat(stat, kind) {
    return stat (kind = "Percent" ? " (%)" : " (+)")
}

; Pips come back in memory order; they are kept in the order the card shows.
InsertPip(pips, pip) {
    for existing in pips {
        if (pip.order < existing.order) {
            pips.InsertAt(A_Index, pip)
            return
        }
    }
    pips.Push(pip)
}

RankIndex(rank) {
    for known in CHARM_RANKS {
        if (known == rank)
            return A_Index
    }
    return 0
}

; "Boss Damage" in the wiki is "BossDamage" on the card.
StatKey(stat) {
    return StrLower(RegExReplace(stat, "[^A-Za-z]"))
}

; Targets: minPips, the fewest pips accepted (0 for any), and stats, a Map from
; PipKey to { rank, count }: at least count pips of that stat at rank or better
; (an index into CHARM_RANKS, 0 for no target). Other pips do not matter.
NewCharmTargets() {
    return { minPips: 0, stats: Map() }
}

MeetsTargets(charm, targets) {
    if (charm.pips.Length < targets.minPips)
        return false
    for key, target in targets.stats {
        if (target.rank && CountPipsAtRank(charm, key, target.rank) < target.count)
            return false
    }
    return true
}

CountPipsAtRank(charm, key, lowest) {
    count := 0
    for pip in charm.pips {
        if (pip.key = key && RankIndex(pip.rank) >= lowest)
            count += 1
    }
    return count
}

; "Luck (%) A, Carry Load (+) C".
DescribePips(charm) {
    if (!charm.pips.Length)
        return "no pips"
    text := ""
    for pip in charm.pips
        text .= (A_Index > 1 ? ", " : "") DescribeStat(pip.stat, pip.kind) " " pip.rank
    return text
}

; What the charm can roll: { maxPips, stats } where stats lists each stat and
; kind once as { key, stat, kind, maxCount }, maxCount being how many of its
; pips the charm can have at once.
CharmPossibilities(charm) {
    entry := FindWikiCharm(charm.name)
    maxPips := entry ? MaxPipsOf(entry["pips"]) : CHARM_DEFAULT_MAX_PIPS
    wikiStats := []
    if (entry) {
        for slot in entry["slots"]
            AddPossibleStat(wikiStats, RegExReplace(slot, "\s*:.*"), InStr(slot, "%") ? "Percent" : "Add")
    }
    stats := []
    for pip in charm.pips
        AddPossibleStat(stats, pip.stat, pip.kind)
    for possible in wikiStats
        MergeWikiStat(stats, possible)
    return { maxPips: Max(maxPips, charm.pips.Length), stats: stats }
}

; Counts one more pip of a stat and kind, adding it the first time.
AddPossibleStat(stats, stat, kind) {
    key := PipKey(stat, kind)
    for possible in stats {
        if (possible.key = key) {
            possible.maxCount += 1
            return
        }
    }
    stats.Push({ key: key, stat: stat, kind: kind, maxCount: 1 })
}

; The card's name for a stat is kept; the wiki can only raise how many it allows.
MergeWikiStat(stats, wikiStat) {
    for possible in stats {
        if (possible.key = wikiStat.key) {
            possible.maxCount := Max(possible.maxCount, wikiStat.maxCount)
            return
        }
    }
    stats.Push(wikiStat)
}

; "1-3" -> 3, "2" -> 2.
MaxPipsOf(range) {
    return RegExMatch(range, "(\d+)\s*$", &match) ? Integer(match[1]) : CHARM_DEFAULT_MAX_PIPS
}

; The card says "Farmers Hat" where the wiki says "Farmer's Hat".
FindWikiCharm(name) {
    static byKey := LoadWikiCharms()
    return byKey.Get(StatKey(name), "")
}

LoadWikiCharms() {
    byKey := Map()
    try {
        for name, entry in JSON.parse(FileRead(CHARM_WIKI_PATH, "UTF-8"))
            byKey[StatKey(name)] := entry
    } catch {
        return byKey
    }
    return byKey
}

; The card under a GUI point, or 0. Cards scrolled out of the list still have a
; position, so the point must also be inside the list.
FindCardAt(list, point) {
    if (!IsPointInRect(point, ReadGuiRect(list)))
        return 0
    for card in ReadChildren(list) {
        if (IsPointInRect(point, ReadGuiRect(card)))
            return card
    }
    return 0
}

IsPointInRect(point, rect) {
    return rect && point[1] >= rect.x && point[1] < rect.x + rect.w && point[2] >= rect.y && point[2] < rect.y + rect.h
}

IsRectInside(inner, outer) {
    return inner && outer && inner.x >= outer.x && inner.y >= outer.y
        && inner.x + inner.w <= outer.x + outer.w && inner.y + inner.h <= outer.y + outer.h
}

CardIds(list) {
    ids := Map()
    for card in ReadChildren(list)
        ids[ReadInstanceName(card)] := true
    return ids
}

; The chosen charm's card, or 0. If its id is gone, a card of the same name and
; rarity that was not in the list before the chisel is taken as its new card.
FindChosenCard(list, charm, idsBefore) {
    card := FindChildByName(list, charm.id)
    if (card || !idsBefore)
        return card
    found := 0
    for candidate in ReadChildren(list) {
        if (idsBefore.Has(ReadInstanceName(candidate)))
            continue
        main := FindChildByName(candidate, "Main")
        if (main && ReadGuiText(FindChildByName(main, "CharmName")) = charm.name && ReadGuiText(FindChildByName(main, "CharmRarity")) = charm.rarity) {
            if (found)
                return 0
            found := candidate
        }
    }
    return found
}
