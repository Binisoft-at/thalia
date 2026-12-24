import SwiftUI
import BinisoftKit
import ThaliaCore

// Kv12 wave 2 (App 1, step 4): one page per goal – its title and why, its categories (add, rename, delete) and per
// category the suggested trackers as toggles, a tap on one opens its details, "Eigener Punkt" a new one (`TrackerBuilder`).

/// A tracker being edited (nil `tracker`: a new one).
struct OnboardingTrackerEditing: Identifiable {
    let id = UUID()
    let goalID: String
    let categoryID: String
    let tracker: TrackerDraft?
}

struct OnboardingTrackersStep: View {
    @Bindable var model: OnboardingModel
    var focus: FocusState<String?>.Binding
    @State private var editing: OnboardingTrackerEditing?
    @State private var addsCategory = false
    @State private var newCategory = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            if let goal = model.pageGoal {
                head(goal)
                InfoNote(OnboardingText.trackerHint, detail: OnboardingText.trackerDetail, symbol: "checklist")
                ForEach(goal.categories) { category in
                    OnboardingCategoryCard(model: model, goalID: goal.id, category: category, focus: focus) { tracker in
                        editing = OnboardingTrackerEditing(goalID: goal.id, categoryID: category.id, tracker: tracker)
                    }
                }
                if goal.categories.isEmpty {
                    Text("Noch keine Kategorie. Eine Kategorie bündelt die Punkte eines Ziels, z. B. „Bewegung“ oder „Schlaf“.")
                        .font(.rowDetail)
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button {
                    newCategory = ""
                    addsCategory = true
                } label: {
                    Label("Kategorie hinzufügen", systemImage: "plus")
                        .frame(maxWidth: .infinity)
                }
                .thaliaSecondaryAction()
                .controlSize(.large)
                .alert("Neue Kategorie", isPresented: $addsCategory) {
                    TextField("Titel", text: $newCategory)
                    Button("Hinzufügen") {
                        model.addCategory(goalID: goal.id, title: newCategory)
                        newCategory = ""
                    }
                    Button("Abbrechen", role: .cancel) { newCategory = "" }
                }
            } else {
                Text("Wähl zuerst ein Ziel.")
                    .font(.rowDetail)
                    .foregroundStyle(Color.textSecondary)
            }
        }
        .sheet(item: $editing) { edit in
            builder(edit)
        }
    }

    private func head(_ goal: OnboardingDraft.Goal) -> some View {
        let title: Binding<String> = Binding(
            get: { model.goal(goal.id)?.title ?? "" },
            set: { model.setGoalTitle(goal.id, $0) }
        )
        let intent: Binding<String> = Binding(
            get: { model.goal(goal.id)?.intent ?? "" },
            set: { model.setIntent(goal.id, $0) }
        )
        return VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.s) {
                Image(systemName: goal.symbol)
                    .foregroundStyle(Brand.accent)
                    .accessibilityHidden(true)
                Text(model.goalPageLabel)
                    .font(.eyebrow)
                    .foregroundStyle(Color.textSecondary)
                    .textCase(.uppercase)
            }
            OnboardingTextField(label: "Ziel", text: title, prompt: "Titel des Ziels", key: "goal-title", focus: focus)
                .font(.cardTitle)
            OnboardingTextField(label: "Warum", text: intent, prompt: "Warum ist dir das wichtig? (optional)", key: "goal-intent",
                                focus: focus)
        }
    }

    private func builder(_ edit: OnboardingTrackerEditing) -> some View {
        let goalID: String = edit.goalID
        let categoryID: String = edit.categoryID
        let existing: TrackerDraft? = edit.tracker
        var remove: (() -> Void)? = nil
        if let tracker = existing {
            let trackerID: String = tracker.id
            remove = { model.removeTracker(goalID: goalID, categoryID: categoryID, trackerID: trackerID) }
        }
        return TrackerBuilder(tracker: existing, onSave: { saved in
            model.saveTracker(saved, goalID: goalID, categoryID: categoryID)
        }, onDelete: remove)
    }
}

/// One category: its title (rename in place), delete, its trackers as toggles, "Eigener Punkt".
struct OnboardingCategoryCard: View {
    @Bindable var model: OnboardingModel
    let goalID: String
    let category: OnboardingDraft.Category
    var focus: FocusState<String?>.Binding
    /// Opens the tracker's details (nil: "Eigener Punkt").
    let edit: (TrackerDraft?) -> Void
    @State private var confirmsDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .center, spacing: Space.s) {
                OnboardingTextField(label: "Kategorie", text: titleBinding, prompt: "Titel der Kategorie",
                                    key: "category-\(category.id)", focus: focus)
                Button(role: .destructive) {
                    if category.chosenTrackers.isEmpty {
                        remove()
                    } else {
                        confirmsDelete = true
                    }
                } label: {
                    Image(systemName: "trash")
                        .frame(width: 36, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Kategorie \(category.title) löschen")
            }
            if category.trackers.isEmpty {
                Text("Noch kein Punkt.")
                    .font(.rowDetail)
                    .foregroundStyle(Color.textSecondary)
            }
            ForEach(category.trackers) { tracker in
                OnboardingTrackerRow(tracker: tracker, isOn: toggleBinding(tracker)) {
                    edit(tracker)
                }
            }
            Button {
                edit(nil)
            } label: {
                Label("Eigener Punkt", systemImage: "plus.circle")
            }
            .buttonStyle(.borderless)
            .tint(Brand.accent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .thaliaCard()
        .confirmationDialog("Kategorie löschen?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) { remove() }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("„\(category.title)“ und ihre gewählten Punkte werden nicht angelegt.")
        }
    }

    private var titleBinding: Binding<String> {
        let categoryID: String = category.id
        return Binding(
            get: { category.title },
            set: { model.setCategoryTitle(goalID: goalID, categoryID: categoryID, $0) }
        )
    }

    private func toggleBinding(_ tracker: TrackerDraft) -> Binding<Bool> {
        let categoryID: String = category.id
        return Binding(
            get: { tracker.isOn },
            set: { on in
                withMotion(Motion.tap) {
                    model.setTracker(on, goalID: goalID, categoryID: categoryID, trackerID: tracker.id)
                }
            }
        )
    }

    private func remove() {
        withMotion(Motion.tap) { model.removeCategory(goalID: goalID, categoryID: category.id) }
    }
}

/// A tracker: the toggle, its title and what it means ("Mo, Mi, Fr", "mind. 20 Seiten am Tag"), the details button.
struct OnboardingTrackerRow: View {
    let tracker: TrackerDraft
    @Binding var isOn: Bool
    let details: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: Space.m) {
            Toggle(isOn: $isOn) {
                HStack(alignment: .top, spacing: Space.s) {
                    Image(systemName: tracker.symbol)
                        .foregroundStyle(isOn ? Brand.accent : Color.textSecondary)
                        .frame(width: 22)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(tracker.title)
                            .font(.rowTitle)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(tracker.kind.title + " · " + tracker.summary)
                            .font(.rowMeta)
                            .foregroundStyle(Color.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Button(action: details) {
                Image(systemName: "slider.horizontal.3")
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("\(tracker.title): Details")
        }
    }
}
