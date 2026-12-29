// Kv14: where a test note starts.
// iPhone/iPad: a small round button with a ladybug that floats above everything – in a window of its own that lets
// every other touch through (`TestNoteOverlayWindow`), draggable to either edge, long press for more – plus shaking
// the device, plus „Als Testnotiz sichern?“ for a moment after a screenshot. Each takes the picture of the screen
// first (without the button) and then shows „Testnotiz“ as a sheet over whatever is open.
// Mac: Hilfe → „Testnotiz hinzufügen…“ (⌃⌘T) takes the front window and opens the note in a window of its own;
// Hilfe → „Testnotizen…“ opens the list.
// Settings: Einstellungen → „Testnotizen“ (the list, and on iPhone/iPad the switches for the button and shaking).
#if os(iOS) || os(macOS)
import SwiftUI
import BinisoftKit
import ThaliaCore
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// Kv14: the switches of „Testnotizen“ (this device only, in UserDefaults).
enum TestNoteSettings {
    static let buttonKey = "testNotes.button"
    static let shakeKey = "testNotes.shake"
    static let sideKey = "testNotes.buttonSide"
    static let heightKey = "testNotes.buttonY"

    /// „Testnotiz-Knopf zeigen“ (on unless turned off).
    static var showsButton: Bool {
        UserDefaults.standard.object(forKey: buttonKey) as? Bool ?? true
    }

    /// „Schütteln öffnet Testnotiz“ (on unless turned off).
    static var shakeOpensNote: Bool {
        UserDefaults.standard.object(forKey: shakeKey) as? Bool ?? true
    }
}

/// Wraps the note's and the list's views for a sheet or a window of their own: the app's model and appearance.
private struct TestNoteHosted: View {
    let app: AppModel
    let content: AnyView

    var body: some View {
        content
            .environment(app)
            .appearanceFromSettings()
            .tint(Brand.accent)
    }
}

#if os(iOS)
extension Notification.Name {
    /// Kv14: the device was shaken (`UIWindow.motionEnded`).
    static let thaliaTestNoteShake = Notification.Name("thalia.testNote.shake")
}

extension UIWindow {
    /// Kv14: shaking opens a test note (`TestNoteCenter`); everything else as before.
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake {
            NotificationCenter.default.post(name: .thaliaTestNoteShake, object: self)
        }
        super.motionEnded(motion, with: event)
    }
}

/// Kv14: the floating button, the shake and the screenshot prompt; shows the note and the list as sheets.
@MainActor
final class TestNoteCenter: NSObject, UIAdaptivePresentationControllerDelegate {
    static let shared = TestNoteCenter()

    private(set) weak var app: AppModel?
    private var overlay: TestNoteOverlayWindow?
    /// The note's or the list's sheet while it is open.
    private weak var presented: UIViewController?
    private var editor: TestNoteEditor?
    /// The picture taken right after a screenshot, for „Als Testnotiz sichern?“.
    private var screenshotPicture: Data?
    private var observing = false

