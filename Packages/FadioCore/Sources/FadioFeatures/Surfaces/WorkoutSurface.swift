import Foundation

/// La séance en direct telle que la montrent l'écran verrouillé, la Dynamic Island et le widget Séance.
/// Les textes sont déjà formatés et traduits par l'app ; l'extension ne fait que les disposer.
public struct LiveSessionCard: Codable, Hashable, Sendable {
    /// Un exercice du tour (superset, triset) : « A », « B », « C ».
    public struct Pill: Codable, Hashable, Identifiable, Sendable {
        public var letter: String
        public var isDone: Bool
        public var isCurrent: Bool
        public var id: String { letter }

        public init(letter: String, isDone: Bool, isCurrent: Bool) {
            self.letter = letter
            self.isDone = isDone
            self.isCurrent = isCurrent
        }
    }

    /// Le petit bilan, une fois la séance terminée.
    public struct Summary: Codable, Hashable, Sendable {
        public var durationSec: TimeInterval
        public var sets: Int
        public var volumeKg: Double

        public init(durationSec: TimeInterval, sets: Int, volumeKg: Double) {
            self.durationSec = durationSec
            self.sets = sets
            self.volumeKg = volumeKg
        }
    }

    /// Un tour de cardio chronométré : le chrono de la carte est alors le sien.
    public struct Cardio: Codable, Hashable, Sendable {
        /// L'objectif, pour une barre tenue par iOS (nil sans objectif, ou en pause).
        public var goalStartedAt: Date?
        public var goalEndsAt: Date?

        public init(goalStartedAt: Date? = nil, goalEndsAt: Date? = nil) {
            self.goalStartedAt = goalStartedAt
            self.goalEndsAt = goalEndsAt
        }
    }

    /// L'exercice en cours (« Développé couché »).
    public var title: String
    /// La série visée, déjà formatée (« Série 2 sur 4 · 80 kg × 8 »).
    public var detail: String
    /// Ce qui vient après la série en cours (« Dips · 12 »), nil si c'est la dernière.
    public var next: String?
    /// Le repos en cours, pour un compte à rebours tenu par iOS.
    public var restStartedAt: Date?
    public var restEndsAt: Date?
    public var completedSets: Int
    public var totalSets: Int
    public var isPaused: Bool
    /// Le départ du chronomètre, décalé des pauses ; nil en pause.
    public var clockStart: Date?
    /// La durée effective au moment de la pause.
    public var pausedElapsed: TimeInterval?
    /// Les exercices du tour (vide hors superset).
    public var pills: [Pill]?
    public var roundNumber: Int?
    public var roundTotal: Int?
    /// Les répétitions visées, réglables sans déverrouiller ; nil s'il n'y a plus de série à faire.
    public var reps: Int?
    public var summary: Summary?
    public var cardio: Cardio?

    public init(title: String, detail: String, next: String? = nil, restStartedAt: Date? = nil, restEndsAt: Date? = nil,
                completedSets: Int, totalSets: Int, isPaused: Bool = false, clockStart: Date? = nil, pausedElapsed: TimeInterval? = nil,
                pills: [Pill]? = nil, roundNumber: Int? = nil, roundTotal: Int? = nil, reps: Int? = nil, summary: Summary? = nil, cardio: Cardio? = nil) {
        self.title = title
        self.detail = detail
        self.next = next
        self.restStartedAt = restStartedAt
        self.restEndsAt = restEndsAt
        self.completedSets = completedSets
        self.totalSets = totalSets
        self.isPaused = isPaused
        self.clockStart = clockStart
        self.pausedElapsed = pausedElapsed
        self.pills = pills
        self.roundNumber = roundNumber
        self.roundTotal = roundTotal
        self.reps = reps
        self.summary = summary
        self.cardio = cardio
    }

    /// Les phrases que l'app formate dans la langue et les unités de l'utilisateur.
    public struct Texts {
        /// « Série 2 sur 4 · 80 kg × 8 ».
        public var detail: (_ set: LiveSet, _ number: Int, _ count: Int) -> String
        /// « Dips · 20 kg × 12 ».
        public var next: (_ exercise: LiveExercise, _ set: LiveSet) -> String
        public var allDone: String
        /// « Objectif 12:00 », « Temps libre ».
        public var cardio: (_ timer: CardioTimer) -> String
        public var defaultName: String

        public init(detail: @escaping (LiveSet, Int, Int) -> String, next: @escaping (LiveExercise, LiveSet) -> String,
                    allDone: String, defaultName: String, cardio: @escaping (CardioTimer) -> String = { _ in "" }) {
            self.detail = detail
            self.next = next
            self.allDone = allDone
            self.defaultName = defaultName
            self.cardio = cardio
        }
    }

