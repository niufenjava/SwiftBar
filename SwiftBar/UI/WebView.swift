import SwiftUI
import WebKit

struct WebView: NSViewRepresentable {
    let request: URLRequest
    let zoomFactor: CGFloat

    init(request: URLRequest, zoomFactor: CGFloat = 1.0) {
        self.request = request
        self.zoomFactor = zoomFactor
    }

    func makeNSView(context: Context) -> WKWebView {
        let webView = WKWebView()
        webView.navigationDelegate = context.coordinator
        return webView
    }

    func updateNSView(_ webView: WKWebView, context _: Context) {
        webView.load(request)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    class Coordinator: NSObject, WKNavigationDelegate {
        var parent: WebView

        init(_ parent: WebView) {
            self.parent = parent
        }

        func webView(_ webView: WKWebView, didFinish _: WKNavigation!) {
            if parent.zoomFactor != 1.0 {
                applyZoom(to: webView, scale: parent.zoomFactor)
            }
        }

        private func applyZoom(to webView: WKWebView, scale: CGFloat) {
            let zoomScript = """
            (function() {
                document.body.style.transformOrigin = 'top left';
                document.body.style.transform = 'scale(\(scale))';
                document.body.style.width = '\(100 / scale)%';
                document.documentElement.style.overflow = 'auto';
            })();
            """
            webView.evaluateJavaScript(zoomScript, completionHandler: nil)
        }
    }
}

struct WebPanelView: View {
    let request: URLRequest
    let name: String
    let zoomFactor: CGFloat

    init(request: URLRequest, name: String, zoomFactor: CGFloat = 1.0) {
        self.request = request
        self.name = name
        self.zoomFactor = zoomFactor
    }

    // This property lets us detect if we're in a detached window
    @State private var isDetachedWindow: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            if !isDetachedWindow {
                ZStack {
                    if #available(macOS 12.0, *) {
                        Rectangle().fill(.bar)
                    } else {
                        Rectangle().fill(.background)
                    }
                    HStack {
                        Spacer()
                        Text("SwiftBar: \(name)")
                            .font(.headline)
                            .lineLimit(1)

                        Spacer()
                    }
                    .padding(.horizontal, 12)
                }
                .frame(height: 28)
                .padding(.top, 4)
            }

            WebView(request: request, zoomFactor: zoomFactor)
        }
    }
}

final class PinnedWebPanel: NSPanel {
    static let titleBarHeight: CGFloat = 30
    static let resetPositionURL = URL(string: "swiftbar-panel://reset-position")!
    static let setAlwaysOnTopPrefix = "swiftbar-panel://set-always-on-top"

    private final class PanelWebView: WKWebView {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    private final class TitleBarView: NSView {
        var onDragBegan: (() -> Void)?
        var onDragEnded: (() -> Void)?

        private var dragStartMouse: NSPoint?
        private var dragStartOrigin: NSPoint?

        init(title: String) {
            super.init(frame: .zero)
            let label = NSTextField(labelWithString: title)
            label.font = .systemFont(ofSize: 13, weight: .medium)
            label.textColor = .secondaryLabelColor
            label.lineBreakMode = .byTruncatingTail
            label.translatesAutoresizingMaskIntoConstraints = false
            addSubview(label)
            NSLayoutConstraint.activate([
                label.centerXAnchor.constraint(equalTo: centerXAnchor),
                label.centerYAnchor.constraint(equalTo: centerYAnchor),
                label.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 12),
                label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -12),
            ])
        }

