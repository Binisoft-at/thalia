import Foundation

// Kv12 wave 2 – the starter library of "Thalia einrichten" (spec "Core" 2): neutral goal templates in plain German, each
// with 1–3 categories and a few suggested trackers (toggles; the person renames, adds and removes). No personal content:
// these are generic examples for anyone. Every tracking kind appears at least once.

/// A category of a starter goal with its suggested trackers.
public struct StarterCategory: Equatable, Sendable {
    public let title: String
    /// Its items and power-hours count as work by default (Arbeit & Karriere).
    public let isWork: Bool
    /// The suggestions – each a `TrackerDraft` with its defaults; `isOn` says whether it starts chosen.
    public let trackers: [TrackerDraft]

    public init(title: String, isWork: Bool = false, trackers: [TrackerDraft]) {
        self.title = title
        self.isWork = isWork
        self.trackers = trackers
    }
}

/// A goal template ("Gesundheit & Fitness").
public struct StarterGoal: Equatable, Sendable, Identifiable {
    /// Stable id ("gesundheit") – the draft remembers which template a goal came from.
    public let id: String
    public let title: String
    /// The goal's intent ("Absicht"), one sentence.
    public let intent: String
    /// SF Symbol name.
    public let symbol: String
    public let categories: [StarterCategory]

    public init(id: String, title: String, intent: String, symbol: String, categories: [StarterCategory]) {
        self.id = id
        self.title = title
        self.intent = intent
        self.symbol = symbol
        self.categories = categories
    }

    /// Every suggested tracker.
    public var trackers: [TrackerDraft] { categories.flatMap(\.trackers) }

    /// The goal as a draft to edit: fresh ids (so the same template can be picked twice), the suggestions as they start.
    public func goalDraft(makeID: () -> String = { UUID().uuidString }) -> OnboardingDraft.Goal {
        OnboardingDraft.Goal(id: makeID(), title: title, intent: intent, symbol: symbol, starterID: id, categories: categories.map { category in
            OnboardingDraft.Category(id: makeID(), title: category.title, isWork: category.isWork, trackers: category.trackers.map { tracker in
                var copy = tracker
                copy.id = makeID()
                return copy
            })
        })
    }
}

/// The goal templates of the onboarding's step "Ziele".
public enum StarterLibrary {
    /// Every template, in the order the cards show them.
    public static let goals: [StarterGoal] = [health, food, sleep, learning, work, money, family, friends, habits, creative, mindfulness]

    /// The template with `id`, nil for an unknown one.
    public static func goal(id: String) -> StarterGoal? { goals.first { $0.id == id } }

    // MARK: The templates

    static let health = StarterGoal(
        id: "gesundheit", title: "Gesundheit & Fitness", intent: "Fit und beweglich bleiben und regelmäßig trainieren.", symbol: "figure.run",
        categories: [
            StarterCategory(title: "Training", trackers: [
                TrackerDraft(id: "gesundheit-1", title: "Training gemacht", details: "Die geplante Einheit gemacht.", kind: .proWoche,
                             symbol: "dumbbell", timesPerWeek: 3),
                TrackerDraft(id: "gesundheit-2", title: "10.000 Schritte gegangen", kind: .appleHealth, symbol: "figure.walk", amount: 10000,
                             healthKind: HealthKind.steps.rawValue),
                TrackerDraft(id: "gesundheit-3", title: "Aktiv gewesen", details: "Bewegung zählt auf das Wochenziel.", kind: .menge,
                             symbol: "figure.mixed.cardio", isOn: false, amount: 150, unit: "min", measureName: "Bewegung", perWeek: true),
            ]),
            StarterCategory(title: "Beweglichkeit", trackers: [
                TrackerDraft(id: "gesundheit-4", title: "Gedehnt oder Mobility gemacht", details: "Zehn Minuten reichen.", kind: .abhaken,
                             symbol: "figure.flexibility", days: DayMask([.monday, .wednesday, .friday])),
            ]),
        ]
    )

    static let food = StarterGoal(
        id: "ernaehrung", title: "Ernährung", intent: "Bewusster essen und genug trinken.", symbol: "fork.knife",
        categories: [
            StarterCategory(title: "Essen", trackers: [
                TrackerDraft(id: "ernaehrung-1", title: "Gemüse zu jeder Hauptmahlzeit", kind: .abhaken, symbol: "carrot"),
                TrackerDraft(id: "ernaehrung-2", title: "Höchstens eine Süßigkeit", kind: .limit, symbol: "birthday.cake", amount: 1, unit: "Stück",
                             measureName: "Süßes"),
            ]),
            StarterCategory(title: "Trinken", trackers: [
                TrackerDraft(id: "ernaehrung-3", title: "2 Liter Wasser getrunken", kind: .menge, symbol: "drop", amount: 2, unit: "l",
                             measureName: "Wasser"),
                TrackerDraft(id: "ernaehrung-4", title: "Höchstens 2 Kaffee", kind: .limit, symbol: "cup.and.saucer", isOn: false, amount: 2,
                             unit: "Tassen", measureName: "Kaffee"),
            ]),
        ]
    )

