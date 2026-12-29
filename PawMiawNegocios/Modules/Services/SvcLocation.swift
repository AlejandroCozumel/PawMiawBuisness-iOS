//
//  SvcLocation.swift
//  PawMiawNegocios
//
//  A walk's route, on the phone that pressed Arrive and only when the business
//  turned it on (Ajustes de Domicilio; backend docs/home-visits-late-and-notices.md
//  and the web's hooks/use-walk-tracker.ts), while the app is open. Families
//  only ever see the route drawn as a line. The place at "I've arrived" and
//  "Finish" is Core/VisitLocation.swift.
//

import CoreLocation
import SwiftUI
import UIKit

// MARK: - Which walk this phone records

/// This phone pressed Arrive on this walk: it is the one that records (and the route waits here until sent).
enum SvcWalkTracking {
    private static func flag(_ appointmentId: String) -> String { "tracking.\(appointmentId)" }
    static func buffer(_ appointmentId: String) -> String { "route.v1.\(appointmentId)" }

    static func mark(_ appointmentId: String) {
        SvcDeviceStore.write(flag(appointmentId), Data(String(Date().timeIntervalSince1970).utf8))
    }

    static func isTracking(_ appointmentId: String) -> Bool { SvcDeviceStore.read(flag(appointmentId)) != nil }

    /// How long ago this phone pressed Arrive on the walk; nil when it didn't.
    static func age(_ appointmentId: String) -> TimeInterval? {
        guard let data = SvcDeviceStore.read(flag(appointmentId)) else { return nil }
        guard let since = Double(String(decoding: data, as: UTF8.self)), since > 0 else { return .infinity }
        return max(0, Date().timeIntervalSince1970 - since)
    }

    /// A walk is never longer than this: past it the phone stops on its own, whatever page is open.
    static let maxAge: TimeInterval = 6 * 3600

    /// The server says the walk is over, or no longer this phone's (object: the outbox item).
    static let closed = Notification.Name("svcWalkRouteClosed")

    static func clear(_ appointmentId: String) {
        SvcDeviceStore.write(flag(appointmentId), nil)
        SvcDeviceStore.write(buffer(appointmentId), nil)
    }
}

/// One fix of a walk: the device's time (epoch ms), where, and how precise.
struct SvcWalkPoint: Codable, Equatable {
    let t: Double
    let lat: Double
    let lng: Double
    let acc: Double

    var json: JSONValue { .object(["t": .number(t), "lat": .number(lat), "lng": .number(lng), "acc": .number(acc)]) }

    static let accuracyMax: Double = 40
    static let minMeters: Double = 8
    static let minSeconds: Double = 20

    /// Kept when it is precise enough and the walker moved 8 m, or 20 s went by.
    static func keep(_ last: SvcWalkPoint?, _ fix: SvcWalkPoint) -> Bool {
        guard fix.acc.isFinite, fix.acc <= accuracyMax else { return false }
        guard let last else { return true }
        guard fix.t > last.t else { return false }
        let moved = CLLocation(latitude: last.lat, longitude: last.lng).distance(from: CLLocation(latitude: fix.lat, longitude: fix.lng))
        return moved >= minMeters || fix.t - last.t >= minSeconds * 1000
    }
}

// MARK: - A walk's route, recorded while the app is open

/// Records a walk's route between "I've arrived" and "Finish" on the phone that pressed Arrive — and only
/// there, only while the app is open and in front (it has no background location). Locking the phone or
/// leaving the app leaves a gap, drawn as a break. The screen is kept on while it records.
/// Kept fixes wait on the phone until they are handed to the outbox in batches (every 30 s or 30 points,
/// and once more right before Finish).
final class SvcWalkTracker: NSObject, ObservableObject, CLLocationManagerDelegate {
    enum Status { case off, recording, paused, unavailable }

    @Published private(set) var status: Status = .off
    /// Kept on this phone since the page was opened, sent or not.
    @Published private(set) var points = 0
    /// The walk it records: a visit's id, or `g_…` for a group walk (one route for all its dogs).
    private(set) var appointmentId: String?
    private var itemId: String?
    private var path = ""
    private weak var outbox: SvcOutbox?

