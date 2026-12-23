import XCTest
@testable import FadioCore

final class GamificationTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONCoding.decoder.decode(T.self, from: Data(json.utf8))
    }

    private func body(_ request: APIRequest) -> String {
        String(decoding: request.body ?? Data(), as: UTF8.self)
    }

    func testSummaryWithStreakList() throws {
        let summary = try decode(GamificationSummary.self, #"{"level":7,"xp":1450,"nextLevelXp":1600,"levelStartXp":1300,"streaks":[{"key":"logging","current":9,"best":21},{"type":"workouts","currentStreak":3}]}"#)
        XCTAssertEqual(summary.level, 7)
        XCTAssertEqual(summary.xp, 1450)
        XCTAssertEqual(summary.streaks.map(\.key), ["logging", "workouts"])
        XCTAssertEqual(summary.streaks.last?.current, 3)
        XCTAssertEqual(summary.levelProgress ?? -1, 0.5, accuracy: 0.0001)
    }

    func testSummaryWithStreakDictionaryAndAliases() throws {
        let summary = try decode(GamificationSummary.self, #"{"currentLevel":"3","totalXp":220.5,"xpForNextLevel":300,"streaks":{"workouts":{"current":2,"longest":5},"logging":4}}"#)
        XCTAssertEqual(summary.level, 3)
        XCTAssertEqual(summary.nextLevelXp, 300)
        XCTAssertEqual(summary.streaks.map(\.key), ["logging", "workouts"])
        XCTAssertEqual(summary.streaks.first?.current, 4)
        XCTAssertEqual(summary.streaks.last?.best, 5)
    }

    func testSummaryEmptyObject() throws {
        let summary = try decode(GamificationSummary.self, #"{}"#)
        XCTAssertNil(summary.level)
        XCTAssertEqual(summary.streaks, [])
        XCTAssertNil(summary.levelProgress)
    }

    func testBadgesAndUnlocks() throws {
        let catalog = try decode(LooseList<Badge>.self, #"{"badges":[{"key":"first_workout","title":"Première séance","tier":"bronze"},{"id":"x","name":"X","unlockedAt":"2026-12-16T10:00:00Z"},{"name":"sans id"}]}"#)
        XCTAssertEqual(catalog.items.map(\.id), ["first_workout", "x"])
        XCTAssertEqual(catalog.items.first?.name, "Première séance")
        XCTAssertFalse(catalog.items[0].isUnlocked)
        XCTAssertTrue(catalog.items[1].isUnlocked)

        let unlocks = try decode(LooseList<BadgeUnlock>.self, #"[{"badge":{"key":"streak_7","name":"7 jours"},"unlockedAt":"2026-12-16T10:00:00Z","xp":50}]"#)
        XCTAssertEqual(unlocks.items.first?.id, "streak_7")
        XCTAssertEqual(unlocks.items.first?.badge?.name, "7 jours")
        XCTAssertEqual(try decode(LooseList<BadgeUnlock>.self, #"{"unlocks":[]}"#).items, [])
    }

    /// Les formes exactes du serveur (`getGamificationSummary`, `listUserBadges`, `listRecentUnlocks`).
    func testServerShapes() throws {
        let summary = try decode(GamificationSummary.self, #"{"xp":{"total":1450,"level":7,"xpIntoLevel":150,"xpForNextLevel":300,"nextLevelXp":1600,"progress":0.5},"lifetime":{"workoutsCompleted":1178,"firstWorkoutDate":"2024-03-02"},"streaks":[{"streakType":"logging","currentCount":12,"bestCount":21,"lastSuccessDate":"2026-12-20"}],"badges":{"earnedCount":4},"objectives":{"active":[]}}"#)
        XCTAssertEqual(summary.level, 7)
        XCTAssertEqual(summary.xp, 1450)
        XCTAssertEqual(summary.nextLevelXp, 1600)
        XCTAssertEqual(summary.levelProgress ?? -1, 0.5, accuracy: 0.0001)
        XCTAssertEqual(summary.lifetime?.workoutsCompleted, 1178)
        XCTAssertEqual(summary.streaks.first?.key, "logging")
        XCTAssertEqual(summary.streaks.first?.current, 12)
        XCTAssertEqual(summary.streaks.first?.best, 21)

        let mine = try decode(LooseList<Badge>.self, #"{"badges":[{"id":"row-1","earnedAt":"2026-12-16T10:00:00Z","context":{},"badge":{"id":"cat-9","key":"streak_7","name":"7 jours","icon":"award"}}]}"#)
        XCTAssertEqual(mine.items.first?.id, "cat-9", "l'identifiant du catalogue, pas celui de la ligne")
        XCTAssertEqual(mine.items.first?.name, "7 jours")
        XCTAssertEqual(mine.items.first?.unlockedAt, "2026-12-16T10:00:00Z")

        let unlocks = try decode(LooseList<BadgeUnlock>.self, #"{"unlocks":[{"kind":"badge","id":"badge:1","at":"2026-12-16T10:00:00Z","badge":{"id":"cat-9","name":"7 jours"}},{"kind":"level_up","id":"event:2","at":"2026-12-15T10:00:00Z","level":12},{"kind":"objective","id":"event:3","at":"2026-12-14T10:00:00Z","title":"12 séances","xp":50}]}"#).items
        XCTAssertEqual(unlocks.map(\.content), [.badge(name: "7 jours"), .levelUp(level: 12), .objective(title: "12 séances")])
        XCTAssertEqual(unlocks.map(\.unlockedAt), ["2026-12-16T10:00:00Z", "2026-12-15T10:00:00Z", "2026-12-14T10:00:00Z"])
    }

    func testLeaderboard() throws {
        let board = try decode(SocialLeaderboardResponse.self, #"{"leaderboard":[{"rank":1,"user":{"id":"u1","username":"sam"},"value":12,"isMe":false},{"rank":2,"userId":"me","score":9,"isMe":true}]}"#)
        XCTAssertEqual(board.rows.map(\.rank), [1, 2])
        XCTAssertEqual(board.rows.last?.user?.id, "me")
        XCTAssertEqual(board.rows.last?.value, 9)
        XCTAssertTrue(board.rows.last?.isMe ?? false)
        XCTAssertTrue(board.supports(.xp))
        XCTAssertFalse(board.supports(.sessions), "un serveur qui ne dit pas ce qu'il range ne connaît pas les séances")
        let sessions = try decode(SocialLeaderboardResponse.self, #"{"metric":"sessions","days":30,"entries":[{"rank":1,"userId":"u1","xp":900,"value":12}]}"#)
        XCTAssertTrue(sessions.supports(.sessions))
        XCTAssertFalse(sessions.supports(.steps))
        XCTAssertEqual(sessions.rows.first?.score(for: .sessions), 12)
    }

    func testObjectiveMetricsFromDocumentation() {
        XCTAssertEqual(ObjectiveMetric.allCases.map(\.rawValue), [
            "log_days_in_period", "hydration_days_in_period", "steps_days_in_period", "macro_days_in_period",
            "workouts_in_period", "meals_in_period", "pr_in_period", "volume_in_period", "distance_in_period",
            "duration_in_period", "e1rm_best_in_period",
        ])
        XCTAssertTrue(metricRequiresReference("e1rm_best_in_period"))
        XCTAssertFalse(metricRequiresReference("workouts_in_period"))
        XCTAssertFalse(metricRequiresReference("metrique_future"))
    }

    func testObjectiveDecodingTolerant() throws {
        let objective = try decode(PerformanceObjective.self, #"{"id":5,"title":"100 kg au développé couché","metric":"e1rm_best_in_period","target":100,"current":92.5,"metricRef":"uuid-exercice","period":"monthly"}"#)
        XCTAssertEqual(objective.id, "5")
        XCTAssertEqual(objective.metricValue, .e1rmBestInPeriod)
        XCTAssertEqual(objective.periodValue, .monthly)
        XCTAssertFalse(objective.isCompleted)
        let unknown = try decode(PerformanceObjective.self, #"{"id":"o","metric":"nouvelle","period":"yearly","target":3,"progress":3}"#)
        XCTAssertNil(unknown.metricValue)
        XCTAssertNil(unknown.periodValue)
        XCTAssertTrue(unknown.isCompleted)
    }

    func testCreateObjectiveFromDocumentation() throws {
        let body = CreateObjectiveBody(title: "100 kg au développé couché", metric: .e1rmBestInPeriod, target: 100, metricRef: "uuid-exercice", period: .monthly)
        XCTAssertTrue(body.isValid)
        let request = try Endpoints.createObjective(body)
        XCTAssertEqual(request.method, .post)
        XCTAssertEqual(request.path, "/gamification/objectives")
        XCTAssertNotNil(request.idempotencyKey)
        XCTAssertEqual(self.body(request), #"{"metric":"e1rm_best_in_period","metricRef":"uuid-exercice","period":"monthly","target":100,"title":"100 kg au développé couché"}"#)
    }

    func testObjectiveValidation() {
        XCTAssertFalse(CreateObjectiveBody(title: "1RM", metric: .e1rmBestInPeriod, target: 100).isValid)
        XCTAssertFalse(CreateObjectiveBody(title: "  ", metric: .workoutsInPeriod, target: 3).isValid)
        XCTAssertFalse(CreateObjectiveBody(title: "Séances", metric: .workoutsInPeriod, target: 0).isValid)
        XCTAssertTrue(CreateObjectiveBody(title: "Séances", metric: .workoutsInPeriod, target: 3).isValid)
    }

    func testReadRoutes() {
        XCTAssertEqual(Endpoints.gamificationSummary().path, "/gamification/summary")
        XCTAssertEqual(Endpoints.badgeCatalog().path, "/gamification/badges/catalog")
        XCTAssertEqual(Endpoints.myBadges().path, "/gamification/badges/me")
        let unlocks = Endpoints.recentUnlocks(days: 7, limit: 10)
        XCTAssertEqual(unlocks.path, "/gamification/unlocks/recent")
        XCTAssertEqual(unlocks.query, ["days": "7", "limit": "10"])
        let board = Endpoints.leaderboard(metric: "workouts", days: 30)
        XCTAssertEqual(board.path, "/gamification/leaderboard")
        XCTAssertEqual(board.query, ["metric": "workouts", "days": "30"])
        XCTAssertEqual(Endpoints.leaderboard().query, [:])
        XCTAssertEqual(Endpoints.objectives().path, "/gamification/objectives")
        XCTAssertEqual(Endpoints.objectives().method, .get)
    }

    func testDeleteObjective() {
        let request = Endpoints.deleteObjective(id: "o1")
        XCTAssertEqual(request.method, .delete)
        XCTAssertEqual(request.path, "/gamification/objectives/o1")
        XCTAssertNotNil(request.idempotencyKey)
    }
}
