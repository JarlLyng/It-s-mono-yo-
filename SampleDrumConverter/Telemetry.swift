//
//  Telemetry.swift
//  It's mono, yo!
//
//  Anonymous crash reports, hang and MetricKit diagnostics, crash-free sessions and one
//  feature count, sent to Sentry (#114). The shared recipe is the package iamjarl-diagnostics:
//  the shared user `anonymous`, no device IDs, the pinned INSTALLATION file, counts limited to
//  the keys declared here, and nothing that watches. What is sent, and how to check it, is in
//  TELEMETRY.md.
//
//  Two things the package doesn't do yet on a Mac, and the portfolio's standard asks for, are
//  added here on top of its options:
//  - the home folder carries the account name, so `/Users/<name>` becomes `/Users/<user>` in
//    stack frames, image paths, exception values, messages and breadcrumbs;
//  - breadcrumbs carry no data and no paths.
//  The environment is the app's own as well: on a Mac a TestFlight receipt looks like any
//  other, so the signing certificate tells TestFlight from the App Store (as TonVault does).
//

import Foundation
import IAMJARLDiagnostics
import Security
// The SDK's static `metrics` isn't marked concurrency-safe; it is thread-safe.
@preconcurrency import Sentry

/// The app's one count: a batch that finished with at least one file converted, and the
/// output format. Fixed values only.
enum AppCount: DiagnosticsCount {
    case conversionFinished(format: OutputFileType)

    static let attributeKeys: Set<String> = ["format"]

    var name: String {
        switch self {
        case .conversionFinished: "conversion.finished"
        }
    }

    var attributes: [String: String] {
        switch self {
        case .conversionFinished(let format): ["format": Telemetry.formatAttribute(format)]
        }
    }
}

enum Telemetry {

    static let diagnostics = Diagnostics<AppCount>(DiagnosticsOptions(
        preferenceKey: "diagnosticsEnabled",
        isDebugBuild: isDebugBuild,
        environment: environment
    ))

    static var isDebugBuild: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }

    // MARK: - Starting

    /// Called once at launch. Starts Sentry only when the build has a DSN in its Info.plist,
    /// diagnostics aren't turned off, and this isn't a test run.
    @MainActor
    static func start(bundle: Bundle = .main) {
        guard diagnostics.isEnabled(), !SentrySDK.isEnabled, !DiagnosticsRecipe.isRunningTests else { return }
        guard let dsn = DiagnosticsRecipe.dsn(in: bundle) else {
            #if DEBUG
            print("[Sentry] No DSN, so nothing is sent: put it in Config/Secrets.xcconfig (gitignored). See TELEMETRY.md.")
            #endif
            return
        }
        let options = makeOptions(dsn: dsn)
        DiagnosticsRecipe.pinInstallationID(cacheDirectoryPath: options.cacheDirectoryPath)
        SentrySDK.start(options: options)
        #if DEBUG
        SentrySDK.capture(message: "It's mono, yo! – Sentry test (Debug build)")
        #endif
    }

    /// The package's options, with the Mac's additions. Separate from `start` so the tests can
    /// check what a build would send without starting the SDK.
    static func makeOptions(dsn: String) -> Options {
        let options = diagnostics.makeSentryOptions(dsn: dsn)
        let shared = options.beforeSend
        options.beforeSend = { event in
            guard let event = shared?(event) else { return nil }
            return redactHomeFolder(event)
        }
        options.beforeBreadcrumb = { scrub($0) }
        return options
    }

    // MARK: - Counts

    static func conversionFinished(format: OutputFileType) {
        diagnostics.count(.conversionFinished(format: format))
    }

    static func formatAttribute(_ format: OutputFileType) -> String {
        switch format {
        case .wav: "wav"
        case .aiff: "aiff"
        }
    }

    // MARK: - The account name

    /// Every place an event can carry a path: stack frames, debug images, exception values and
    /// mechanisms, the message, breadcrumbs, contexts and extras. A captured NSError puts its
    /// userInfo in `contexts["user info"]` and in the mechanism's data and description, and that
    /// text can hold a path (found in the envelope test, 2026-12-30). The rest of each path
    /// stays, so the app's own frames are still recognised.
    @discardableResult
    static func redactHomeFolder(_ event: Event) -> Event {
        let stacktraces = (event.threads ?? []).map(\.stacktrace)
            + (event.exceptions ?? []).map(\.stacktrace)
            + [event.stacktrace]
        for frame in stacktraces.compactMap({ $0 }).flatMap(\.frames) {
            frame.package = frame.package.map(redactAccountName)
        }
        for image in event.debugMeta ?? [] {
            image.codeFile = image.codeFile.map(redactAccountName)
        }
        for exception in event.exceptions ?? [] {
            exception.value = exception.value.map(redactAccountName)
            if let mechanism = exception.mechanism {
                mechanism.desc = mechanism.desc.map(redactAccountName)
                mechanism.data = mechanism.data.map(redactStrings)
            }
        }
        event.context = event.context?.mapValues(redactStrings)
        event.extra = event.extra.map(redactStrings)
        if let message = event.message {
            event.message = SentryMessage(formatted: redactAccountName(message.formatted))
        }
        for crumb in event.breadcrumbs ?? [] {
            crumb.message = crumb.message.map(redactAccountName)
        }
        return event
    }

    /// Every string in a dictionary, at any depth.
    static func redactStrings(_ dictionary: [String: Any]) -> [String: Any] {
        dictionary.mapValues(redactValue)
    }

    private static func redactValue(_ value: Any) -> Any {
        switch value {
        case let text as String: redactAccountName(text)
        case let dictionary as [String: Any]: redactStrings(dictionary)
        case let array as [Any]: array.map(redactValue)
        default: value
        }
    }

    /// `/Users/<name>` becomes `/Users/<user>`, wherever it appears in the text.
    static func redactAccountName(_ text: String) -> String {
        text.replacingOccurrences(of: #"/Users/[^/\s"']+"#, with: "/Users/<user>", options: .regularExpression)
    }

    // MARK: - Breadcrumbs

    /// Breadcrumbs ride on every report, so they say what the app was doing, never with which
    /// file: no data, and no message that holds a path.
    static func scrub(_ breadcrumb: Breadcrumb) -> Breadcrumb {
        breadcrumb.data = nil
        if let message = breadcrumb.message, message.contains("/") || message.contains("file:") {
            breadcrumb.message = nil
        }
        return breadcrumb
    }

    // MARK: - The environment

    /// `production` only for a build the Mac App Store signed. Apple signs TestFlight and App
    /// Store builds with certificates that carry different marker extensions, and the running
    /// app's signature has already been checked by the system, so asking costs next to nothing.
    static let environment: String = environment(
        isDebugBuild: isDebugBuild,
        isTestFlight: signatureSatisfies("anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.25.1]"),
        isAppStore: signatureSatisfies("anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.9]")
    )

    static func environment(isDebugBuild: Bool, isTestFlight: Bool, isAppStore: Bool) -> String {
        if isDebugBuild { return "development" }
        if isTestFlight { return "testflight" }
        if isAppStore { return "production" }
        return "development"
    }

    private static func signatureSatisfies(_ text: String) -> Bool {
        var code: SecCode?
        var requirement: SecRequirement?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess, let requirement
        else { return false }
        return SecCodeCheckValidity(code, [], requirement) == errSecSuccess
    }
}