    /// La carte de la séance en cours.
    public init(state: LiveWorkoutState, now: Date, texts: Texts) {
        self.init(title: state.name ?? texts.defaultName, detail: texts.allDone,
                  completedSets: state.completedSets, totalSets: state.totalSets, isPaused: state.isPaused,
                  clockStart: state.clockStart, pausedElapsed: state.isPaused ? state.elapsed(at: now) : nil)
        if !state.isPaused, let rest = state.rest, !rest.isOver(at: now) {
            restStartedAt = rest.startedAt
            restEndsAt = rest.endsAt
        }
        guard let position = state.position else { return }
        let exercise = state.exercises[position.exerciseIndex]
        let set = exercise.sets[position.setIndex]
        title = exercise.name
        detail = texts.detail(set, position.setIndex + 1, exercise.sets.count)
        // Une course ou un gainage se règle dans l'app : pas de répétitions à changer sur l'écran verrouillé.
        reps = exercise.kind == .strength ? set.reps ?? 0 : nil
        // Un cardio pas encore lancé annonce son objectif, pas « Série 1 sur 1 ».
        if exercise.isCardio { detail = texts.cardio(CardioTimer(exerciseID: exercise.id, setID: set.id, startedAt: now, goalSec: set.goalSec)) }
        if let timer = state.cardio, timer.setID == set.id {
            detail = texts.cardio(timer)
            isPaused = state.isPaused || timer.isPaused
            clockStart = isPaused ? nil : timer.clockStart
            pausedElapsed = isPaused ? timer.elapsed(at: now) : nil
            cardio = Cardio(goalStartedAt: isPaused || timer.goalDate == nil ? nil : timer.clockStart, goalEndsAt: isPaused ? nil : timer.goalDate)
        }
        if let upcoming = state.upcoming { next = texts.next(upcoming.exercise, upcoming.set) }
        if let round = state.round {
            pills = round.rows.map { Pill(letter: $0.letter, isDone: $0.progress == .done, isCurrent: $0.progress == .current) }
            roundNumber = round.number
            roundTotal = round.total
        }
    }

    /// La carte d'une séance terminée : le bilan reste un moment sur l'écran verrouillé.
    public init(finished state: LiveWorkoutState, now: Date, texts: Texts) {
        self.init(title: state.name ?? texts.defaultName, detail: texts.allDone,
                  completedSets: state.completedSets, totalSets: state.totalSets,
                  summary: Summary(durationSec: state.elapsed(at: now), sets: state.completedSets, volumeKg: state.completedVolumeKg))
    }

    /// Vrai si le repos court encore à cet instant.
    public func isResting(at date: Date) -> Bool {
        guard !isPaused, let restEndsAt else { return false }
        return restEndsAt > date
    }

    /// Le repos est fini : la même carte, prête pour la série suivante.
    public var withoutRest: LiveSessionCard {
        var copy = self
        copy.restStartedAt = nil
        copy.restEndsAt = nil
        return copy
    }

    /// Part des séries faites (0…1).
    public var fraction: Double {
        guard totalSets > 0 else { return 0 }
        return min(max(Double(completedSets) / Double(totalSets), 0), 1)
    }
}

/// La prochaine séance à proposer sur l'écran d'accueil.
public struct NextWorkout: Codable, Equatable, Sendable {
    /// Le nom de la séance ; nil : séance libre (aucun programme).
    public var name: String?
    public var exerciseCount: Int?
    public var setCount: Int?
    /// Une séance est déjà faite aujourd'hui : son nom, pour le dire avant de proposer la suivante.
    public var doneTodayName: String?
    public var isDoneToday: Bool

    public init(name: String?, exerciseCount: Int? = nil, setCount: Int? = nil, doneTodayName: String? = nil, isDoneToday: Bool = false) {
        self.name = name
        self.exerciseCount = exerciseCount
        self.setCount = setCount
        self.doneTodayName = doneTodayName
        self.isDoneToday = isDoneToday
    }

    /// D'après la séance du jour choisie par l'onglet Sport.
    public init(training: TodayTraining, routines: [Routine], lastDone: WorkoutSession?) {
        self.init(name: nil, doneTodayName: lastDone?.name, isDoneToday: lastDone != nil)
        switch training {
        case .inProgress(let session), .planned(let session):
            name = session.name
            let day = routines.lazy.compactMap(\.days).joined().first { $0.id == session.sourceRoutineDayId }
            count(day?.exercises)
        case .nextRoutineDay(_, let day):
            name = day.name
            count(day.exercises)
        case .nothingPlanned:
            break
        }
    }