    private let manager = CLLocationManager()
    private var buffer: [SvcWalkPoint] = []
    private var last: SvcWalkPoint?
    private var lastBatchAt = Date()
    private var ticker: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []

    private static let batchSize = 30
    private static let batchSeconds: TimeInterval = 30
    private static let bufferMax = 3000
    /// The server takes at most this many points in one call.
    private static let uploadMax = 200

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 5
        manager.activityType = .fitness
        manager.pausesLocationUpdatesAutomatically = false
    }

    /// The open walk this phone records (nil: none). Called as the day changes.
    func follow(appointmentId: String?, itemId: String?, path: String? = nil, outbox: SvcOutbox) {
        guard appointmentId != self.appointmentId else { return }
        stop()
        guard let appointmentId, let itemId else { return }
        self.appointmentId = appointmentId
        self.itemId = itemId
        self.path = path ?? "/provider-appointments/\(appointmentId)/walk-route/points"
        self.outbox = outbox
        // A restart on this phone picks up what it had gathered.
        buffer = SvcDeviceStore.read(SvcWalkTracking.buffer(appointmentId)).flatMap { try? JSONDecoder().decode([SvcWalkPoint].self, from: $0) } ?? []
        last = buffer.last
        points = buffer.count
        lastBatchAt = Date()
        switch manager.authorizationStatus {
        case .denied, .restricted:
            status = .unavailable
            return
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        default: break
        }
        status = UIApplication.shared.applicationState == .active ? .recording : .paused
        manager.startUpdatingLocation()
        UIApplication.shared.isIdleTimerDisabled = true
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard let self, !Task.isCancelled else { return }
                if (SvcWalkTracking.age(appointmentId) ?? 0) > SvcWalkTracking.maxAge {
                    self.stop()
                    SvcWalkTracking.clear(appointmentId)
                    return
                }
                if self.batchDue() { self.handOver() }
            }
        }
        observers.append(NotificationCenter.default.addObserver(forName: SvcWalkTracking.closed, object: nil, queue: .main) { [weak self] note in
            let closedId = note.object as? String
            MainActor.assumeIsolated {
                guard let self, closedId == itemId, self.itemId == itemId else { return }
                // Finished by someone else, or given to them: what is left here has nowhere to go.
                self.buffer = []
                self.stop()
                SvcWalkTracking.clear(appointmentId)
            }
        })
        observers.append(NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.status != .unavailable else { return }
                self.status = .paused
                self.handOver()
            }
        })
        observers.append(NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                // "Paused" stays until the next position arrives, so the walker sees there was a gap.
                guard let self, self.appointmentId != nil else { return }
                UIApplication.shared.isIdleTimerDisabled = true
            }
        })
    }

    /// Hands what is left to the outbox and waits for it, never more than `timeout`.
    func flushNow(timeout: TimeInterval = 5) async {
        guard let itemId else { return }
        handOver()
        if let outbox { await outbox.settled(itemId: itemId, kind: "route_points", timeout: timeout) }
    }

    /// Hands what was gathered to the outbox now (a finish saved with no signal goes right after it).
    func handOverNow() { handOver() }

    func stop() {
        guard appointmentId != nil else { return }
        // What was gathered and not sent goes out with the finish (the server keeps the part of while the walk was open).
        handOver()
        manager.stopUpdatingLocation()
        ticker?.cancel()
        ticker = nil
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
        UIApplication.shared.isIdleTimerDisabled = false
        appointmentId = nil
        itemId = nil
        buffer = []
        last = nil
        status = .off
        points = 0
    }

    private func batchDue() -> Bool {
        !buffer.isEmpty && (buffer.count >= Self.batchSize || Date().timeIntervalSince(lastBatchAt) >= Self.batchSeconds)
    }

    private func handOver() {
        guard let appointmentId, let itemId, let outbox, !buffer.isEmpty, !path.isEmpty else { return }
        var start = 0
        while start < buffer.count {
            let batch = Array(buffer[start..<min(buffer.count, start + Self.uploadMax)])
            outbox.add(kind: "route_points", itemId: itemId, path: path, body: ["points": .array(batch.map(\.json))])
            start += Self.uploadMax
        }
        // From here the outbox keeps them (and lets them go once the server has them).
        buffer = []
        SvcDeviceStore.write(SvcWalkTracking.buffer(appointmentId), nil)
        lastBatchAt = Date()
    }

    private func take(_ fix: SvcWalkPoint) {
        guard let appointmentId else { return }
        if UIApplication.shared.applicationState == .active { status = .recording }
        guard SvcWalkPoint.keep(last, fix) else { return }
        last = fix
        buffer.append(fix)
        if buffer.count > Self.bufferMax { buffer.removeFirst(buffer.count - Self.bufferMax) }
        SvcDeviceStore.write(SvcWalkTracking.buffer(appointmentId), try? JSONEncoder().encode(buffer))
        points += 1
        if batchDue() { handOver() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let fixes = locations.filter { CLLocationCoordinate2DIsValid($0.coordinate) && $0.horizontalAccuracy >= 0 }.map {
            SvcWalkPoint(t: ($0.timestamp.timeIntervalSince1970 * 1000).rounded(), lat: $0.coordinate.latitude, lng: $0.coordinate.longitude, acc: $0.horizontalAccuracy.rounded())
        }
        MainActor.assumeIsolated { fixes.forEach { take($0) } }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Denied: nothing will come. Anything else may recover on its own.
        let denied = (error as? CLError)?.code == .denied
        MainActor.assumeIsolated { if denied && appointmentId != nil { status = .unavailable } }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        MainActor.assumeIsolated {
            guard appointmentId != nil else { return }
            if status == .denied || status == .restricted {
                self.status = .unavailable
            } else if status == .authorizedWhenInUse || status == .authorizedAlways {
                manager.startUpdatingLocation()
                self.status = .recording
            }
        }
    }
}

