import AppKit
import ApplicationServices
import SwiftUI

@MainActor
final class AppLifecycleController: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private weak var runtimeStore: DownloadRuntimeStore?
    private weak var coordinator: EngineSessionCoordinator?
    private weak var commandService: DownloadCommandService?
    private weak var mainWindow: NSWindow?
    private var isHandlingTermination = false
    private var shouldShowDockIcon = true

    override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleDockIconVisibilityChange(_:)),
            name: .dockIconVisibilityChanged,
            object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    func configure(
        runtimeStore: DownloadRuntimeStore,
        coordinator: EngineSessionCoordinator,
        commandService: DownloadCommandService
    ) {
        self.runtimeStore = runtimeStore
        self.coordinator = coordinator
        self.commandService = commandService
        if let settings = try? coordinator.repository.currentSettings() {
            shouldShowDockIcon = settings.showDockIcon
        } else {
            shouldShowDockIcon = true
        }
    }

    func registerMainWindow(_ window: NSWindow) {
        guard mainWindow !== window else { return }
        mainWindow?.delegate = nil
        mainWindow = window
        window.delegate = self
    }

    func showMainWindow() {
        updateDockPresentation(isVisible: true)
        NSApp.unhide(nil)

        guard let mainWindow else {
            NSRunningApplication.current.activate(options: [.activateAllWindows])
            return
        }

        if mainWindow.isMiniaturized {
            mainWindow.deminiaturize(nil)
        }

        mainWindow.orderFrontRegardless()
        mainWindow.makeKeyAndOrderFront(nil)
        NSRunningApplication.current.activate(options: [.activateAllWindows])
    }

    func applyDockIconVisibility(isVisible: Bool) {
        shouldShowDockIcon = isVisible
        if isVisible {
            updateDockPresentation(isVisible: true)
        } else if mainWindow?.isVisible != true {
            updateDockPresentation(isVisible: false)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(
        _ sender: NSApplication,
        hasVisibleWindows flag: Bool
    ) -> Bool {
        guard !flag else { return false }
        showMainWindow()
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let commandService else { return .terminateNow }
        guard commandService.hasActiveDownloads else { return .terminateNow }
        guard !isHandlingTermination else { return .terminateLater }

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "仍有任务正在下载")
        alert.informativeText = String(
            localized: "退出 Veloria 前会先暂停正在下载的任务，以避免下载文件损坏。确定要退出吗？"
        )
        alert.addButton(withTitle: String(localized: "退出并暂停"))
        alert.addButton(withTitle: String(localized: "取消"))

        guard alert.runModal() == .alertFirstButtonReturn else {
            return .terminateCancel
        }

        isHandlingTermination = true
        Task { [weak self] in
            await commandService.prepareForTermination()
            await self?.coordinator?.stop()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        guard !isHandlingTermination else { return }

        Task { [weak self] in
            await self?.commandService?.prepareForTermination()
            await self?.coordinator?.stop()
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard sender === mainWindow, !isHandlingTermination else { return true }
        sender.orderOut(nil)
        NSApp.hide(nil)
        if !shouldShowDockIcon {
            DispatchQueue.main.async { [weak self] in
                self?.updateDockPresentation(isVisible: false)
            }
        }
        return false
    }

    @objc
    private func handleDockIconVisibilityChange(_ notification: Notification) {
        guard let isVisible = notification.userInfo?["isVisible"] as? Bool else { return }
        applyDockIconVisibility(isVisible: isVisible)
    }

    private func updateDockPresentation(isVisible: Bool) {
        let transformState = isVisible
            ? ProcessApplicationTransformState(kProcessTransformToForegroundApplication)
            : ProcessApplicationTransformState(kProcessTransformToUIElementApplication)
        var processSerialNumber = ProcessSerialNumber(
            highLongOfPSN: 0,
            lowLongOfPSN: UInt32(kCurrentProcess)
        )

        if TransformProcessType(&processSerialNumber, transformState) != noErr {
            NSApp.setActivationPolicy(isVisible ? .regular : .accessory)
        }
    }
}

struct MainWindowAccessor: NSViewRepresentable {
    let onResolve: @MainActor (NSWindow) -> Void

    func makeNSView(context: Context) -> WindowObserverView {
        WindowObserverView(onResolve: onResolve)
    }

    func updateNSView(_ nsView: WindowObserverView, context: Context) {}
}

final class WindowObserverView: NSView {
    private let onResolve: @MainActor (NSWindow) -> Void

    init(onResolve: @escaping @MainActor (NSWindow) -> Void) {
        self.onResolve = onResolve
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        Task { @MainActor in
            onResolve(window)
        }
    }
}
