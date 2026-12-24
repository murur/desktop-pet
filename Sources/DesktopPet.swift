import AppKit

@MainActor
private final class PetView: NSView {
    let art: PetArt
    weak var controller: DesktopPetController?
    var motion: PetMotion = .idle
    var phase = 0.0
    var direction: CGFloat = -1

    init(frame: NSRect, art: PetArt) {
        self.art = art
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("피카츄 데스크톱 펫")
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.clear(dirtyRect)
        art.draw(in: context, canvas: bounds, motion: motion, phase: phase, direction: direction)
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            controller?.showMenu(with: event, for: self)
        } else {
            controller?.beginDrag()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        controller?.drag()
    }

    override func mouseUp(with event: NSEvent) {
        controller?.endDrag()
    }

    override func rightMouseDown(with event: NSEvent) {
        controller?.showMenu(with: event, for: self)
    }
}

@MainActor
private final class DesktopPetController: NSObject, NSApplicationDelegate {
    private static let windowSize = NSSize(width: 162, height: 184)
    private static let margin: CGFloat = 14
    private let sequence: [(motion: PetMotion, loops: Double)] = [
        (.idle, 3), (.look, 2), (.walk, 3), (.cute, 2), (.idle, 2),
        (.jump, 2), (.run, 2), (.idle, 2), (.doze, 3)
    ]
    private var panel: NSPanel?
    private var petView: PetView?
    private var timer: Timer?
    private var selectedMotion: PetMotion?
    private var automaticIndex = 0
    private var elapsed = 0.0
    private var lastTick = ProcessInfo.processInfo.systemUptime
    private var direction: CGFloat = -1
    private var travelX: CGFloat?
    private var dragOffset: NSPoint?
    private var menuIsOpen = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            guard let source = Bundle.main.url(forResource: "character", withExtension: "png") else {
                throw CocoaError(.fileNoSuchFile)
            }
            let art = try PetArt(imageAt: source)
            showPet(art: art)
        } catch {
            let alert = NSAlert()
            alert.alertStyle = .critical
            alert.messageText = "펫을 열 수 없어요"
            alert.informativeText = "앱에 포함된 캐릭터 이미지를 확인해 주세요."
            alert.runModal()
            NSApp.terminate(nil)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        guard let panel, let screen = panel.screen ?? NSScreen.main else { return }
        panel.setFrameOrigin(clamped(panel.frame.origin, to: screen.visibleFrame))
        travelX = nil
    }

    private func showPet(art: PetArt) {
        let rect = NSRect(origin: .zero, size: Self.windowSize)
        let view = PetView(frame: rect, art: art)
        view.controller = self

        let window = NSPanel(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        window.contentView = view
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.hidesOnDeactivate = false
        window.becomesKeyOnlyIfNeeded = true
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        window.isReleasedWhenClosed = false
        if let frame = NSScreen.main?.visibleFrame {
            let corner = NSPoint(x: frame.maxX - Self.windowSize.width - Self.margin, y: frame.minY + Self.margin)
            window.setFrameOrigin(clamped(corner, to: frame))
        }

        panel = window
        petView = view
        selectedMotion = Self.startupMotion()
        updateView()
        window.orderFrontRegardless()
        writeWindowStatusIfRequested()

        lastTick = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 1.0 / 60, target: self, selector: #selector(tick(_:)), userInfo: nil, repeats: true)
        timer.tolerance = 0.002
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func writeWindowStatusIfRequested() {
        let arguments = ProcessInfo.processInfo.arguments
        guard let option = arguments.firstIndex(of: "--status-file"),
              option + 1 < arguments.count else { return }
        let output = URL(fileURLWithPath: arguments[option + 1])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let window = self?.panel else { return }
            let entries = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID)
                as? [[String: Any]] ?? []
            let onScreen = entries.contains {
                ($0[kCGWindowNumber as String] as? NSNumber)?.intValue == window.windowNumber
            }
            let state: [String: Any] = [
                "visible": window.isVisible,
                "onScreen": onScreen,
                "screenCount": NSScreen.screens.count,
                "windowNumber": window.windowNumber,
                "width": window.frame.width,
                "height": window.frame.height,
                "transparent": !window.isOpaque && (window.backgroundColor?.alphaComponent == 0),
            ]
            do {
                let data = try JSONSerialization.data(withJSONObject: state, options: [.prettyPrinted, .sortedKeys])
                try data.write(to: output, options: .atomic)
            } catch {
                NSLog("Window status could not be written: %@", error.localizedDescription)
            }
        }
    }

    private static func startupMotion() -> PetMotion? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let option = arguments.firstIndex(of: "--motion"), option + 1 < arguments.count else { return nil }
        let motions: [String: PetMotion] = [
            "idle": .idle, "walk": .walk, "run": .run, "cute": .cute,
            "jump": .jump, "doze": .doze, "look": .look
        ]
        return motions[arguments[option + 1]]
    }

    private var motion: PetMotion {
        selectedMotion ?? sequence[automaticIndex].motion
    }

    @objc private func tick(_ timer: Timer) {
        let now = ProcessInfo.processInfo.systemUptime
        let delta = min(now - lastTick, 0.05)
        lastTick = now
        guard dragOffset == nil, !menuIsOpen else { return }
        let previous = motion
        elapsed += delta
        if selectedMotion == nil {
            let segment = sequence[automaticIndex]
            let segmentDuration = segment.motion.duration * segment.loops
            if elapsed >= segmentDuration {
                elapsed -= segmentDuration
                automaticIndex = (automaticIndex + 1) % sequence.count
            }
        }
        let speed: CGFloat = motion == .walk ? 28 : (motion == .run ? 104 : 0)
        if motion == previous && speed > 0 {
            advance(speed * delta)
        } else {
            travelX = nil
        }
        updateView()
    }

    private func updateView() {
        petView?.motion = motion
        petView?.phase = elapsed.truncatingRemainder(dividingBy: motion.duration) / motion.duration
        petView?.direction = direction
        petView?.needsDisplay = true
    }

    private func advance(_ distance: CGFloat) {
        guard let panel, let screen = panel.screen ?? NSScreen.main else { return }
        let origin = panel.frame.origin
        let target = NSPoint(x: (travelX ?? origin.x) + direction * distance, y: origin.y)
        let edge = clamped(target, to: screen.visibleFrame)
        if target.x != edge.x {
            direction = -direction
        }
        travelX = edge.x
        panel.setFrameOrigin(edge)
    }

    private func clamped(_ point: NSPoint, to frame: NSRect) -> NSPoint {
        let left = frame.minX + Self.margin
        let bottom = frame.minY + Self.margin
        let right = max(left, frame.maxX - Self.windowSize.width - Self.margin)
        let top = max(bottom, frame.maxY - Self.windowSize.height - Self.margin)
        return NSPoint(x: min(max(point.x, left), right), y: min(max(point.y, bottom), top))
    }

    func beginDrag() {
        guard let panel else { return }
        travelX = nil
        let point = NSEvent.mouseLocation
        dragOffset = NSPoint(x: point.x - panel.frame.minX, y: point.y - panel.frame.minY)
    }

    func drag() {
        guard let panel, let dragOffset else { return }
        let point = NSEvent.mouseLocation
        let target = NSPoint(x: point.x - dragOffset.x, y: point.y - dragOffset.y)
        let screen = NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? panel.screen
        panel.setFrameOrigin(screen.map { clamped(target, to: $0.visibleFrame) } ?? target)
    }

    func endDrag() {
        dragOffset = nil
    }

    func showMenu(with event: NSEvent, for view: NSView) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let automatic = NSMenuItem(title: "자동으로 동작 바꾸기", action: #selector(chooseAutomatic), keyEquivalent: "")
        automatic.target = self
        automatic.state = selectedMotion == nil ? .on : .off
        menu.addItem(automatic)
        menu.addItem(.separator())

        for motion in PetMotion.allCases {
            let item = NSMenuItem(title: motion.title, action: #selector(chooseMotion(_:)), keyEquivalent: "")
            item.target = self
            item.tag = motion.rawValue
            item.state = selectedMotion == motion ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "펫 종료", action: #selector(quitPet), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        menuIsOpen = true
        NSMenu.popUpContextMenu(menu, with: event, for: view)
        menuIsOpen = false
    }

    @objc private func chooseAutomatic() {
        selectedMotion = nil
        automaticIndex = 0
        elapsed = 0
        updateView()
    }

    @objc private func chooseMotion(_ sender: NSMenuItem) {
        guard let chosen = PetMotion(rawValue: sender.tag) else { return }
        selectedMotion = chosen
        elapsed = 0
        updateView()
    }

    @objc private func quitPet() {
        NSApp.terminate(nil)
    }
}

@main
@MainActor
private enum DesktopPet {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let controller = DesktopPetController()
        app.delegate = controller
        withExtendedLifetime(controller) {
            app.run()
        }
    }
}
