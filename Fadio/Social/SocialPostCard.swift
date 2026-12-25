import SwiftUI
import FadioFeatures

/// Une publication du fil : auteur, texte, séance mise en scène (ou événement), réactions, commentaires, menu.
/// Utilisée par l'onglet Social et par `FriendsFeedSection` (Aujourd'hui).
struct SocialPostCard: View {
    let item: FeedItem
    let model: FeedModel
    @Environment(AppRouter.self) private var router
    @State private var confirmDelete = false
    @State private var showReport = false

    private var author: PersonRow? { (item.author ?? item.post?.author).map(PersonRow.init) }

    var body: some View {
        FadioCard(spacing: FadioSpacing.s) {
            header
            if item.isAchievement {
                achievement
            } else {
                if let workout = item.workout {
                    workoutTitle(workout)
                }
                if let content = item.content ?? item.post?.content, !content.isEmpty {
                    Text(verbatim: content)
                        .font(.body)
                        .foregroundStyle(.fadioInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let workout = item.workout {
                    // Le titre est déjà au-dessus : la carte de séance ne le répète pas.
                    SocialWorkoutCard(workout: workout, postID: item.postId, showsTitle: false)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: FadioSpacing.xs) {
                        reactions
                        Spacer(minLength: FadioSpacing.xs)
                        commentsButton
                    }
                    VStack(alignment: .leading, spacing: FadioSpacing.xs) {
                        reactions
                        commentsButton
                    }
                }
            }
        }
        .confirmationDialog("you.post.delete.confirm", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("you.post.delete", role: .destructive) {
                Task { await model.delete(item, label: YouSyncLabel.post) }
            }
            Button("action.cancel", role: .cancel) {}
        }
        .youReportDialog(isPresented: $showReport) { reason in
            Task { await model.report(item, reason: reason, label: YouSyncLabel.report) }
        }
    }

    /// En-tête : qui et quand. Le titre de la séance a sa propre ligne, plus bas.
    private var header: some View {
        HStack(spacing: FadioSpacing.s) {
            Button {
                if let id = author?.id { router.present(.you(.profile(userId: id))) }
            } label: {
                HStack(spacing: FadioSpacing.s) {
                    YouAvatar(person: author, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        YouPersonName(person: author)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.fadioInk)
                            .lineLimit(1)
                        HStack(spacing: FadioSpacing.xxs) {
                            YouRelativeTime(date: SocialTime.date(item.createdAt))
                            if let visibility = item.post?.visibilityValue {
                                Text(verbatim: "·")
                                    .accessibilityHidden(true)
                                Text(SocialText.visibility(visibility))
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.fadioInk2)
                    }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint(Text("you.post.authorHint"))
            Spacer(minLength: 0)
            if item.allowsInteraction {
                Menu {
                    if model.isMine(item) {
                        Button("you.post.delete", systemImage: "trash", role: .destructive) { confirmDelete = true }
                    } else {
                        Button("you.report.action", systemImage: "flag") { showReport = true }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.body.weight(.bold))
                        .foregroundStyle(.fadioInk2)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(Text("you.post.more"))
            }
        }
    }

    /// Le type d'activité en pastille, puis le titre de la séance : ce qu'on lit en premier dans la carte.
    private func workoutTitle(_ workout: SharedWorkoutSummary) -> some View {
        VStack(alignment: .leading, spacing: FadioSpacing.xxs) {
            if let kind = SocialActivityKind.of(workout) {
                SocialActivityPill(kind: kind)
            }
            Group {
                if let name = workout.name, !name.isEmpty {
                    Text(verbatim: name)
                } else {
                    Text("you.workout.untitled")
                }
            }
            .font(.title3.bold())
            .foregroundStyle(.fadioInk)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var achievement: some View {
        HStack(spacing: FadioSpacing.s) {
            FadioIconBadge(systemName: SocialText.eventSymbol(item.eventType), color: .fadioAmber, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(SocialText.event(item.eventType))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.fadioInk2)
                if let title = item.content.map(ObjectiveTitle.name), !title.isEmpty {
                    Text(verbatim: title)
                        .font(.headline)
                        .foregroundStyle(.fadioInk)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var reactions: some View {
        SocialReactionBar(reactions: item.reactions) { target in
            Task { await model.react(target, on: item, label: YouSyncLabel.reaction) }
        }
    }

    private var commentsButton: some View {
        Button {
            router.present(.you(.comments(postId: item.postId)))
        } label: {
            HStack(spacing: FadioSpacing.xxs) {
                Image(systemName: "bubble.left")
                    .accessibilityHidden(true)
                Text(item.commentCount ?? 0, format: .number)
                    .monospacedDigit()
            }
            .font(.subheadline.weight(.bold))
            .foregroundStyle(.fadioInk2)
            .padding(.horizontal, FadioSpacing.s)
            .frame(minWidth: 44, minHeight: 44)
            .background(Color.fadioSurface2, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("you.post.comments \(item.commentCount ?? 0)"))
    }
}

/// La séance d'une publication : record en bandeau, chiffres clés, exercices clés avec mini-graphique,
/// ou carte course (tracé, distance, allure) quand l'API la donne.
struct SocialWorkoutCard: View {
    let workout: SharedWorkoutSummary
    var postID: String?
    /// Faux dans le fil : la publication montre déjà le titre de la séance au-dessus.
    var showsTitle = true
    @Environment(AppRouter.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize

    private var card: WorkoutCardHighlights { WorkoutCardHighlights.make(workout) }

    var body: some View {
        let card = self.card
        VStack(alignment: .leading, spacing: FadioSpacing.s) {
            if card.isEmpty && showsTitle {
                Label {
                    if let name = workout.name, !name.isEmpty { Text(verbatim: name) } else { Text("you.workout.untitled") }
                } icon: {
                    Image(systemName: "dumbbell.fill")
                }
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.fadioCoralText)
            }
            if let record = card.headlineRecord {
                recordBanner(record, others: card.otherRecordCount)
            }
            if card.isRun && !card.route.isEmpty {
                SocialRouteView(points: card.route)
            }
            if !card.stats.isEmpty {
                stats(card.stats)
            }
            if !card.keyExercises.isEmpty {
                exercises(card)
            }
            footer(card)
        }
    }

    // MARK: Record

    private func recordBanner(_ record: SharedPersonalRecord, others: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: FadioSpacing.xs) {
            Image(systemName: "trophy.fill")
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("social.record.title \(record.exerciseName)")
                    .font(.subheadline.weight(.heavy))
                if let kind = record.kind {
                    Text(SocialText.record(kind))
                        .font(.caption.weight(.semibold))
                }
                if others > 0 {
                    Text("social.record.more \(others)")
                        .font(.caption)
                }
            }
            Spacer(minLength: FadioSpacing.xs)
            Text(verbatim: SocialText.recordValue(record))
                .font(.headline.monospacedDigit())
        }
        .foregroundStyle(.fadioCoralText)
        .padding(FadioSpacing.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.fadioCoral.opacity(0.14), in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    // MARK: Chiffres

    @ViewBuilder
    private func stats(_ stats: [WorkoutCardHighlights.Stat]) -> some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: FadioSpacing.xs) {
                ForEach(stats.indices, id: \.self) { index in
                    statCell(stats[index])
                }
            }
        } else {
            // Colonnes de même largeur, une ligne chacune (chiffre, libellé) : les chiffres tombent sur la même ligne.
            HStack(alignment: .top, spacing: FadioSpacing.xs) {
                ForEach(stats.indices, id: \.self) { index in
                    statCell(stats[index])
                }
            }
        }
    }

    private func statCell(_ stat: WorkoutCardHighlights.Stat) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: SocialText.statValue(stat))
                .font(.headline.weight(.heavy).monospacedDigit())
                .foregroundStyle(.fadioInk)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(SocialText.statLabel(stat))
                .font(.caption)
                .foregroundStyle(.fadioInk2)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, FadioSpacing.s)
        .padding(.vertical, FadioSpacing.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.fadioSurface2, in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    // MARK: Exercices clés

    private func exercises(_ card: WorkoutCardHighlights) -> some View {
        VStack(alignment: .leading, spacing: FadioSpacing.xs) {
            ForEach(card.keyExercises.indices, id: \.self) { index in
                exerciseRow(card.keyExercises[index], card: card)
            }
            if card.moreExerciseCount > 0 {
                Text("social.exercise.more \(card.moreExerciseCount)")
                    .font(.caption)
                    .foregroundStyle(.fadioInk2)
            }
        }
    }

    private func exerciseRow(_ exercise: SharedExerciseLine, card: WorkoutCardHighlights) -> some View {
        let isRecord = card.headlineRecord?.exerciseName.lowercased() == exercise.name.lowercased()
        let share = card.bars.first(where: { $0.name == exercise.name })?.share
        return VStack(alignment: .leading, spacing: FadioSpacing.xxs) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: FadioSpacing.xs) {
                    exerciseName(exercise, isRecord: isRecord)
                    Spacer(minLength: FadioSpacing.xs)
                    exerciseDetail(exercise)
                }
                VStack(alignment: .leading, spacing: 2) {
                    exerciseName(exercise, isRecord: isRecord)
                    exerciseDetail(exercise)
                }
            }
            if let share {
                // Mini-graphique : la charge estimée de l'exercice, relative au plus chargé (le détail est écrit à côté).
                FadioProgressBar(progress: share, color: isRecord ? .fadioCoral : .fadioViolet, height: 4)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func exerciseName(_ exercise: SharedExerciseLine, isRecord: Bool) -> some View {
        HStack(spacing: FadioSpacing.xxs) {
            if isRecord {
                Image(systemName: "trophy.fill")
                    .font(.caption)
                    .foregroundStyle(.fadioCoralText)
                    .accessibilityHidden(true)
            }
            Text(verbatim: exercise.name)
                .font(.subheadline.weight(isRecord ? .bold : .medium))
                .foregroundStyle(.fadioInk)
        }
    }

    private func exerciseDetail(_ exercise: SharedExerciseLine) -> some View {
        HStack(spacing: FadioSpacing.xxs) {
            if let sets = exercise.setCount, sets > 0 {
                Text("social.exercise.sets \(sets)")
            }
            if let weight = exercise.topWeightKg, weight > 0 {
                if let reps = exercise.topReps, reps > 0 {
                    Text(verbatim: "· \(Format.load(weight)) × \(SocialFormat.number(reps))")
                } else {
                    Text(verbatim: "· \(Format.load(weight))")
                }
            }
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(.fadioInk2)
    }

    // MARK: Pied

    @ViewBuilder
    private func footer(_ card: WorkoutCardHighlights) -> some View {
        let hasNumber = card.sessionNumber != nil
        if hasNumber || postID != nil {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: FadioSpacing.xs) {
                    sessionNumber(card)
                    Spacer(minLength: FadioSpacing.xs)
                    // Sur une seule ligne : sinon la disposition verticale prend le relais.
                    detailButton.fixedSize()
                }
                VStack(alignment: .leading, spacing: FadioSpacing.xs) {
                    sessionNumber(card)
                    detailButton
                }
            }
        }
    }

    @ViewBuilder
    private func sessionNumber(_ card: WorkoutCardHighlights) -> some View {
        if let milestone = card.milestone {
            Label("social.workout.milestone \(milestone)", systemImage: "flag.checkered")
                .font(.caption.weight(.bold))
                .foregroundStyle(.fadioSuccessText)
        } else if let number = card.sessionNumber {
            Text("social.workout.number \(number)")
                .font(.caption)
                .foregroundStyle(.fadioInk2)
        }
    }

    @ViewBuilder
    private var detailButton: some View {
        if let postID, !card.isRun {
            Button {
                router.present(.social(.sharedWorkout(postId: postID)))
            } label: {
                Label("social.workout.open", systemImage: "list.bullet.rectangle")
            }
            .buttonStyle(.fadioSecondary)
        }
    }
}

/// Le type d'activité d'une séance en pastille : icône et libellé dans la teinte du type
/// (muscu en violet, course et cardio en bleu), sur un fond léger de la même teinte.
struct SocialActivityPill: View {
    let kind: SocialActivityKind

    var body: some View {
        HStack(spacing: FadioSpacing.xxs) {
            Image(systemName: SocialText.activitySymbol(kind))
                .accessibilityHidden(true)
            Text(SocialText.activity(kind))
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(SocialText.activityTextColor(kind))
        .padding(.horizontal, FadioSpacing.xs)
        .padding(.vertical, FadioSpacing.xxs)
        .background(SocialText.activityColor(kind).opacity(0.14), in: Capsule())
    }
}

/// Les textes du social (clés), choisis à partir des valeurs typées de FadioFeatures.
enum SocialText {
    static func activity(_ kind: SocialActivityKind) -> LocalizedStringKey {
        switch kind {
        case .strength: return "social.activity.strength"
        case .run: return "social.activity.run"
        case .cardio: return "social.activity.cardio"
        }
    }

    static func activitySymbol(_ kind: SocialActivityKind) -> String {
        switch kind {
        case .strength: return "dumbbell.fill"
        case .run: return "figure.run"
        case .cardio: return "heart.fill"
        }
    }

    /// Teinte de fond (« Fill ») du type.
    static func activityColor(_ kind: SocialActivityKind) -> Color {
        switch kind {
        case .strength: return .fadioViolet
        case .run, .cardio: return .fadioSky
        }
    }

    /// Teinte lisible en texte (contraste suffisant en clair et en sombre).
    static func activityTextColor(_ kind: SocialActivityKind) -> Color {
        switch kind {
        case .strength: return .fadioVioletText
        case .run, .cardio: return .fadioSkyText
        }
    }

    static func visibility(_ visibility: SocialVisibility) -> LocalizedStringKey {
        switch visibility {
        case .friends: return "you.visibility.friends"
        case .public: return "you.visibility.public"
        case .private: return "you.visibility.private"
        }
    }

    static func record(_ kind: SharedRecordKind) -> LocalizedStringKey {
        switch kind {
        case .maxWeight: return "social.record.maxWeight"
        case .bestE1RM: return "social.record.bestE1RM"
        case .maxReps: return "social.record.maxReps"
        case .maxVolume: return "social.record.maxVolume"
        }
    }

    static func recordValue(_ record: SharedPersonalRecord) -> String {
        if record.isReps {
            return String(localized: "social.record.reps \(Int(record.value.rounded()))")
        }
        return Format.kg(record.value)
    }

    static func statValue(_ stat: WorkoutCardHighlights.Stat) -> String {
        switch stat {
        case .duration(let seconds): return SocialFormat.duration(seconds)
        case .volume(let kg): return Format.kg(kg)
        case .sets(let count): return count.formatted()
        case .calories(let kcal): return SocialFormat.kcal(kcal)
        case .distance(let km): return SocialFormat.km(km)
        case .pace(let seconds): return String(localized: "social.stat.pace.value \(SocialFormat.pace(seconds))")
        }
    }

    static func statLabel(_ stat: WorkoutCardHighlights.Stat) -> LocalizedStringKey {
        switch stat {
        case .duration: return "social.stat.duration"
        case .volume: return "social.stat.volume"
        case .sets: return "social.stat.sets"
        case .calories: return "social.stat.calories"
        case .distance: return "social.stat.distance"
        case .pace: return "social.stat.pace"
        }
    }

    static func event(_ type: String?) -> LocalizedStringKey {
        switch type?.lowercased() {
        case "badge_unlocked", "badge": return "social.event.badge"
        case "level_up": return "social.event.level"
        case "pr", "personal_record": return "social.event.record"
        case "streak", "streak_milestone": return "social.event.streak"
        case "objective_completed": return "social.event.objective"
        default: return "social.event.other"
        }
    }

    static func eventSymbol(_ type: String?) -> String {
        switch type?.lowercased() {
        case "level_up": return "sparkles"
        case "pr", "personal_record": return "trophy.fill"
        case "streak", "streak_milestone": return "flame.fill"
        case "objective_completed": return "target"
        default: return "rosette"
        }
    }
}
