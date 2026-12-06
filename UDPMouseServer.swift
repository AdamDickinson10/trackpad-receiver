import Foundation
import Network
import Combine
import CoreGraphics
import AppKit

final class UDPMouseServer: ObservableObject {
    @Published var status: String = "Stopped"

    private var listener: NWListener?
    private var netService: NetService?
    private var activeConnections: [NWConnection] = []

    private let queue = DispatchQueue(label: "udp.mouse.server")

    private var cursorPoint: CGPoint?
    private var targetCursorPoint: CGPoint?
    
    private var pendingMoveDX: CGFloat = 0
    private var pendingMoveDY: CGFloat = 0

    private let receiverTinyDeltaThreshold: CGFloat = 0.01
    private let receiverMaxMovePerFrame: CGFloat = 55.0

    private var isLeftButtonDown = false
    private var dragWatchdog: Timer?
    private var ignoreMovementUntilBegin = true
    private var isReceiverPaused = false

    // Smooth cursor movement.
    // These are the first values to tune if it still feels too jumpy or too slow.
    private var movementTimer: DispatchSourceTimer?
    private let movementSmoothing: CGFloat = 0.90
    private let movementMaxStepPerFrame: CGFloat = 120.0
    private let movementSnapDistance: CGFloat = 0.35

    func start() {
        if listener != nil {
            resetPointerState()
            ignoreMovementUntilBegin = true
            isReceiverPaused = false
            startMovementTimer()

            DispatchQueue.main.async {
                self.status = "Receiver Running"
            }

            return
        }

        resetPointerState()
        ignoreMovementUntilBegin = true
        isReceiverPaused = false
        startMovementTimer()

        do {
            let port = NWEndpoint.Port(rawValue: 5555)!

            let parameters = NWParameters.udp
            parameters.includePeerToPeer = false
            parameters.requiredInterfaceType = .wifi

            listener = try NWListener(using: parameters, on: port)

            listener?.stateUpdateHandler = { [weak self] state in
                guard let self else { return }

                DispatchQueue.main.async {
                    switch state {
                    case .ready:
                        self.status = "Receiver Running"

                    case .failed(let error):
                        self.status = "Failed: \(error.localizedDescription)"

                    case .waiting(let error):
                        self.status = "Waiting: \(error.localizedDescription)"

                    case .cancelled:
                        self.status = "Stopped"

                    default:
                        break
                    }
                }
            }

            listener?.newConnectionHandler = { [weak self] connection in
                guard let self else { return }

                self.activeConnections.append(connection)

                connection.stateUpdateHandler = { [weak self, weak connection] state in
                    guard let self, let connection else { return }

                    switch state {
                    case .failed, .cancelled:
                        self.queue.async {
                            self.activeConnections.removeAll { $0 === connection }
                        }

                    default:
                        break
                    }
                }

                connection.start(queue: self.queue)
                self.receive(on: connection)
            }

            listener?.start(queue: queue)
            publishBonjourService()
        } catch {
            DispatchQueue.main.async {
                self.status = "Failed: \(error.localizedDescription)"
            }
        }
    }

    func stop() {
        hardMouseUpCleanup()
        resetPointerState()
        ignoreMovementUntilBegin = true
        isReceiverPaused = true

        DispatchQueue.main.async {
            self.status = "Stopped"
        }
    }

    func shutdown() {
        hardMouseUpCleanup()
        resetPointerState()
        stopMovementTimer()
        ignoreMovementUntilBegin = true
        isReceiverPaused = true

        for connection in activeConnections {
            connection.cancel()
        }
        activeConnections.removeAll()

        listener?.cancel()
        listener = nil

        netService?.stop()
        netService = nil

        DispatchQueue.main.async {
            self.status = "Stopped"
        }
    }

    private func receive(on connection: NWConnection) {
        connection.receiveMessage { [weak self] data, _, _, error in
            if let data,
               let text = String(data: data, encoding: .utf8) {
                self?.handlePacket(text, connection: connection)
            }

            if error == nil {
                self?.receive(on: connection)
            }
        }
    }

