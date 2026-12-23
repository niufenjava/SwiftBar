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
    private final class PanelWebView: WKWebView {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    override var canBecomeKey: Bool { keyboardEnabled }
    override var canBecomeMain: Bool { false }

    private let keyboardEnabled: Bool
    private let coordinator: WebView.Coordinator

    init(url: URL, zoom: CGFloat, keyboardEnabled: Bool) {
        self.keyboardEnabled = keyboardEnabled
        let view = WebView(request: URLRequest(url: url), zoomFactor: zoom)
        coordinator = view.makeCoordinator()
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .floating
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        acceptsMouseMovedEvents = true

        let webView = PanelWebView()
        contentView = webView
        webView.navigationDelegate = coordinator
        webView.load(view.request)
    }

    func matches(url: URL, zoom: CGFloat, keyboardEnabled: Bool) -> Bool {
        self.keyboardEnabled == keyboardEnabled && coordinator.parent.request.url == url && coordinator.parent.zoomFactor == zoom
    }

    func show(below button: NSStatusBarButton, size: NSSize) {
        guard let window = button.window, let screen = window.screen else { return }
        let anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
        let bounds = screen.visibleFrame
        let width = min(max(size.width, 1), bounds.width)
        let height = min(max(size.height, 1), bounds.height)
        let x = min(max(anchor.midX - width / 2, bounds.minX), bounds.maxX - width)
        let y = max(bounds.minY, min(anchor.minY, bounds.maxY) - height)
        setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
        orderFrontRegardless()
        if keyboardEnabled {
            makeKey()
            makeFirstResponder(contentView)
        }
    }
}
