import XCTest
@testable import FadioFeatures

final class BadgeArtTests: XCTestCase {
    private func badge(_ json: String) throws -> Badge {
        try JSONCoding.decoder.decode(Badge.self, from: Data(json.utf8))
    }

    func testPerfectWeekIsACalendarWithSeven() {
        XCTAssertEqual(BadgeArt.objective(title: "Semaine parfaite").glyph, .calendar("7"))
        XCTAssertEqual(BadgeArt.objective(title: "Assiduité mensuelle").glyph, .calendar("25"))
        XCTAssertEqual(BadgeArt.make(key: "perfect_weeks_12"), BadgeArt(glyph: .calendar("7"), number: "× 12", tint: .amber))
        XCTAssertNil(BadgeArt.make(key: "perfect_weeks_1").number)
    }

    func testObjectivesFromTheirTitleOrTheServer() {
        XCTAssertEqual(BadgeArt.objective(title: "Un nouveau record").glyph, .symbol("trophy.fill"))
        XCTAssertNil(BadgeArt.objective(title: "Un nouveau record").number)
        XCTAssertEqual(BadgeArt.objective(title: "3 séances cette semaine"), BadgeArt(glyph: .symbol("dumbbell.fill"), number: "3", tint: .effort))
        XCTAssertEqual(BadgeArt.objective(title: "Hydratation 5 jours").glyph, .symbol("drop.fill"))
        XCTAssertEqual(BadgeArt.objective(title: "10 000 pas"), BadgeArt(glyph: .symbol("figure.walk"), tint: .water))
        XCTAssertEqual(BadgeArt.objective(title: "Manger des protéines").glyph, .symbol("target"), "« pr… » n'est pas un record")
        XCTAssertEqual(BadgeArt.objective(title: "Mon titre", metric: "volume_in_period", target: 50_000).number, "50 t")
    }

    func testBadgesFromTheirMetricOrTheirKey() throws {
        XCTAssertEqual(try badge(#"{"id":"u","key":"workouts_100","metric":"workouts_completed","ruleValue":100}"#).art.number, "100")
        XCTAssertEqual(BadgeArt.make(key: "workouts_100").number, "100")
        XCTAssertEqual(BadgeArt.make(key: "steps_day_20k").number, "20k")
        XCTAssertEqual(BadgeArt.make(key: "steps_total_1m").number, "1M")
        XCTAssertEqual(BadgeArt.make(key: "volume_10t").number, "10 t")
        XCTAssertEqual(BadgeArt.make(key: "distinct_foods_50").glyph, .symbol("carrot.fill"))
        XCTAssertEqual(BadgeArt.make(key: "first_log").glyph, .symbol("sparkles"))
        XCTAssertEqual(BadgeArt.make(key: "inconnu").glyph, .symbol("rosette"))
        XCTAssertEqual(BadgeArt.make(key: nil).glyph, .symbol("rosette"))
    }

    func testDatesHaveTheirOwnDrawing() {
        XCTAssertEqual(BadgeArt.make(key: "workout_on_12_25").glyph, .symbol("gift.fill"))
        XCTAssertNil(BadgeArt.make(key: "workout_on_12_25").number)
        XCTAssertEqual(BadgeArt.make(key: "workout_on_01_01").glyph, .symbol("party.popper.fill"))
        XCTAssertEqual(BadgeArt.make(key: "friday13_workouts").glyph, .calendar("13"))
        XCTAssertEqual(BadgeArt.make(key: "workout_on_08_15").glyph, .calendar("15"), "une fête ajoutée plus tard au serveur")
    }

    func testMysteryStaysHiddenUntilEarned() throws {
        var secret = try badge(#"{"id":"u","key":"workout_on_12_25","name":"Séance de Noël","secret":true}"#)
        XCTAssertTrue(secret.isMystery)
        XCTAssertTrue(secret.isAboutADay)
        secret.unlockedAt = "2026-12-25T10:00:00Z"
        XCTAssertFalse(secret.isMystery)
        XCTAssertFalse(try badge(#"{"id":"v","key":"workouts_10"}"#).isMystery)
    }

    /// Vingt badges d'un coup : une seule célébration, la plus rare en vedette, et tous sont vus.
    func testBurstIsCelebratedOnce() throws {
        let unlocks = try ["bronze", "silver", "gold", "silver", "gold"].enumerated().map { index, tier in
            try JSONCoding.decoder.decode(BadgeUnlock.self, from: Data(#"""
            {"kind":"badge","id":"b\#(index)","at":"2026-12-25T10:00:0\#(index)Z","badge":{"key":"k\#(index)","name":"N\#(index)","tier":"\#(tier)"}}
            """#.utf8))
        }
        let now = try XCTUnwrap(CelebrationPicker.parseDate("2026-12-25T10:05:00Z"))
        let burst = CelebrationPicker.next(unlocks: unlocks, seen: [], initialized: true, now: now)
        XCTAssertEqual(burst.celebrate?.id, "b2")
        XCTAssertEqual(burst.others, 4)
        XCTAssertEqual(Set(burst.markSeen), Set(unlocks.map(\.id)))
        let few = CelebrationPicker.next(unlocks: Array(unlocks.prefix(3)), seen: [], initialized: true, now: now)
        XCTAssertEqual(few.celebrate?.id, "b0")
        XCTAssertEqual(few.markSeen, ["b0"])
        XCTAssertEqual(few.others, 0)
    }
}
