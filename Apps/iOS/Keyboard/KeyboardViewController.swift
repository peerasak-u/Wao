import Combine
import SwiftUI
import UIKit
import WaoTyping

final class KeyboardViewController: UIInputViewController {
    private let model = KeyboardModel()
    private var host: UIHostingController<KeyboardView>?
    private var heightFollowsMode: AnyCancellable?
    private var emojiFaceFollowsPage: AnyCancellable?
    private var heightFollowsTypingPage: AnyCancellable?

    override func loadView() {
        view = ClickingInputView(frame: .zero, inputViewStyle: .keyboard)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        model.hostInsert = { [weak self] in
            self?.textDocumentProxy.insertText($0)
            self?.model.refreshContext()
        }
        model.hostDelete = { [weak self] in
            self?.textDocumentProxy.deleteBackward()
            self?.model.refreshContext()
        }
        model.adjustCursor = { [weak self] in self?.textDocumentProxy.adjustTextPosition(byCharacterOffset: $0) }
        model.readCursorText = { [weak self] in
            CursorText(before: self?.textDocumentProxy.documentContextBeforeInput ?? "",
                       after: self?.textDocumentProxy.documentContextAfterInput ?? "")
        }
        model.readContext = { [weak self] in self?.textDocumentProxy.documentContextBeforeInput ?? "" }
        model.openApp = { [weak self] in self?.openContainingApp() ?? false }
        model.dismiss = { [weak self] in self?.dismissKeyboard() }
        model.nextKeyboard = { [weak self] in self?.advanceToNextInputMode() }

        let host = UIHostingController(rootView: KeyboardView(model: model, globe: { [weak self] in self?.globeButton() }))
        // iOS hands a touch on a fully transparent part of a keyboard to the app behind it, so the touch surface
        // and the suggestion bar, which draw nothing of their own, would never see one.
        host.view.backgroundColor = UIColor(white: 0, alpha: 0.001)
        host.sizingOptions = []
        addChild(host)
        view.addSubview(host.view)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        host.didMove(toParent: self)
        self.host = host

        // `mode` publishes before it changes, so the new height and the new page land in the same layout pass.
        height.isActive = true
        follow(screenWidth: screenWidth)
        heightFollowsMode = model.$mode
            .map(\.isEmojiPage)
            .removeDuplicates()
            .sink { [weak self] in self?.fitHeight(emoji: $0) }
        // iOS 27 fits the keyboard to each typing page. `typing` too publishes before it changes.
        heightFollowsTypingPage = model.$typing
            .removeDuplicates { $0.page == $1.page && $0.board == $1.board }
            .sink { [weak self] in self?.fitHeight(emoji: self?.model.mode.isEmojiPage ?? false, typing: $0) }
        emojiFaceFollowsPage = model.$mode
            .map(\.isEmojiPage)
            .removeDuplicates()
            .filter { !$0 }
            .sink { _ in EmojiFace.drop() }
    }

    private var hostObservers: [NSObjectProtocol] = []
    private lazy var height = view.heightAnchor.constraint(equalToConstant: 0)

    /// As tall as the system keyboard on this screen, so switching keyboards does not move the host app; the emoji
    /// page, search included, is taller, as Apple's is.
    private func fitHeight(emoji: Bool, typing: Typing? = nil) {
        let width = model.screenWidth ?? screenWidth
        let target = emoji ? EmojiMetrics(width: width).height : (typing ?? model.typing).height(width: width)
        if height.constant != target { height.constant = target }
    }

    /// The screen this keyboard is on now: turning an iPad, or folding a phone that folds, changes it while the
    /// extension stays alive. Before the view has a window, the main screen stands in.
    private var screenWidth: CGFloat { screenSize.width }

    private var screenSize: CGSize {
        (view.window?.windowScene?.screen ?? UIScreen.main).bounds.size
    }

    /// The width the keys spread over, and the height that goes with it, follow the screen rather than being read
    /// once. The layout follows the device, not the width: a wide phone keeps the phone's keys, an iPad's keyboard is
    /// the one iPadOS draws on that iPad. Only an iPad keyboard as narrow as a phone's (floating, or in a compact
    /// window) is a phone keyboard, spread over its own width rather than the screen's.
    private func follow(screenWidth: CGFloat) {
        let pad = traitCollection.userInterfaceIdiom == .pad
        let own = view.bounds.width > 0 ? view.bounds.width : screenWidth
        let board = Board(pad: pad, screen: screenSize, width: own)
        let width = pad && board == .phone ? own : screenWidth
        guard width != model.screenWidth || board != model.typing.board else { return }
        model.screenWidth = width
        if board != model.typing.board { model.typing = Typing(board: board) }
        fitHeight(emoji: model.mode.isEmojiPage)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        model.hasFullAccess = hasFullAccess
        if hasFullAccess { KeyboardConnection.appeared() }
        KeyFeedback.shared.refresh(hasFullAccess: hasFullAccess)
        model.activate()
        model.refreshContext()
        if hostObservers.isEmpty {
            let center = NotificationCenter.default
            hostObservers = [
                center.addObserver(forName: .NSExtensionHostDidBecomeActive, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.model.hostBecameActive() }
                },
                center.addObserver(forName: .NSExtensionHostWillResignActive, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.model.hostWillResignActive() }
                },
            ]
        }
    }

    /// The cursor moved, or the host changed the text.
    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        model.hostChanged()
    }

    /// `needsInputModeSwitchKey` is only reliable once layout starts; on devices where iOS draws its own globe
    /// below the keyboard it is false.
    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        if model.showsGlobe != needsInputModeSwitchKey { model.showsGlobe = needsInputModeSwitchKey }
        follow(screenWidth: screenWidth)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        model.deactivate()
    }

    private func globeButton() -> UIView {
        let button = UIButton(type: .system)
        button.setImage(UIImage(systemName: "globe"), for: .normal)
        button.tintColor = .label
        button.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
        return button
    }

    /// Keyboards cannot call `UIApplication.shared`; walking the responder chain to the app object is the
    /// remaining way to open our own app, and it needs Full Access.
    private func openContainingApp() -> Bool {
        guard let url = URL(string: "wao://session") else { return false }
        let selector = NSSelectorFromString("openURL:options:completionHandler:")
        typealias OpenURL = @convention(c) (AnyObject, Selector, NSURL, NSDictionary, AnyObject?) -> Void
        var responder: UIResponder? = self
        while let current = responder {
            if current is UIApplication, current.responds(to: selector) {
                let open = unsafeBitCast(current.method(for: selector), to: OpenURL.self)
                open(current, selector, url as NSURL, NSDictionary(), nil)
                return true
            }
            responder = current.next
        }
        return false
    }
}
