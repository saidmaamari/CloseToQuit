// CloseToQuit — when you close an app's last window, quit the app (like Windows).
//
// How it decides, in order. Any doubt means "don't quit".
//   1. It watches every normal (Dock) app through the macOS Accessibility API.
//   2. It records each standard window the app opens, by its window ID.
//   3. When a recorded window reports "destroyed" (closed), it waits a moment, then quits the
//      app only if ALL of these are true:
//        - the app has no standard windows left (minimized windows count as open),
//        - none of the windows it recorded still exist anywhere (other desktops, full screen),
//        - the app has nothing visible on screen,
//        - the app is not hidden (Cmd+H) and is not on the exclude list.
//   4. Quitting uses NSRunningApplication.terminate(): the same polite request as Cmd+Q.
//      Apps still ask "Save changes?" and can refuse.
//
// Flags: --dry-run  logs "would quit" instead of quitting.
// Exclude list: ~/.config/close-to-quit/exclude.txt, one bundle ID per line (e.g. com.apple.mail).
// Log: ~/Library/Logs/CloseToQuit.log

import AppKit
import ApplicationServices
import ServiceManagement

// Read-only, undocumented, used by window managers for years: AX window element -> CGWindowID.
@_silgen_name("_AXUIElementGetWindow")
func _AXUIElementGetWindow(_ element: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

let dryRun = CommandLine.arguments.contains("--dry-run")
let home = FileManager.default.homeDirectoryForCurrentUser
let logURL = home.appendingPathComponent("Library/Logs/CloseToQuit.log")
let excludeURL = home.appendingPathComponent(".config/close-to-quit/exclude.txt")
let alwaysExcluded: Set<String> = ["com.apple.finder", "local.closetoquit"]

func log(_ s: String) {
    let line = "\(ISO8601DateFormatter().string(from: Date())) \(s)\n"
    if let h = try? FileHandle(forWritingTo: logURL) {
        h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close()
    } else {
        try? line.write(to: logURL, atomically: true, encoding: .utf8)
    }
}

let debugOn = CommandLine.arguments.contains("--debug")
func debug(_ s: String) { if debugOn { log("debug: " + s) } }

func excludedIDs() -> Set<String> {
    let text = (try? String(contentsOf: excludeURL, encoding: .utf8)) ?? ""
    let user = text.split(whereSeparator: \.isNewline)
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty && !$0.hasPrefix("#") }
    return alwaysExcluded.union(user)
}

func attr<T>(_ el: AXUIElement, _ name: String) -> T? {
    var v: CFTypeRef?
    guard AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success else { return nil }
    return v as? T
}

func windowID(_ el: AXUIElement) -> CGWindowID? {
    var id: CGWindowID = 0
    return _AXUIElementGetWindow(el, &id) == .success && id != 0 ? id : nil
}

func isStandardWindow(_ el: AXUIElement) -> Bool {
    (attr(el, kAXRoleAttribute) as String?) == kAXWindowRole
        && (attr(el, kAXSubroleAttribute) as String?) == kAXStandardWindowSubrole
}

/// Layer-0 windows of at least 100x100 owned by pid, on every desktop. id -> isOnscreen.
func systemWindows(_ pid: pid_t) -> [CGWindowID: Bool] {
    guard let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] else { return [:] }
    var out: [CGWindowID: Bool] = [:]
    for w in list {
        guard (w[kCGWindowOwnerPID as String] as? pid_t) == pid,
              (w[kCGWindowLayer as String] as? Int) == 0,
              let b = w[kCGWindowBounds as String] as? [String: CGFloat],
              (b["Width"] ?? 0) >= 100, (b["Height"] ?? 0) >= 100,
              let id = w[kCGWindowNumber as String] as? CGWindowID else { continue }
        out[id] = (w[kCGWindowIsOnscreen as String] as? Bool) ?? false
    }
    return out
}

/// AXUIElement wrapper usable as a dictionary key.
struct ElementKey: Hashable {
    let el: AXUIElement
    static func == (a: ElementKey, b: ElementKey) -> Bool { CFEqual(a.el, b.el) }
    func hash(into h: inout Hasher) { h.combine(CFHash(el)) }
}

final class AppWatcher {
    let app: NSRunningApplication
    let axApp: AXUIElement
    var observer: AXObserver?
    var tracked: [ElementKey: CGWindowID] = [:]   // windows we registered a close-watch on
    var unknownIDs: Set<CGWindowID> = []          // windows that existed before we started: never quit while they exist
    var pendingCheck: DispatchWorkItem?

    init?(app: NSRunningApplication, preexisting: Bool) {
        self.app = app
        self.axApp = AXUIElementCreateApplication(app.processIdentifier)
        var obs: AXObserver?
        let cb: AXObserverCallback = { _, element, notification, refcon in
            guard let refcon else { return }
            let me = Unmanaged<AppWatcher>.fromOpaque(refcon).takeUnretainedValue()
            me.handle(element, notification as String)
        }
        guard AXObserverCreate(app.processIdentifier, cb, &obs) == .success, let obs else { return nil }
        observer = obs
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
        subscribe(attempt: 0)
        if preexisting {
            // We can't see windows on desktops we haven't visited yet. Treat every window the system
            // knows about, that we aren't tracking, as "might be open somewhere": blocks quitting.
            let known = Set(tracked.values)
            unknownIDs = Set(systemWindows(app.processIdentifier).keys).subtracting(known)
        }
    }