    static let sleep = StarterGoal(
        id: "schlaf", title: "Schlaf & Erholung", intent: "Regelmäßig und ausreichend schlafen, Pausen ernst nehmen.", symbol: "bed.double",
        categories: [
            StarterCategory(title: "Schlaf", trackers: [
                TrackerDraft(id: "schlaf-1", title: "Vor 23:00 im Bett", kind: .uhrzeit, symbol: "bed.double", measureName: "Bettzeit", time: "23:00",
                             atMost: true),
                TrackerDraft(id: "schlaf-2", title: "7 Stunden geschlafen", kind: .appleHealth, symbol: "moon.zzz", amount: 7,
                             healthKind: HealthKind.sleep.rawValue),
                TrackerDraft(id: "schlaf-3", title: "Eine Stunde vor dem Schlafen ohne Bildschirm", kind: .abhaken, symbol: "iphone.slash",
                             isOn: false),
            ]),
            StarterCategory(title: "Erholung", trackers: [
                TrackerDraft(id: "schlaf-4", title: "Spaziergang zum Abschalten", kind: .optional, symbol: "leaf"),
            ]),
        ]
    )

    static let learning = StarterGoal(
        id: "lernen", title: "Lernen & Lesen", intent: "Mehr lesen und regelmäßig etwas Neues lernen.", symbol: "book",
        categories: [
            StarterCategory(title: "Lesen", trackers: [
                TrackerDraft(id: "lernen-1", title: "20 Seiten gelesen", details: "Zählt aus der Leseliste.", kind: .liste, symbol: "book",
                             amount: 20, listKind: ListItem.defaultKind, resultTitle: "Bücher lesen", resultTarget: 12, resultUnit: "Bücher"),
            ]),
            StarterCategory(title: "Lernen", trackers: [
                TrackerDraft(id: "lernen-2", title: "Gelernt", details: "Eine Sprache, ein Kurs, ein Instrument …", kind: .proWoche,
                             symbol: "graduationcap", timesPerWeek: 3),
                TrackerDraft(id: "lernen-3", title: "Kurs abgeschlossen", kind: .jahresergebnis, symbol: "checkmark.seal", isOn: false,
                             resultKind: GoalResult.Kind.check.rawValue, resultTitle: "Einen Kurs abschließen"),
            ]),
        ]
    )

    static let work = StarterGoal(
        id: "arbeit", title: "Arbeit & Karriere", intent: "Fokussiert arbeiten und beruflich vorankommen.", symbol: "briefcase",
        categories: [
            StarterCategory(title: "Fokus", isWork: true, trackers: [
                TrackerDraft(id: "arbeit-1", title: "Fokusblock am Vormittag", details: "Eine Stunde ohne Unterbrechung.", kind: .abhaken,
                             symbol: "target", days: .workdays),
                TrackerDraft(id: "arbeit-2", title: "Tagesplan gemacht", details: "Die drei wichtigsten Aufgaben festgelegt.", kind: .abhaken,
                             symbol: "list.bullet.clipboard", days: .workdays),
            ]),
            StarterCategory(title: "Weiterbildung", isWork: true, trackers: [
                TrackerDraft(id: "arbeit-3", title: "Weitergebildet", kind: .proWoche, symbol: "graduationcap", isOn: false, timesPerWeek: 1),
            ]),
        ]
    )

    static let money = StarterGoal(
        id: "finanzen", title: "Finanzen", intent: "Den Überblick behalten, sparen und bewusst ausgeben.", symbol: "eurosign.circle",
        categories: [
            StarterCategory(title: "Ausgaben", trackers: [
                TrackerDraft(id: "finanzen-1", title: "Höchstens 30 € ausgegeben", kind: .limit, symbol: "creditcard", amount: 30, unit: "€",
                             measureName: "Ausgaben"),
                TrackerDraft(id: "finanzen-2", title: "Konten angeschaut", kind: .proWoche, symbol: "chart.line.uptrend.xyaxis", timesPerWeek: 1),
            ]),
            StarterCategory(title: "Sparen", trackers: [
                TrackerDraft(id: "finanzen-3", title: "Rücklage aufbauen", kind: .jahresergebnis, symbol: "banknote", atMost: false,
                             resultKind: GoalResult.Kind.value.rawValue, resultTitle: "Rücklage", resultTarget: 1000, resultUnit: "€", resultStart: 0),
            ]),
        ]
    )

