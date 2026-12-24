import ChalkCore
import Foundation
import Testing
@testable import Chalk

@MainActor @Suite struct RestTimerTests {
    let defaults = UserDefaults(suiteName: "chalk.tests.\(UUID())")!
    let alerts = RecordingAlerts()

    @Test func survivesRelaunch() {
        RestTimer(defaults: defaults).start(seconds: 90)
        let relaunched = RestTimer(defaults: defaults)
        #expect(relaunched.isRunning())
        #expect(relaunched.duration == 90)
    }

    @Test func removingMoreThanIsLeftStopsIt() {
        let timer = RestTimer(defaults: defaults)
        timer.start(seconds: 20)
        timer.adjust(by: 30)
        #expect(timer.duration == 50)
        timer.adjust(by: -60)
        #expect(!timer.isRunning())
        #expect(timer.endDate == nil)
    }

    @Test func alertFollowsEveryChange() throws {
        let timer = RestTimer(defaults: defaults, alerts: alerts)
        timer.start(seconds: 60)
        let first = try #require(timer.endDate)
        #expect(alerts.scheduled == first)
        timer.adjust(by: 15)
        #expect(alerts.scheduled == first.addingTimeInterval(15))
        timer.stop()
        #expect(alerts.scheduled == nil)
    }

    @Test func addingTimeRestartsAFinishedTimer() {
        let timer = RestTimer(defaults: defaults, alerts: alerts)
        timer.addTime(30)
        #expect(timer.duration == 30)
        timer.addTime(30)
        #expect(timer.duration == 60)
    }

    @Test func adjustingKeepsTheStartOfTheInterval() throws {
        let timer = RestTimer(defaults: defaults)
        timer.start(seconds: 60)
        let start = try #require(timer.interval?.lowerBound)
        timer.adjust(by: 15)
        let moved = try #require(timer.interval?.lowerBound)
        #expect(abs(moved.timeIntervalSince(start)) < 0.001)
    }

    @Test(.timeLimit(.minutes(1))) func runningOutClearsItAndKeepsTheNotification() async {
        let timer = RestTimer(defaults: defaults, alerts: alerts)
        timer.start(seconds: 0.05)
        await withCheckedContinuation { continuation in
            timer.onChange { continuation.resume() }
        }
        #expect(timer.endDate == nil && timer.interval == nil)
        #expect(alerts.ended == 1 && alerts.cancelled == 0)
        #expect(!RestTimer(defaults: defaults).isRunning())
    }

    @Test func newSoundPlaysAndReachesARunningRest() {
        let timer = RestTimer(defaults: defaults, alerts: alerts)
        timer.soundDidChange()
        #expect(alerts.played == 1 && alerts.scheduled == nil)
        timer.start(seconds: 60)
        alerts.scheduled = nil
        timer.soundDidChange()
        #expect(alerts.played == 2 && alerts.scheduled == timer.endDate)
    }

    @Test(arguments: RestSound.allCases) func soundIsInTheBundle(_ sound: RestSound) {
        #expect(Bundle.main.url(forResource: sound.fileName, withExtension: nil) != nil)
    }

    @Test func notificationActions() {
        #expect(RestNotifications.Action(identifier: "rest.add") == .add(30))
        #expect(RestNotifications.Action(identifier: "rest.stop") == .stop)
        #expect(RestNotifications.Action(identifier: "com.apple.UNNotificationDefaultActionIdentifier") == nil)
    }
}

final class RecordingAlerts: RestAlerts {
    var scheduled: Date?
    var cancelled = 0
    var ended = 0
    var played = 0

    func schedule(at end: Date) { scheduled = end }
    func cancel() { scheduled = nil; cancelled += 1 }
    func restDidEnd(at end: Date) { ended += 1 }
    func finishScheduling() async {}
    func playSound() { played += 1 }
}
