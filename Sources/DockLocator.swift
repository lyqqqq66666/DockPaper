import AppKit
import ApplicationServices
import CoreGraphics

enum DockOrientation: String {
    case bottom
    case left
    case right
}

struct DockSnapshot: Equatable {
    /// Global AppKit screen coordinates (origin at bottom-left of primary screen)
    let dockRect: CGRect
    let restingDockRect: CGRect
    var liveDockRect: CGRect
    let screenFrame: CGRect
    let orientation: DockOrientation
    var isHidden: Bool
    let isUsingAccessibility: Bool
    let occludedScreenX: ClosedRange<CGFloat>?
    var isActiveWindowNearDock: Bool { occludedScreenX != nil }
    let isFullscreen: Bool
    let isUncertain: Bool
    let isNarrowGap: Bool
    let layoutTier: SideLayoutTier
    var isMagnificationActive: Bool
    var isPointerInDockBand: Bool
    let leftGap: CGFloat
    let rightGap: CGFloat

    func containsPointer(_ point: CGPoint) -> Bool {
        // Leave room for a fast vertical approach, without catching a display below this one.
        guard !isHidden, !isFullscreen, orientation == .bottom else { return false }
        let top = max(screenFrame.minY + 115, restingDockRect.maxY + 50)
        return screenFrame.contains(point) && point.y <= top &&
            (liveDockRect.minX - 24 ... liveDockRect.maxX + 24).contains(point.x)
    }

    mutating func updateHover(at point: CGPoint, magnificationEnabled: Bool) {
        isPointerInDockBand = containsPointer(point)
        let expanded = liveDockRect.width > restingDockRect.width + 6 ||
            liveDockRect.height > restingDockRect.height + 6
        isMagnificationActive = isPointerInDockBand && (magnificationEnabled || expanded)
    }
}

@MainActor
final class DockLocator {
    private var dockAppPID: pid_t?
    private var dockList: AXUIElement?
    private var lastPrimaryHeight: CGFloat = 0
    private var runningBundleIDs = Set<String>()
    private var runningWithoutID = 0
    private var runningAppsValidUntil: CFTimeInterval = 0

    func invalidateRunningApplications() {
        runningAppsValidUntil = 0
    }

    func invalidateTracking() {
        restingRawAXRect = nil
        dockList = nil
        lastMagnificationPrefReadTime = 0
        invalidateRunningApplications()
    }

    // 3-tier layout hysteresis state (evaluated strictly against resting unmagnified bounds)
    static let fullGapThreshold: CGFloat = 100
    static let compactGapThreshold: CGFloat = 56
    static let gapHysteresis: CGFloat = 12
    static let gapRecoveryDelay: CFTimeInterval = 0.30

    private var currentTierState: SideLayoutTier = .onLedge
    private var pendingTierTarget: SideLayoutTier?
    private var gapRecoveryStartTime: CFTimeInterval?
    private var lastOrientation: DockOrientation?
    private var lastScreenFrame: CGRect?
    private var restingRawAXRect: CGRect?
    private var cachedMagnificationPref: Bool = false
    private var lastMagnificationPrefReadTime: CFTimeInterval = 0

