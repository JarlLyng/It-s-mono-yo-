//
//  TelemetryTests.swift
//  It's mono, yo!
//
//  The anonymous recipe for Sentry (#114): nothing that identifies an install, names a file
//  or carries the account name may leave the Mac. The shared recipe is tested in
//  iamjarl-diagnostics; these check what this app adds on top, and that the package's part
//  still runs through it.
//

import XCTest
import IAMJARLDiagnostics
// SPI only for SentryMetric's initializer, to build a metric the way the SDK does.
@_spi(Private) import Sentry
@testable import It_s_mono__yo_

final class TelemetryTests: XCTestCase {

    private let options = Telemetry.makeOptions(dsn: "https://key@example.invalid/1")
    private let appPath = "/Users/someone/Downloads/It's mono, yo!.app/Contents/MacOS/It's mono, yo!"
    private let redactedAppPath = "/Users/<user>/Downloads/It's mono, yo!.app/Contents/MacOS/It's mono, yo!"

    func testEventsCarryOnlyTheSharedUserAndNoDeviceIDs() throws {
        let event = Event()
        event.user = User(userId: "4F1C2A9E-installation-id")
        event.context = [
            "app": ["device_app_hash": "a1b2c3", "app_version": "1.4.6"],
            "device": ["id": "device-id", "model": "Mac14,2"],
        ]

        let out = try XCTUnwrap(options.beforeSend?(event))

        XCTAssertEqual(out.user?.userId, "anonymous")
        XCTAssertNil(out.context?["app"]?["device_app_hash"])
        XCTAssertNil(out.context?["device"]?["id"])
        // Coarse facts stay.
        XCTAssertEqual(out.context?["app"]?["app_version"] as? String, "1.4.6")
        XCTAssertEqual(out.context?["device"]?["model"] as? String, "Mac14,2")
    }

    func testTheAccountNameIsRedactedAndTheRestOfThePathKept() {
        XCTAssertEqual(Telemetry.redactAccountName(appPath), redactedAppPath)
        XCTAssertEqual(Telemetry.redactAccountName("Couldn't open “/Users/someone/Samples/Kick 01.wav”."),
                       "Couldn't open “/Users/<user>/Samples/Kick 01.wav”.")
        // Paths outside a home folder are left alone.
        let system = "/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit"
        XCTAssertEqual(Telemetry.redactAccountName(system), system)
        XCTAssertEqual(Telemetry.redactAccountName("/Applications/It's mono, yo!.app"), "/Applications/It's mono, yo!.app")
    }

    func testEveryPathInAnEventLosesTheAccountName() throws {
        let threadFrame = Frame()
        threadFrame.package = appPath
        let thread = SentryThread(threadId: 1)
        thread.stacktrace = SentryStacktrace(frames: [threadFrame], registers: [:])

        let exceptionFrame = Frame()
        exceptionFrame.package = appPath
        let exception = Exception(value: "Couldn't write /Users/someone/Mono/Kick 01.wav", type: "NSCocoaErrorDomain")
        exception.stacktrace = SentryStacktrace(frames: [exceptionFrame], registers: [:])

        let image = DebugMeta()
        image.codeFile = appPath
        let crumb = Breadcrumb(level: .info, category: "app")
        crumb.message = "Launched from /Users/someone/Applications"

        let event = Event()
        event.threads = [thread]
        event.exceptions = [exception]
        event.debugMeta = [image]
        event.message = SentryMessage(formatted: "Failed at /Users/someone/Samples")
        event.breadcrumbs = [crumb]

        let out = try XCTUnwrap(options.beforeSend?(event))

        XCTAssertEqual(out.threads?.first?.stacktrace?.frames.first?.package, redactedAppPath)
        XCTAssertEqual(out.exceptions?.first?.stacktrace?.frames.first?.package, redactedAppPath)
        XCTAssertEqual(out.exceptions?.first?.value, "Couldn't write /Users/<user>/Mono/Kick 01.wav")
        XCTAssertEqual(out.debugMeta?.first?.codeFile, redactedAppPath)
        XCTAssertEqual(out.message?.formatted, "Failed at /Users/<user>/Samples")
        XCTAssertEqual(out.breadcrumbs?.first?.message, "Launched from /Users/<user>/Applications")
    }