        @available(*, unavailable)
        required init?(coder _: NSCoder) {
            fatalError("init(coder:) is not supported")
        }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let superview, bounds.contains(convert(point, from: superview)) else { return nil }
            return self
        }

        override func draw(_ dirtyRect: NSRect) {
            NSColor.windowBackgroundColor.setFill()
            bounds.fill()
            NSColor.separatorColor.setFill()
            NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
        }

        override func mouseDown(with event: NSEvent) {
            dragStartMouse = NSEvent.mouseLocation
            dragStartOrigin = window?.frame.origin
            onDragBegan?()
        }

        override func mouseDragged(with event: NSEvent) {
            guard let dragStartMouse, let dragStartOrigin, let window else { return }
            let location = NSEvent.mouseLocation
            window.setFrameOrigin(NSPoint(
                x: dragStartOrigin.x + location.x - dragStartMouse.x,
                y: dragStartOrigin.y + location.y - dragStartMouse.y
            ))
        }

        override func mouseUp(with event: NSEvent) {
            dragStartMouse = nil
            dragStartOrigin = nil
            onDragEnded?()
        }
    }

    override var canBecomeKey: Bool { keyboardEnabled }
    override var canBecomeMain: Bool { false }

    private let keyboardEnabled: Bool
    private let coordinator: WebView.Coordinator
    private let positionKey: String
    private let alwaysOnTopKey: String
    private let container = NSView(frame: .zero)
    private let titleBar: TitleBarView
    private let webView = PanelWebView()
    private weak var anchorButton: NSStatusBarButton?
    private var lastRequestedSize: NSSize = .zero
    private var originBeforeDrag: NSPoint = .zero
    private var dismissMonitor: Any?
    private var spaceObserver: NSObjectProtocol?
    private(set) var alwaysOnTop: Bool
    var onAutoHide: (() -> Void)?

    init(url: URL, zoom: CGFloat, keyboardEnabled: Bool, title: String, positionKey: String, defaultAlwaysOnTop: Bool = true) {
        self.keyboardEnabled = keyboardEnabled
        self.positionKey = positionKey
        let key = "PinnedWebPanel AlwaysOnTop \(positionKey)"
        alwaysOnTopKey = key
        if let stored = UserDefaults.standard.object(forKey: key) as? Bool {
            alwaysOnTop = stored
        } else {
            alwaysOnTop = defaultAlwaysOnTop
        }
        let view = WebView(request: URLRequest(url: url), zoomFactor: zoom)
        coordinator = view.makeCoordinator()
        titleBar = TitleBarView(title: title)
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .floating
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        acceptsMouseMovedEvents = true

        titleBar.onDragBegan = { [weak self] in
            guard let self else { return }
            self.originBeforeDrag = self.frame.origin
        }
        titleBar.onDragEnded = { [weak self] in
            guard let self else { return }
            guard self.frame.origin != self.originBeforeDrag else { return }
            self.saveOrigin(self.frame.origin)
        }

        container.addSubview(webView)
        container.addSubview(titleBar)
        contentView = container
        webView.navigationDelegate = self
        webView.load(view.request)
    }

    func matches(url: URL, zoom: CGFloat, keyboardEnabled: Bool) -> Bool {
        self.keyboardEnabled == keyboardEnabled && coordinator.parent.request.url == url && coordinator.parent.zoomFactor == zoom
    }

    func show(below button: NSStatusBarButton, size: NSSize) {
        anchorButton = button
        lastRequestedSize = size
        guard let window = button.window, let screen = window.screen else { return }
        let visible = screen.visibleFrame
        let barHeight = Self.titleBarHeight
        let width = min(max(size.width, 1), visible.width)
        let contentHeight = min(max(size.height, 1), max(visible.height - barHeight, 1))
        let frameSize = NSSize(width: width, height: contentHeight + barHeight)
        let origin = restoredOrigin(for: frameSize) ?? defaultOrigin(below: button, window: window, size: frameSize, visible: visible)
        setFrame(NSRect(origin: origin, size: frameSize), display: true)
        layoutContent(in: frameSize)
        orderFrontRegardless()
        if keyboardEnabled {
            makeKey()
            makeFirstResponder(webView)
        }
        updateDismissMonitors()
    }

    func setAlwaysOnTop(_ on: Bool) {
        alwaysOnTop = on
        UserDefaults.standard.set(on, forKey: alwaysOnTopKey)
        updateDismissMonitors()
        pushPanelState()
    }

    override func orderOut(_ sender: Any?) {
        super.orderOut(sender)
        stopDismissMonitors()
    }

    override func close() {
        stopDismissMonitors()
        super.close()
    }

    deinit {
        stopDismissMonitors()
    }

    private func updateDismissMonitors() {
        stopDismissMonitors()
        guard isVisible, !alwaysOnTop else { return }
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        dismissMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
            DispatchQueue.main.async {
                self?.autoHide()
            }
        }
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.autoHide()
        }
    }

    private func stopDismissMonitors() {
        if let monitor = dismissMonitor {
            NSEvent.removeMonitor(monitor)
            dismissMonitor = nil
        }
        if let observer = spaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            spaceObserver = nil
        }
    }

    private func autoHide() {
        guard isVisible, !alwaysOnTop else { return }
        orderOut(nil)
        onAutoHide?()
    }

    private func pushPanelState() {
        let script = "window.__swiftbarPanelState = { alwaysOnTop: \(alwaysOnTop ? "true" : "false") }; window.dispatchEvent(new Event('swiftbar-panel-state'));"
        webView.evaluateJavaScript(script, completionHandler: nil)
    }

    private func layoutContent(in size: NSSize) {
        container.frame = NSRect(origin: .zero, size: size)
        let barHeight = min(Self.titleBarHeight, size.height)
        webView.frame = NSRect(x: 0, y: 0, width: size.width, height: size.height - barHeight)
        titleBar.frame = NSRect(x: 0, y: size.height - barHeight, width: size.width, height: barHeight)
    }

    private func defaultOrigin(below button: NSStatusBarButton, window: NSWindow, size: NSSize, visible: NSRect) -> NSPoint {
        let anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
        let x = min(max(anchor.midX - size.width / 2, visible.minX), max(visible.maxX - size.width, visible.minX))
        let y = max(visible.minY, min(anchor.minY, visible.maxY) - size.height)
        return NSPoint(x: x, y: y)
    }

    private var frameKey: String { "PinnedWebPanel Frame \(positionKey)" }

    private func saveOrigin(_ origin: NSPoint) {
        UserDefaults.standard.set("\(origin.x),\(origin.y)", forKey: frameKey)
    }

    private func savedOrigin() -> NSPoint? {
        guard let value = UserDefaults.standard.string(forKey: frameKey) else { return nil }
        let parts = value.split(separator: ",")
        guard parts.count == 2, let x = Double(parts[0]), let y = Double(parts[1]) else { return nil }
        return NSPoint(x: x, y: y)
    }

    private func restoredOrigin(for size: NSSize) -> NSPoint? {
        guard let saved = savedOrigin() else { return nil }
        let frame = NSRect(origin: saved, size: size)
        for screen in NSScreen.screens {
            let visible = screen.visibleFrame
            let intersection = frame.intersection(visible)
            guard !intersection.isNull,
                  intersection.width >= min(size.width, 120),
                  intersection.height >= Self.titleBarHeight else { continue }
            let x = max(visible.minX, min(saved.x, visible.maxX - size.width))
            let y = max(visible.minY, min(saved.y, visible.maxY - size.height))
            return NSPoint(x: x, y: y)
        }
        return nil
    }

    private func resetToDefaultPosition() {
        UserDefaults.standard.removeObject(forKey: frameKey)
        guard let button = anchorButton, lastRequestedSize != .zero else { return }
        show(below: button, size: lastRequestedSize)
    }
}

extension PinnedWebPanel: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if navigationAction.request.url == Self.resetPositionURL {
            decisionHandler(.cancel)
            resetToDefaultPosition()
            return
        }
        if let url = navigationAction.request.url,
           url.scheme == "swiftbar-panel", url.host == "set-always-on-top"
        {
            decisionHandler(.cancel)
            let on = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?
                .first(where: { $0.name == "on" })?
                .value
            setAlwaysOnTop(on == "1" || on == "true")
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        coordinator.webView(webView, didFinish: navigation)
        pushPanelState()
    }
}
