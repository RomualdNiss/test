import XCTest
@testable import FadioFeatures

/// Un PNG 8×8 (celui de Léa en démo).
private let tinyPNG = "iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAATklEQVR42mP4n5/4LS/nTU754+ymW1m9FzJmHE9fvC9tHQNW0S0puxiwiq5OPsqAVXRh4gUGrKIzEm4zYBXtj3/GgFW0NfYjA1bRmpg/AHB7dGWTIythAAAAAElFTkSuQmCC"

final class AvatarLinkTests: XCTestCase {
    func testAcceptsHttpsPhotos() throws {
        let url = try XCTUnwrap(AvatarLink.url("https://cdn.example.com/avatars/lea.jpg"))
        XCTAssertTrue(AvatarLink.isRemote(url))
        XCTAssertFalse(AvatarLink.isInline(url))
        XCTAssertNil(AvatarLink.inlineData(url))
        XCTAssertEqual(AvatarLink.cacheKey(url), "https://cdn.example.com/avatars/lea.jpg")
        XCTAssertNotNil(AvatarLink.url("  http://example.com/a.png \n"), "espaces autour retirés")
    }

    func testDecodesInlineImagesLikeTheWebApp() throws {
        let url = try XCTUnwrap(AvatarLink.url("data:image/png;base64,\(tinyPNG)"))
        XCTAssertTrue(AvatarLink.isInline(url))
        XCTAssertFalse(AvatarLink.isRemote(url))
        let data = try XCTUnwrap(AvatarLink.inlineData(url))
        XCTAssertEqual(Array(data.prefix(4)), [0x89, 0x50, 0x4E, 0x47], "signature PNG")

        // Type en majuscules, paramètre en plus, retours à la ligne dans les données : acceptés.
        let messy = "DATA:image/JPEG;charset=binary;base64,\(tinyPNG.prefix(40))\n\(tinyPNG.dropFirst(40))"
        let normalized = try XCTUnwrap(AvatarLink.url(messy))
        XCTAssertEqual(AvatarLink.inlineData(normalized), data)
        for type in ["jpg", "webp", "heic", "gif"] {
            XCTAssertNotNil(AvatarLink.url("data:image/\(type);base64,\(tinyPNG)"), type)
        }
    }

    func testRejectsAnythingElse() {
        let refused: [String?] = [
            nil, "", "   ",
            "javascript:alert(1)",
            "file:///etc/passwd",
            "ftp://example.com/a.png",
            "https://",
            "data:text/html;base64,PHNjcmlwdD5hbGVydCgxKTwvc2NyaXB0Pg==",
            "data:image/svg+xml;base64,PHN2Zz48L3N2Zz4=",
            "data:image/png,pasdebase64",
            "data:image/png;base64,",
            "data:image/png;base64,<script>",
            "data:image/png;base64," + String(repeating: "A", count: AvatarLink.maxInlineLength + 4),
        ]
        for text in refused {
            XCTAssertNil(AvatarLink.url(text), text ?? "nil")
        }
        XCTAssertNil(SafeURL.avatar("javascript:alert(1)"))
        XCTAssertNil(SafeURL.http("data:image/png;base64,\(tinyPNG)"), "SafeURL.http reste réservé à http(s)")
    }

    func testInlineCacheKeyIsShortAndStable() throws {
        let a = try XCTUnwrap(AvatarLink.url("data:image/png;base64,\(tinyPNG)"))
        let b = try XCTUnwrap(AvatarLink.url("data:image/png;base64,\(tinyPNG)"))
        let other = try XCTUnwrap(AvatarLink.url("data:image/png;base64,\(tinyPNG.dropLast(4))AAAA"))
        XCTAssertEqual(AvatarLink.cacheKey(a), AvatarLink.cacheKey(b))
        XCTAssertNotEqual(AvatarLink.cacheKey(a), AvatarLink.cacheKey(other))
        XCTAssertTrue(AvatarLink.cacheKey(a).hasPrefix("inline-"))
        XCTAssertLessThan(AvatarLink.cacheKey(a).count, 48)
    }

    func testPersonRowKeepsInlinePhotoAndSnakeCaseKey() throws {
        let json = #"{"id":"u1","username":"lea","displayName":"Léa","avatar_url":"data:image/png;base64,\#(tinyPNG)"}"#
        let user = try JSONCoding.decoder.decode(SocialUser.self, from: Data(json.utf8))
        XCTAssertNotNil(user.avatarUrl, "`avatar_url` est lu aussi")
        let person = PersonRow(user)
        XCTAssertNotNil(person.avatarURL)
        XCTAssertNotNil(person.avatarURL.flatMap(AvatarLink.inlineData))

        let hostile = PersonRow(SocialUser(id: "u2", avatarUrl: "javascript:alert(1)"))
        XCTAssertNil(hostile.avatarURL)
    }

