import SwiftUI
import Charts
import FadioFeatures

/// Le poids dans le temps : points enregistrés (pas de moyenne : l'API n'en fournit pas), puis la liste des pesées.
struct YouWeightHistoryView: View {
    @Environment(\.fadioContext) private var context

    var body: some View {
        WeightHistoryContent(model: WeightHistoryModel(context: context), context: context)
    }
}

private struct WeightHistoryContent: View {
    @State private var model: WeightHistoryModel
    let context: FadioContext
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router

    init(model: WeightHistoryModel, context: FadioContext) {
        _model = State(wrappedValue: model)
        self.context = context
    }

    var body: some View {
        List {
            Section {
                Picker("you.weight.range", selection: $model.range) {
                    Text("you.weight.range.month").tag(WeightHistoryModel.Range.month)
                    Text("you.weight.range.quarter").tag(WeightHistoryModel.Range.quarter)
                    Text("you.weight.range.year").tag(WeightHistoryModel.Range.year)
                }
                .pickerStyle(.segmented)
                .listRowSeparator(.hidden)
            }
            switch model.state {
            case .idle, .loading(.none):
                LoadingStateView().frame(minHeight: 200)
            case .failed(let error, .none):
                ErrorStateView(message: error.userMessage) { await model.load() }
            default:
                let points = model.state.value ?? []
                if model.state.isStale { YouStaleNote() }
                if points.isEmpty {
                    YouEmptyView(title: "you.weight.empty.title", message: "you.weight.empty.message", symbol: "scalemass")
                } else {
                    Section {
                        YouWeightChart(points: points, context: context)
                            .frame(height: 220)
                        if let change = model.change, let first = points.first {
                            Text("you.weight.change \(signed(change)) \(dayText(first.day))")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Section("you.weight.entries") {
                        ForEach(points.reversed()) { point in
                            HStack {
                                Text(context.startOfDay(point.day), format: dayStyle)
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(verbatim: Format.kg(point.kg))
                                        .font(.body.monospacedDigit().weight(.semibold))
                                    if let waist = point.waistCm {
                                        Text("you.weight.waist \(Format.cm(waist))")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    if let fat = point.bodyFatPercent {
                                        Text("you.weight.bodyFat \(Format.whole(fat))")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.fadioBackground)
        .navigationTitle("you.weight.title")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                // Saisie du poids : feuille du domaine Aujourd'hui (route CONTRAT).
                Button {
                    router.present(.today(.weight(day: context.today)))
                } label: {
                    Label("you.weight.add", systemImage: "plus")
                }
            }
        }
        .task(id: "\(model.range.rawValue)-\(app.syncGeneration)") { await model.load() }
    }

    private var dayStyle: Date.FormatStyle {
        var style = Date.FormatStyle.dateTime.day().month(.abbreviated).year()
        style.timeZone = context.timeZone()
        return style
    }

    private func dayText(_ day: DayKey) -> String {
        context.startOfDay(day).formatted(dayStyle)
    }

    private func signed(_ value: Double) -> String {
        (value > 0 ? "+" : "") + Format.kg(value)
    }
}

/// Les pesées (points) et la tendance lissée sur 7 jours (ligne violette), axe des poids sans zéro.
struct YouWeightChart: View {
    let points: [ProfileWeightPoint]
    let context: FadioContext

    var body: some View {
        let trend = ProfileWeightTrend.smoothed(points)
        Chart {
            ForEach(points) { point in
                PointMark(x: .value(LocalizedStringKey("you.chart.date"), context.startOfDay(point.day), unit: .day, calendar: context.calendar),
                          y: .value(LocalizedStringKey("you.chart.weight"), point.kg))
                    .foregroundStyle(Color.fadioInk3)
                    .symbolSize(points.count > 60 ? 10 : 24)
            }
            ForEach(trend) { point in
                LineMark(x: .value(LocalizedStringKey("you.chart.date"), context.startOfDay(point.day), unit: .day, calendar: context.calendar),
                         y: .value(LocalizedStringKey("you.chart.trend"), point.kg))
                    .foregroundStyle(Color.fadioViolet)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                    .interpolationMethod(.monotone)
            }
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .accessibilityLabel(Text("you.weight.chart"))
    }
}

/// Séances terminées par semaine (comptées depuis l'historique).
struct YouWeeklyWorkoutsChart: View {
    let weeks: [WeekCount]
    let context: FadioContext

    var body: some View {
        Chart(weeks) { week in
            BarMark(x: .value(LocalizedStringKey("you.chart.week"), context.startOfDay(week.weekStart), unit: .weekOfYear, calendar: context.calendar),
                    y: .value(LocalizedStringKey("you.chart.workouts"), week.count))
                .foregroundStyle(Color.fadioCoral.gradient)
                .cornerRadius(4)
        }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 3))
        }
        .accessibilityLabel(Text("you.workouts.chart"))
    }
}