    private func handlePacket(_ text: String, connection: NWConnection) {
        // Important:
        // Keep spaces for "type " packets so the Space button can work.
        let packet = text.trimmingCharacters(in: .newlines)
        let cleanText = packet.trimmingCharacters(in: .whitespacesAndNewlines)

        if cleanText == "status?" {
            sendStatusReply(on: connection)
            return
        }

        guard !isReceiverPaused else {
            return
        }

        if cleanText == "begin" {
            syncCursorPointToCurrentMouse()
            ignoreMovementUntilBegin = false
            return
        }

        if packet.hasPrefix("type keep ") {
            let textToInsert = String(packet.dropFirst(10))
            insertText(textToInsert, restorePreviousClipboard: false)
            return
        }

        if packet.hasPrefix("type restore ") {
            let textToInsert = String(packet.dropFirst(13))
            insertText(textToInsert, restorePreviousClipboard: true)
            return
        }

        if packet.hasPrefix("type ") {
            let textToInsert = String(packet.dropFirst(5))
            insertText(textToInsert, restorePreviousClipboard: false)
            return
        }

        if cleanText == "click left" {
            leftClick()
            return
        }

        if cleanText == "click double" {
            doubleClick()
            return
        }

        if cleanText == "click right" {
            rightClick()
            return
        }

        if cleanText == "key enter" {
            pressEnter()
            return
        }

        if cleanText == "key delete" {
            pressDelete()
            return
        }

        if cleanText == "key space" {
            pressSpace()
            return
        }
        
        if cleanText == "key tab" {
            pressTab()
            return
        }

        if cleanText == "key arrow up" {
            pressArrowUp()
            return
        }

        if cleanText == "key arrow down" {
            pressArrowDown()
            return
        }

        if cleanText == "key arrow left" {
            pressArrowLeft()
            return
        }

        if cleanText == "key arrow right" {
            pressArrowRight()
            return
        }

        if cleanText == "drag start" {
            startLeftDrag()
            return
        }

        if cleanText == "drag end" {
            endLeftDrag()
            return
        }

        let parts = cleanText.split(separator: " ")

        if parts.count == 3,
           parts[0] == "move",
           let dx = Double(parts[1]),
           let dy = Double(parts[2]) {

            if ignoreMovementUntilBegin {
                syncCursorPointToCurrentMouse()
                ignoreMovementUntilBegin = false
            }

            moveMouse(dx: CGFloat(dx), dy: CGFloat(dy))
            return
        }

        if parts.count == 4,
           parts[0] == "scroll",
           let timestamp = Double(parts[1]),
           let dx = Double(parts[2]),
           let dy = Double(parts[3]) {

            guard !isStaleMotionPacket(timestamp) else {
                return
            }

            scrollMouse(dx: CGFloat(dx), dy: CGFloat(dy))
            return
        }

        if parts.count == 3,
           parts[0] == "scroll",
           let dx = Double(parts[1]),
           let dy = Double(parts[2]) {
            scrollMouse(dx: CGFloat(dx), dy: CGFloat(dy))
            return
        }
    }

    private func sendStatusReply(on connection: NWConnection) {
        let reply = isReceiverPaused ? "status stopped" : "status running"

        guard let data = reply.data(using: .utf8) else {
            return
        }

        connection.send(
            content: data,
            completion: .contentProcessed { _ in }
        )
    }

    private func syncCursorPointToCurrentMouse() {
        releaseLeftButtonIfNeeded()

        let point = currentMousePoint()
        cursorPoint = point
        targetCursorPoint = point
    }

    private func currentMousePoint() -> CGPoint {
        let mouse = NSEvent.mouseLocation
        let displayBounds = CGDisplayBounds(CGMainDisplayID())

        return CGPoint(
            x: mouse.x,
            y: displayBounds.height - mouse.y
        )
    }

    private func moveMouse(dx: CGFloat, dy: CGFloat) {
        pendingMoveDX += dx
        pendingMoveDY += dy
    }

    private func startMovementTimer() {
        guard movementTimer == nil else { return }

        let timer = DispatchSource.makeTimerSource(queue: queue)

        timer.schedule(
            deadline: .now(),
            repeating: .milliseconds(8),
            leeway: .milliseconds(1)
        )

        timer.setEventHandler { [weak self] in
            self?.applySmoothedMovementFrame()
        }

        movementTimer = timer
        timer.resume()
    }

    private func stopMovementTimer() {
        movementTimer?.cancel()
        movementTimer = nil
    }

