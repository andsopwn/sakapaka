import AppKit
import Combine
import SwiftUI

@MainActor
final class FloatingPetWindowController {
    private let settingsStore: AppSettingsStore
    private let metricStore: MetricStore?
    private let loader: CharacterLoader
    private let idleMonitor: UserIdleMonitoring
    private let mischiefOverlayController = PetMischiefOverlayController()
    private var window: NSWindow?
    private var loadedCharacters: [LoadedCharacter] = []
    private var actor = CharacterActor(
        characterID: AppSettings.default.selectedCharacterID,
        frame: CGRect(x: 120, y: 120, width: 96, height: 104),
        state: .idle
    )
    private var behaviorEngine = BehaviorEngine(random: SystemRandomSource())
    private var activeBehaviorProfile = PetBehaviorProfile.default
    private var dragState = PetDragState()
    nonisolated(unsafe) private var wanderTimer: Timer?
    nonisolated(unsafe) private var walkTimer: Timer?
    nonisolated(unsafe) private var reactionResetTimer: Timer?
    nonisolated(unsafe) private var mischiefTimer: Timer?
    nonisolated(unsafe) private var idleTimer: Timer?
    nonisolated(unsafe) private var cursorTimer: Timer?
    private var walkFrames: [CGRect] = []
    private var walkFrameIndex = 0
    private var peekReturnFrame: CGRect?
    private var cancellables: Set<AnyCancellable> = []

    init(
        settingsStore: AppSettingsStore,
        metricStore: MetricStore? = nil,
        loader: CharacterLoader = CharacterLoader(),
        idleMonitor: UserIdleMonitoring = SystemUserIdleMonitor()
    ) {
        self.settingsStore = settingsStore
        self.metricStore = metricStore
        self.loader = loader
        self.idleMonitor = idleMonitor
        loadCharacters()
        applySelectedCharacter(preserveCenter: false)
        observeSettings()
        observeMetrics()
    }

    deinit {
        wanderTimer?.invalidate()
        walkTimer?.invalidate()
        reactionResetTimer?.invalidate()
        mischiefTimer?.invalidate()
        idleTimer?.invalidate()
        cursorTimer?.invalidate()
    }

    func show() {
        if window == nil {
            createWindow()
        }
        applyWindowSettings()
        installPetView()
        window?.orderFrontRegardless()
        startIdleObservationIfNeeded()
        startCursorAwarenessIfNeeded()
        evaluateSleepState()
        if actor.state != .sleeping {
            startWandering()
        }
        startMischiefIfNeeded()
    }

    func hide() {
        stopWandering()
        stopWalk()
        stopMischief(clearOverlays: true)
        stopIdleObservation()
        stopCursorAwareness()
        window?.orderOut(nil)
    }

    func toggle() {
        var settings = settingsStore.settings
        settings.floatingPetEnabled.toggle()
        settingsStore.update(settings)
    }

    private func observeSettings() {
        settingsStore.$settings
            .receive(on: RunLoop.main)
            .sink { [weak self] settings in
                self?.apply(settings: settings)
            }
            .store(in: &cancellables)
    }

    private func apply(settings: AppSettings) {
        var needsViewRefresh = false

        if actor.characterID != settings.selectedCharacterID {
            applySelectedCharacter(preserveCenter: true)
            needsViewRefresh = true
            restartBehaviorTimersIfNeeded()
        }

        needsViewRefresh = resizeActorForCurrentSettings() || needsViewRefresh
        if needsViewRefresh {
            installPetView()
        }
        applyWindowSettings()

        if PetMischiefPolicy.availableKinds(settings: settings).isEmpty {
            stopMischief(clearOverlays: true)
        }

        if settings.floatingPetEnabled {
            show()
            startMischiefIfNeeded()
            startIdleObservationIfNeeded()
            startCursorAwarenessIfNeeded()
        } else {
            hide()
        }

        if !settings.sleepWhenIdleEnabled {
            wakeFromSleepIfNeeded()
        }
    }