    func attach(_ app: AppModel) {
        guard !app.isSandbox else { return }
        self.app = app
        if !observing {
            observing = true
            let center = NotificationCenter.default
            center.addObserver(self, selector: #selector(sceneChanged), name: UIScene.didActivateNotification, object: nil)
            center.addObserver(self, selector: #selector(sceneChanged), name: UIScene.didDisconnectNotification, object: nil)
            center.addObserver(self, selector: #selector(shaken), name: .thaliaTestNoteShake, object: nil)
            center.addObserver(self, selector: #selector(screenshotTaken), name: UIApplication.userDidTakeScreenshotNotification,
                               object: nil)
        }
        // After launch: the application and its first scene exist by then.
        DispatchQueue.main.async { [weak self] in
            self?.applyShake()
            self?.refresh()
        }
    }

    /// The button only for real use and the list's demo screen – never in other screenshots, never on the practice page.
    private var showsButton: Bool {
        guard let app, !app.isSandbox else { return false }
        if app.launch.isDemo { return app.launch.screen == "test-notes" }
        return TestNoteSettings.showsButton
    }

    /// Shows or hides the button (after a switch, a new scene, a sheet of ours).
    func refresh() {
        guard showsButton, presented == nil, let scene = TestNoteCapture.activeScene else {
            overlay?.isHidden = true
            return
        }
        if overlay == nil || overlay?.windowScene !== scene {
            overlay?.isHidden = true
            let window = TestNoteOverlayWindow(windowScene: scene)
            let controller = TestNoteOverlayController()
            controller.center = self
            window.rootViewController = controller
            window.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.normal.rawValue + 1)
            window.backgroundColor = .clear
            overlay = window
        }
        overlay?.isHidden = false
        overlay?.controller?.setNeedsStatusBarAppearanceUpdate()
    }

    /// „Schütteln öffnet Testnotiz“ – meanwhile shaking undoes nothing (it would ask both at once).
    func applyShake() {
        let shake: Bool = TestNoteSettings.shakeOpensNote && app?.launch.isDemo != true
        UIApplication.shared.applicationSupportsShakeToEdit = !shake
    }

    @objc private func sceneChanged() {
        refresh()
    }

    @objc private func shaken() {
        guard TestNoteSettings.shakeOpensNote, app?.launch.isDemo != true else { return }
        beginNote()
    }

    @objc private func screenshotTaken() {
        guard showsButton, presented == nil, let overlay, !overlay.isHidden else { return }
        screenshotPicture = TestNoteCapture.screen(excluding: overlay)
        overlay.controller?.showPrompt()
    }

    // MARK: Note and list

    /// A new note with the picture of the screen as it is now (or the one taken after a screenshot).
    func beginNote(picture: Data? = nil) {
        guard let app, presented == nil else { return }
        let image: Data? = picture ?? TestNoteCapture.screen(excluding: overlay)
        screenshotPicture = nil
        let editor = TestNoteEditor(screen: app.testNoteScreen, images: image.map { [$0] } ?? [])
        let sheet = TestNoteSheet(store: app.testNotes, editor: editor) { [weak self] in self?.close() }
        present(AnyView(sheet), editor: editor)
    }

    /// „Als Testnotiz sichern?“ after a screenshot.
    func beginNoteFromScreenshot() {
        beginNote(picture: screenshotPicture)
    }

    /// The list (the button's long press, Hilfe → „Testnotizen…“ on an iPad keyboard).
    func showList() {
        guard let app, presented == nil else { return }
        let list = NavigationStack {
            TestNotesListView(store: app.testNotes) { [weak self] in self?.close() }
        }
        present(AnyView(list), editor: nil)
    }

    var noteCount: Int {
        app?.testNotes.notes.count ?? 0
    }

    private func present(_ content: AnyView, editor: TestNoteEditor?) {
        guard let app, let top = topViewController() else { return }
        let host = UIHostingController(rootView: TestNoteHosted(app: app, content: content))
        host.modalPresentationStyle = UIDevice.current.userInterfaceIdiom == .pad ? .formSheet : .pageSheet
        if let sheet = host.sheetPresentationController {
            sheet.detents = [.large()]
            sheet.prefersGrabberVisible = true
        }
        host.presentationController?.delegate = self
        self.editor = editor
        presented = host
        refresh()
        top.present(host, animated: true)
    }

    private func close() {
        guard let host = presented else {
            cleared()
            return
        }
        if let presenting = host.presentingViewController {
            presenting.dismiss(animated: true) { [weak self] in self?.cleared() }
        } else {
            cleared()
        }
    }

    private func cleared() {
        presented = nil
        editor = nil
        refresh()
    }

    /// The view controller on top of the front window (nil while an alert is open).
    func topViewController() -> UIViewController? {
        guard let scene = TestNoteCapture.activeScene else { return nil }
        let windows: [UIWindow] = scene.windows.filter { !($0 is TestNoteOverlayWindow) && !$0.isHidden }
        guard let window = windows.first(where: \.isKeyWindow) ?? windows.first else { return nil }
        var top: UIViewController? = window.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed {
            if next is UIAlertController { return nil }
            top = next
        }
        return top
    }

    /// The controller the status bar and the orientations follow: the front window's top one.
    func appearanceController() -> UIViewController? {
        var controller: UIViewController? = topViewController()
        while let child = controller?.childForStatusBarStyle { controller = child }
        return controller
    }

    // MARK: Sheet

    func presentationControllerShouldDismiss(_ presentationController: UIPresentationController) -> Bool {
        !(editor?.isDirty ?? false)
    }

    func presentationControllerDidAttemptToDismiss(_ presentationController: UIPresentationController) {
        guard let host = presented else { return }
        let alert = UIAlertController(title: "Eingabe verwerfen?", message: "Was du getippt hast, geht verloren.",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Verwerfen", style: .destructive) { [weak self] _ in self?.close() })
        alert.addAction(UIAlertAction(title: "Weiterschreiben", style: .cancel))
        var top: UIViewController = host
        while let next = top.presentedViewController { top = next }
        top.present(alert, animated: true)
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        cleared()
    }
}

/// Kv14: the button's window – above the app's window, never the key window, every touch beside the button goes
/// through to the app.
final class TestNoteOverlayWindow: UIWindow {
    var controller: TestNoteOverlayController? {
        rootViewController as? TestNoteOverlayController
    }

    override var canBecomeKey: Bool { false }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit: UIView? = super.hitTest(point, with: event)
        return hit === rootViewController?.view ? nil : hit
    }
}

/// Kv14: the button (drag to either edge, long press for more) and the short screenshot prompt.
final class TestNoteOverlayController: UIViewController {
    weak var center: TestNoteCenter?
    private let button = UIButton(configuration: .filled())
    private let prompt = UIButton(configuration: .filled())
    private var promptTask: Task<Void, Never>?
    /// 0 left edge, 1 right edge.
    private var side: CGFloat = 1
    /// Height between the top and bottom of the free area (0…1).
    private var height: CGFloat = 0.58
    private var dragging = false
    private var dragStart: CGPoint = .zero
    private let size: CGFloat = 46
    private let margin: CGFloat = 10

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        let defaults = UserDefaults.standard
        if defaults.object(forKey: TestNoteSettings.sideKey) != nil { side = defaults.double(forKey: TestNoteSettings.sideKey) < 0.5 ? 0 : 1 }
        if defaults.object(forKey: TestNoteSettings.heightKey) != nil {
            height = min(1, max(0, defaults.double(forKey: TestNoteSettings.heightKey)))
        }

        var config = UIButton.Configuration.filled()
        config.image = UIImage(systemName: "ladybug.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 19, weight: .semibold))
        config.baseBackgroundColor = UIColor(named: "ThaliaAccentFill") ?? .systemBrown
        config.baseForegroundColor = .white
        config.cornerStyle = .capsule
        config.contentInsets = .zero
        button.configuration = config
        button.alpha = 0.86
        button.layer.shadowColor = UIColor.black.cgColor
        button.layer.shadowOpacity = 0.22
        button.layer.shadowRadius = 6
        button.layer.shadowOffset = CGSize(width: 0, height: 2)
        button.accessibilityLabel = "Testnotiz hinzufügen"
        button.accessibilityHint = "Nimmt den Bildschirm auf. Lange drücken: Testnotizen und Knopf ausblenden."
        button.addAction(UIAction { [weak self] _ in self?.center?.beginNote() }, for: .primaryActionTriggered)
        button.menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] completion in
            completion(self?.menuItems() ?? [])
        }])
        button.showsMenuAsPrimaryAction = false
        let pan = UIPanGestureRecognizer(target: self, action: #selector(dragged(_:)))
        button.addGestureRecognizer(pan)
        view.addSubview(button)

        var promptConfig = UIButton.Configuration.filled()
        promptConfig.title = "Als Testnotiz sichern?"
        promptConfig.image = UIImage(systemName: "ladybug")
        promptConfig.imagePadding = 6
        promptConfig.baseBackgroundColor = UIColor(named: "ThaliaAccentFill") ?? .systemBrown
        promptConfig.baseForegroundColor = .white
        promptConfig.cornerStyle = .capsule
        promptConfig.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16)
        prompt.configuration = promptConfig
        prompt.alpha = 0
        prompt.isHidden = true
        prompt.layer.shadowColor = UIColor.black.cgColor
        prompt.layer.shadowOpacity = 0.2
        prompt.layer.shadowRadius = 8
        prompt.addAction(UIAction { [weak self] _ in
            self?.hidePrompt()
            self?.center?.beginNoteFromScreenshot()
        }, for: .primaryActionTriggered)
        view.addSubview(prompt)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if !dragging { place() }
        layoutPrompt()
    }

    // The status bar and the orientations stay the app's.
    override var preferredStatusBarStyle: UIStatusBarStyle {
        center?.appearanceController()?.preferredStatusBarStyle ?? .default
    }

    override var prefersStatusBarHidden: Bool {
        center?.appearanceController()?.prefersStatusBarHidden ?? false
    }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        center?.topViewController()?.supportedInterfaceOrientations ?? .all
    }

    private var freeArea: CGRect {
        view.bounds.inset(by: view.safeAreaInsets).insetBy(dx: margin, dy: margin)
    }

    private func place() {
        let area: CGRect = freeArea
        guard area.width > size, area.height > size else { return }
        let x: CGFloat = side < 0.5 ? area.minX : area.maxX - size
        let y: CGFloat = area.minY + (area.height - size) * height
        button.frame = CGRect(x: x, y: y, width: size, height: size)
    }

    @objc private func dragged(_ pan: UIPanGestureRecognizer) {
        switch pan.state {
        case .began:
            dragging = true
            dragStart = button.center
        case .changed:
            let move: CGPoint = pan.translation(in: view)
            let area: CGRect = freeArea
            let half: CGFloat = size / 2
            button.center = CGPoint(x: min(area.maxX - half, max(area.minX + half, dragStart.x + move.x)),
                                    y: min(area.maxY - half, max(area.minY + half, dragStart.y + move.y)))
        default:
            dragging = false
            let area: CGRect = freeArea
            side = button.center.x < view.bounds.midX ? 0 : 1
            height = area.height > size ? min(1, max(0, (button.frame.minY - area.minY) / (area.height - size))) : 0.5
            UserDefaults.standard.set(Double(side), forKey: TestNoteSettings.sideKey)
            UserDefaults.standard.set(Double(height), forKey: TestNoteSettings.heightKey)
            if UIAccessibility.isReduceMotionEnabled {
                place()
            } else {
                UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.82, initialSpringVelocity: 0.4) {
                    self.place()
                }
            }
        }
    }

    private func menuItems() -> [UIMenuElement] {
        let count: Int = center?.noteCount ?? 0
        let add = UIAction(title: "Testnotiz hinzufügen", image: UIImage(systemName: "square.and.pencil")) { [weak self] _ in
            self?.center?.beginNote()
        }
        let list = UIAction(title: "Testnotizen (\(count))", image: UIImage(systemName: "list.bullet")) { [weak self] _ in
            self?.center?.showList()
        }
        let hide = UIAction(title: "Knopf ausblenden", image: UIImage(systemName: "eye.slash")) { [weak self] _ in
            UserDefaults.standard.set(false, forKey: TestNoteSettings.buttonKey)
            self?.center?.refresh()
        }
        hide.subtitle = "Wieder einblenden: Einstellungen → Testnotizen"
        return [add, list, UIMenu(options: .displayInline, children: [hide])]
    }

    // MARK: Screenshot prompt

    func showPrompt() {
        promptTask?.cancel()
        prompt.isHidden = false
        layoutPrompt()
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.25) { self.prompt.alpha = 1 }
        UIAccessibility.post(notification: .announcement, argument: "Als Testnotiz sichern?")
        promptTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            self?.hidePrompt()
        }
    }

    private func hidePrompt() {
        promptTask?.cancel()
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.25) {
            self.prompt.alpha = 0
        } completion: { _ in
            if self.prompt.alpha == 0 { self.prompt.isHidden = true }
        }
    }

    private func layoutPrompt() {
        let fitting: CGSize = prompt.sizeThatFits(CGSize(width: view.bounds.width - 40, height: 60))
        let top: CGFloat = view.safeAreaInsets.top + 8
        prompt.frame = CGRect(x: (view.bounds.width - fitting.width) / 2, y: top, width: fitting.width, height: fitting.height)
    }
}
#else