    /// Subscribe to "window created". A just-launched app often refuses (-25204, cannot complete)
    /// until it has finished starting up, so retry every 0.25 s for up to 15 s.
    func subscribe(attempt: Int) {
        guard let observer, !app.isTerminated else { return }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let err = AXObserverAddNotification(observer, axApp, kAXWindowCreatedNotification as CFString, refcon)
        debug("subscribe \(app.localizedName ?? "?") attempt=\(attempt) err=\(err.rawValue)")
        if err == .success || err == .notificationAlreadyRegistered {
            scan()
        } else if attempt < 60 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.subscribe(attempt: attempt + 1)
            }
        } else {
            log("gave up watching \(name): error \(err.rawValue)")
        }
    }

    deinit {
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        }
    }

    /// Register a close-watch on every standard window the Accessibility API shows right now.
    func scan() {
        let windows: [AXUIElement] = attr(axApp, kAXWindowsAttribute) ?? []
        debug("scan \(app.localizedName ?? "?"): \(windows.count) window(s), tracked=\(tracked.count)")
        for w in windows { track(w) }
    }

    func track(_ w: AXUIElement) {
        let key = ElementKey(el: w)
        guard tracked[key] == nil else { return }
        guard isStandardWindow(w), let id = windowID(w), let observer else {
            debug("skip window of \(app.localizedName ?? "?"): standard=\(isStandardWindow(w)) id=\(windowID(w).map(String.init) ?? "nil")")
            return
        }
        tracked[key] = id
        unknownIDs.remove(id)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let e = AXObserverAddNotification(observer, w, kAXUIElementDestroyedNotification as CFString, refcon)
        debug("track window \(id) of \(app.localizedName ?? "?") registerErr=\(e.rawValue)")
    }

    func handle(_ element: AXUIElement, _ notification: String) {
        if notification == kAXWindowCreatedNotification {
            track(element)
        } else if notification == kAXUIElementDestroyedNotification {
            let key = ElementKey(el: element)
            guard let id = tracked.removeValue(forKey: key) else { return }
            log("closed window \(id) of \(name)")
            scheduleCheck()
        }
    }

    var name: String { "\(app.localizedName ?? "?") (\(app.bundleIdentifier ?? "?"))" }

    func scheduleCheck() {
        pendingCheck?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.checkAndQuit() }
        pendingCheck = item
        // Short wait: lets apps that swap one window for another (dialogs, tabs) open the new one.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: item)
    }

    func checkAndQuit() {
        guard !app.isTerminated, app.activationPolicy == .regular else { return }
        if let bid = app.bundleIdentifier, excludedIDs().contains(bid) { return }
        if app.isHidden { return }

        scan() // pick up any window opened in the meantime
        let axWindows: [AXUIElement] = attr(axApp, kAXWindowsAttribute) ?? []
        let standard = axWindows.filter(isStandardWindow)
        if !standard.isEmpty { return }

        let sys = systemWindows(app.processIdentifier)
        unknownIDs.formIntersection(sys.keys)            // forget pre-existing windows that are gone
        let stillTracked = Set(tracked.values).intersection(sys.keys)
        if !stillTracked.isEmpty { log("keep \(name): \(stillTracked.count) tracked window(s) elsewhere"); return }
        if !unknownIDs.isEmpty { log("keep \(name): \(unknownIDs.count) window(s) from before CloseToQuit started"); return }
        if sys.values.contains(true) { log("keep \(name): something still on screen"); return }

        if dryRun {
            log("DRY RUN: would quit \(name)")
        } else {
            log("quit \(name)")
            app.terminate()
        }
    }
}

final class Controller: NSObject, NSApplicationDelegate {
    var watchers: [pid_t: AppWatcher] = [:]

    func applicationDidFinishLaunching(_ n: Notification) {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        if !AXIsProcessTrustedWithOptions(opts) {
            log("waiting for Accessibility permission")
            Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { t in
                if AXIsProcessTrusted() { t.invalidate(); self.start() }
            }
            return
        }
        start()
    }

    func start() {
        log("started\(dryRun ? " (dry run)" : "")")
        // Add to Login Items once. If you turn it off in System Settings, it stays off.
        let d = UserDefaults.standard
        if !d.bool(forKey: "loginItemRegistered"), Bundle.main.bundleIdentifier == "local.closetoquit" {
            do { try SMAppService.mainApp.register(); d.set(true, forKey: "loginItemRegistered"); log("added to Login Items") }
            catch { log("could not add to Login Items: \(error.localizedDescription)") }
        }
        for app in NSWorkspace.shared.runningApplications { watch(app, preexisting: true) }
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { n in
            if let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                // Give the app a moment to finish registering with the Accessibility system.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.watch(a, preexisting: false) }
            }
        }
        nc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { n in
            if let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                self.watchers.removeValue(forKey: a.processIdentifier)
            }
        }
        // Visiting a desktop or switching apps reveals windows the API couldn't see before.
        nc.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { _ in
            self.watchers.values.forEach { $0.scan() }
        }
        nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { n in
            if let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                if let w = self.watchers[a.processIdentifier] { w.scan() } else { self.watch(a, preexisting: false) }
            }
        }
    }

    func watch(_ app: NSRunningApplication, preexisting: Bool) {
        debug("watch? \(app.localizedName ?? "?") policy=\(app.activationPolicy.rawValue) finished=\(app.isFinishedLaunching) have=\(watchers[app.processIdentifier] != nil)")
        guard app.activationPolicy == .regular, !app.isTerminated,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              watchers[app.processIdentifier] == nil else { return }
        watchers[app.processIdentifier] = AppWatcher(app: app, preexisting: preexisting)
    }
}

let nsApp = NSApplication.shared
nsApp.setActivationPolicy(.accessory) // no Dock icon, no menu bar
let controller = Controller()
nsApp.delegate = controller
nsApp.run()
