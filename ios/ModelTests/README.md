# iOS model approval integration test

From the repo root on a Mac with Node, Xcode 26.6, an installed iOS 26.5
simulator runtime and at least 40 GiB free:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer node ios/ModelTests/run.mjs
```

The runner compiles eight production Swift files and a simulator-only SwiftUI
test app. It creates its own disposable iPhone 17 Pro, installs only the
ad-hoc-signed test app (`ai.openpocket.qa.model`), and checks a fresh UUID-named
JSON report. The report goes to stdout; progress goes to stderr. A nonzero
exit indicates failure. The runner removes its own simulator and temporary
build directory on normal completion or a test failure. It does not target
an already existing simulator or a physical phone.

The production planner builds the POST and validates the response. Only the
test binary shadows the URL session configuration to intercept every request
with an in-process `URLProtocol`. Hosts end in `.invalid`, the token is
synthetic, and the fixtures verify both the outgoing prompt and the absence
of private workspace data. No provider account or network service is used.

This is a session integration test, not a model quality test or a UI tap
test. It drives the actual `TaskSession` approval, stop and background
callbacks in a foreground app. It reads the workspace back from disk before
and after writes. Stopping blocks pending changes and invalidates approvals;
it does not roll back an already approved, saved record. A second suite,
`OpenPocketUITests`, covers interactions in the regular app.