    private func observeMetrics() {
        metricStore?.$snapshot
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] snapshot in
                self?.evaluateSystemReaction(snapshot)
            }
            .store(in: &cancellables)
    }

    private func loadCharacters() {
        guard let rootURL = CharacterLoader.bundledCharactersRoot(in: .main),
              let characters = try? loader.loadCharacters(from: rootURL) else {
            loadedCharacters = []
            return
        }
        loadedCharacters = characters
    }

    private func applySelectedCharacter(preserveCenter: Bool) {
        let selected = selectedCharacter
        let center = CGPoint(x: actor.frame.midX, y: actor.frame.midY)
        let size = configuredSize(for: selected)
        let origin = preserveCenter
            ? CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2)
            : actor.frame.origin

        actor = CharacterActor(
            characterID: selected?.manifest.id ?? settingsStore.settings.selectedCharacterID,
            frame: CGRect(origin: origin, size: size),
            state: .idle
        )
        activeBehaviorProfile = PetBehaviorProfile.profile(for: selected?.manifest)
        clampToVisibleScreen()
    }

    private var selectedCharacter: LoadedCharacter? {
        loadedCharacters.first { $0.manifest.id == settingsStore.settings.selectedCharacterID }
            ?? loadedCharacters.first
    }

    private func configuredSize(for character: LoadedCharacter?) -> CGSize {
        let baseSize: CGSize
        if let character {
            baseSize = CGSize(
                width: character.manifest.defaultSize.width,
                height: character.manifest.defaultSize.height
            )
        } else {
            baseSize = CGSize(width: 96, height: 104)
        }

        let scale = settingsStore.settings.characterScale
        return CGSize(width: baseSize.width * scale, height: baseSize.height * scale)
    }

    private func createWindow() {
        let window = NSWindow(
            contentRect: actor.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.ignoresMouseEvents = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.window = window
    }

    private func installPetView() {
        let size = actor.frame.size
        let view = CharacterPetView(
            asset: assetForCurrentState(),
            onClick: { [weak self] in self?.react() },
            onDrag: { [weak self] translation in self?.drag(by: translation) },
            onDragEnded: { [weak self] in self?.finishDrag() }
        )
        .frame(width: size.width, height: size.height)

        let hostingView = NSHostingView(rootView: view)
        hostingView.frame = CGRect(origin: .zero, size: size)
        hostingView.autoresizingMask = [.width, .height]
        hostingView.sizingOptions = []

        window?.contentView = hostingView
        window?.setContentSize(size)
    }

    private func applyWindowSettings() {
        guard let window else { return }
        window.level = settingsStore.settings.floatingPetAlwaysOnTop ? .floating : .normal
        window.setFrame(actor.frame, display: true)
    }

    @discardableResult
    private func resizeActorForCurrentSettings() -> Bool {
        let size = configuredSize(for: selectedCharacter)
        guard size != actor.frame.size else { return false }

        let center = CGPoint(x: actor.frame.midX, y: actor.frame.midY)
        actor.frame.size = size
        actor.frame.origin = CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2)
        clampToVisibleScreen()
        return true
    }

    private func react() {
        if actor.state == .sleeping {
            wakeFromSleepIfNeeded()
        }
        showTemporaryState(.reacting, duration: 0.8)
    }

    private func drag(by translation: CGSize) {
        if dragState.startIfNeeded(from: actor.frame) {
            stopWandering()
            stopWalk()
            reactionResetTimer?.invalidate()
            reactionResetTimer = nil
            peekReturnFrame = nil
        }

        guard let dragStartFrame = dragState.startFrame else { return }
        let origin = CGPoint(
            x: dragStartFrame.origin.x + translation.width,
            y: dragStartFrame.origin.y - translation.height
        )
        actor.move(to: origin)
        clampToVisibleScreen()
        actor.state = .dragged
        window?.setFrame(actor.frame, display: true)
    }

    private func finishDrag() {
        dragState.finish()
        actor.state = .idle
        installPetView()
        if settingsStore.settings.floatingPetEnabled, window?.isVisible == true {
            startWandering()
        }
    }

    private func startWandering() {
        guard actor.state != .sleeping else { return }
        wanderTimer?.invalidate()
        wanderTimer = Timer.scheduledTimer(withTimeInterval: activeBehaviorProfile.wanderInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.wander()
            }
        }
    }

    private func stopWandering() {
        wanderTimer?.invalidate()
        wanderTimer = nil
    }

    private func wander() {
        guard dragState.canWander,
              actor.state == .idle,
              let bounds = ScreenPlacement.selectedVisibleFrame(for: actor.frame, in: visibleScreenFrames) else {
            return
        }
        let destinationActor = behaviorEngine.nextActor(
            from: actor,
            in: bounds,
            speed: settingsStore.settings.characterMovementSpeed
        )
        startWalk(to: destinationActor.frame)
    }

    private func startWalk(to destinationFrame: CGRect) {
        stopWalk(resetState: false)
        actor.state = .wandering
        installPetView()
        walkFrames = PetWalkAnimation.frames(
            from: actor.frame,
            to: destinationFrame,
            duration: 0.9,
            framesPerSecond: 30
        )
        walkFrameIndex = 0

        walkTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.advanceWalkFrame()
            }
        }
    }

    private func advanceWalkFrame() {
        guard dragState.canWander, walkFrameIndex < walkFrames.count else {
            stopWalk()
            return
        }

        actor.frame = walkFrames[walkFrameIndex]
        walkFrameIndex += 1
        window?.setFrame(actor.frame, display: true, animate: false)

        if walkFrameIndex >= walkFrames.count {
            stopWalk()
        }
    }

    private func stopWalk(resetState: Bool = true) {
        walkTimer?.invalidate()
        walkTimer = nil
        walkFrames = []
        walkFrameIndex = 0

        if resetState, actor.state == .wandering {
            actor.state = .idle
            installPetView()
        }
    }

    private func startMischiefIfNeeded() {
        guard window?.isVisible == true,
              !PetMischiefPolicy.availableKinds(settings: settingsStore.settings, profile: activeBehaviorProfile).isEmpty else {
            stopMischief(clearOverlays: false)
            return
        }

        guard mischiefTimer == nil else { return }
        mischiefTimer = Timer.scheduledTimer(withTimeInterval: activeBehaviorProfile.mischiefInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.triggerMischief()
            }
        }
        mischiefTimer?.tolerance = 3
    }

    private func stopMischief(clearOverlays: Bool) {
        mischiefTimer?.invalidate()
        mischiefTimer = nil
        if clearOverlays {
            mischiefOverlayController.clear()
        }
    }

    private func triggerMischief() {
        guard window?.isVisible == true,
              dragState.canWander,
              actor.state != .sleeping,
              let kind = nextMischiefKind() else {
            return
        }

        switch kind {
        case .pizza:
            showTemporaryState(.holdingPizza, duration: 2.4)
            mischiefOverlayController.show(
                kind,
                near: actor.frame,
                alwaysOnTop: settingsStore.settings.floatingPetAlwaysOnTop
            )
        case .poop:
            mischiefOverlayController.show(
                kind,
                near: actor.frame,
                alwaysOnTop: settingsStore.settings.floatingPetAlwaysOnTop
            )
        case .peek:
            startPeekMischief()
        case .ball:
            showTemporaryState(.playingBall, duration: 2.4)
            mischiefOverlayController.show(
                kind,
                near: actor.frame,
                alwaysOnTop: settingsStore.settings.floatingPetAlwaysOnTop
            )
        case .bone:
            showTemporaryState(.chewingBone, duration: 2.8)
            mischiefOverlayController.show(
                kind,
                near: actor.frame,
                alwaysOnTop: settingsStore.settings.floatingPetAlwaysOnTop
            )
        case .tug:
            showTemporaryState(.tuggingToy, duration: 2.6)
            mischiefOverlayController.show(
                kind,
                near: actor.frame,
                alwaysOnTop: settingsStore.settings.floatingPetAlwaysOnTop
            )
        case .treat:
            showTemporaryState(.takingTreat, duration: 2.2)
            mischiefOverlayController.show(
                kind,
                near: actor.frame,
                alwaysOnTop: settingsStore.settings.floatingPetAlwaysOnTop
            )
        }
    }

    private func evaluateSystemReaction(_ snapshot: MetricSnapshot) {
        guard settingsStore.settings.systemReactionsEnabled,
              window?.isVisible == true,
              actor.state == .idle,
              dragState.canWander,
              let reactionState = PetSystemReactionPolicy.reactionState(for: snapshot) else {
            return
        }

        showTemporaryState(reactionState, duration: 1.4)
    }

    private func showTemporaryState(_ state: CharacterState, duration: TimeInterval) {
        guard window?.isVisible == true,
              dragState.canWander,
              actor.state != .sleeping,
              actor.state != .dragged,
              actor.state != .wandering,
              actor.state != .peeking else {
            return
        }

        stopWandering()
        stopWalk(resetState: false)
        reactionResetTimer?.invalidate()
        actor.state = state
        installPetView()
        reactionResetTimer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.returnToIdleAfterTemporaryState()
            }
        }
    }

    private func returnToIdleAfterTemporaryState() {
        guard dragState.canWander, actor.state != .sleeping else { return }
        actor.state = .idle
        installPetView()
        if settingsStore.settings.floatingPetEnabled, window?.isVisible == true {
            startWandering()
        }
    }

    private func startPeekMischief() {
        guard window?.isVisible == true,
              dragState.canWander,
              actor.state == .idle,
              let bounds = ScreenPlacement.selectedVisibleFrame(for: actor.frame, in: visibleScreenFrames) else {
            return
        }

        stopWandering()
        stopWalk(resetState: false)
        reactionResetTimer?.invalidate()
        peekReturnFrame = actor.frame
        actor.state = .peeking
        actor.frame = PetPeekPolicy.peekFrame(for: actor.frame, in: bounds, edge: PetPeekPolicy.randomEdge())
        installPetView()
        window?.setFrame(actor.frame, display: true, animate: true)
        reactionResetTimer = Timer.scheduledTimer(withTimeInterval: 2.2, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.finishPeekMischief()
            }
        }
    }

    private func finishPeekMischief() {
        guard actor.state == .peeking else { return }
        if let peekReturnFrame {
            actor.frame = peekReturnFrame
            window?.setFrame(actor.frame, display: true, animate: true)
        }
        self.peekReturnFrame = nil
        returnToIdleAfterTemporaryState()
    }

    private func startIdleObservationIfNeeded() {
        guard settingsStore.settings.sleepWhenIdleEnabled,
              window?.isVisible == true else {
            stopIdleObservation()
            return
        }

        guard idleTimer == nil else { return }
        idleTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.evaluateSleepState()
            }
        }
        idleTimer?.tolerance = 1
    }

    private func stopIdleObservation() {
        idleTimer?.invalidate()
        idleTimer = nil
    }

    private func startCursorAwarenessIfNeeded() {
        guard settingsStore.settings.cursorAwarenessEnabled,
              window?.isVisible == true else {
            stopCursorAwareness()
            return
        }

        guard cursorTimer == nil else { return }
        cursorTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.evaluateCursorAwareness()
            }
        }
        cursorTimer?.tolerance = 0.15
    }

    private func stopCursorAwareness() {
        cursorTimer?.invalidate()
        cursorTimer = nil
    }

    private func evaluateCursorAwareness() {
        guard settingsStore.settings.cursorAwarenessEnabled,
              window?.isVisible == true,
              actor.state == .idle,
              dragState.canWander,
              PetCursorAwarenessPolicy.shouldReact(to: NSEvent.mouseLocation, petFrame: actor.frame) else {
            return
        }

        showTemporaryState(.curious, duration: 0.7)
    }

    private func evaluateSleepState() {
        let settings = settingsStore.settings
        let idleSeconds = idleMonitor.idleSeconds()

        if actor.state == .sleeping {
            if !settings.sleepWhenIdleEnabled || idleSeconds < settings.sleepIdleThresholdSeconds {
                wakeFromSleepIfNeeded()
            }
            return
        }

        guard PetSleepPolicy.shouldSleep(
            settings: settings,
            actorState: actor.state,
            idleSeconds: idleSeconds
        ) else {
            return
        }

        enterSleep()
    }

    private func enterSleep() {
        stopWandering()
        stopWalk(resetState: false)
        reactionResetTimer?.invalidate()
        reactionResetTimer = nil
        actor.state = .sleeping
        installPetView()
    }

    private func wakeFromSleepIfNeeded() {
        guard actor.state == .sleeping else { return }

        actor.state = .idle
        installPetView()
        if settingsStore.settings.floatingPetEnabled, window?.isVisible == true {
            startWandering()
        }
    }

    private func clampToVisibleScreen() {
        actor.frame = ScreenPlacement.clamp(actor.frame, to: visibleScreenFrames)
    }

    private var visibleScreenFrames: [CGRect] {
        NSScreen.screens.map(\.visibleFrame)
    }

    private func assetForCurrentState() -> CharacterPetAsset? {
        guard let character = selectedCharacter else { return nil }
        let asset = asset(in: character.manifest, for: actor.state)
        guard let asset else { return nil }

        return CharacterPetAsset(
            state: asset.state,
            type: asset.type,
            url: character.baseURL.appendingPathComponent(asset.path)
        )
    }

    private func asset(in manifest: CharacterManifest, for state: CharacterState) -> CharacterAsset? {
        CharacterActionAssetResolver.asset(in: manifest, for: state.action)
    }

    private func nextMischiefKind() -> PetMischief? {
        let kinds = PetMischiefPolicy.availableKinds(settings: settingsStore.settings, profile: activeBehaviorProfile)
        let preferredKinds = kinds.filter { activeBehaviorProfile.preferredMischiefs.contains($0) }
        if !preferredKinds.isEmpty, Double.random(in: 0...1) < 0.65 {
            return preferredKinds.randomElement()
        }
        return kinds.randomElement()
    }

    private func restartBehaviorTimersIfNeeded() {
        guard settingsStore.settings.floatingPetEnabled, window?.isVisible == true else { return }
        if actor.state == .idle {
            startWandering()
        }
        if mischiefTimer != nil {
            stopMischief(clearOverlays: false)
            startMischiefIfNeeded()
        }
    }
}
