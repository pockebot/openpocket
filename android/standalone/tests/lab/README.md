# Android offline transport test

This fixture has **no INTERNET permission**. It compiles the unmodified production `ModelClient`, `ModelConfig`, `ApprovalGate`, `Suggestion` and command/screen validators. An explicit `TransportActivity` runs in its own `:transport` process, separate from the foreground UI fixture and from the application being shipped.

Use the pre-installed Android build tools from the repository root:

```sh
bash android/standalone/build.sh --fixture
```

On an authorized, disposable Android 14 AVD with this self-built TestLab already installed, verify its serial and name. No accessibility permission or production application is required. For example, with OP_Test_34 on emulator-5584:

```sh
adb -s emulator-5584 emu avd name
adb -s emulator-5584 shell am start -W -n ai.openpocket.standalone.lab/.TransportActivity
```

The activity should display **10 / 10 groups passed**. A fresh process can be used to repeat the run; the process-local URL handler can only be installed once, so relaunching within the same process displays its cached report. The test activity ignores Intent data. It refuses to run with network permission, makes no changes to system trust or device settings, and never falls back to a network transport. It opens only the exact synthetic HTTPS URL defined in the test, using an in-memory HttpsURLConnection.

The test verifies the real request method builds UTF-8 JSON, uses the correct authorization header, excludes sensitive labels and existing editor contents, disables redirects and caching, sets timeouts, rejects error responses, handles cancellation and expiry, enforces response limits, and decodes only permitted single actions. Timeout exceptions are injected; expiry at output stream acquisition is tested against the actual Android monotonic clock. The test does not prove live networking, TLS behavior, provider acceptance, user approval UI, or OS network-stack behavior.

TestLab and its synthetic transport **are not packaged in OpenPocket.apk**. Do not distribute the fixture as part of the end-user installation.