    func currentSnapshot(
        manualWidthOffset: CGFloat,
        manualYOffset: CGFloat,
        pointerInDockBand: Bool = false,
        preserveRestingBounds: Bool = false
    ) -> DockSnapshot? {
        guard let screen = primaryDockScreen() else { return nil }
        let orientation = readDockOrientation()
        let screenFrame = screen.frame

        if lastOrientation != orientation || lastScreenFrame != screenFrame {
            currentTierState = .onLedge
            pendingTierTarget = nil
            gapRecoveryStartTime = nil
            invalidateTracking()
            lastOrientation = orientation
            lastScreenFrame = screenFrame
        }

        // Single window-list snapshot reused for both fullscreen and active-window-near-Dock checks
        let windowList = (CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]]) ?? []
        let primaryHeight = primaryCoordinateHeight(fallback: screenFrame.height)
        lastPrimaryHeight = primaryHeight
        let isFullscreen = checkFullscreen(
            windowList: windowList,
            screenFrame: screenFrame,
            primaryHeight: primaryHeight
        )
        let trusted = AXIsProcessTrusted()

        if orientation != .bottom {
            currentTierState = .onLedge
            pendingTierTarget = nil
            gapRecoveryStartTime = nil
            invalidateTracking()
            return DockSnapshot(
                dockRect: .zero,
                restingDockRect: .zero,
                liveDockRect: .zero,
                screenFrame: screenFrame,
                orientation: orientation,
                isHidden: true,
                isUsingAccessibility: trusted,
                occludedScreenX: nil,
                isFullscreen: isFullscreen,
                isUncertain: false,
                isNarrowGap: true,
                layoutTier: .onLedge,
                isMagnificationActive: false,
                isPointerInDockBand: false,
                leftGap: 0,
                rightGap: 0
            )
        }

        let now = CACurrentMediaTime()
        if now - lastMagnificationPrefReadTime > 1.5 {
            if let cfVal = CFPreferencesCopyAppValue("magnification" as CFString, "com.apple.dock" as CFString) as? Bool {
                cachedMagnificationPref = cfVal
            } else {
                cachedMagnificationPref = UserDefaults(suiteName: "com.apple.dock")?.bool(forKey: "magnification") ?? false
            }
            lastMagnificationPrefReadTime = now
        }

        // Primary: exact pixel-level bounds via AXUIElement when Accessibility permission is granted
        if trusted, let rawAXRect = readDockAXRect(screenFrame: screenFrame, primaryHeight: primaryHeight) {
            if (!pointerInDockBand && !preserveRestingBounds) || restingRawAXRect == nil {
                restingRawAXRect = rawAXRect
            } else if let prevRest = restingRawAXRect,
                      abs(rawAXRect.minY - prevRest.minY) > 12 || abs(rawAXRect.height - prevRest.height) > 4 {
                // Screen/dock position or Dock tile size genuinely changed
                restingRawAXRect = rawAXRect
            }
            let baseRaw = restingRawAXRect ?? rawAXRect

            // Compute gaps strictly from unmodified resting AXList rect so magnification & manual offsets cannot flicker tiers
            let rawLeftGap = max(0, baseRaw.minX - screenFrame.minX)
            let rawRightGap = max(0, screenFrame.maxX - baseRaw.maxX)

            let restingAdjusted = applyManualOffset(to: baseRaw, widthOffset: manualWidthOffset, yOffset: manualYOffset)
            let liveAdjusted = applyManualOffset(to: rawAXRect, widthOffset: manualWidthOffset, yOffset: manualYOffset)

            let isHidden = rawAXRect.maxY <= screenFrame.minY + 6
            let isUncertain = false
            let tier = updateLayoutTierHysteresis(
                rawLeftGap: rawLeftGap,
                rawRightGap: rawRightGap,
                isUncertain: isUncertain,
                now: now
            )
            let hasLiveExpansion = rawAXRect.width > baseRaw.width + 6 || rawAXRect.height > baseRaw.height + 6
            let isMagActive = pointerInDockBand && (cachedMagnificationPref || hasLiveExpansion)

            let near = checkActiveWindowNearDock(
                windowList: windowList,
                dockRect: restingAdjusted,
                screenFrame: screenFrame,
                primaryHeight: primaryHeight
            )
            return DockSnapshot(
                dockRect: restingAdjusted,
                restingDockRect: restingAdjusted,
                liveDockRect: liveAdjusted,
                screenFrame: screenFrame,
                orientation: orientation,
                isHidden: isHidden,
                isUsingAccessibility: true,
                occludedScreenX: near,
                isFullscreen: isFullscreen,
                isUncertain: isUncertain,
                isNarrowGap: tier == .onLedge,
                layoutTier: tier,
                isMagnificationActive: isMagActive,
                isPointerInDockBand: pointerInDockBand,
                leftGap: rawLeftGap,
                rightGap: rawRightGap
            )
        }

        restingRawAXRect = nil
        // Zero-permission fallback: conservative width estimate from Dock prefs + running apps
        let estimate = estimateDockRect(
            screen: screen,
            manualWidthOffset: manualWidthOffset,
            manualYOffset: manualYOffset
        )
        let rawLeftGap = max(0, estimate.rawRect.minX - screenFrame.minX)
        let rawRightGap = max(0, screenFrame.maxX - estimate.rawRect.maxX)
        let tier = updateLayoutTierHysteresis(
            rawLeftGap: rawLeftGap,
            rawRightGap: rawRightGap,
            isUncertain: estimate.isUncertain,
            now: now
        )
        let near = checkActiveWindowNearDock(
            windowList: windowList,
            dockRect: estimate.adjustedRect,
            screenFrame: screenFrame,
            primaryHeight: primaryHeight
        )
        return DockSnapshot(
            dockRect: estimate.adjustedRect,
            restingDockRect: estimate.adjustedRect,
            liveDockRect: estimate.adjustedRect,
            screenFrame: screenFrame,
            orientation: orientation,
            isHidden: estimate.isHidden,
            isUsingAccessibility: false,
            occludedScreenX: near,
            isFullscreen: isFullscreen,
            isUncertain: estimate.isUncertain,
            isNarrowGap: tier == .onLedge,
            layoutTier: tier,
            isMagnificationActive: pointerInDockBand && cachedMagnificationPref,
            isPointerInDockBand: pointerInDockBand,
            leftGap: rawLeftGap,
            rightGap: rawRightGap
        )
    }

    /// During magnification the Dock width is the only external geometry that needs
    /// animation-rate samples. Environment, screen, app lists and defaults stay at 1 Hz.
    func trackingSnapshot(from previous: DockSnapshot, pointer: CGPoint, sampleBounds: Bool,
                          manualWidthOffset: CGFloat, manualYOffset: CGFloat) -> DockSnapshot {
        var next = previous
        if sampleBounds, previous.isUsingAccessibility, let list = dockList {
            if let live = dockBounds(of: list, screenFrame: previous.screenFrame, primaryHeight: lastPrimaryHeight) {
                next.isHidden = live.maxY <= previous.screenFrame.minY + 6
                next.liveDockRect = applyManualOffset(to: live, widthOffset: manualWidthOffset, yOffset: manualYOffset)
            } else {
                // Retry at the next environment probe instead of timing out every frame.
                dockList = nil
            }
        }
        next.updateHover(at: pointer, magnificationEnabled: cachedMagnificationPref)
        return next
    }

    private func applyManualOffset(to raw: CGRect, widthOffset: CGFloat, yOffset: CGFloat) -> CGRect {
        let adjustedWidth = max(120, raw.width + widthOffset)
        return CGRect(
            x: raw.origin.x - (adjustedWidth - raw.width) * 0.5,
            y: raw.origin.y + yOffset,
            width: adjustedWidth,
            height: raw.height
        )
    }

    func isFrontmostAppFullscreen() -> Bool {
        guard let screen = primaryDockScreen() else { return false }
        let windowList = (CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]]) ?? []
        let primaryHeight = primaryCoordinateHeight(fallback: screen.frame.height)
        return checkFullscreen(
            windowList: windowList,
            screenFrame: screen.frame,
            primaryHeight: primaryHeight
        )
    }

    // MARK: - Screen & Orientation

    private func primaryDockScreen() -> NSScreen? {
        let screens = NSScreen.screens
        // Choose the screen with the largest bottom inset (handles multi-monitor origins cleanly)
        let best = screens
            .map { (screen: $0, inset: $0.visibleFrame.minY - $0.frame.minY) }
            .filter { $0.inset > 4 }
            .max { $0.inset < $1.inset }
        if let best {
            return best.screen
        }
        return NSScreen.main ?? screens.first
    }

    private func primaryCoordinateHeight(fallback: CGFloat) -> CGFloat {
        if let primary = NSScreen.screens.first(where: { $0.frame.origin == .zero }) {
            return primary.frame.height
        }
        return NSScreen.screens.first?.frame.height ?? fallback
    }

    private func readDockOrientation() -> DockOrientation {
        let dockDefaults = UserDefaults(suiteName: "com.apple.dock")
        let raw = dockDefaults?.string(forKey: "orientation") ?? "bottom"
        return DockOrientation(rawValue: raw) ?? .bottom
    }

    // MARK: - 3-Tier Layout Hysteresis

    func updateLayoutTierHysteresis(
        rawLeftGap: CGFloat,
        rawRightGap: CGFloat,
        isUncertain: Bool,
        now: CFTimeInterval = CACurrentMediaTime()
    ) -> SideLayoutTier {
        if isUncertain {
            currentTierState = .onLedge
            pendingTierTarget = nil
            gapRecoveryStartTime = nil
            return .onLedge
        }

        let g = min(rawLeftGap, rawRightGap)
        let tFull = Self.fullGapThreshold
        let tCompact = Self.compactGapThreshold
        let h = Self.gapHysteresis

        // Immediate downward collapse when below threshold
        if g < tCompact {
            currentTierState = .onLedge
            pendingTierTarget = nil
            gapRecoveryStartTime = nil
            return .onLedge
        }
        if currentTierState == .full && g < tFull {
            currentTierState = .compact
            pendingTierTarget = nil
            gapRecoveryStartTime = nil
            return .compact
        }

        // Determine highest upward target meeting deadband margin
        let target: SideLayoutTier
        if g >= tFull + h {
            target = .full
        } else if g >= tCompact + h && currentTierState == .onLedge {
            target = .compact
        } else {
            pendingTierTarget = nil
            gapRecoveryStartTime = nil
            return currentTierState
        }

        guard target != currentTierState else {
            pendingTierTarget = nil
            gapRecoveryStartTime = nil
            return currentTierState
        }

        // Wait 0.30s stable before upgrading tier
        if pendingTierTarget == target, let start = gapRecoveryStartTime {
            if now - start >= Self.gapRecoveryDelay {
                currentTierState = target
                pendingTierTarget = nil
                gapRecoveryStartTime = nil
            }
        } else {
            pendingTierTarget = target
            gapRecoveryStartTime = now
        }

        return currentTierState
    }

    // MARK: - Accessibility Bounds (Safe CFType Extraction)

    private func currentDockPID() -> pid_t? {
        if let pid = dockAppPID,
           let app = NSRunningApplication(processIdentifier: pid),
           !app.isTerminated,
           app.bundleIdentifier == "com.apple.dock" {
            return pid
        }
        dockAppPID = NSRunningApplication
            .runningApplications(withBundleIdentifier: "com.apple.dock")
            .first(where: { !$0.isTerminated })?
            .processIdentifier
        return dockAppPID
    }

    private func readDockAXRect(screenFrame: CGRect, primaryHeight: CGFloat) -> CGRect? {
        if let list = dockList {
            if let rect = dockBounds(of: list, screenFrame: screenFrame, primaryHeight: primaryHeight) {
                return rect
            }
            dockList = nil
        }
        guard let pid = currentDockPID() else { return nil }

        let dockElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(dockElement, 0.08)
        var childrenRef: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(
            dockElement,
            kAXChildrenAttribute as CFString,
            &childrenRef
        )
        if status == .cannotComplete || status == .invalidUIElement {
            dockAppPID = nil
            return nil
        }
        guard status == .success, let children = childrenRef as? [AXUIElement] else {
            return nil
        }

        for child in children {
            AXUIElementSetMessagingTimeout(child, 0.04)
            var roleRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(child, kAXRoleAttribute as CFString, &roleRef) == .success,
                  let role = roleRef as? String,
                  role == "AXList" else {
                continue
            }

            if let rect = dockBounds(of: child, screenFrame: screenFrame, primaryHeight: primaryHeight) {
                dockList = child
                return rect
            }
        }
        return nil
    }

    private func dockBounds(of list: AXUIElement, screenFrame: CGRect, primaryHeight: CGFloat) -> CGRect? {
        // Read both attributes in one IPC call, avoiding mixed frames during animation.
        var result: CFArray?
        let attributes = [kAXPositionAttribute, kAXSizeAttribute] as CFArray
        guard AXUIElementCopyMultipleAttributeValues(list, attributes, [], &result) == .success,
              let values = result as? [AnyObject], values.count == 2,
              let origin = extractCGPoint(from: values[0]),
              let size = extractCGSize(from: values[1]),
              size.width.isFinite, size.height.isFinite, size.width > 80, size.height > 10 else {
            return nil
        }
        let rect = CGRect(x: origin.x, y: primaryHeight - origin.y - size.height, width: size.width, height: size.height)
        guard rect.maxX > screenFrame.minX, rect.minX < screenFrame.maxX,
              rect.minY <= screenFrame.minY + max(30, size.height),
              rect.maxY >= screenFrame.minY - 12 else { return nil }
        return rect
    }

    private func extractCGPoint(from ref: CFTypeRef?) -> CGPoint? {
        guard let ref, CFGetTypeID(ref) == AXValueGetTypeID() else { return nil }
        let value = unsafeDowncast(ref, to: AXValue.self)
        guard AXValueGetType(value) == .cgPoint else { return nil }
        var point = CGPoint.zero
        guard AXValueGetValue(value, .cgPoint, &point) else { return nil }
        return point
    }

    private func extractCGSize(from ref: CFTypeRef?) -> CGSize? {
        guard let ref, CFGetTypeID(ref) == AXValueGetTypeID() else { return nil }
        let value = unsafeDowncast(ref, to: AXValue.self)
        guard AXValueGetType(value) == .cgSize else { return nil }
        var size = CGSize.zero
        guard AXValueGetValue(value, .cgSize, &size) else { return nil }
        return size
    }

    // MARK: - Conservative Zero-Permission Width Estimator

    private struct DockEstimate {
        let rawRect: CGRect
        let adjustedRect: CGRect
        let isHidden: Bool
        let isUncertain: Bool
    }

    private func estimateDockRect(
        screen: NSScreen,
        manualWidthOffset: CGFloat,
        manualYOffset: CGFloat
    ) -> DockEstimate {
        let frame = screen.frame
        let visible = screen.visibleFrame
        let rawBottomInset = max(0, visible.minY - frame.minY)
        let dockDefaults = UserDefaults(suiteName: "com.apple.dock")
        let autoHide = dockDefaults?.bool(forKey: "autohide") ?? false

        if autoHide && rawBottomInset < 6 {
            let hiddenRect = CGRect(x: frame.midX - 240, y: frame.minY, width: 480, height: 0)
            return DockEstimate(
                rawRect: hiddenRect,
                adjustedRect: hiddenRect,
                isHidden: true,
                isUncertain: false
            )
        }

        let storedTileSize: Double
        if let cfTile = CFPreferencesCopyAppValue("tilesize" as CFString, "com.apple.dock" as CFString) as? NSNumber {
            storedTileSize = cfTile.doubleValue
        } else {
            storedTileSize = dockDefaults?.double(forKey: "tilesize") ?? 54
        }
        let tileSize: CGFloat = storedTileSize > 0 ? CGFloat(storedTileSize) : 54
        let hasReliableBound = rawBottomInset >= 10 && dockDefaults != nil
        let isUncertain = !hasReliableBound
        let dockHeight = rawBottomInset > 12 ? rawBottomInset : (tileSize + 18)

        // Persistent apps (count EVERY entry, including placeholder/spacer items without bundle ID)
        var pinnedBundleIDs = Set<String>()
        let persistentAppsCount: Int
        if let persistentApps = dockDefaults?.array(forKey: "persistent-apps") {
            persistentAppsCount = persistentApps.count
            for entry in persistentApps {
                guard let dict = entry as? [String: Any],
                      let tileData = dict["tile-data"] as? [String: Any],
                      let bundleID = tileData["bundle-identifier"] as? String,
                      !bundleID.isEmpty else {
                    continue
                }
                pinnedBundleIDs.insert(bundleID.lowercased())
            }
        } else {
            persistentAppsCount = 10
        }

        // Finder is always shown exactly once in the Dock
        let finderExtra = pinnedBundleIDs.contains("com.apple.finder") ? 0 : 1
        pinnedBundleIDs.insert("com.apple.finder")

        // Unpinned regular running apps deduplicated by bundle identifier against pinned apps
        // activationPolicy may synchronously ask Launch Services about each process.
        // Launch/quit notifications invalidate immediately, TTL covers changes of policy.
        let now = CACurrentMediaTime()
        if now >= runningAppsValidUntil {
            runningBundleIDs.removeAll(keepingCapacity: true)
            runningWithoutID = 0
            for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && !app.isTerminated {
                if let bid = app.bundleIdentifier?.lowercased(), !bid.isEmpty {
                    runningBundleIDs.insert(bid)
                } else {
                    runningWithoutID += 1
                }
            }
            runningAppsValidUntil = now + 15
        }
        let unpinnedCount = runningBundleIDs.subtracting(pinnedBundleIDs).count + runningWithoutID

        let persistentOthersCount = dockDefaults?.array(forKey: "persistent-others")?.count ?? 1
        let trashCount = 1
        let showRecents = (dockDefaults?.object(forKey: "show-recents") as? Bool) ?? true
        // Deduplicate recent-apps against pinned + currently running apps (prevents counting running recents twice!)
        var recentExtra = 0
        if showRecents {
            if let recents = dockDefaults?.array(forKey: "recent-apps") {
                for entry in recents {
                    guard let dict = entry as? [String: Any],
                          let tileData = dict["tile-data"] as? [String: Any],
                          let bid = (tileData["bundle-identifier"] as? String)?.lowercased(),
                          !bid.isEmpty else {
                        continue
                    }
                    if !pinnedBundleIDs.contains(bid) && !runningBundleIDs.contains(bid) {
                        recentExtra += 1
                    }
                }
            } else {
                recentExtra = 0
            }
        }

        let totalItems = max(
            4,
            persistentAppsCount + finderExtra + unpinnedCount + persistentOthersCount + trashCount + recentExtra
        )

        // Realistic macOS Dock icon size: visibleFrame inset includes bottom gap + glass rim padding (~18pt on macOS 26),
        // and macOS auto-shrinks icons to fit screen width even when tilesize pref stays larger.
        let maxIconFromHeight = rawBottomInset > 22 ? (rawBottomInset - 18) : tileSize
        let preferredIcon = max(16, min(maxIconFromHeight, tileSize))
        let dividersCount: CGFloat = (recentExtra > 0 ? 1 : 0) + (persistentOthersCount + trashCount > 0 ? 1 : 0)
        let maxSlotBudget = (frame.width - 36) / CGFloat(totalItems)
        let iconSize = max(16, min(preferredIcon, maxSlotBudget * 0.87))
        let itemSpacing = max(3.5, iconSize * 0.14)
        let estimatedItemWidth = iconSize + itemSpacing
        let dividerWidth: CGFloat = dividersCount * max(10, iconSize * 0.28)
        let outerPadding: CGFloat = max(20, iconSize * 0.78)
        let computedRawWidth = CGFloat(totalItems) * estimatedItemWidth + dividerWidth + outerPadding
        let rawWidth = min(frame.width - 16, max(160, computedRawWidth))

        let estimatedGlassHeight = max(28, min(dockHeight - 6, iconSize + max(12, iconSize * 0.34)))
        let rawRect = CGRect(
            x: frame.midX - rawWidth * 0.5,
            y: frame.minY + 4,
            width: rawWidth,
            height: estimatedGlassHeight
        )

        let adjustedWidth = min(frame.width - 16, max(120, rawWidth + manualWidthOffset))
        let adjustedRect = CGRect(
            x: frame.midX - adjustedWidth * 0.5,
            y: frame.minY + 4 + manualYOffset,
            width: adjustedWidth,
            height: rawRect.height
        )

        let isHidden = rawRect.height < 8
        return DockEstimate(
            rawRect: rawRect,
            adjustedRect: adjustedRect,
            isHidden: isHidden,
            isUncertain: isUncertain
        )
    }

    // MARK: - Window-List Queries (Shared Snapshot)

    private func checkFullscreen(
        windowList: [[String: Any]],
        screenFrame: CGRect,
        primaryHeight: CGFloat
    ) -> Bool {
        guard let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier else {
            return false
        }
        let myPID = ProcessInfo.processInfo.processIdentifier
        let dockPID = currentDockPID()
        guard frontPID != myPID, frontPID != dockPID else { return false }

        for window in windowList {
            guard let ownerPID = window[kCGWindowOwnerPID as String] as? pid_t,
                  ownerPID == frontPID,
                  let layer = window[kCGWindowLayer as String] as? Int,
                  layer == 0,
                  let boundsDict = window[kCGWindowBounds as String] as? NSDictionary,
                  let quartzRect = CGRect(dictionaryRepresentation: boundsDict) else {
                continue
            }
            if let alpha = window[kCGWindowAlpha as String] as? Double, alpha <= 0.1 {
                continue
            }
            let appKitRect = CGRect(
                x: quartzRect.origin.x,
                y: primaryHeight - quartzRect.maxY,
                width: quartzRect.width,
                height: quartzRect.height
            )
            // Compare intersection against the SAME Dock screen frame
            let overlap = appKitRect.intersection(screenFrame)
            if !overlap.isNull &&
                overlap.width >= screenFrame.width - 2 &&
                overlap.height >= screenFrame.height - 2 {
                return true
            }
        }
        return false
    }

    private func checkActiveWindowNearDock(
        windowList: [[String: Any]],
        dockRect: CGRect,
        screenFrame: CGRect,
        primaryHeight: CGFloat
    ) -> ClosedRange<CGFloat>? {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              pid != ProcessInfo.processInfo.processIdentifier,
              pid != currentDockPID() else { return nil }
        return Self.occlusion(frontPID: pid, windowList: windowList, dockRect: dockRect,
                              screenFrame: screenFrame, primaryHeight: primaryHeight)
    }

    /// Window Server returns windows front-to-back. Only the front document on the
    /// Dock screen constrains play. A lower document of the same app is not active.
    static func occlusion(frontPID: pid_t, windowList: [[String: Any]], dockRect: CGRect,
                          screenFrame: CGRect, primaryHeight: CGFloat) -> ClosedRange<CGFloat>? {
        guard dockRect.width > 0 else { return nil }
        let contactBand = CGRect(x: dockRect.minX, y: dockRect.maxY, width: dockRect.width, height: 26)
        for window in windowList {
            guard window[kCGWindowLayer as String] as? Int == 0,
                  window[kCGWindowOwnerPID as String] as? pid_t == frontPID,
                  (window[kCGWindowAlpha as String] as? Double ?? 1) > 0.1,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds),
                  rect.width > 200, rect.height > 120 else { continue }
            let frame = CGRect(x: rect.minX, y: primaryHeight - rect.maxY,
                               width: rect.width, height: rect.height)
            let visible = frame.intersection(screenFrame)
            guard !visible.isEmpty else { continue }
            let overlap = visible.intersection(contactBand)
            return overlap.isEmpty ? nil : overlap.minX ... overlap.maxX
        }
        return nil
    }
}