    static let family = StarterGoal(
        id: "familie", title: "Beziehungen & Familie", intent: "Präsent sein und Zeit für die Menschen, die mir wichtig sind.",
        symbol: "figure.2.and.child.holdinghands",
        categories: [
            StarterCategory(title: "Zeit füreinander", trackers: [
                TrackerDraft(id: "familie-1", title: "Zeit füreinander ohne Handy", kind: .proWoche, symbol: "heart", timesPerWeek: 3),
                TrackerDraft(id: "familie-2", title: "Gemeinsam gegessen", kind: .proWoche, symbol: "fork.knife", isOn: false, timesPerWeek: 4),
            ]),
            StarterCategory(title: "Kontakt", trackers: [
                TrackerDraft(id: "familie-3", title: "Bei der Familie angerufen", kind: .proWoche, symbol: "phone", timesPerWeek: 1),
            ]),
        ]
    )

    static let friends = StarterGoal(
        id: "freunde", title: "Freundschaften", intent: "Kontakt halten und Freundschaften pflegen.", symbol: "person.2",
        categories: [
            StarterCategory(title: "Kontakt halten", trackers: [
                TrackerDraft(id: "freunde-1", title: "Mich bei jemandem gemeldet", kind: .proWoche, symbol: "message", timesPerWeek: 2),
                TrackerDraft(id: "freunde-2", title: "Freund:innen getroffen", kind: .proWoche, symbol: "person.2", timesPerWeek: 1),
                TrackerDraft(id: "freunde-3", title: "Treffen im Jahr", kind: .jahresergebnis, symbol: "calendar", isOn: false,
                             resultKind: GoalResult.Kind.count.rawValue, resultTitle: "Treffen mit Freund:innen", resultTarget: 24,
                             resultUnit: "Treffen"),
            ]),
        ]
    )

    static let habits = StarterGoal(
        id: "gewohnheiten", title: "Gewohnheiten ablegen", intent: "Eine Gewohnheit loswerden, die mir nicht guttut.", symbol: "nosign",
        categories: [
            StarterCategory(title: "Bildschirmzeit", trackers: [
                TrackerDraft(id: "gewohnheiten-1", title: "Kein Social Media nach 21 Uhr", kind: .abhaken, symbol: "iphone.slash"),
                TrackerDraft(id: "gewohnheiten-2", title: "Höchstens 30 Minuten Social Media", kind: .limit, symbol: "hourglass", isOn: false,
                             amount: 30, unit: "min", measureName: "Social Media"),
            ]),
            StarterCategory(title: "Auslöser", trackers: [
                TrackerDraft(id: "gewohnheiten-3", title: "Auslöser notiert", details: "Wann kam der Impuls, was hat geholfen?", kind: .optional,
                             symbol: "note.text"),
            ]),
        ]
    )

    static let creative = StarterGoal(
        id: "kreativ", title: "Kreativität & Hobby", intent: "Regelmäßig Zeit für ein Hobby mit sichtbarem Ergebnis.", symbol: "paintpalette",
        categories: [
            StarterCategory(title: "Hobby", trackers: [
                TrackerDraft(id: "kreativ-1", title: "Am Hobby gearbeitet", details: "Zählt auf das Wochenziel.", kind: .menge, symbol: "paintbrush",
                             amount: 120, unit: "min", measureName: "Hobby", perWeek: true),
                TrackerDraft(id: "kreativ-2", title: "Projekte fertig", kind: .jahresergebnis, symbol: "star",
                             resultKind: GoalResult.Kind.count.rawValue, resultTitle: "Projekte abschließen", resultTarget: 3, resultUnit: "Projekte"),
                TrackerDraft(id: "kreativ-3", title: "Etwas Neues ausprobiert", kind: .proWoche, symbol: "sparkles", isOn: false, timesPerWeek: 1),
            ]),
        ]
    )

    static let mindfulness = StarterGoal(
        id: "achtsamkeit", title: "Achtsamkeit", intent: "Ruhiger werden und bewusster leben.", symbol: "brain.head.profile",
        categories: [
            StarterCategory(title: "Praxis", trackers: [
                TrackerDraft(id: "achtsamkeit-1", title: "10 Minuten meditiert", kind: .appleHealth, symbol: "brain.head.profile", amount: 10,
                             healthKind: HealthKind.mindful.rawValue),
                TrackerDraft(id: "achtsamkeit-2", title: "Ins Journal geschrieben", kind: .abhaken, symbol: "book.closed"),
                TrackerDraft(id: "achtsamkeit-3", title: "Dankbarkeit notiert", kind: .optional, symbol: "heart.text.square", isOn: false),
            ]),
        ]
    )
}
