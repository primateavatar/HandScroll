import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = Controller()
    private var item: NSStatusItem!
    private var panel: NSPanel!
    private lazy var cursor = CursorHalo()
    private lazy var shots = ShotOverlay()
    private lazy var inkOverlay = InkOverlay()
    private var hidingHUD = false
    private var presentation:Surface?
    private var deferredLayout = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let bar = NSMenu()
        let root = NSMenuItem()
        bar.addItem(root)
        let menu = NSMenu()
        menu.addItem(withTitle:"Settings…",action:#selector(toggle),keyEquivalent:",").target = self
        addSupportItems(to:menu)
        menu.addItem(withTitle:"Quit Fingermouse",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        root.submenu = menu
        NSApp.mainMenu = bar
        item = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        item.button?.target = self
        item.button?.action = #selector(toggle)
        model.updateIcon = { [weak self] symbol, state in self?.icon(symbol,state) }
        model.drawPointer = { [weak self] frame in
            if let frame { self?.cursor.update(frame) }
            else { self?.cursor.hide() }
        }
        model.showShot = { [weak self] state in
            guard let self else { return }
            switch state {
            case .frame, .saving:
                if !self.hidingHUD { self.hidingHUD = true; self.panel.orderOut(nil) }
            case .hidden, .message, .saved:
                if self.hidingHUD { self.hidingHUD = false; self.panel.orderFrontRegardless() }
            }
            self.shots.update(state)
        }
        model.resize = { [weak self] in self?.scheduleLayout() }
        model.showInk = { [weak self] board, rect in self?.inkOverlay.update(board,rect) }
        model.showOnCurrentSpace = { [weak self] in
            guard let self else { return }
            self.scheduleLayout()
            self.panel.orderFrontRegardless()
        }
        icon("circle.circle.fill","Starting")
        panel = NSPanel(contentRect:NSRect(x:0,y:0,width:418,height:540),
                        styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        panel.title = "Fingermouse"
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.stationary,.ignoresCycle]
        model.start()
        AppUpdates.shared.start()
        layout()
        panel.orderFrontRegardless()
    }
    func applicationDockMenu(_ sender:NSApplication) -> NSMenu? {
        let menu = NSMenu()
        if model.live {
            menu.addItem(withTitle:model.drawing ? "Done drawing" : "Draw",action:#selector(drawMode),keyEquivalent:"").target = self
        }
        menu.addItem(withTitle:model.settingsOpen ? "Done" : "Settings…",action:#selector(toggle),keyEquivalent:"").target = self
        if !model.calibrating {
            menu.addItem(withTitle:model.paused ? "Resume" : "Pause",action:#selector(pause),keyEquivalent:"").target = self
        }
        addSupportItems(to:menu)
        return menu
    }
    private func addSupportItems(to menu:NSMenu) {
        menu.addItem(.separator())
        menu.addItem(withTitle:"Open Screenshots Folder",action:#selector(openShots),keyEquivalent:"").target = self
        menu.addItem(withTitle:"Send feedback…",action:#selector(feedback),keyEquivalent:"").target = self
        menu.addItem(withTitle:"Check for updates…",action:#selector(updates),keyEquivalent:"").target = self
        menu.addItem(.separator())
    }
    @objc private func openShots() { model.openShots() }
    @objc private func feedback() { SupportPage.feedback.open() }
    @MainActor @objc private func updates() { AppUpdates.shared.check() }
    @objc private func pause() { model.togglePause() }
    @objc private func drawMode() { if model.drawing { model.endDrawing() } else { model.startDrawing() } }
    private func icon(_ symbol:String, _ state:String) {
        let img = NSImage(systemSymbolName:symbol,accessibilityDescription:"Fingermouse")
        img?.isTemplate = true
        item.button?.image = img
        item.button?.toolTip = "Fingermouse • " + state
    }
    @objc private func toggle() {
        if model.calibrating { model.cancelCalibration() }
        else { model.toggleSettings() }
    }
    private func scheduleLayout() {
        guard !deferredLayout else { return }
        deferredLayout = true
        DispatchQueue.main.async { [weak self] in
            self?.deferredLayout = false
            self?.layout()
        }
    }
    private func layout() {
        guard let screen = NSScreen.screens.first, let panel else { return }
        let bounds = screen.visibleFrame.insetBy(dx:16,dy:14)
        if model.setupHeight != bounds.height { model.setupHeight = bounds.height }
        let mode = model.surface
        if presentation != mode {
            presentation = mode
            panel.hasShadow = mode == .settings || mode == .prompt || mode == .lessons
            panel.level = mode == .guide ? .statusBar : .floating
            if mode == .lessons {
                let host = NSHostingView(rootView:LessonView(model:model))
                host.sizingOptions = []
                panel.contentView = host
            } else if mode == .guide {
                let host = NSHostingView(rootView:ReachGuide(model:model))
                host.sizingOptions = []
                panel.contentView = host
            } else if mode == .prompt {
                let host = NSHostingView(rootView:LaunchCard(model:model))
                host.sizingOptions = [.intrinsicContentSize]
                panel.contentView = host
            } else if mode == .settings {
                let host = NSHostingView(rootView:Panel(model:model))
                host.sizingOptions = [.intrinsicContentSize]
                panel.contentView = host
            } else {
                let host = NSHostingView(rootView:CompactHUD(model:model))
                host.sizingOptions = []
                panel.contentView = host
            }
        }
        guard let content = panel.contentView else { return }
        let frame:NSRect
        model.railGeometry = nil
        model.inkTools = .zero
        if mode == .guide {
            frame = screen.frame
        } else if mode == .lessons {
            let scale = min(1,bounds.width/720,bounds.height/510)
            frame = NSRect(x:bounds.midX-360*scale,y:bounds.midY-255*scale,width:720*scale,height:510*scale).integral
        } else {
            let width = mode == .settings ? 418.0 : (mode == .prompt ? LaunchCard.width : InkTool.width)
            let height = mode != .hud ? min(bounds.height,ceil(content.fittingSize.height)) :
                (model.drawing ? InkTool.height : Rails.height + (model.showMonitor ? HandMonitor.height : 0))
            frame = NSRect(x:bounds.maxX-width,y:bounds.minY,width:width,height:height)
            if mode == .hud && model.drawing {
                model.inkTools = CGRect(x:frame.minX-screen.frame.minX,y:screen.frame.maxY-frame.maxY,width:width,height:height)
            } else if mode == .hud {
                model.railGeometry = Rails(origin:Point(frame.maxX-Rails.width-screen.frame.minX,screen.frame.maxY-frame.minY-Rails.height),
                                           display:Point(screen.frame.width,screen.frame.height))
            }
        }
        if panel.frame != frame {
            panel.setFrame(frame,display:true)
            panel.invalidateShadow()
        }
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool) -> Bool {
        if panel != nil {
            if model.settingsOpen && !model.calibrating { model.toggleSettings() }
            else { model.refresh() }
            panel.orderFrontRegardless()
        }
        return true
    }
    func applicationWillTerminate(_ notification:Notification) { model.shutdown(); AppUpdates.shared.onQuit() }
}

// Import only local calibration and gesture values from the prototype, once.
let defaults = UserDefaults.standard
if !defaults.bool(forKey:"imported19") {
    let old = defaults.persistentDomain(forName:"local.rexmachina.HandScrollMouse") ?? [:]
    for key in ["reachProfiles16","reachProfiles15","reachProfiles14","fistHand","handSelection","gestureOptions",
                "mouseGain","mouseHold","marblePrecision","assistButtons","stabilityMode"] where defaults.object(forKey:key) == nil {
        if let value = old[key] { defaults.set(value,forKey:key) }
    }
    defaults.set(true,forKey:"imported19")
}
let app = NSApplication.shared
let delegate = AppDelegate()
app.setActivationPolicy(.regular)
app.delegate = delegate
app.run()