// MARK: - A group walk's route

/// The route of the group walk this phone started: one for all its dogs (each report gets the part its dog was there
/// for). It outlives the page — whoever leads the walk goes from the roster to a dog's visit and back — and ends when
/// the last dog is home, or after six hours.
@MainActor
final class SvcGroupWalkRecorder: ObservableObject {
    static let shared = SvcGroupWalkRecorder()

    let tracker = SvcWalkTracker()
    /// Whether the business records routes and when a walk is late (nil: not read yet).
    @Published private(set) var settings: SvcHomeVisitSettings?
    private var clinicId: String?
    private var memberId: String?
    private weak var outbox: SvcOutbox?
    private var watch: Task<Void, Never>?
    private var foreground: NSObjectProtocol?

    static func key(_ sessionId: String) -> String { "g_\(sessionId)" }

    /// A session was read: what the business records, who this is, and whether this phone goes on recording it.
    func read(_ session: SvcSessionDetail, workspace: Workspace, userId: String?) async {
        guard let clinic = workspace.current?.clinicId else { return }
        if clinicId != clinic || settings == nil {
            if clinicId != clinic { settings = nil; memberId = nil }
            clinicId = clinic
            settings = try? await API.get("/provider-home-visits/settings")
            if settings?.walkRoutes == true { memberId = await svcLoadMembers(workspace).first { $0.isCurrentMember == true }?.id }
        }
        follow(session, outbox: SvcOutbox.store(clinicId: clinic, userId: userId))
    }

    /// Signed out: nothing goes on being recorded.
    func reset() {
        tracker.stop()
        unwatch()
        settings = nil
        clinicId = nil
        memberId = nil
        objectWillChange.send()
    }

    func isRecording(_ sessionId: String) -> Bool { tracker.appointmentId == Self.key(sessionId) }

    /// This phone started the walk: it records from here on (only whoever leads it, as the server takes no one else's).
    func started(_ session: SvcSessionDetail) {
        guard session.isWalk, settings?.walkRoutes == true, session.assignedMember == nil || session.assignedMember?.id == memberId else { return }
        SvcWalkTracking.mark(Self.key(session.id))
    }

    /// Whether this phone could take up the route: the person leads the walk that is out, and nothing records it here
    /// (it was handed over to them, or they started it on another phone).
    func canTakeUp(_ session: SvcSessionDetail) -> Bool {
        guard session.isWalk, session.active, session.withThem > 0, settings?.walkRoutes == true, let memberId else { return false }
        return !isRecording(session.id) && (session.assignedMember == nil || session.assignedMember?.id == memberId)
    }