/// Kv14: Hilfe → „Testnotiz hinzufügen…“ and „Testnotizen…“ – the note and the list in windows of their own.
@MainActor
final class TestNoteCenter: NSObject, NSWindowDelegate {
    static let shared = TestNoteCenter()

    private(set) weak var app: AppModel?
    private var noteWindow: NSWindow?
    private var listWindow: NSWindow?
    private var editor: TestNoteEditor?
    /// After „Verwerfen“: the window closes without asking again.
    private var closesAnyway = false

    func attach(_ app: AppModel) {
        guard !app.isSandbox else { return }
        self.app = app
    }

    func refresh() { }

    /// The front window as a picture, then the note in a window of its own (an open note stays as it is).
    func beginNote() {
        guard let app else { return }
        if let noteWindow, noteWindow.isVisible {
            noteWindow.makeKeyAndOrderFront(nil)
            return
        }
        let own: [NSWindow] = [noteWindow, listWindow].compactMap { $0 }
        let screen: String = NSApp.keyWindow?.identifier?.rawValue.localizedCaseInsensitiveContains("settings") == true
            ? "Einstellungen" : app.testNoteScreen
        let editor = TestNoteEditor(screen: screen, images: TestNoteCapture.frontWindows(excluding: own))
        self.editor = editor
        let sheet = TestNoteSheet(store: app.testNotes, editor: editor) { [weak self] in self?.closeNote() }
        noteWindow = makeWindow(id: "test-note", title: "Testnotiz", content: AnyView(sheet), size: CGSize(width: 540, height: 600))
    }