    private mutating func count(_ exercises: [RoutineExercise]?) {
        guard let exercises, !exercises.isEmpty else { return }
        exerciseCount = exercises.count
        let sets = exercises.compactMap(\.targetSets).reduce(0, +)
        setCount = sets > 0 ? sets : nil
    }
}

/// Choisit la prochaine séance avec les mêmes lectures (et le même cache) que l'onglet Sport.
public enum NextWorkoutLoader {
    public struct Result: Equatable, Sendable {
        public var training: TodayTraining
        public var next: NextWorkout
    }

    /// Comme `TrainingHomeModel.recentCount` : la même requête, donc le même cache.
    private static let recentCount = 5

    /// Nil si l'API et le cache ne savent rien des programmes.
    public static func load(context: FadioContext) async -> Result? {
        let today = context.today
        let start = context.weekStart(containing: today)
        guard let list: Fresh<RoutineList> = try? await context.reader.fetch(Endpoints.routines()) else { return nil }
        let routines = list.value.routines.filter { !$0.isArchived }
        let weekQuery = WorkoutSessionQuery(view: .summary, from: start, to: start.adding(days: 6), limit: 50)
        let recentQuery = WorkoutSessionQuery(view: .summary, status: .completed, limit: recentCount)
        let week: Fresh<WorkoutSessionPage>? = try? await context.reader.fetch(Endpoints.workoutSessions(weekQuery))
        let recent: Fresh<WorkoutSessionPage>? = try? await context.reader.fetch(Endpoints.workoutSessions(recentQuery))
        let sessions = week?.value.sessions ?? []
        let training = TodayTraining.pick(today: today, sessions: sessions, routines: routines, recent: recent?.value.sessions ?? [])
        let next = NextWorkout(training: training, routines: routines, lastDone: TodayTraining.lastDone(on: today, sessions: sessions))
        return Result(training: training, next: next)
    }
}

/// Ce que lit le widget Séance, déposé par l'app dans le groupe d'apps.
public struct WorkoutWidgetSnapshot: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public var version: Int
    /// Nom de la séance en cours.
    public var sessionName: String?
    /// La séance en cours, s'il y en a une.
    public var live: LiveSessionCard?
    /// La prochaine séance, et le jour où elle a été choisie.
    public var next: NextWorkout?
    public var nextDay: DayKey?
    public var timeZoneID: String?

    public init(sessionName: String? = nil, live: LiveSessionCard? = nil, next: NextWorkout? = nil, nextDay: DayKey? = nil,
                timeZoneID: String? = nil) {
        version = Self.currentVersion
        self.sessionName = sessionName
        self.live = live
        self.next = next
        self.nextDay = nextDay
        self.timeZoneID = timeZoneID
    }

    /// La prochaine séance à cet instant : choisie un autre jour, elle reste une proposition, mais « faite
    /// aujourd'hui » n'est plus vrai.
    public func next(at date: Date) -> NextWorkout? {
        guard var next else { return nil }
        let zone = timeZoneID.flatMap(TimeZone.init(identifier:)) ?? .current
        if nextDay != DayKey(date: date, timeZone: zone) {
            next.isDoneToday = false
            next.doneTodayName = nil
        }
        return next
    }
}

/// Lecture et écriture de l'instantané du widget Séance.
public struct WorkoutWidgetStore: Sendable {
    public static let fileName = "workout-widget.json"
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    private var url: URL { directory.appendingPathComponent(Self.fileName) }

    public func load() -> WorkoutWidgetSnapshot? {
        guard let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(WorkoutWidgetSnapshot.self, from: data),
              snapshot.version == WorkoutWidgetSnapshot.currentVersion else { return nil }
        return snapshot
    }

    /// Modifie l'instantané ; rend vrai s'il a changé (il faut alors redessiner le widget).
    @discardableResult
    public func update(_ change: (inout WorkoutWidgetSnapshot) -> Void) -> Bool {
        let previous = load()
        var snapshot = previous ?? WorkoutWidgetSnapshot()
        change(&snapshot)
        guard snapshot != previous else { return false }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            // Dates en secondes, sans arrondi : relire l'instantané rend exactement ce qui a été écrit.
            try JSONEncoder().encode(snapshot).write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    public func clear() {
        try? FileManager.default.removeItem(at: url)
    }
}
