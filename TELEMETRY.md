# Telemetry

It's mono, yo! sends anonymous crash reports, diagnostics and one feature count to
[Sentry](https://sentry.io), stored in Sentry's EU region (#114). Nothing else leaves the Mac:
audio files are converted on the Mac and never uploaded.

The setup is IAMJARL's shared package
[`iamjarl-diagnostics`](https://github.com/JarlLyng/iamjarl-diagnostics) (1.0.0, exact), on
sentry-cocoa 9.34.0. What this app adds on top is in
[`SampleDrumConverter/Telemetry.swift`](SampleDrumConverter/Telemetry.swift).

## What is sent

| Kind | When | Details |
|---|---|---|
| Crash report | the app crashes | where in the app's code it happened, the thread stacks, the app and macOS versions, the Mac model |
| App hang | the main thread is blocked | the same |
| MetricKit diagnostics | macOS delivers them | hangs, CPU and disk-write exceptions |
| Session | each launch | started, ended or crashed, for the crash-free rate |
| `conversion.finished` | a batch finishes with at least one file converted | one attribute, `format`: `wav` or `aiff` |

Every report carries the SDK version, the release, the environment, the macOS version and the Mac
model. Sentry adds some facts about the Mac by itself: the language, region and time zone, the
memory in use and free, the processor count, the heat state, Low Power Mode, and the kind of
network connection. None of it says who you are.

Sentry also gives each launch and each report a random ID of its own (a session's `sid`, a
`trace_id`). They are new every time the app starts and tie nothing to your Mac or to you. So the
privacy text says that nothing identifies you or your Mac, never that there is no ID at all.

## The five rules

Anonymous is a recipe, not Sentry's default. Out of the box, sentry-cocoa sends a random installation
ID as the user, as every session's `did` and on every metric, plus a hash of the vendor ID. With the
package and this app's additions:

1. **No identifier that points to the install, the Mac or the person.**
   - The user is `anonymous` on every install, set before any event or metric.
   - `beforeSend` drops `contexts.app.device_app_hash` and `contexts.device.id`.
   - `beforeSendMetric` keeps only the SDK's coarse facts and `format`, so `user.id` never leaves.
   - Sessions take their `did` from the SDK's `INSTALLATION` file, which is pinned to `anonymous`
     before the SDK starts.
   - **The account name** (this app's addition, since the package doesn't do it on a Mac yet):
     `/Users/<name>` becomes `/Users/<user>`, and the rest of the path stays. That covers stack
     frames, image paths, exception values and mechanisms, the message, breadcrumbs, contexts and
     extras. A captured NSError puts its `userInfo` in `contexts["user info"]` and in the mechanism,
     which the 2026-12-30 envelope test found.
   - `sendDefaultPii` is off, and the SDK sends `infer_ip: never`. The Sentry organisation also
     stores no IP addresses and scrubs these fields server-side as a safety net.
2. **Stores nothing to measure.** No analytics ID and no "first seen" date. The pinned
   `INSTALLATION` file holds only the word `anonymous`.
3. **Sends only counts and coarse facts.** No file names, paths or audio. Breadcrumbs lose their
   data, and any message with a path (this app's addition). Performance tracing is off in Release
   builds.
4. **Watches nothing.** No screenshots, view hierarchy, session replay or profiling.
5. **Says it plainly.** The [privacy policy](https://itsmonoyo.iamjarl.com/privacy.html),
   `PrivacyInfo.xcprivacy` and the App Store label say the same as this file: Crash Data,
   Performance Data and Other Diagnostic Data for App Functionality, and Product Interaction for
   Analytics, none of it linked to the user or used for tracking. On the label that reads: Data Not
   Linked to You, Diagnostics (Crash Data, Performance Data, Other Diagnostic Data) and Usage Data
   (Product Interaction).

## Environments

`production` only for a build the Mac App Store signed. On a Mac a TestFlight receipt looks like any
other, so the app reads its signing certificate instead, as TonVault does: TestFlight builds report
as `testflight`, Debug builds and anything signed locally as `development`.

## For maintainers

- **The DSN** is not in git. It reaches the app as the Info.plist key `SENTRY_DSN`, from the build
  setting in `Config/App.xcconfig`, which includes the gitignored `Config/Secrets.xcconfig`.
  - **Xcode Cloud:** `ci_scripts/ci_post_clone.sh` writes that file from the workflow's `SENTRY_DSN`
    secret.
  - **Locally:** write it by hand. An xcconfig reads `//` as a comment, so write
    `SENTRY_DSN = https:/$()/<key>@<host>/<project>`.
  - **Never in the scheme:** it is shared (`xcshareddata`), so its environment variables are
    committed, which is how a DSN leaked in echolume#10.
  - Without a DSN the app sends nothing.
- **An archive without a DSN fails.** `ci_scripts/ci_post_xcodebuild.sh` runs the package's
  `check-dsn.sh` on every archive. It never prints the DSN.
- **dSYMs:** the same script then uploads them with sentry-cli, pinned and checked by SHA-256. It
  needs the `SENTRY_AUTH_TOKEN` secret, and only warns without it.
- **The switch:** the package reads the UserDefaults key `diagnosticsEnabled`, and unset means on.
  The app has no setting for it yet.
- **After every upgrade of iamjarl-diagnostics or sentry-cocoa,** repeat the envelope test:
  1. Run a small server on `127.0.0.1` that saves each POST body, gunzipped.
  2. Build Release with `SENTRY_DSN=http://test@127.0.0.1:<port>/1`, from a folder under `/Users`.
  3. Send a message, an NSError with a home path in its description, a breadcrumb with a path and a
     count, then quit the app.
  4. Read every envelope. The account name must not appear anywhere. `user` and every session's
     `did` must be `anonymous`. There must be no `device_app_hash` and no device `id`. A count may
     carry only the SDK's facts and `format`.
- **A new count** needs a reason in an issue, a fixed set of values, and its key in
  `AppCount.attributeKeys`. Never a value from the user's files.