    func showList() {
        guard let app else { return }
        if let listWindow, listWindow.isVisible {
            listWindow.makeKeyAndOrderFront(nil)
            return
        }
        let list = NavigationStack { TestNotesListView(store: app.testNotes) }
        listWindow = makeWindow(id: "test-notes", title: "Testnotizen", content: AnyView(list), size: CGSize(width: 580, height: 680))
    }

    private func makeWindow(id: String, title: String, content: AnyView, size: CGSize) -> NSWindow? {
        guard let app else { return nil }
        let host = NSHostingController(rootView: TestNoteHosted(app: app, content: content))
        host.sceneBridgingOptions = [.title, .toolbars]
        let window = NSWindow(contentViewController: host)
        window.identifier = NSUserInterfaceItemIdentifier(id)
        window.title = title
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.isReleasedWhenClosed = false
        window.setContentSize(size)
        window.delegate = self
        if let main = MainWindow.existing {
            let frame: NSRect = main.frame
            window.setFrameTopLeftPoint(NSPoint(x: frame.midX - size.width / 2, y: frame.maxY - 60))
        } else {
            window.center()
        }
        window.makeKeyAndOrderFront(nil)
        return window
    }

    private func closeNote() {
        closesAnyway = true
        noteWindow?.close()
        closesAnyway = false
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard sender === noteWindow, !closesAnyway, let editor, editor.isDirty else { return true }
        let alert = NSAlert()
        alert.messageText = "Eingabe verwerfen?"
        alert.informativeText = "Was du getippt hast, geht verloren."
        alert.addButton(withTitle: "Weiterschreiben")
        alert.addButton(withTitle: "Verwerfen")
        alert.buttons.last?.hasDestructiveAction = true
        alert.beginSheetModal(for: sender) { [weak self] response in
            guard response == .alertSecondButtonReturn else { return }
            self?.closeNote()
        }
        return false
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === noteWindow {
            noteWindow = nil
            editor = nil
        } else if window === listWindow {
            listWindow = nil
        }
    }
}
#endif
#endif