    private func applySmoothedMovementFrame() {
        guard !isReceiverPaused else { return }
        guard !ignoreMovementUntilBegin else { return }

        guard abs(pendingMoveDX) > receiverTinyDeltaThreshold ||
              abs(pendingMoveDY) > receiverTinyDeltaThreshold else {
            return
        }

        let displayBounds = CGDisplayBounds(CGMainDisplayID())
        let current = cursorPoint ?? currentMousePoint()

        // Do NOT consume the whole pending movement burst at once.
        // Drain it over multiple frames so delayed packets do not jump the cursor.
        let drainFactor: CGFloat = 0.42

        var dx = pendingMoveDX * drainFactor
        var dy = pendingMoveDY * drainFactor

        // If the remaining movement is tiny, finish it cleanly.
        if hypot(pendingMoveDX, pendingMoveDY) < 0.75 {
            dx = pendingMoveDX
            dy = pendingMoveDY
        }

        // Cap each frame so a network burst cannot throw the cursor across the screen.
        let maxStepPerFrame: CGFloat = 38.0
        let stepDistance = hypot(dx, dy)

        if stepDistance > maxStepPerFrame {
            let scale = maxStepPerFrame / stepDistance
            dx *= scale
            dy *= scale
        }

        pendingMoveDX -= dx
        pendingMoveDY -= dy

        if abs(pendingMoveDX) < receiverTinyDeltaThreshold {
            pendingMoveDX = 0
        }

        if abs(pendingMoveDY) < receiverTinyDeltaThreshold {
            pendingMoveDY = 0
        }

        let newPoint = clampPoint(
            CGPoint(
                x: current.x + dx,
                y: current.y + dy
            ),
            to: displayBounds
        )

        cursorPoint = newPoint
        targetCursorPoint = newPoint
        postMouseMove(to: newPoint)
    }

    private func postMouseMove(to point: CGPoint) {
        if isLeftButtonDown {
            refreshDragWatchdog()

            let dragEvent = CGEvent(
                mouseEventSource: nil,
                mouseType: .leftMouseDragged,
                mouseCursorPosition: point,
                mouseButton: .left
            )

            dragEvent?.setIntegerValueField(
                .mouseEventButtonNumber,
                value: Int64(CGMouseButton.left.rawValue)
            )

            dragEvent?.post(tap: .cghidEventTap)
            CGDisplayShowCursor(CGMainDisplayID())
            return
        }

        CGWarpMouseCursorPosition(point)

        let moveEvent = CGEvent(
            mouseEventSource: nil,
            mouseType: .mouseMoved,
            mouseCursorPosition: point,
            mouseButton: .left
        )

        moveEvent?.post(tap: .cghidEventTap)
        CGDisplayShowCursor(CGMainDisplayID())
    }

    private func clampPoint(_ point: CGPoint, to bounds: CGRect) -> CGPoint {
        CGPoint(
            x: min(max(point.x, bounds.minX), bounds.maxX - 1),
            y: min(max(point.y, bounds.minY), bounds.maxY - 1)
        )
    }

    private func leftClick() {
        releaseLeftButtonIfNeeded()

        let point = currentMousePoint()
        cursorPoint = point
        targetCursorPoint = point

        let currentFlags = CGEventSource.flagsState(.hidSystemState)

        let down = CGEvent(
            mouseEventSource: nil,
            mouseType: .leftMouseDown,
            mouseCursorPosition: point,
            mouseButton: .left
        )

        let up = CGEvent(
            mouseEventSource: nil,
            mouseType: .leftMouseUp,
            mouseCursorPosition: point,
            mouseButton: .left
        )

        down?.setIntegerValueField(
            .mouseEventButtonNumber,
            value: Int64(CGMouseButton.left.rawValue)
        )

        up?.setIntegerValueField(
            .mouseEventButtonNumber,
            value: Int64(CGMouseButton.left.rawValue)
        )

        down?.setIntegerValueField(.mouseEventClickState, value: 1)
        up?.setIntegerValueField(.mouseEventClickState, value: 1)

        down?.flags = currentFlags
        up?.flags = currentFlags

        down?.post(tap: .cghidEventTap)
        Thread.sleep(forTimeInterval: 0.018)
        up?.post(tap: .cghidEventTap)
    }

    private func doubleClick() {
        releaseLeftButtonIfNeeded()

        let point = currentMousePoint()
        cursorPoint = point
        targetCursorPoint = point

        let down = CGEvent(
            mouseEventSource: nil,
            mouseType: .leftMouseDown,
            mouseCursorPosition: point,
            mouseButton: .left
        )

        let up = CGEvent(
            mouseEventSource: nil,
            mouseType: .leftMouseUp,
            mouseCursorPosition: point,
            mouseButton: .left
        )

        down?.setIntegerValueField(
            .mouseEventButtonNumber,
            value: Int64(CGMouseButton.left.rawValue)
        )

        up?.setIntegerValueField(
            .mouseEventButtonNumber,
            value: Int64(CGMouseButton.left.rawValue)
        )

        down?.setIntegerValueField(.mouseEventClickState, value: 2)
        up?.setIntegerValueField(.mouseEventClickState, value: 2)

        down?.post(tap: .cghidEventTap)
        Thread.sleep(forTimeInterval: 0.025)
        up?.post(tap: .cghidEventTap)
    }