    /// "Record the route on this phone": from here on.
    func takeUp(_ session: SvcSessionDetail) {
        guard canTakeUp(session), let outbox else { return }
        SvcWalkTracking.mark(Self.key(session.id))
        follow(session, outbox: outbox)
    }

    /// Called whenever the session is read: records while a dog is out, stops when the last one is home.
    private func follow(_ session: SvcSessionDetail, outbox: SvcOutbox) {
        let key = Self.key(session.id)
        self.outbox = outbox
        guard let age = SvcWalkTracking.age(key) else { return }
        // Another person on this phone, or the walk was given to someone else: it is no longer this phone's to record.
        guard session.assignedMember == nil || memberId == nil || session.assignedMember?.id == memberId else {
            if tracker.appointmentId == key { tracker.stop(); unwatch() }
            SvcWalkTracking.clear(key)
            return
        }
        if session.active, session.withThem > 0, age < SvcWalkTracking.maxAge {
            guard settings?.walkRoutes == true else { return }
            objectWillChange.send()
            tracker.follow(appointmentId: key, itemId: key, path: "/provider-sessions/\(session.id)/walk-route/points", outbox: outbox)
            keepWatch(session.id)
        } else if session.doneCount > 0 || !session.active || age > 120 {
            if tracker.appointmentId == key { tracker.stop(); unwatch() }
            SvcWalkTracking.clear(key)
            objectWillChange.send()
        }
    }

    /// Whatever page is open, the walk is read again every two minutes and on coming back to the app:
    /// someone else may have finished it, or taken it over.
    private func keepWatch(_ sessionId: String) {
        guard watch == nil else { return }
        watch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(120))
                guard !Task.isCancelled else { return }
                await self?.check(sessionId)
            }
        }
        foreground = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in await self?.check(sessionId) }
        }
    }

    private func unwatch() {
        watch?.cancel()
        watch = nil
        if let foreground { NotificationCenter.default.removeObserver(foreground) }
        foreground = nil
    }

    private func check(_ sessionId: String) async {
        guard isRecording(sessionId) else { unwatch(); return }
        guard let outbox else { return }
        do {
            let session: SvcSessionDetail = try await API.get("/provider-sessions/\(sessionId)")
            follow(outbox.apply(session), outbox: outbox)
        } catch let error as APIError where [401, 403, 404].contains(error.status) {
            // Given to someone else and no longer theirs to see, or gone: this phone has nothing more to record.
            tracker.stop()
            unwatch()
            SvcWalkTracking.clear(Self.key(sessionId))
            objectWillChange.send()
        } catch {}
    }

    /// Before a dog is taken home: what was walked until now is with the server first.
    func flush(_ sessionId: String) async {
        guard isRecording(sessionId) else { return }
        // With no signal there is nothing to wait for: they go when it is back, and still count.
        guard SvcConnectivity.shared.online else { tracker.handOverNow(); return }
        await tracker.flushNow(timeout: 5)
    }
}

/// What the phone is recording of the walk right now — said plainly, gaps included (web `RouteRecording`).
struct SvcRouteRecording: View {
    @ObservedObject var tracker: SvcWalkTracker

    var body: some View {
        switch tracker.status {
        case .off:
            EmptyView()
        case .unavailable:
            HStack(alignment: .top, spacing: 8) {
                Glyph("footprints", size: 16).padding(.top, 1)
                Text(L("The route couldn’t be recorded on this phone."))
            }
            .font(Theme.text(14, weight: .semibold)).foregroundStyle(Theme.inkSoft)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous))
        case .recording, .paused:
            let paused = tracker.status == .paused
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Glyph(paused ? "circle-pause" : "radio", size: 16).foregroundStyle(paused ? Theme.inkStrong : Theme.blue)
                    Text(paused ? L("Paused — the app was in the background") : LP(tracker.points, "Recording route · 1 point", "Recording route · %d points"))
                }
                .font(Theme.text(14, weight: .heavy)).foregroundStyle(Theme.inkStrong)
                Text(L("Keep the app open and the screen on during the walk.")).font(Theme.text(12, weight: .semibold)).foregroundStyle(Theme.inkSoft)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous).strokeBorder(Theme.borderSoft, lineWidth: Theme.borderWidth))
        }
    }
}

// MARK: - A walk's route as the family sees it