    func testProfilesReadSnakeCaseAvatar() throws {
        let profile = try JSONCoding.decoder.decode(UserProfile.self, from: Data(#"{"id":"me","avatar_url":"https://x.example/a.png"}"#.utf8))
        XCTAssertEqual(profile.avatarUrl, "https://x.example/a.png")
        let camel = try JSONCoding.decoder.decode(UserProfile.self, from: Data(#"{"id":"me","avatarUrl":"https://x.example/b.png"}"#.utf8))
        XCTAssertEqual(camel.avatarUrl, "https://x.example/b.png")
        let publicProfile = try JSONCoding.decoder.decode(PublicProfile.self, from: Data(#"{"profile":{"id":"u1","avatar_url":"https://x.example/c.png"}}"#.utf8))
        XCTAssertEqual(publicProfile.avatarUrl, "https://x.example/c.png")
    }

    func testInitialsNeverQuestionMark() {
        XCTAssertEqual(PersonRow(id: "1", name: "Léa Martin").initials, "LM")
        XCTAssertEqual(PersonRow(id: "2", name: "Hugo").initials, "H")
        XCTAssertEqual(PersonRow(id: "3", name: "jean paul marc").initials, "JP", "deux lettres au plus")
        XCTAssertEqual(PersonRow(id: "4", username: "max").initials, "M")
        XCTAssertEqual(PersonRow(id: "5", name: "", username: "nora").initials, "N", "un nom vide ne cache pas le pseudo")
        XCTAssertEqual(PersonRow(id: "6", name: "🔥 Max").initials, "M")
        XCTAssertEqual(PersonRow(id: "7").initials, "", "sans nom : vide, la vue montre la silhouette")
        XCTAssertEqual(PersonRow(id: "8", name: "   ").initials, "")
        XCTAssertNil(PersonRow(id: "9", name: "", username: "").title)
        XCTAssertEqual(PersonRow(SocialUser(id: "10", username: "ines", displayName: "")).title, "ines")
    }
}

final class NotificationVisualTests: XCTestCase {
    func testServerTypesMapToKinds() {
        let expected: [(String, NotificationGroup.Kind)] = [
            ("social_post_reaction_received", .reaction),
            ("social_comment_reaction_received", .reaction),
            ("social_comment_received", .comment),
            ("social_comment_reply_received", .reply),
            ("social_post_published", .post),
            ("friend_request_received", .friendRequest),
            ("friend_request_accepted", .friendAccepted),
            ("friend_request", .friendRequest),
            ("badge_earned", .badge),
            ("badge_unlocked", .badge),
            ("level_up", .levelUp),
            ("objective_completed", .objective),
            ("goal_reached", .objective),
            ("streak_milestone", .streak),
            ("challenge_invite", .challenge),
            ("encouragement", .encouragement),
            ("system_announcement", .system),
            ("mystere", .other),
        ]
        for (type, kind) in expected {
            XCTAssertEqual(NotificationGroup.kind(of: type), kind, type)
        }
        XCTAssertEqual(NotificationGroup.kind(of: nil), .other)
    }

    func testVisualFollowsNatureNeverAnEmptyAvatar() {
        let lea = PersonRow(id: "u1", name: "Léa")
        func visual(_ kind: NotificationGroup.Kind, actors: [PersonRow] = []) -> NotificationVisual {
            NotificationGroup(id: "n", kind: kind, actors: actors).visual
        }
        XCTAssertEqual(visual(.reaction, actors: [lea]), .person)
        XCTAssertEqual(visual(.friendRequest, actors: [lea]), .person)
        XCTAssertEqual(visual(.challenge, actors: [lea]), .person)
        XCTAssertEqual(visual(.comment), .bell, "social sans auteur : la cloche, pas « ? »")
        XCTAssertEqual(visual(.badge), .badge)
        XCTAssertEqual(visual(.badge, actors: [lea]), .badge, "un badge reste un badge")
        XCTAssertEqual(visual(.levelUp), .level)
        XCTAssertEqual(visual(.objective), .objective)
        XCTAssertEqual(visual(.streak), .streak)
        XCTAssertEqual(visual(.encouragement), .mascot)
        XCTAssertEqual(visual(.system), .fadio)
        XCTAssertEqual(visual(.other), .bell)
        XCTAssertEqual(visual(.other, actors: [lea]), .person)
    }

    func testGroupsKeepTypeAndPayload() throws {
        let json = """
        [
          {"id":"a","type":"badge_earned","payload":{"badgeKey":"streak_7","badgeName":"7 jours d'affilée","tier":"bronze"},"createdAt":"2026-12-17T08:00:00Z","relatedUser":null},
          {"id":"b","type":"level_up","payload":{"level":8,"previousLevel":7},"createdAt":"2026-12-17T07:00:00Z"},
          {"id":"c","type":"objective_completed","payload":{"objectiveId":"o1","title":"Squat à 80 kg","xp":50},"createdAt":"2026-12-17T06:00:00Z"},
          {"id":"d","type":"social_post_reaction_received","payload":{"postId":"p1","fromUserId":"u1","reactionType":"fire"},
           "relatedUser":{"id":"u1","username":"lea","displayName":"Léa","avatarUrl":"data:image/png;base64,\(tinyPNG)"},
           "createdAt":"2026-12-17T05:00:00Z"}
        ]
        """
        let list = try JSONCoding.decoder.decode([SocialNotification].self, from: Data(json.utf8))
        let context = FadioContext.stub(now: { Date(timeIntervalSince1970: 1_797_498_000) })
        let groups = NotificationGrouping.sections(list, context: context).flatMap(\.groups)
        XCTAssertEqual(groups.map(\.kind), [.badge, .levelUp, .objective, .reaction])
        XCTAssertEqual(groups.map(\.rawType), ["badge_earned", "level_up", "objective_completed", "social_post_reaction_received"])
        XCTAssertEqual(groups.map(\.visual), [.badge, .level, .objective, .person])

        XCTAssertEqual(groups[0].details.badgeName, "7 jours d'affilée")
        XCTAssertEqual(groups[0].details.badgeTier, "bronze")
        XCTAssertTrue(groups[0].actors.isEmpty)
        XCTAssertEqual(groups[0].target, .badges)
        XCTAssertEqual(groups[1].details.level, 8)
        XCTAssertEqual(groups[1].target, .badges)
        XCTAssertEqual(groups[2].details.objectiveTitle, "Squat à 80 kg")
        XCTAssertEqual(groups[2].target, .objectives)
        XCTAssertEqual(groups[3].details.reactionType, "fire")
        XCTAssertEqual(groups[3].postID, "p1")
        XCTAssertNotNil(groups[3].actors.first?.avatarURL, "la photo intégrée de l'auteur arrive jusqu'à la ligne")
    }

    func testDetailsReadNestedBadgeAndIgnoreOtherShapes() throws {
        let nested = try JSONCoding.decoder.decode(JSONValue.self, from: Data(#"{"badge":{"name":"100 séances","tier":"gold"}}"#.utf8))
        XCTAssertEqual(NotificationDetails(nested).badgeName, "100 séances")
        XCTAssertEqual(NotificationDetails(nested).badgeTier, "gold")
        XCTAssertEqual(NotificationDetails(.string("x")), NotificationDetails())
        XCTAssertEqual(NotificationDetails(nil), NotificationDetails())
        let text = try JSONCoding.decoder.decode(JSONValue.self, from: Data(#"{"level":"9","title":"  "}"#.utf8))
        XCTAssertEqual(NotificationDetails(text).level, 9)
        XCTAssertNil(NotificationDetails(text).objectiveTitle, "un titre vide est ignoré")
    }
}

final class DayMomentTests: XCTestCase {
    /// Lundi 21 décembre 2026, 8 h 30 à Paris.
    private let context = FadioContext.stub(now: { SocialTime.date("2026-12-21T07:30:00Z")! })

    private func moment(_ stamp: String) -> DayMoment {
        DayMoment.of(SocialTime.date(stamp)!, in: context)
    }

    func testCountsCalendarDaysNotRoundedGaps() {
        XCTAssertEqual(moment("2026-12-21T06:00:00Z"), .today)
        XCTAssertEqual(moment("2026-12-20T23:30:00Z"), .today, "0 h 30 à Paris : déjà lundi")
        XCTAssertEqual(moment("2026-12-20T20:40:00Z"), .yesterday)
        XCTAssertEqual(moment("2026-12-19T23:30:00Z"), .yesterday, "dimanche 0 h 30 à Paris")
        XCTAssertEqual(moment("2026-12-19T18:50:00Z"), .day(DayKey("2026-12-19")!), "avant-hier : on nomme le jour")
        // Vendredi soir vu lundi matin : ~2,5 jours, que le format relatif arrondit en « avant-hier ».
        XCTAssertEqual(moment("2026-12-18T19:00:00Z"), .day(DayKey("2026-12-18")!))
        XCTAssertEqual(moment("2026-12-22T09:00:00Z"), .day(DayKey("2026-12-22")!), "un jour à venir est nommé")
    }

    func testSectionHeadersUseTheSameRule() {
        XCTAssertEqual(DayMoment.of(DayKey("2026-12-21")!, in: context), .today)
        XCTAssertEqual(DayMoment.of(DayKey("2026-12-20")!, in: context), .yesterday)
        XCTAssertEqual(DayMoment.of(DayKey("2026-12-18")!, in: context), .day(DayKey("2026-12-18")!))
    }
}