    func testACapturedErrorsUserInfoLosesTheAccountName() throws {
        let exception = Exception(value: "Code: 4", type: "NSCocoaErrorDomain")
        let mechanism = Mechanism(type: "NSError")
        mechanism.desc = "Couldn't open /Users/someone/Samples/Kick 01.wav"
        mechanism.data = ["NSLocalizedDescription": "Couldn't open /Users/someone/Samples/Kick 01.wav"]
        exception.mechanism = mechanism
        let event = Event()
        event.exceptions = [exception]
        event.context = ["user info": ["NSLocalizedDescription": "Couldn't open /Users/someone/Samples/Kick 01.wav",
                                       "nested": ["paths": ["/Users/someone/a", "/Users/someone/b"]]]]
        event.extra = ["file": "/Users/someone/Samples"]

        let out = try XCTUnwrap(options.beforeSend?(event))

        let redacted = "Couldn't open /Users/<user>/Samples/Kick 01.wav"
        XCTAssertEqual(out.exceptions?.first?.mechanism?.desc, redacted)
        XCTAssertEqual(out.exceptions?.first?.mechanism?.data?["NSLocalizedDescription"] as? String, redacted)
        let userInfo = try XCTUnwrap(out.context?["user info"])
        XCTAssertEqual(userInfo["NSLocalizedDescription"] as? String, redacted)
        XCTAssertEqual((userInfo["nested"] as? [String: Any])?["paths"] as? [String], ["/Users/<user>/a", "/Users/<user>/b"])
        XCTAssertEqual(out.extra?["file"] as? String, "/Users/<user>/Samples")
    }

    func testMetricsKeepOnlyTheAllowedAttributes() throws {
        let metric = SentryMetric(
            timestamp: Date(),
            traceId: SentryId(),
            name: "conversion.finished",
            value: .counter(1),
            unit: nil,
            attributes: [
                "format": .string("wav"),
                "user.id": .string("4F1C2A9E-installation-id"),
                "file.name": .string("Kick 01.wav"),
                "os.version": .string("26.1"),
            ]
        )
        let out = try XCTUnwrap(options.beforeSendMetric?(metric))

        XCTAssertEqual(Set(out.attributes.keys), ["format", "os.version"])
    }

    func testTheCountIsConversionFinishedWithAFixedFormat() {
        XCTAssertEqual(AppCount.conversionFinished(format: .wav).name, "conversion.finished")
        XCTAssertEqual(AppCount.conversionFinished(format: .wav).attributes, ["format": "wav"])
        XCTAssertEqual(AppCount.conversionFinished(format: .aiff).attributes, ["format": "aiff"])
        XCTAssertEqual(AppCount.attributeKeys, ["format"])
    }

    func testBreadcrumbsLoseTheirDataAndAnyPath() throws {
        let crumb = Breadcrumb(level: .info, category: "file")
        crumb.message = "Opened /Users/someone/Samples/Kick 01.wav"
        crumb.data = ["path": "/Users/someone/Samples/Kick 01.wav"]

        let out = try XCTUnwrap(options.beforeBreadcrumb?(crumb))

        XCTAssertNil(out.data)
        XCTAssertNil(out.message)
        XCTAssertEqual(out.category, "file")

        let plain = Breadcrumb(level: .info, category: "app.lifecycle")
        plain.message = "Window closed"
        XCTAssertEqual(options.beforeBreadcrumb?(plain)?.message, "Window closed")
    }

    func testProductionOnlyForAnAppStoreSignature() {
        XCTAssertEqual(Telemetry.environment(isDebugBuild: true, isTestFlight: false, isAppStore: true), "development")
        XCTAssertEqual(Telemetry.environment(isDebugBuild: false, isTestFlight: true, isAppStore: false), "testflight")
        XCTAssertEqual(Telemetry.environment(isDebugBuild: false, isTestFlight: false, isAppStore: true), "production")
        XCTAssertEqual(Telemetry.environment(isDebugBuild: false, isTestFlight: false, isAppStore: false), "development")
    }

    func testReleaseBuildsSendNothingThatWatches() {
        let release = Diagnostics<AppCount>(DiagnosticsOptions(preferenceKey: "test", isDebugBuild: false))
            .makeSentryOptions(dsn: "https://key@example.invalid/1")
        XCTAssertFalse(release.sendDefaultPii)
        XCTAssertEqual(release.tracesSampleRate?.doubleValue ?? 0, 0)
        XCTAssertEqual(options.dsn, "https://key@example.invalid/1")
    }
}
