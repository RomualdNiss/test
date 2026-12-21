import XCTest
@testable import FadioCore

final class DayAPITests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONCoding.decoder.decode(T.self, from: Data(json.utf8))
    }

    private func body(_ request: APIRequest) -> String {
        String(decoding: request.body ?? Data(), as: UTF8.self)
    }

    private let entryJSON = #"{"id":812,"date":"2026-12-16","kcalIn":1850,"kcalOut":2620,"balance":-770,"steps":9400,"water":1.75,"weight":81.4,"p":142,"c":190,"f":58,"sleepHours":7.5,"notes":""}"#
    private let day = DayKey("2026-12-16")!

    func testDaySummaryFromDocumentation() throws {
        let summary = try decode(DaySummary.self, #"{"date":"2026-12-16","hasEntry":true,"planLevel":"intermediate","entry":{"id":812,"date":"2026-12-16","kcalIn":1850,"kcalOut":2620,"balance":-770,"steps":9400,"water":1.75,"weight":81.4,"p":142,"c":190,"f":58,"sleepHours":7.5,"notes":""},"energy":{"kcalIn":1850,"tef":185,"kcalOut":2620,"balance":-770,"activeKcal":610},"goals":{"kcalIn":2380,"kcalInBase":2250,"kcalInAdaptiveBonus":130,"kcalInAdaptive":true,"macros":{"proteinGoal":165,"carbsGoal":262,"fatGoal":75},"activeKcal":480,"totalOut":2750,"balance":-500,"steps":9000,"hydration":2.5},"status":{"kcalIn":{"status":"under","remaining":530},"balance":{"status":"on_target"}},"targets":{},"settings":{}}"#)
        XCTAssertEqual(summary.day, day)
        XCTAssertEqual(summary.hasEntry, true)
        XCTAssertEqual(summary.planLevel, "intermediate")
        XCTAssertEqual(summary.entry?.id, 812)
        XCTAssertEqual(summary.entry?.p, 142)
        XCTAssertEqual(summary.entry?.sleepHours, 7.5)
        XCTAssertEqual(summary.energy?.tef, 185)
        XCTAssertEqual(summary.energy?.activeKcal, 610)
        XCTAssertEqual(summary.goals?.kcalIn, 2380)
        XCTAssertEqual(summary.goals?.kcalInBase, 2250)
        XCTAssertEqual(summary.goals?.kcalInAdaptive, true)
        XCTAssertEqual(summary.goals?.macros?.carbsGoal, 262)
        XCTAssertEqual(summary.goals?.activeKcal, 480)
        XCTAssertEqual(summary.goals?.totalOut, 2750)
        XCTAssertEqual(summary.goals?.balance, -500)
        XCTAssertEqual(summary.goals?.steps, 9000)
        XCTAssertEqual(summary.goals?.hydration, 2.5)
        XCTAssertEqual(summary.status?.kcalIn?.status, "under")
        XCTAssertEqual(summary.status?.kcalIn?.remaining, 530)
        XCTAssertEqual(summary.status?.balance?.isOnTarget, true)
        XCTAssertNil(summary.status?.steps)
    }

    func testDaySummaryWithoutEntryAndUnknownStatuses() throws {
        let summary = try decode(DaySummary.self, #"{"date":"2026-12-17","hasEntry":false,"entry":null,"status":{"sleep":{"status":"over"},"broken":3}}"#)
        XCTAssertNil(summary.entry)
        XCTAssertEqual(summary.status?["sleep"]?.status, "over")
        XCTAssertNil(summary.status?["broken"])
        XCTAssertThrowsError(try decode(DaySummary.self, #"{"hasEntry":false}"#))
    }

    func testDayRoutes() {
        XCTAssertEqual(Endpoints.day().path, "/days/today")
        XCTAssertEqual(Endpoints.day(day).path, "/days/2026-12-16")
        XCTAssertEqual(Endpoints.day(day).method, .get)
    }

    func testEntriesListFromDocumentation() throws {
        let list = try decode(LenientList<DayEntry>.self, "[\(entryJSON)]")
        XCTAssertEqual(list.items.count, 1)
        XCTAssertEqual(list.items.first?.day, day)
        XCTAssertEqual(list.items.first?.kcalOut, 2620)
        XCTAssertEqual(list.items.first?.notes, "")

        let request = Endpoints.entries(from: day, to: day)
        XCTAssertEqual(request.path, "/entries")
        XCTAssertEqual(request.query, ["from": "2026-12-16", "to": "2026-12-16"])
        XCTAssertEqual(Endpoints.entries().query, [:])
    }

    func testZeroMeansNoMeasurement() throws {
        // La base renvoie 0 pour une journée sans pesée (colonne non nulle) : ce n'est pas « 0 kg ».
        let entry = try decode(DayEntry.self, #"{"date":"2026-12-16","weight":0,"steps":0,"water":0,"sleepHours":0,"restingHr":0,"hrv":"0"}"#)
        XCTAssertNil(entry.weight)
        XCTAssertNil(entry.sleepHours)
        XCTAssertNil(entry.restingHr)
        XCTAssertNil(entry.hrv)
        // Zéro pas ou zéro litre restent de vraies valeurs (journée qui commence).
        XCTAssertEqual(entry.steps, 0)
        XCTAssertEqual(entry.water, 0)
    }

    func testEntryReadsMeasurementsFlatOrNested() throws {
        let flat = try decode(DayEntry.self, #"{"date":"2026-12-16","waistCm":82,"restDay":1,"poop":true,"session":"Push"}"#)
        XCTAssertEqual(flat.waistCm, 82)
        XCTAssertTrue(flat.hasMeasurements)
        XCTAssertEqual(flat.restDay, true)
        XCTAssertEqual(flat.poop, "1")
        XCTAssertEqual(try decode(DayEntry.self, #"{"poop":"normal"}"#).poop, "normal")
        XCTAssertEqual(flat.session, "Push")

        let nested = try decode(DayEntry.self, #"{"id":"e1","mensurations":{"hipsCm":"95,5","neckCm":38}}"#)
        XCTAssertEqual(nested.id, "e1")
        XCTAssertEqual(nested.hipsCm, 95.5)
        XCTAssertEqual(nested.neckCm, 38)
        XCTAssertFalse(DayEntry(date: "2026-12-16").hasMeasurements)
    }

    func testUpsertEntryFromDocumentation() throws {
        let fields = EntryFields(date: day, kcalIn: 1850, p: 142, c: 190, f: 58, steps: 9400, water: 1.75, weight: 81.4)
        let request = try Endpoints.upsertEntry(fields)
        XCTAssertEqual(request.method, .post)
        XCTAssertEqual(request.path, "/entries")
        XCTAssertEqual(body(request), #"{"c":190,"date":"2026-12-16","f":58,"kcalIn":1850,"p":142,"steps":9400,"water":1.75,"weight":81.4}"#)
        XCTAssertNotNil(request.idempotencyKey)
        XCTAssertEqual(try decode(DayEntry.self, entryJSON).balance, -770)
    }

    func testUpdateEntryFromDocumentation() throws {
        let timestamp = ClientTimestamp.string(from: Date(timeIntervalSince1970: 1_797_445_800))
        XCTAssertEqual(timestamp, "2026-12-16T18:30:00.000Z")
        let request = try Endpoints.updateEntry(.date(day), EntryFields(steps: 12000, clientUpdatedAt: timestamp))
        XCTAssertEqual(request.method, .patch)
        XCTAssertEqual(request.path, "/entries/2026-12-16")
        XCTAssertEqual(body(request), #"{"clientUpdatedAt":"2026-12-16T18:30:00.000Z","steps":12000}"#)

        let forced = try Endpoints.updateEntry(.id(812), EntryFields(water: 2, force: true))
        XCTAssertEqual(forced.path, "/entries/812")
        XCTAssertEqual(body(forced), #"{"force":true,"water":2}"#)
    }

    func testEntryFieldsSendRecoveryAndMeasurements() throws {
        var fields = EntryFields()
        fields.restingHr = 52
        fields.hrv = 61
        fields.restDay = true
        fields.waistCm = 82
        fields.excludeFromStats = false
        XCTAssertEqual(body(try Endpoints.upsertEntry(fields)), #"{"excludeFromStats":false,"hrv":61,"restDay":true,"restingHr":52,"waistCm":82}"#)
    }

    func testDeleteEntry() {
        let request = Endpoints.deleteEntry(.date(day))
        XCTAssertEqual(request.method, .delete)
        XCTAssertEqual(request.path, "/entries/2026-12-16")
        XCTAssertNil(request.body)
    }

    func testQuickLogWaterFromDocumentation() throws {
        let request = try Endpoints.logWater(liters: 0.25, on: day)
        XCTAssertEqual(request.method, .post)
        XCTAssertEqual(request.path, "/quick-entry/log")
        XCTAssertEqual(body(request), #"{"date":"2026-12-16","type":"hydration","water":0.25}"#)
        XCTAssertNotNil(request.idempotencyKey)

        var log = QuickLog.hydration(water: 0.25, on: day)
        log.clientMutationId = "7c1e…"
        XCTAssertEqual(body(try Endpoints.quickLog(log)), #"{"clientMutationId":"7c1e…","date":"2026-12-16","type":"hydration","water":0.25}"#)
    }

    func testQuickLogEveryType() throws {
        XCTAssertEqual(body(try Endpoints.quickLog(.meal(kcal: 90, protein: 5, carbs: 8, fat: 4, on: day))), #"{"c":8,"date":"2026-12-16","f":4,"kcalIn":90,"p":5,"type":"meal"}"#)
        XCTAssertEqual(body(try Endpoints.quickLog(.steps(1200, on: day))), #"{"date":"2026-12-16","steps":1200,"type":"steps"}"#)
        XCTAssertEqual(body(try Endpoints.quickLog(.session(durationMin: 45, kcal: 320, steps: 600, on: day))), #"{"date":"2026-12-16","sessionCals":320,"sessionDurationMin":45,"steps":600,"type":"session"}"#)
        XCTAssertEqual(body(try Endpoints.quickLog(.weight(81.2, on: nil))), #"{"type":"weight","weight":81.2}"#)
        XCTAssertEqual(body(try Endpoints.quickLog(.recovery(sleepHours: 7.5, restingHr: 52, mood: 4, on: day))), #"{"date":"2026-12-16","mood":4,"restingHr":52,"sleepHours":7.5,"type":"recovery"}"#)
        XCTAssertEqual(body(try Endpoints.quickLog(.hydration(otherDrink: 0.33, on: day))), #"{"date":"2026-12-16","otherDrink":0.33,"type":"hydration"}"#)
        XCTAssertTrue(QuickLogType.hydration.isAdditive)
        XCTAssertFalse(QuickLogType.weight.isAdditive)
        XCTAssertFalse(QuickLogType.recovery.isAdditive)
    }

    func testQuickLogResultFromDocumentation() throws {
        let result = try decode(QuickLogResult.self, #"{"ok":true,"idempotencyKey":"7c1e…","entry":\#(entryJSON)}"#)
        XCTAssertEqual(result.ok, true)
        XCTAssertEqual(result.idempotencyKey, "7c1e…")
        XCTAssertEqual(result.entry?.water, 1.75)
        XCTAssertEqual(try decode(QuickLogResult.self, #"{"duplicate":true}"#).duplicate, true)
    }

    func testQuickTemplatesFromDocumentation() throws {
        let draft = QuickTemplateDraft(name: "Café au lait", type: .meal, isFavorite: true, payload: QuickTemplatePayload(kcalIn: 90, p: 5, c: 8, f: 4))
        let create = try Endpoints.createQuickTemplate(draft)
        XCTAssertEqual(create.method, .post)
        XCTAssertEqual(create.path, "/quick-entry/templates")
        XCTAssertEqual(body(create), #"{"isFavorite":true,"name":"Café au lait","payload":{"c":8,"f":4,"kcalIn":90,"p":5},"type":"meal"}"#)

        let list = try decode(LenientList<QuickTemplate>.self, #"{"templates":[{"id":3,"name":"Café au lait","type":"meal","isFavorite":true,"payload":{"kcalIn":90,"p":5,"c":8,"f":4}},{"name":"sans id"},{"id":"t9","type":"nouveau"}]}"#)
        XCTAssertEqual(list.items.count, 2)
        let template = try XCTUnwrap(list.items.first)
        XCTAssertEqual(template.typeValue, .meal)
        XCTAssertEqual(body(try Endpoints.quickLog(XCTUnwrap(QuickLog.template(template, on: day)))), #"{"c":8,"date":"2026-12-16","f":4,"kcalIn":90,"p":5,"templateId":3,"type":"meal"}"#)
        XCTAssertNil(QuickLog.template(list.items[1], on: day))

        XCTAssertEqual(Endpoints.quickTemplates().query, [:])
        XCTAssertEqual(Endpoints.quickTemplates(type: .meal).query, ["type": "meal"])
        let update = try Endpoints.updateQuickTemplate(id: 3, QuickTemplatePatch(isFavorite: false))
        XCTAssertEqual(update.method, .patch)
        XCTAssertEqual(update.path, "/quick-entry/templates/3")
        XCTAssertEqual(body(update), #"{"isFavorite":false}"#)
        XCTAssertEqual(Endpoints.deleteQuickTemplate(id: "t9").path, "/quick-entry/templates/t9")
        XCTAssertEqual(Endpoints.deleteQuickTemplate(id: "t9").method, .delete)
    }

    func testActivitiesFromDocumentation() throws {
        let create = try Endpoints.createActivity(ActivityDraft(key: "velo", label: "Vélo", active: true))
        XCTAssertEqual(create.method, .post)
        XCTAssertEqual(create.path, "/activities")
        XCTAssertEqual(body(create), #"{"active":true,"key":"velo","label":"Vélo"}"#)

        let replace = try Endpoints.replaceActivities([ActivityDraft(key: "velo", label: "Vélo")])
        XCTAssertEqual(replace.method, .put)
        XCTAssertEqual(body(replace), #"{"activities":[{"key":"velo","label":"Vélo"}]}"#)

        let update = try Endpoints.updateActivity(key: "course à pied", ActivityPatch(active: false))
        XCTAssertEqual(update.method, .patch)
        XCTAssertEqual(update.path, "/activities/course%20%C3%A0%20pied")
        XCTAssertEqual(body(update), #"{"active":false}"#)
        XCTAssertEqual(Endpoints.deleteActivity(key: "velo").path, "/activities/velo")
        XCTAssertEqual(Endpoints.activities().path, "/activities")

        let list = try decode(LenientList<Activity>.self, #"{"activities":[{"key":"velo","label":"Vélo","active":true},{"label":"sans clé"}]}"#)
        XCTAssertEqual(list.items.map(\.id), ["velo"])
    }

    func testMonthFocusFromDocumentation() throws {
        let month = try XCTUnwrap(MonthKey("2026-12"))
        XCTAssertEqual(MonthKey(day), month)
        XCTAssertNil(MonthKey("2026-13"))
        XCTAssertTrue(MonthKey("2026-11")! < month)

        let get = Endpoints.monthFocus(month)
        XCTAssertEqual(get.path, "/month-focus")
        XCTAssertEqual(get.query, ["month": "2026-12"])

        let put = try Endpoints.setMonthFocus("8 000 pas par jour", for: month)
        XCTAssertEqual(put.method, .put)
        XCTAssertEqual(put.path, "/month-focus")
        XCTAssertEqual(body(put), #"{"focus":"8 000 pas par jour","month":"2026-12"}"#)

        let patch = try Endpoints.updateMonthFocus("10 000 pas", for: month)
        XCTAssertEqual(patch.method, .patch)
        XCTAssertEqual(patch.path, "/month-focus/2026-12")
        XCTAssertEqual(body(patch), #"{"focus":"10 000 pas"}"#)

        XCTAssertEqual(try decode(MonthFocus.self, #"{"month":"2026-12","focus":"8 000 pas par jour"}"#).focus, "8 000 pas par jour")
        XCTAssertEqual(try decode(MonthFocus.self, #"{"focus":{"month":"2026-12","focus":"Sommeil"}}"#).focus, "Sommeil")
        XCTAssertNil(try decode(MonthFocus.self, #"{"focus":null}"#).focus)
    }

    func testMonthGoalsFromDocumentation() throws {
        let months = [MonthKey("2026-11")!, MonthKey("2026-12")!]
        let get = Endpoints.monthGoals(months)
        XCTAssertEqual(get.path, "/month-goals")
        XCTAssertEqual(get.query, ["months": "2026-11,2026-12"])

        let list = try decode(MonthGoalsList.self, #"{"months":[{"month":"2026-12","goals":[]}]}"#)
        XCTAssertEqual(list.months.count, 1)
        XCTAssertEqual(list.goals(for: months[1])?.goals, [])
        XCTAssertNil(list.goals(for: months[0]))

        let item = try decode(MonthGoalItem.self, #"{"id":1,"title":"Courir 50 km","completed":true}"#)
        XCTAssertEqual(item.label, "Courir 50 km")
        XCTAssertEqual(item.done, true)

        let auto = try decode(MonthGoalItem.self, #"{"type":"auto","metric":"steps","target":1000,"outcome":"partial","value":750}"#)
        let preserved = try Endpoints.setMonthGoals([auto], for: months[1])
        XCTAssertEqual(body(preserved), #"{"goals":[{"metric":"steps","outcome":"partial","target":1000,"type":"auto","value":750}]}"#)
        let save = try Endpoints.setMonthGoals([MonthGoalItem(label: "Courir 50 km", target: 50)], for: months[1])
        XCTAssertEqual(save.method, .patch)
        XCTAssertEqual(save.path, "/month-goals/2026-12")
        XCTAssertEqual(body(save), #"{"goals":[{"target":50,"title":"Courir 50 km","type":"number"}]}"#)

        let result = try decode(MonthGoalsSaveResult.self, #"{"ok":true,"month":{}}"#)
        XCTAssertEqual(result.ok, true)
        XCTAssertEqual(result.month?.goals, [])
    }
}