    private func rightClick() {
        releaseLeftButtonIfNeeded()

        let point = currentMousePoint()
        cursorPoint = point
        targetCursorPoint = point

        let down = CGEvent(
            mouseEventSource: nil,
            mouseType: .rightMouseDown,
            mouseCursorPosition: point,
            mouseButton: .right
        )

        let up = CGEvent(
            mouseEventSource: nil,
            mouseType: .rightMouseUp,
            mouseCursorPosition: point,
            mouseButton: .right
        )

        down?.setIntegerValueField(
            .mouseEventButtonNumber,
            value: Int64(CGMouseButton.right.rawValue)
        )

        up?.setIntegerValueField(
            .mouseEventButtonNumber,
            value: Int64(CGMouseButton.right.rawValue)
        )

        down?.setIntegerValueField(.mouseEventClickState, value: 1)
        up?.setIntegerValueField(.mouseEventClickState, value: 1)

        down?.post(tap: .cghidEventTap)
        Thread.sleep(forTimeInterval: 0.025)
        up?.post(tap: .cghidEventTap)
    }

    private func pressEnter() {
        pressKey(36)
    }

    private func pressSpace() {
        pressKey(49)
    }

    private func pressArrowUp() {
        pressKey(126)
    }

    private func pressArrowDown() {
        pressKey(125)
    }

    private func pressArrowLeft() {
        pressKey(123)
    }

    private func pressArrowRight() {
        pressKey(124)
    }

    private func pressDelete() {
        pressKey(51)
    }
    
    private func pressTab() {
        pressKey(48)
    }

    private func pressKey(_ keyCode: CGKeyCode) {
        releaseLeftButtonIfNeeded()

        let source = CGEventSource(stateID: .hidSystemState)

        let down = CGEvent(
            keyboardEventSource: source,
            virtualKey: keyCode,
            keyDown: true
        )

        let up = CGEvent(
            keyboardEventSource: source,
            virtualKey: keyCode,
            keyDown: false
        )

        down?.flags = CGEventFlags(rawValue: 0)
        up?.flags = CGEventFlags(rawValue: 0)

        down?.post(tap: .cghidEventTap)
        Thread.sleep(forTimeInterval: 0.015)
        up?.post(tap: .cghidEventTap)
    }

    private func scrollMouse(dx: CGFloat, dy: CGFloat) {
        let vertical = Int32((dy * 4).rounded())
        let horizontal = Int32((dx * 4).rounded())

        let event = CGEvent(
            scrollWheelEvent2Source: nil,
            units: .pixel,
            wheelCount: 2,
            wheel1: vertical,
            wheel2: horizontal,
            wheel3: 0
        )

        event?.post(tap: .cghidEventTap)
    }

    private func insertText(
        _ text: String,
        restorePreviousClipboard: Bool
    ) {
        releaseLeftButtonIfNeeded()
        releaseAllModifierKeys()

        let pasteboard = NSPasteboard.general

        let previousString = pasteboard.string(forType: .string)
        let previousChangeCount = pasteboard.changeCount

        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)

        let source = CGEventSource(stateID: .hidSystemState)

        let keyDown = CGEvent(
            keyboardEventSource: source,
            virtualKey: 9,
            keyDown: true
        )

        let keyUp = CGEvent(
            keyboardEventSource: source,
            virtualKey: 9,
            keyDown: false
        )

        keyDown?.flags = .maskCommand
        keyUp?.flags = .maskCommand

        keyDown?.post(tap: .cghidEventTap)
        Thread.sleep(forTimeInterval: 0.015)
        keyUp?.post(tap: .cghidEventTap)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            self.releaseAllModifierKeys()
        }

        guard restorePreviousClipboard else {
            return
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            let pasteboardWasOnlyChangedByUs =
                pasteboard.changeCount == previousChangeCount + 2 ||
                pasteboard.changeCount == previousChangeCount + 1

            guard pasteboardWasOnlyChangedByUs else {
                return
            }

            pasteboard.clearContents()

            if let previousString {
                pasteboard.setString(previousString, forType: .string)
            }
        }
    }

    private func releaseAllModifierKeys() {
        let source = CGEventSource(stateID: .hidSystemState)

        let modifierKeyCodes: [CGKeyCode] = [
            55, // left command
            54, // right command
            56, // left shift
            60, // right shift
            58, // left option
            61, // right option
            59, // left control
            62  // right control
        ]

        for keyCode in modifierKeyCodes {
            let up = CGEvent(
                keyboardEventSource: source,
                virtualKey: keyCode,
                keyDown: false
            )

            up?.flags = CGEventFlags(rawValue: 0)
            up?.post(tap: .cghidEventTap)
        }
    }

    private func startLeftDrag() {
        releaseLeftButtonIfNeeded()

        let point = currentMousePoint()
        cursorPoint = point
        targetCursorPoint = point
        isLeftButtonDown = true
        refreshDragWatchdog()

        let down = CGEvent(
            mouseEventSource: nil,
            mouseType: .leftMouseDown,
            mouseCursorPosition: point,
            mouseButton: .left
        )

        down?.setIntegerValueField(
            .mouseEventButtonNumber,
            value: Int64(CGMouseButton.left.rawValue)
        )

        down?.setIntegerValueField(.mouseEventClickState, value: 1)

        down?.post(tap: .cghidEventTap)
    }

    private func endLeftDrag() {
        releaseLeftButtonIfNeeded()
    }

    private func releaseLeftButtonIfNeeded() {
        guard isLeftButtonDown else { return }

        let point = cursorPoint ?? currentMousePoint()

        let up = CGEvent(
            mouseEventSource: nil,
            mouseType: .leftMouseUp,
            mouseCursorPosition: point,
            mouseButton: .left
        )

        up?.setIntegerValueField(
            .mouseEventButtonNumber,
            value: Int64(CGMouseButton.left.rawValue)
        )

        up?.setIntegerValueField(.mouseEventClickState, value: 1)

        up?.post(tap: .cghidEventTap)

        isLeftButtonDown = false
        cursorPoint = point
        targetCursorPoint = point

        dragWatchdog?.invalidate()
        dragWatchdog = nil
    }

    private func refreshDragWatchdog() {
        DispatchQueue.main.async {
            self.dragWatchdog?.invalidate()

            self.dragWatchdog = Timer.scheduledTimer(
                withTimeInterval: 0.8,
                repeats: false
            ) { [weak self] _ in
                self?.releaseLeftButtonIfNeeded()
            }
        }
    }

    private func resetPointerState() {
        isLeftButtonDown = false
        cursorPoint = nil
        targetCursorPoint = nil
        pendingMoveDX = 0
        pendingMoveDY = 0

        dragWatchdog?.invalidate()
        dragWatchdog = nil
    }

    private func hardMouseUpCleanup(at point: CGPoint? = nil) {
        let cleanupPoint = point ?? cursorPoint ?? currentMousePoint()

        let leftUp = CGEvent(
            mouseEventSource: nil,
            mouseType: .leftMouseUp,
            mouseCursorPosition: cleanupPoint,
            mouseButton: .left
        )

        leftUp?.setIntegerValueField(
            .mouseEventButtonNumber,
            value: Int64(CGMouseButton.left.rawValue)
        )

        leftUp?.setIntegerValueField(
            .mouseEventClickState,
            value: 1
        )

        leftUp?.post(tap: .cghidEventTap)

        let rightUp = CGEvent(
            mouseEventSource: nil,
            mouseType: .rightMouseUp,
            mouseCursorPosition: cleanupPoint,
            mouseButton: .right
        )

        rightUp?.setIntegerValueField(
            .mouseEventButtonNumber,
            value: Int64(CGMouseButton.right.rawValue)
        )

        rightUp?.setIntegerValueField(
            .mouseEventClickState,
            value: 1
        )

        rightUp?.post(tap: .cghidEventTap)

        isLeftButtonDown = false
        cursorPoint = cleanupPoint
        targetCursorPoint = cleanupPoint

        dragWatchdog?.invalidate()
        dragWatchdog = nil
    }

    private func publishBonjourService() {
        netService?.stop()

        let computerName = Host.current().localizedName ?? "Mac Receiver"

        netService = NetService(
            domain: "local.",
            type: "_trackpad._udp.",
            name: computerName,
            port: 5555
        )

        netService?.includesPeerToPeer = false
        netService?.publish()
    }
    
    private func isStaleMotionPacket(_ timestamp: Double) -> Bool {
        return false
    }
}
