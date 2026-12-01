// GENERATED FILE. Do not edit by hand: run `task skill:bundle` after editing lib/skill/*.md.

/// Embedded copies of `lib/skill/*.md` for standalone AOT builds (`dart install` / `dart compile exe`)
/// where package source files are not present on disk.
const Map<String, String> bundledSkillFiles = <String, String>{
  'DATA.md': r'''
## fdb skill: data

App state and data commands — SharedPreferences, clean, VM extensions, and runtime permissions.

## Contents
- Best practices
- SharedPreferences
- Clean app data
- VM service extensions
- Grant, revoke, or reset runtime permissions

## Best practices

- Run `fdb shared-prefs get-all` before asserting app state in a test — know what's there before you check it.
- Seed feature flags and onboarding state with `fdb shared-prefs set` before launching a scenario, not after. This avoids race conditions where the app reads prefs before you write them.
- Run `fdb clean` + `fdb shared-prefs clear` together for a fully hermetic test scenario (clears both file storage and KV storage).
- Pre-grant permissions with `fdb grant-permission` before launching the app. A grant is more reliable than tapping the OS dialog, and nothing appears to tap. When a dialog does appear, `fdb native-tap` taps it on Android and the iOS simulator, by label (`--text Allow`) or by coordinates; see `fdb skill interact` and `fdb skill simulator`.
- Use `fdb ext list` on an unfamiliar app to discover debug hooks the team has registered — you may find shortcuts for clearing caches, resetting auth state, or overriding platform behaviour.

## SharedPreferences

Requires `fdb_helper` in the app.

```bash
fdb shared-prefs get <key>                          # read one key
fdb shared-prefs get-all                            # dump all keys+values as JSON
fdb shared-prefs set <key> <value>                  # write string (default)
fdb shared-prefs set <key> <value> --type bool      # write bool
fdb shared-prefs set <key> <value> --type int       # write int
fdb shared-prefs set <key> <value> --type double    # write double
fdb shared-prefs remove <key>                       # delete one key
fdb shared-prefs clear                              # delete all keys
```

Output tokens: `PREF_VALUE=<v>`, `PREF_NOT_FOUND`, `PREF_ALL=<json>`, `PREF_ENTRY=<key>=<value>`, `PREF_SET=<key>`, `PREF_REMOVED=<key>`, `PREF_CLEARED`

Common patterns:
```bash
# Inspect before asserting
fdb shared-prefs get-all

# Seed feature flag
fdb shared-prefs set new_checkout_flow true --type bool

# Skip onboarding
fdb shared-prefs set onboarding_complete true --type bool

# Reset to first-run state
fdb shared-prefs clear
```

## Clean app data

Requires `fdb_helper` in the app.

```bash
fdb clean
```

Deletes all files inside the app's temporary directory (cache) and application support/documents directories. The app keeps running — no restart needed.

Output: `CLEANED`, `DIRS=<comma-separated paths>`, `DELETED_ENTRIES=<count>`

Use `fdb clean` to reset file-based state (downloaded assets, cached responses, SQLite databases) before a test that requires a clean slate. Combine with `fdb shared-prefs clear` to reset everything:

```bash
fdb clean
fdb shared-prefs clear
# now re-run the scenario from a first-run state
```

## VM service extensions

```bash
fdb ext list                                           # list all registered ext.* extensions
fdb ext call ext.flutter.imageCache.size               # invoke and print JSON result
fdb ext call ext.flutter.platformOverride --arg value=iOS  # pass parameters
fdb ext call ext.myapp.clearAuthCache                  # invoke app-specific extension
```

Output of `fdb ext list`:
```
EXT_LIST_COUNT=<n>
ext.dart.io.getOpenFiles
ext.flutter.debugPaint
ext.flutter.imageCache.clear
ext.flutter.imageCache.size
ext.myapp.clearAuthCache
...
```
(or `EXT_LIST_EMPTY` when no extensions are registered)

Output of `fdb ext call`: pretty-printed JSON returned by the extension.

Does not require `fdb_helper`. Works on any platform the VM service supports (macOS, iOS, Android).

Run `fdb ext list` first to discover what debug hooks are available — many teams register app-specific extensions for clearing auth caches, resetting navigation state, or overriding platform config.

## Grant, revoke, or reset runtime permissions

```bash
# Grant a permission (iOS simulator or Android)
fdb grant-permission camera
# stdout: PERMISSION_GRANTED=camera

# Revoke a permission
fdb grant-permission camera --revoke
# stdout: PERMISSION_REVOKED=camera

# Reset a single permission (re-prompts on next access)
fdb grant-permission camera --reset
# stdout: PERMISSION_RESET=camera

# Reset ALL permissions for the app
fdb grant-permission --reset-all
# stdout: PERMISSION_RESET_ALL=true

# Override bundle ID / package name
fdb grant-permission --bundle com.example.app camera

# Pre-grant before launch on a specific iOS simulator
fdb grant-permission camera --bundle com.example.app --device <simulator_udid>
```

On the iOS simulator the target is `--device`, then the session's device, then the only booted iOS simulator. With several booted and neither of the first two, the command fails and lists them.

Supported permission tokens: `camera`, `microphone`, `location`, `location-always`, `contacts`, `contacts-read`, `photos`, `photos-add`, `calendar`, `reminders`, `motion`, `media-library`, `siri` (iOS), `notifications` (Android), `screen-capture` (macOS).

**Platform support:**
- iOS simulator: full grant / revoke / reset support. Pass `--bundle` + `--device` to pre-grant before the app is running. `notifications` is not supported (`xcrun simctl privacy` has no such service): it fails with `ERROR: 'notifications' on ios-simulator requires an external tool`. `photos` / `photos-add` grants print a `WARNING:` that the app may still prompt.
- Android: full grant / revoke / reset support.
- Physical iOS: not supported.
- macOS: `--reset` only; grant/revoke emit `WARNING:` and exit 1.

A successful iOS simulator grant emits `WARNING: Permission change may have terminated the app. Run \`fdb reload\` or \`fdb launch\` to restart.` on stderr — this is expected.

**Pre-grant pattern for automated tests:**
```bash
# Grant all needed permissions before launching
fdb grant-permission camera --bundle com.example.app --device <simulator_udid>
fdb grant-permission microphone --bundle com.example.app --device <simulator_udid>
fdb launch --device <simulator_udid> --project .
# No permission dialogs will appear during the test
```
''',
  'DIAGNOSTICS.md': r'''
## fdb skill: diagnostics

Logging, crash records, and debugging tools — app logs, native system logs, crash reports, websocat fallback, and debugging best practices.

## Contents
- Best practices: instrumentation
- App logs
- Native system logs (Android logcat / iOS syslog / macOS log)
- OS-level crash and OOM records
- Webview debugging
- Fallback: raw websocat

## Best practices: instrumentation

**Use `debugPrint`, not `log()` from `dart:developer`:**
- `debugPrint(...)` goes to stdout → captured in `.fdb/logs.txt` → visible via `fdb logs`
- `dart:developer` `log()` goes to the Dart DevTools protocol only — invisible to `fdb logs`

```dart
// GOOD — appears in fdb logs
debugPrint('[Auth-DEBUG] token refreshed, expires=${token.expiry}');

// BAD — invisible to fdb logs
developer.log('token refreshed', name: 'Auth');
```

**Use consistent tag prefixes so you can filter precisely:**
```dart
debugPrint('[Checkout-DEBUG] cart total=$total items=${cart.length}');
debugPrint('[Checkout-DEBUG] payment result=$result');
```
Then: `fdb logs --tag "Checkout-DEBUG" --last 50`

**Log at boundaries, not inside loops:** log on entering/leaving a screen, after each network call, and on state transitions. Avoid per-frame logging.

**When the app crashes or is killed silently:** check `fdb syslog` and `fdb crash-report` before Crashlytics — jetsam kills and LMK events never reach crash reporting SDKs.

## App logs

```bash
fdb logs --tag "MyTag" --last 50
fdb logs --tag "DEBUG" --last 100
fdb logs --last 200              # tail without tag filter
```

Reads from the tee'd log file at `.fdb/logs.txt`. Use `--tag` to grep for specific tags.

## Native system logs (Android logcat / iOS syslog / macOS log)

```bash
fdb syslog --since 5m --last 50            # last 50 lines from the past 5 minutes
fdb syslog --predicate jetsam              # filter by substring
fdb syslog --follow                        # stream live, exits on Ctrl-C
```

Use this to diagnose native crashes that don't reach Crashlytics or appear in `fdb logs` — iOS jetsam kills, Android low-memory-killer events, kernel-level errors. Dispatches per platform: `adb logcat` (Android), `xcrun simctl spawn <udid> log` (iOS simulator), `idevicesyslog` (iOS physical, requires `brew install libimobiledevice`), or host `log` (macOS).

Flags:
- `--since <duration>` — time window (`30s`, `5m`, `1h`); default `5m`. Not valid with `--follow`.
- `--predicate <substring>` — substring match across platforms (post-filtered for adb / idevicesyslog, native NSPredicate for `log show`).
- `--last <n>` — cap output to last N lines. Not valid with `--follow`.
- `--follow` — stream live, exit cleanly on Ctrl-C.

Output is the raw native log format — not parsed into fdb tokens. Errors print `ERROR: ...` (e.g. `ERROR: idevicesyslog not found. Install: brew install libimobiledevice`).

## OS-level crash and OOM records

```bash
fdb crash-report                           # most recent record, last 1h
fdb crash-report --last 30m               # custom time window
fdb crash-report --all                    # all crash sources in window
fdb crash-report --app-id com.example.app # explicit bundle id / package name
```

Fetches jetsam kills, Android LMK events, and native crash files that **never reach Crashlytics**. Works after the app has died — no running session required, only `.fdb/platform.txt`.

App id is auto-read from `.fdb/app_id.txt` (written by `fdb launch`). Pass `--app-id` to override.

Output tokens: `CRASH_REPORT_FOUND ENTRIES=N` (followed by `---` / `LABEL=` / optional `FILE=` / raw text per entry) or `CRASH_REPORT_NONE`. Errors include install hints when a required platform tool is missing.

**Diagnostic flow when the app disappears silently:**
```bash
fdb crash-report          # check for jetsam / LMK in the last hour
fdb syslog --since 10m --predicate jetsam   # broader system context
fdb syslog --since 10m --predicate "your.bundle.id"
```

## Webview debugging

For webview issues, inject diagnostic JS via `controller.evaluateJavascript()`:
- In `onWebviewCreated` — runs before page loads
- In `onPageFinishedLoading` — runs after page is ready

Wire up all webview callbacks for logging: `onConsoleMessage`, `onReceivedError`, `onReceivedHttpError`, `onNavigationResponse`, `onCreateWindow`.

Use `agent-browser --headed` for testing webview behaviour in a real browser with JS injection.

## Fallback: raw websocat

If fdb's VM service commands fail or return unexpected results, communicate with the VM service directly using `websocat`:

```bash
# Get VM service URI
VM_URI=$(fdb status 2>/dev/null | grep VM_SERVICE_URI | cut -d= -f2)

# Get isolate IDs
echo '{"jsonrpc":"2.0","method":"getVM","params":{},"id":"1"}' \
  | websocat -n1 -B 10485760 "$VM_URI"

# Widget tree (try the second isolate if the first returns null)
echo '{"jsonrpc":"2.0","method":"ext.flutter.inspector.getRootWidgetSummaryTree","params":{"isolateId":"isolates/<ID>","objectGroup":"g"},"id":"2"}' \
  | websocat -n1 -B 10485760 "$VM_URI"

# Enable widget selection overlay
echo '{"jsonrpc":"2.0","method":"ext.flutter.inspector.show","params":{"isolateId":"isolates/<ID>","enabled":"true"},"id":"3"}' \
  | websocat -n1 "$VM_URI"

# Get selected widget info
echo '{"jsonrpc":"2.0","method":"ext.flutter.inspector.getSelectedSummaryWidget","params":{"isolateId":"isolates/<ID>","objectGroup":"g"},"id":"4"}' \
  | websocat -n1 -B 1048576 "$VM_URI"
```

**Key gotchas:**
- Apps have multiple isolates — try each until one returns a non-null widget tree.
- Use `-B 10485760` for large responses (widget trees from complex apps easily exceed the default buffer).
- Both `http://` and `ws://` URI forms work with websocat.
''',
  'INTERACT.md': r'''
## fdb skill: interact

UI interaction commands — screenshot, describe, tap, input, scroll, swipe, and navigation.

## Contents
- Best practices: making widgets targetable
- Selector priority
- Screenshot
- Widget tree
- Describe the current screen
- Widget selection
- Tap native UI (system dialogs)
- Swipe native OS UI
- Press native hardware buttons
- Tap a widget
- Long-press
- Double-tap
- Enter text
- Scroll
- Scroll to widget
- Swipe (PageView, Dismissible)
- Navigate back
- Agent workflow patterns

## Best practices: making widgets targetable

Add `ValueKey` (or any stable `Key`) to every widget you plan to target with fdb commands. Keys appear in `fdb describe` output and make `--key` targeting immune to text changes, widget tree restructuring, and localization.

```dart
// Buttons
ElevatedButton(
  key: const ValueKey('save_button'),
  onPressed: save,
  child: const Text('Save'),
)

// Text fields
TextField(
  key: const ValueKey('email_field'),
  controller: emailController,
)

// List items (use the data id, not the index — indices shift)
ListTile(
  key: ValueKey('contact_${contact.id}'),
  title: Text(contact.name),
)

// PageView pages
PageView(
  children: pages.map((p) => MyPage(key: ValueKey('page_${p.id}'), ...)).toList(),
)

// Dismissible items
Dismissible(
  key: ValueKey('todo_${todo.id}'),
  child: TodoTile(todo: todo),
)
```

Add keys to: buttons, text fields, list rows, tabs, cards, bottom-sheet handles, and any container that wraps interactive children you might need to breadcrumb in `fdb describe`.

## Press native hardware buttons

```bash
fdb native-button home
# NATIVE_BUTTON=home PLATFORM=ios-simulator
fdb native-button lock
# NATIVE_BUTTON=lock PLATFORM=android
```

- Exactly one positional action: `home` or `lock`. Targets only the recorded
  `.fdb/device.txt` and `.fdb/platform.txt`; global `--session-dir` selects a session.
  No VM, controller or `fdb_helper` connection, including while the app is suspended.
- Home returns to OS home when unlocked. It does not universally unlock devices.
- Lock delivers one short power/lock press, not an idempotent lock request.
  An awake device may sleep; a sleeping device may wake to the lock screen.
  Passcode unlocking is outside this command. Inspect the screen before another press.
- iOS simulator requires macOS/Xcode and uses the cached HID hardware-button builder,
  without reading orientation or touch bounds. Android uses exact-serial adb
  `KEYCODE_HOME` / `KEYCODE_POWER`. Physical iOS and desktop targets fail clearly.
- `NATIVE_BUTTON` confirms delivery, not final OS state. An injection failure or
  timeout returns `ERROR:`. Uncertain delivery is never retried or sent by another
  path, since another lock press could toggle state again.

## Swipe native OS UI

```bash
# iPhone 17 Pro portrait, 402x874 points: open Notification Center
fdb native-swipe --from 150,1 --to 150,650 --duration 600
# NATIVE_SWIPED=ios-simulator FROM=150.0,1.0 TO=150.0,650.0 DURATION_MS=600

# Android example for a 1440x3200 pixel display: open the notification shade
fdb native-swipe --from 360,1 --to 360,2400 --duration 600
# NATIVE_SWIPED=android FROM=360.0,1.0 TO=360.0,2400.0 DURATION_MS=600
```

- Flags: `--from x,y`, `--to x,y`, `--duration <milliseconds>`, all required.
- Coordinates: finite, non-negative and inside the screen. Endpoints must differ.
  iOS uses points in the current interface orientation; Android uses physical
  display pixels, including resolution overrides. There is no `--logical` flag.
  Use the screen's actual dimensions; screenshot pixels may be downscaled.
  Convert with `coordinate = screenshot_pixel * screen_width / image_width`.
- Duration: integer 1-60000 ms, nominal touch-down to touch-up time. iOS sends
  linear interpolated moves at about 60 Hz using a monotonic schedule; Android
  delegates timing to `adb input swipe`. IPC and OS scheduling can make delivery
  longer. Compilation, tool startup and cleanup are outside the requested duration.
- Target: only `.fdb/device.txt` with `.fdb/platform.txt`, recorded by launch or
  attach. Missing metadata fails; another booted simulator is never selected.
  Use global `--session-dir <path>` for an explicit session, including a stale
  session. No controller, VM or `fdb_helper` connection is made, so backgrounded
  or unresponsive Flutter apps do not prevent OS gestures.
- iOS: requires macOS and Xcode; uses the same cached Swift HID helper as
  native-tap. Orientation is sampled once before down and held for the stroke.
  Keep the device orientation stable while swiping. Physical iOS and desktop
  targets fail with `ERROR: native-swipe is not supported ...`.
- Failure: iOS attempts touch up twice after any uncertain down/move and on
  timeout cancellation. The process budget includes duration plus 35 seconds;
  cancellation allows another 12 seconds for release before forced termination.
  A crash or forced kill cannot guarantee cleanup. Android's input process owns
  down/move/up; a transport timeout cannot guarantee release. Uncertain delivery
  returns `ERROR:` and never retries or falls back to a Flutter gesture. Inspect
  the OS screen before deciding whether to run another swipe.
- Verification: `NATIVE_SWIPED` confirms injection, not which panel opened.
  Take a screenshot and check the intended OS panel; OEM edge gestures differ.
  On Android `fdb screenshot --full --output screen.png` captures the OS display
  through adb. For an independent capture use
  `adb -s <session-id> exec-out screencap -p > screen.png`. Let the panel settle
  before capturing; a delivered gesture does not guarantee that the OS opened it.

## Selector priority

ALWAYS run `fdb describe` before any tap, input, or scroll. It shows every interactive widget, its `@N` ref, and its key in one call. Use that output — do NOT guess coordinates or target by `--text`/`--type` without checking first.

After `fdb describe`, choose a selector in this order:

1. `@N` ref — from `fdb describe`. Fastest path. A ref names one widget and keeps naming it while that widget stays on screen; it never jumps to another widget.
2. `--key` — stable across navigation changes; prefer for repeated or scripted taps. Keys are shown in `fdb describe` output.
3. `--text` — brittle if text is localised or changes. Use only when neither a ref nor a key is available.
4. `--type` — most brittle; breaks on widget type refactors. Last resort before coordinates.
5. `--at x,y` — coordinate tap. Use ONLY for elements with no other selector (in-app native overlays, canvas); for system dialogs and permission prompts use `fdb native-tap`. NEVER guess coordinates.

NEVER reach for `--text`, `--type`, or `--at` without first running `fdb describe` and exhausting `@N` ref and `--key` options.

## Screenshot

```bash
fdb screenshot [--output <path>] [--full]
```

Dispatches to the right capture tool per platform: `adb` (Android), `xcrun simctl` (iOS simulator), `screencapture` (macOS), `xdotool`+`import` (Linux X11), Chrome DevTools Protocol (web), or `fdb_helper` VM extension (physical iOS, Windows, Wayland). On the iOS simulator fdb captures the session's simulator; without a session device it captures the only booted iOS simulator and fails listing the candidates if several are booted. Default output: `<project>/.fdb/screenshot.png`. Output is downscaled so the longest side fits within 1200px; pass `--full` to skip downscaling. Read the file with the Read tool to view it.

Use `fdb describe` instead when you need to understand the UI for interaction — it's faster, text-based, and exposes widget refs. Use `fdb screenshot` to visually verify results after interactions.

## Widget tree

```bash
fdb tree --depth 5
fdb tree --depth 3 --user-only
```

Connects to VM service and prints the indented widget tree. `--user-only` filters to project widgets (excludes Flutter framework internals).

If this returns empty or unknown, fall back to raw websocat — see `fdb skill diagnostics`.

## Describe the current screen

Requires `fdb_helper` in the app.

```bash
fdb describe
```

Returns a compact, text-based snapshot: interactive elements with `@N` refs, ancestor breadcrumbs for context, and all visible text including TextField values. Prefer this over screenshot when you need to understand the UI and interact with it.

Example output:
```
SCREEN: Permissions
ROUTE: /settings/permissions

INTERACTIVE:
  @1 ElevatedButton "Save" key=save_btn
  ListTile "Camera · granted"
    @2 ElevatedButton "Request" key=perm_request_camera
  ListTile "Location · denied"
    @3 ElevatedButton "Request" key=perm_request_location
  Card(key=contact_card) > ListTile "John Doe"
    @4 IconButton key=call_john
    @5 IconButton key=delete_john
  @6 ListTile "Notifications · enabled" key=notif_tile

VISIBLE TEXT:
  "Manage your app permissions"
  "Permissions"
```

**Breadcrumbs:** When an interactive widget is nested inside a container with a key or text (like a `ListTile`, `Card`, `Tab`), its parent context is printed above it — this tells you *which* list item or card a button belongs to.

**ListTile handling:**
- `ListTile` with `onTap` → surfaced as its own interactive entry
- `ListTile` without `onTap` → not surfaced, but its interactive children are (with the tile as breadcrumb context)
- Display-only tiles (no `onTap`, no interactive children) → appear in VISIBLE TEXT only

**Text inputs that aren't `EditableText`** (flutter_quill, custom `TextInputClient` editors) are listed as interactive entries flagged `(editable)`, with their current text:
```
  @4 QuillRawEditor(editable) "current text"
```
JSON fields: `editable: true`, `inputClient: <StateType>`. Plain `TextField` lines are unchanged. Target them with `fdb tap @N` + `fdb input`, or `fdb input --type QuillRawEditor`.

**Disabled widgets** are flagged `(disabled)` (JSON: `enabled: false`): a button with no `onPressed`, a `Switch`/`Checkbox`/`Slider` with no `onChanged`, a `ListTile` or text field with `enabled: false`. Tapping one does nothing. Lines for enabled widgets are unchanged. A disabled custom button (its `GestureDetector` has no callbacks) is not listed at all; a selector tap on it still reports `is disabled`.
```
  @5 ElevatedButton(disabled) "Send" key=send_button
```
A send button often stays disabled until the app processes `fdb input`; tap it with `--key`/`--text` so fdb waits for it (see below).

**Foreground check.** If the app's lifecycle state isn't `resumed` (e.g. another app on the same simulator is in front), `describe` and `screenshot` print `WARNING: App is not in the foreground (lifecycle=paused). ...` (or `WARNING: App is inactive (lifecycle=inactive). ...`) on stderr. Stdout and exit code are unchanged — the output reflects the app's last frame, not what's on screen. Bring the app to the front before trusting it. Needs an fdb_helper with `ext.fdb.lifecycle`; describe JSON also carries `lifecycleState`.

**Helper version check.** `describe` prints `WARNING: The app runs fdb_helper X but the project resolves Y. Hot reload/restart does not reload it; stop and rebuild the app (fdb kill, then fdb launch).` on stderr when the running helper differs from the project's resolved `fdb_helper`, and `WARNING: fdb X with fdb_helper Y; update fdb_helper to ^X and rebuild.` when the helper is older than the CLI's major.minor. Stdout and exit code are unchanged. A helper older than 1.13 does not report its version; the warnings then say so instead of naming one. After changing `fdb_helper` in `pubspec.yaml`, run `fdb kill` and `fdb launch`. Hot reload/restart keeps the old helper.

**Refs are IDs, not positions.** `@N` names one widget instance in the running app, like agent-browser's `@eN` refs. Lines stay in top-to-bottom order, so the numbers are not 1..n and have gaps:

- A widget keeps its ref across describes while it stays mounted: rebuilds, state changes, scrolling within a list that keeps it built, a dialog on top.
- A widget that is removed or replaced (its route popped, the list rebuilt with new items, a different key or type) gets a new ref, and its old ref goes stale. Stale refs fail and never reach another widget:
  ```
  ERROR: @12 is stale: the widget was removed or rebuilt. Run fdb describe again.
  ```
- Refs are never reused while the app runs. Hot reload keeps them; hot restart starts again at `@1`.
- A list child that is not built yet (listed by describe but off screen, JSON `built: false`) also has a ref. `fdb scroll-to @N` brings it into view and it keeps the same ref once built. Tapping it before that fails with `ERROR: @N is not built on screen. Bring it into view with fdb scroll-to @N first`. Its ref goes stale when the list is rebuilt with new widgets.
- `tap`, `longpress`, `double-tap`, `input` and `scroll-to` accept `@N`. `swipe` and `wait` don't.

Run `fdb describe` again after navigation, and whenever a ref is stale. The describe JSON lists the refs from the previous describe that went stale in `removedRefs`.

A ref still names the same widget when that widget changes its label (a "Follow" button that now reads "Unfollow"). Add `--expect-text` (or `--expect-type`) to taps that would do damage (delete, submit, pay, create):

```bash
fdb tap @4 --expect-text "Save"     # fails, tapping nothing, if @4 no longer shows "Save"
```

## Widget selection

```bash
fdb select on     # enable tap-to-select overlay on device
fdb select off    # disable overlay
fdb selected      # get what widget was tapped
```

Use `select on` to interactively identify a widget's key or type by tapping it on the device screen.

## Tap native UI (system dialogs, permission sheets)

```bash
fdb native-tap --at 200,400              # tap at device coordinates (x,y)
fdb native-tap --x 200 --y 400           # same, two-flag form
fdb native-tap --at 340,793 --logical    # Android: Flutter logical pixels, scaled to physical
fdb native-tap --text "While using the app"   # tap a native element by label (Android, iOS simulator)
fdb native-tap --text Allow              # iOS simulator: the notification prompt's Allow button
fdb native-tap --text "OK" --index 1     # the second match (0-based)
```

Output: `NATIVE_TAPPED=<platform> X=<x> Y=<y>`, plus ` TEXT="<matched label>"` with `--text`. X and Y are physical pixels on Android and points on the iOS simulator.

**System prompts: which command.**
1. Known permission: `fdb grant-permission <perm>` before the app asks (iOS simulator: not `notifications`).
2. Otherwise: `fdb screenshot`, `fdb native-tap --text <button>` (or `--at x,y`), then `fdb screenshot` to confirm.
3. In-app dialogs (Flutter, `UIAlertController`): `fdb tap`.
4. Physical iOS: unsupported; pre-grant or avoid the prompt.

Platform dispatch:
- **Android**: `adb shell input tap X Y`, in physical pixels. Reaches all on-screen UI including system dialogs.
- **iOS simulator**: injects a real touch through the simulator's HID stack, the same way Simulator.app does. Coordinates are iOS points in the current screen orientation, so they match `fdb tap --at` and `fdb describe` in portrait and in landscape. Screenshot pixels must be converted (see "Getting coordinates from a screenshot" below). fdb reads the orientation from the simulator and rotates the touch itself. If the simulator reports an orientation fdb can't map, it fails with `ERROR: native-tap can't tell which way the simulator is rotated (...)` instead of tapping; this is usually brief during boot or a rotation, so wait a moment and try again. If the orientation can't be read at all, it falls back to the in-process tap with the `WARNING: iOS simulator HID tap unavailable` line below. Reaches anything on screen in any app, including SpringBoard: permission prompts ("Allow notifications", location), "Open in <App>?" URL confirmations, and the paste prompt. Needs Xcode only. The first tap on a machine compiles a small helper with `xcrun swiftc` (about 5-10 s) and caches it in `~/Library/Caches/fdb/` (set `FDB_CACHE_DIR` to change it).
- **iOS physical / macOS**: not supported. Use `fdb tap --at`.

native-tap only taps. It can't type; use `fdb input` for text entry.

**Android units.** Without `--logical`, `--at` is physical pixels. `fdb tap`, `fdb describe` and `fdb scroll-to` print Flutter logical pixels; pass those with `--logical` and fdb multiplies them by the app's device pixel ratio (from fdb_helper; without it, `adb shell wm density` / 160, which is the same value unless the app sets its own density). `fdb screenshot` pixels are neither: the image is downscaled so its longest side is at most 1200px. Convert: `physical px = screenshot px * (screen width in physical px / screenshot width)`; `adb shell wm size` prints the physical size. On the iOS simulator `--logical` changes nothing, since coordinates are already points. `--logical` assumes the Flutter view starts at the top-left corner of the screen, which holds for a full-screen app. In split-screen or freeform windows, in landscape with a display cutout inset, or for a Flutter view embedded in a native app (add-to-app), the tap lands offset by the view's position.

**Tap by label on Android.** `--text <label>` reads the screen with `uiautomator dump` and taps the center of the matching element, so it works on system dialogs. It matches, in this order, and stops at the first rule that finds something:
1. `text` or `content-desc` equal to the label (both trimmed)
2. the same, ignoring case and treating curly quotes as straight ones and a no-break space as a space (`Don't allow` matches `Don’t allow`)
3. `resource-id`, either `com.android.permissioncontroller:id/permission_allow_button` or just `permission_allow_button`

fdb taps the center of the matched element itself, not of a clickable container around it; Android delivers the touch to the view under that point that handles it, so a label inside a clickable row still taps the row. Only an element without on-screen bounds falls back to its nearest clickable ancestor. Disabled elements (`enabled="false"`) and elements whose center is off screen are skipped. uiautomator also sees the app's own accessibility nodes, so `--text Allow` can match a text in the app if the dialog hasn't appeared yet. It retries until a match appears or `--timeout` seconds pass (default 5), since dialogs show up after a delay. `--timeout` bounds the retries, not a single dump: one dump usually takes 1-3 s and can take up to about 10 s on a busy screen, so the command can run a little past the timeout. Labels differ by Android version and vendor ("While using the app", "Only this time", "Allow"); when you don't know the label, tap a label that doesn't exist with `--timeout 1` and read the list in the error.

```
ERROR: No native element matching "Allow". Visible labels: "Allow test_app to take pictures and record video?", "While using the app", "Only this time", "Don’t allow"
ERROR: Found 2 native elements matching "Ok". Use --index to specify which one (0-based):
  [0] "OK" at 270,650
  [1] "ok" at 810,650
ERROR: Could not read the Android UI hierarchy (uiautomator dump): ERROR: could not get idle state.
```

The last one means the screen never stopped animating long enough for uiautomator; retry, or tap by coordinates. `--text` can't be combined with `--at`/`--x`/`--y` or `--logical`, and `--index`/`--timeout` only apply to `--text`.

**Tap by label on the iOS simulator.** `--text <label>` reads the simulator's accessibility tree and taps the center of the matching element through the HID stack, like `--at`. The tree is the frontmost app's, or SpringBoard's while a system alert is up, so `fdb native-tap --text Allow` answers a notification prompt and `--text Open` answers "Open in “Test App”?". The rules match Android's:
1. the accessibility label equal to the label (both trimmed). Only the label: unlike Android's `text`, a text field's typed value is not matched
2. the same, ignoring case, curly quotes and no-break spaces (`Don't Allow` matches `Don’t Allow`, `Open in "Test App"?` matches `Open in “Test App”?`)
3. the accessibility identifier (UIKit `accessibilityIdentifier`, Flutter `Semantics(identifier:)`)

In a Flutter app the labels are the semantics labels, usually the text `fdb describe` shows. Disabled elements, the application element and elements whose center is off screen are skipped; Flutter reports semantics nodes scrolled out of view with a zero frame, so a button listed twice by `describe` can still match once. Frames are converted to points in the current orientation, landscape included, and X/Y in the output are the tapped frame center rounded to whole points. The no-match, several-matches and `--index` errors are the ones shown above.

It reads the tree again every 300 ms until a match appears or `--timeout` seconds pass (default 5). A read that fails or times out, a moment when the simulator's orientation is unknown, and a tree the simulator only returned in part are retried too; at the deadline it reports the last problem. How long it can take:
- The first `native-tap` on a machine compiles the helper (about 5-10 s, once).
- The first read on a freshly booted simulator can take several seconds (2.6-7.5 s measured); later reads take about 0.2 s.
- One read may run until the deadline but gets at least 10 s, so the command can end up to about 10 s after `--timeout`.

`--text` has no in-process fallback. If the tree can't be read at all (no Xcode, a CoreSimulator without the accessibility API, an unknown or shut down simulator), it taps nothing and fails at once with:
```
ERROR: native-tap --text needs the iOS simulator accessibility API, which is not available (<reason>). Tap by coordinates with --at x,y instead.
```
Other `--text` errors on the iOS simulator:
```
ERROR: native-tap --text could not read the iOS simulator accessibility tree (<last failure>).
ERROR: native-tap --text could not tap on the iOS simulator (<reason>).
ERROR: native-tap --text could not place the native elements on the iOS simulator screen (<orientation>), so "<label>" can't be tapped by label. Rotate the simulator to portrait, or tap with --at x,y. Labels: ...
```
The last one means the tree had labels but fdb couldn't work out where they are on a rotated screen.

**Blocked input injection (Android).** Some vendors block `adb shell input` until a Developer options switch is on. native-tap then fails with:
```
ERROR: Android blocked input injection (INJECT_EVENTS). Enable it in Developer options: Xiaomi/HyperOS "USB debugging (Security settings)", OPPO/OnePlus/Realme "Disable permission monitoring".
  adb said: java.lang.SecurityException: ...
```
Turn that switch on and retry. adb exits 0 in this case, so fdb checks the output instead of the exit code.

On the iOS simulator, coordinates outside the screen fail with exit 1 and tap nothing:
```
ERROR: coordinates X,Y are outside the screen (WxH points, <orientation>)
```

WxH is the size in the current orientation, for example `874.0x402.0 points, landscapeLeft` on an iPhone 17 Pro in landscape.

If the simulator accepted the touch-down but not the touch-up, native-tap fails with an `ERROR:` and exit 1 instead of retrying, to avoid a double tap. It doesn't fall back to the in-process tap in that case.

If the helper can't be built or run, native-tap still taps, but in-process, and prints:
```
WARNING: iOS simulator HID tap unavailable (<reason>); fell back to in-process tap (UIApplication.sendEvent), which cannot reach SpringBoard system dialogs.
```
That tap reaches `UIAlertController` and other in-app native overlays only. Fix the reason to get the HID tap back. It is usually `xcode-select` pointing at the Command Line Tools instead of Xcode (`sudo xcode-select -s /Applications/Xcode.app`), or an unaccepted Xcode license.

**Getting coordinates from a screenshot.** `fdb screenshot` downscales the image so its longest side is at most 1200px, so screenshot pixels are not points. Convert:

```
points = screenshot px * (screen width in points / screenshot width in px)
```

For example, an iPhone 17 Pro is 402x874 points and its screenshot is 552x1200 px, so a button at 378,651 in the screenshot is at 275,474 points. The out-of-screen error above names the screen size in points if you don't know it.

Tap a SpringBoard dialog on the iOS simulator:
```bash
fdb screenshot                 # find the button; convert its position to points
fdb native-tap --at 275,474    # e.g. "Open" in the "Open in <App>?" alert on iPhone 17 Pro
fdb screenshot                 # verify the dialog is gone
```

For in-app alerts (`UIAlertController`), `fdb tap --at` works too:
```bash
fdb screenshot                 # locate button coordinates
fdb tap --at 285,508           # tap at those coordinates
fdb screenshot                 # verify dismissed
```

The system photo picker needs an app test hook; see `fdb skill simulator`.

## Tap a widget

Requires `fdb_helper` in the app.

```bash
fdb tap @3                            # tap by describe ref  ← use after fdb describe
fdb tap @3 --expect-text "Save"       # ...and fail unless @3 still shows "Save"
fdb tap --key "increment_button"      # tap by widget key    ← stable across navigation
fdb tap --text "Submit"               # tap by visible text  (only if no key)
fdb tap --type "FloatingActionButton" # tap by widget type   (last resort before coordinates)
fdb tap --at 200,400                  # tap absolute coordinates — LAST RESORT ONLY
```

Output: `TAPPED=<type|coordinates> X=<x> Y=<y>`. For `@N` the widget's describe text is appended: `TAPPED=ElevatedButton X=196.0 Y=410.0 TEXT="Save"`.

A selector tap (and `longpress`, `double-tap`, `swipe --key/--text/--type`) only lands on a point inside the matched widget that actually reaches it. If something is on top, it retries until `--timeout` (default 5s), then fails with exit 1 and taps nothing:

```
ERROR: ElevatedButton is not hittable: it is covered by ModalBarrier at 200.0,410.0. Dismiss what covers it or use --index/another selector
ERROR: ElevatedButton is scrolled out of view. Bring it into view first with fdb scroll-to
```

A selector `tap`, `longpress` or `double-tap` on a disabled widget is never dispatched. fdb retries until the app enables it (up to `--timeout`), then fails with exit 1:

```
ERROR: ElevatedButton is disabled
```

For custom buttons, disabled means the button's own `GestureDetector`/`InkWell` has no callbacks. When fdb can't tell, it treats the widget as enabled. Coordinate taps (`--at`) don't check.

`@N` goes through the same checks: the ref's widget is tapped like a selector match, never at raw coordinates. A covered or disabled one waits up to `--timeout`; one on an off-screen `PageView` page or scrolled out of its list gets the `scrolled out of view` error above. A stale or not-built ref fails at once. A ref can't be combined with `--key`/`--text`/`--type`/`--at`. These errors exit 1 and tap nothing:

```
ERROR: @12 is stale: the widget was removed or rebuilt. Run fdb describe again.
ERROR: @40 is not built on screen. Bring it into view with fdb scroll-to @40 first
ERROR: @4 is now TextButton "Delete", not "Save". Nothing was tapped. Run fdb describe again.
ERROR: fdb_helper in the app is too old for @N refs. Update fdb_helper to the version of fdb and rebuild the app.
```

## Long-press a widget

Requires `fdb_helper` in the app.

```bash
fdb longpress @5                             # long-press a describe ref
fdb longpress --key "photo_card"             # long-press by key (default 500ms)
fdb longpress --text "Hold me"              # long-press by text
fdb longpress --type "GestureDetector"      # long-press by type
fdb longpress --key "item" --duration 1000  # long-press for 1 second
fdb longpress --at 200,400 --duration 1000  # long-press at coordinates
```

Output: `LONG_PRESSED=<type|coordinates> X=<x> Y=<y>`

## Double-tap a widget

Requires `fdb_helper` in the app.

```bash
fdb double-tap @5
fdb double-tap --key "map_widget"
fdb double-tap --text "Zoom here"
fdb double-tap --type "InteractiveViewer"
fdb double-tap --type "InteractiveViewer" --index 1  # 0-based when multiple match
fdb double-tap --at 200,400
```

Output: `DOUBLE_TAPPED=<type> X=<x> Y=<y>`

## Enter text

Requires `fdb_helper` in the app.

```bash
fdb input @3 "flutter"                     # type into the field behind a describe ref
fdb input --key "search_field" "flutter"   # type into field by key  ← prefer this
fdb input --text "Search" "query text"     # type into field by its label/hint text
fdb input "fallback text"                  # type into focused field
fdb input "QA test" --action send          # type, then send the IME "send" action
fdb input --action done                    # IME action only, no text
```

`@N` must come first and be followed by the text or `--action`; a lone `@3` is typed as text into the focused field.

Output:
```
INPUT=<type> VALUE=<text>              # when text was given
IME_ACTION=<action> TARGET=<type>      # when --action was given
```
`<type>` is the matched widget with a selector (e.g. `TextField`, `QuillEditor`), or the input widget itself when using focus (e.g. `EditableText`, `QuillRawEditor`).

Tap the field first if it isn't already focused:
```bash
fdb tap --key "search_field"
fdb input --key "search_field" "flutter"
```

**Which widgets work:** any text input, not just `TextField`/`EditableText`. fdb_helper resolves the target (focused element by default, or the `--text`/`--key`/`--type`/`--index` match), then looks for a text input client on that element, then below it (`EditableText` first, then any `State` implementing `TextInputClient`), then above it. That covers flutter_quill (`QuillEditor` → `QuillRawEditorState`) and custom editors implementing `TextInputClient`/`DeltaTextInputClient`. `--text` on a Quill placeholder and `--type QuillEditor`/`--type QuillRawEditor` both resolve to the editor. With a selector, fdb never searches other branches of an ancestor: a match that holds several fields fails with the count, and a standalone `Text` next to a field (not its `labelText`/`hintText`) fails instead of typing into whichever field comes first. Target the field with `--key`, or `--type` plus `--index`.

**Mode is replace.** The field's content is replaced with `<text>`. Text goes through the client interface (`updateEditingValue`, or `updateEditingValueWithDeltas` for `DeltaTextInputClient`), so the widget's own controller and listeners run. No soft or hardware keyboard is needed. Rich-text editors keep their trailing document newline.

**`--action <name>`** calls `TextInputClient.performAction` on the same client, after the text if both are given. Valid: `send`, `done`, `newline`, `go`, `search`, `next`, `previous`, `join`, `route`, `continue`, `emergencyCall`, `none`, `unspecified`. What happens next is up to the widget:
- `EditableText`/`TextField` → `onSubmitted` / `onEditingComplete`.
- flutter_quill → forwards to `QuillEditorConfig.onPerformAction`; does nothing if the app didn't set it. In that case tap the app's send button instead (`fdb describe`, then `fdb tap @N`).
- `--action newline` does not insert a line break. Put `\n` in the text for that.

Errors name the widget and the reason:
```
ERROR: Focused element is not an editable text field: ElevatedButton is not a text input: no EditableText and no State implementing TextInputClient was found on it, below it, or above it
ERROR: enterText failed: QuillRawEditor (QuillRawEditorState) has no active text input connection ... Tap the field to focus it, then retry
ERROR: Invalid value for --action: <x>. Valid: send, done, ...
```
If the app's fdb_helper predates `--action`, the command fails saying the action was not performed — update fdb_helper and rebuild the app.

Rich-text editor (flutter_quill) example:
```bash
fdb describe                               # @4 QuillRawEditor(editable) ""
fdb tap @4                                 # focus the editor
fdb input "Hello from fdb"                 # replaces document content
fdb input --action send                    # only does something if onPerformAction is set
fdb describe                               # verify; otherwise tap the app's send button
```

## Scroll

Requires `fdb_helper` in the app.

```bash
fdb scroll down              # scroll down
fdb scroll up                # scroll up
fdb scroll left              # scroll left
fdb scroll right             # scroll right
fdb scroll down --at 200,400 # scroll at specific screen coordinates
```

Output: `SCROLLED=<DIR> DISTANCE=<n>`

## Scroll to widget

Requires `fdb_helper` in the app.

Scrolls the nearest `Scrollable` until the target widget becomes visible. Works for lazy lists (`ListView.builder`) where off-screen widgets don't exist in the element tree yet — `fdb describe` won't show them until after `scroll-to`.

```bash
fdb scroll-to @42                          # scroll a describe ref into view (also a not-built list child)
fdb scroll-to --key "list_item_42"         # scroll until widget with key is visible  ← prefer
fdb scroll-to --text "Item 42"             # scroll until widget with text is visible
fdb scroll-to --type "MyListItemWidget"    # scroll until widget of type is visible
fdb scroll-to --type "ListTile" --index 5  # scroll to the 6th ListTile (0-based)
```

Output: `SCROLLED_TO=<type> X=<x> Y=<y>`

**Tip:** Give every list item a `ValueKey` keyed on its data ID (not its index) so `scroll-to --key` works even after the list reorders.

## Swipe (PageView, Dismissible)

Requires `fdb_helper` in the app.

Use `swipe` when you need to trigger `PageView` page changes, `Dismissible` dismissals, or any gesture that requires crossing a snap/dismiss threshold. Unlike `scroll`, `swipe` targets a specific widget and uses 60% of its dimension as the default distance — enough to cross most snap thresholds.

```bash
fdb swipe left --key "photo_card"    # swipe widget left by key  ← prefer
fdb swipe right --text "Next"        # swipe widget right by text
fdb swipe up --type "Dismissible"    # swipe widget up by type
fdb swipe left                       # swipe from screen center (fallback)
fdb swipe left --at 200,400         # swipe from specific coordinates
fdb swipe left --distance 400       # custom pixel distance
```

Output: `SWIPED=<DIR> DISTANCE=<n>`

## Swipe path (freeform drawing, handwriting, signatures)

Requires `fdb_helper` in the app.

Use `swipe-path` when a gesture needs to follow a shape `swipe` can't express — a curve, a zigzag, a loop, a letter — as one continuous stroke. This is the tool for drawing canvases, signature pads, and `$1`/`$P`-style handwriting/gesture recognizers. `swipe-path` only accepts raw screen coordinates (no `--key`/`--text`/`--type` selector); run `fdb describe` first if you need to anchor the path relative to a widget's position.

```bash
fdb swipe-path --points "10,10;15,40;40,55;70,40;75,10"   # freeform path, min 2 points
fdb swipe-path --points "10,10;300,300" --precision 4      # finer interpolation (smaller = smoother)
```

Output: `SWIPED_PATH POINTS=<n>`

## Navigate back

Requires `fdb_helper` in the app.

```bash
fdb back
```

Presses the system back button, exactly like the Android back button: the app's own back handling (router, nested `AutoRouter`, `PopScope`, dialogs) decides what closes. Returns `POPPED` when the app handled it. At the root screen it exits 1 with `ERROR: Nothing in the app handled back ...`. On Android the press then goes to the OS like a real one and the app leaves the foreground (bring it back by relaunching it); on iOS and desktop the app is left alone. If back does not close a screen, a real user's back press would not either: use its on-screen back button (`fdb tap`).

## Agent workflow patterns

```bash
# Standard launch + inspect
DEVICE=$(fdb devices 2>/dev/null | grep '^DEVICE_ID=' | head -1 | sed 's/DEVICE_ID=\([^ ]*\).*/\1/')
fdb launch --device "$DEVICE" --project /path/to/flutter/app
fdb doctor                                 # verify environment before interacting
fdb describe                               # compact screen snapshot — preferred over screenshot for navigation
fdb screenshot                             # visual verification

# Describe-driven interaction (required — always start here)
fdb describe                               # ALWAYS run first — gives @N refs, keys, visible text
fdb tap @2                                 # tap by @N ref from describe output
fdb tap --key perm_request_camera          # or tap by key (stable across navigation)
fdb describe                               # re-run after navigation or a stale-ref error
# NEVER tap by --text, --type, or --at without first running fdb describe
# NEVER guess coordinates

# Full interaction loop
fdb tap --key "submit_button"
fdb longpress --key "photo_card"
fdb screenshot                             # verify after each significant action
fdb input --key "search_field" "flutter"
fdb tap --text "Search"
fdb wait --key "loading_spinner" --absent  # wait for UI state — NOT shell sleep
fdb scroll down
fdb scroll-to --key "list_item_42"
fdb swipe left --key "photo_card"
fdb back
fdb logs --tag "fdb_test" --last 20

# Form fill
fdb tap --key "username_field"
fdb input --key "username_field" "testuser"
fdb tap --key "password_field"
fdb input --key "password_field" "secret"
fdb tap --text "Login"
fdb screenshot
```
''',
  'LAUNCH.md': r'''
## fdb skill: launch

Session lifecycle commands — devices, launch, attach, doctor, reload, status, kill, deeplinks, and state files.

## Contents
- Best practices
- List devices
- Launch app
- Launch error categories
- Attach to a running app
- Doctor pre-flight check
- Hot reload / restart
- Status / Kill
- Deep links
- State files

## Best practices

- Always run `fdb doctor` at the start of an interaction session to confirm the app is alive, the VM service is reachable, and `fdb_helper` is registered.
- `fdb kill` when you are done with a session. `fdb launch` replaces a running session on its own, and if the previous app or controller is already gone (app killed outside fdb, simulator shut down) it stops the leftover fdb processes, removes the stale files and prints `WARNING: Cleaned up a stale session ...` on stderr before launching.
- Use `fdb attach` (not `fdb launch`) whenever the app must be started by native tooling (Xcode, Android Studio, Firebase DebugView, `simctl`, `adb shell am start`). Launching from fdb in those cases fights the native tooling.
- Add `fdb_helper` to the app for reliable `fdb attach` auto-discovery — without it, fdb must parse Flutter's raw log output, whose format has changed across SDK versions.
- Use a custom URL scheme (not Universal Links) for `fdb deeplink` tests — `https://` links may open Safari on the iOS simulator.

## List devices

```bash
fdb devices
```

Output (one line per device):
```
DEVICE_ID=<id> NAME=<name> PLATFORM=<targetPlatform> EMULATOR=<true|false>
```

Lists all devices Flutter can target: physical phones, emulators, simulators, desktop, and web.

## Launch app

```bash
fdb launch --device <device_id> --project <path> [--flavor <flavor>] [--target <target>] [--timeout <seconds>]
```

`--timeout` is how long to wait for the VM service (default 600 seconds). Raise it for first debug builds of large apps that print `LAUNCH_TIMEOUT` while the build is still running. An invalid value prints `ERROR: Invalid value for --timeout: <value>`. `fdb attach` takes the same flag (default 300 seconds).

Output on success: `APP_STARTED`, `VM_SERVICE_URI=...`, `PID=...`, `LOG_FILE=...`. `PID=` is the app process ID, the same value `fdb status` reports. The line is left out only if fdb cannot get the PID from either the session files or the VM service.

Replacing a hung live session can take up to about 30 s, not counted in `--timeout`; `fdb launch` stops the old app, `fdb attach` leaves it running.

Output on failure (process exited before VM service appeared):
```
ERROR: flutter process exited unexpectedly
LAUNCH_ERROR=<CATEGORY>
LAUNCH_ERROR_CAUSE=<one-line description>
HINT: <remediation hint>          # omitted when category is UNKNOWN
--- log context ---
L42: <most informative log lines>
---
```

## Launch error categories

| Category | Meaning |
|---|---|
| `IOS_BUNDLE_ID_CLAIMED` | Bundle ID registered to a different team — change or reclaim it |
| `IOS_NO_ACCOUNT_FOR_TEAM` | Apple ID for the Xcode team is not signed in on this Mac |
| `IOS_CODESIGN_PROVISIONING` | Code signing or provisioning profile failure (may include keychain issues) |
| `IOS_BUILD_SCRIPT` | An Xcode build script phase failed (CocoaPods embed, etc.) |
| `ANDROID_INSTALL_ADB` | ADB install failed — incompatible signatures, storage, or device offline |
| `SDK_TOOLCHAIN` | Flutter SDK, Android SDK, or Xcode toolchain is missing or misconfigured |
| `FLUTTER_BUILD` | Dart/Gradle compile error — fix the first error and retry |
| `UNKNOWN` | No recognised pattern matched — open LOG_FILE for full output |

Find device IDs: `fdb devices`

## Attach to a running app

```bash
fdb attach --device <device_id> --project <path> [--app-id <bundle_or_package>] [--debug-url <vm_service_url>]
```

Output on success: `APP_ATTACHED`, `VM_SERVICE_URI=...`, `PID=...`, `LOG_FILE=...` (`PID=` follows the same rule as for `launch`)

Use `attach` when the app must be started by native tooling first, such as Xcode, Android Studio, `simctl`, or `adb`. The target app must be a debug/profile Flutter app exposing the Dart VM service.

**Auto-discovery** — when `--debug-url` is omitted fdb scans device logs to find the VM service URI automatically:

| Platform | Discovery method |
|---|---|
| **Android** (physical + emulator) | `adb logcat` + automatic `adb forward` for the VM port |
| **iOS Simulator** | `xcrun simctl spawn <udid> log show --last 5m` |
| **Physical iOS** | `idevicesyslog archive --age-limit 300` + `log show --archive` — looks back up to 5 minutes (`brew install libimobiledevice` required) |
| **macOS / Linux / Windows** | Not supported — pass `--debug-url` manually |

For more reliable discovery, add `fdb_helper` to the app — it emits a stable `[FDB_VM_URI]` log marker at startup that fdb prefers over Flutter's own output (whose format has changed several times across versions).

**Firebase Analytics DebugView / GA4 workflow:**

```text
Xcode -> Product -> Scheme -> Edit Scheme -> Run -> Arguments
Add: -FIRDebugEnabled
Optional console logging: -FIRAnalyticsDebugEnabled
```

Launch from Xcode, then run:

```bash
fdb attach --device <ios_device_or_simulator_id> --project <path> --app-id <bundle_id>
```

fdb will auto-discover the VM service URI from the simulator/device log.

If auto-discovery fails or the platform is unsupported, copy the Dart VM service URL from Xcode, `flutter logs`, or `fdb status`. Both `http://.../` and `ws://.../ws` forms are accepted:

```bash
fdb attach --device <device_id> --project <path> --debug-url <vm_service_url>
```

## Doctor pre-flight check

```bash
fdb doctor
```

Run this before an interaction session to validate that the app is running, the VM service is reachable, `fdb_helper` is registered, and platform tools are present. Prints `DOCTOR_SUMMARY=pass|fail CHECKS=<n> FAILED=<n>`.

Example output:
```
DOCTOR_CHECK=app_running STATUS=pass
DOCTOR_CHECK=vm_service STATUS=pass VM_SERVICE_URI=ws://127.0.0.1:56789/ws
DOCTOR_CHECK=fdb_helper STATUS=pass
DOCTOR_CHECK=platform_tools STATUS=warn TOOLS=xcrun,screencapture MISSING=adb HINT=adb missing — Android screenshots and interactions will fail. Install Android platform-tools.
DOCTOR_CHECK=device STATUS=pass DEVICE_ID=macos PLATFORM=darwin-x64
DOCTOR_SUMMARY=pass CHECKS=5 FAILED=0
```

When the running app's `fdb_helper` does not match the version the project resolves (`.dart_tool/package_config.json`), or is older than the fdb CLI's major.minor, doctor adds a sixth line, always `warn`, after `device`:

```
DOCTOR_CHECK=fdb_helper_version STATUS=warn RUNNING=1.13.0 RESOLVED=1.14.0 FDB=1.14.0 HINT=The app runs fdb_helper 1.13.0 but the project resolves 1.14.0. Hot reload/restart does not reload it; stop and rebuild the app (fdb kill, then fdb launch).
```

`RUNNING=unreported` means the helper is older than 1.13 and does not report its version. The line is absent when the versions match or cannot be read. Changing `fdb_helper` in `pubspec.yaml` needs a full rebuild: `fdb kill`, then `fdb launch`. `reload`/`restart` keep the old build.

Warnings do not make the summary fail. Failed checks include `HINT=...` remediation text. The command always exits `0` — parse the summary token instead of the exit code.

`doctor` takes no options. It reads the device from the session; `fdb doctor --device X` fails with `ERROR: Could not find an option named "--device".`

## Hot reload / restart

```bash
fdb reload    # SIGUSR1 - preserves state
fdb restart   # SIGUSR2 - resets state
```

Use `reload` to pick up Dart code changes without losing widget state. Use `restart` after changing `initState` or app startup logic.

## Status / Kill

```bash
fdb status    # RUNNING=true/false, PID, VM_SERVICE_URI
fdb kill      # stop app, clean up temp files
```

fdb auto-locates the active `.fdb/` session by walking up from the current directory — no need to `cd` to the project root. Use `--session-dir` to override:

```bash
fdb --session-dir /path/to/project/.fdb status
```

`--session-dir` is global: it goes before the command (`fdb --session-dir $S input "x"`), never after it.

## Deep links

```bash
fdb deeplink <url> [--device <id>]
```

Opens a deep link URL on the session's device (`.fdb/device.txt`). Works with Android and iOS simulators only. `--device` takes an iOS simulator UDID or an Android serial and overrides the session device; with it, no session is needed. An iOS simulator target must be booted, and the URL opens on that simulator even when several are booted. Android runs `adb -s <serial>`.

```bash
fdb deeplink "myapp://products/123"
fdb deeplink "https://example.com/products/123?ref=home"
fdb deeplink "myapp://products/123" --device <simulator_udid>
```

Output on success: `DEEPLINK_OPENED=<url>`

Targeting errors: a shut down session simulator fails with `ERROR: The session simulator <UDID> (<name>) is not booted ...`; an unknown `--device` fails with `ERROR: No iOS simulator or Android device with ID <id>. List devices with: fdb devices`.

**Limitations:**
- Physical iOS not supported (Apple has no CLI for this)
- Desktop and web not supported
- On iOS simulator, Universal Links (`https://`) may open Safari — use a custom URL scheme for reliable testing

## State files

All state lives in `<project>/.fdb/`. fdb resolves this automatically by walking up from CWD. Pass `--session-dir <path>` to bypass.

- `.fdb/fdb.pid` — flutter-tools process ID (fallback for teardown)
- `.fdb/fdb.app_pid` — app VM process ID from `getVM` (used for liveness detection)
- `.fdb/controller.pid` — long-lived fdb controller process ID
- `.fdb/controller.port` — loopback port for controller requests
- `.fdb/controller.token` — per-session controller auth token
- `.fdb/log_collector.pid` — detached log collector process ID
- `.fdb/logs.txt` — full app output
- `.fdb/vm_uri.txt` — VM service websocket URI
- `.fdb/device.txt` — device ID used at launch
- `.fdb/platform.txt` — target platform + emulator flag (read by screenshot, syslog, crash-report, grant-permission)
- `.fdb/app_id.txt` — bundle id / package name (read by crash-report, simulator, grant-permission)
- `.fdb/screenshot.png` — last screenshot
''',
  'MEMORY.md': r'''
## fdb skill: memory

Memory profiling — heap inspection, forced GC, and heap snapshots.

No `fdb_helper` required for any of these commands — they use the VM service directly and work on any platform fdb supports.

## Contents
- Best practices
- Heap memory inspection
- Forced garbage collection
- Heap snapshot (DevTools-loadable)
- Leak-hunting workflow

## Best practices

- **Always `fdb gc` before profiling.** Dart's GC is not deterministic. A heap snapshot or profile taken without a preceding GC will contain objects that are already unreachable but not yet collected — this creates false positives in leak analysis. Run `fdb gc` immediately before every `fdb mem profile` or `fdb heap dump`.
- **Never interpret a single profile.** A raw heap snapshot tells you what's allocated, not whether it's leaking. Always diff two profiles — one before and one after the suspected-leak scenario.
- **Use `fdb mem diff` before `fdb heap dump`.** The diff is fast and text-based. Only reach for a full heap snapshot when the diff points to a class whose retaining path you need to explore in DevTools.
- **Navigate the suspect scenario at least 3 times before the second profile.** A single navigation may leave transient objects. Repeated navigation makes true leaks stand out clearly in the diff.
- **Sort by bytes (`--sort bytes`) when objects are large.** The default sort is by instance count, which highlights many small objects. For large retained objects (e.g. image caches, large BLoC state), sort by bytes instead.

## Heap memory inspection

```bash
fdb mem                              # per-isolate heap totals (human-readable table)
fdb mem --json                       # same, machine-readable JSON

fdb mem profile --output before.json            # capture allocation profile to file
fdb mem profile --output before.json --isolate isolates/123   # specific isolate
fdb mem profile --output before.json --all-isolates           # one file per isolate
```

`fdb mem` output:
```
isolate                          heapUsage    external    capacity
------------------------------------------------------------------
main                               81.0 MB      5.5 KB     89.5 MB
------------------------------------------------------------------
TOTAL                              81.0 MB      5.5 KB     89.5 MB
```

`fdb mem profile` output (one line per key):
```
MEM_PROFILE_SAVED=/tmp/before.json
CLASSES=6405
ISOLATE=main
```

**Diff two profiles:**
```bash
fdb mem diff before.json after.json           # top 20 classes by instance count delta
fdb mem diff before.json after.json --all     # all changed classes
fdb mem diff before.json after.json --sort bytes  # sort by byte delta instead
fdb mem diff before.json after.json --json    # machine-readable JSON
```

`fdb mem diff` output:
```
Top 3 changed classes (by instance count delta):
   +12  ProductPageBloc                           12 -> 24
   +12  StreamSubscriptionImpl<Product>           47 -> 59
    +8  _ProductImageState                         4 -> 12
```

## Forced garbage collection

```bash
fdb gc           # force GC across all isolates; human-readable summary
fdb gc --json    # same, KEY=value tokens for scripting
```

`fdb gc` output:
```
GC_COMPLETE HEAP_BEFORE=322.4 MB HEAP_AFTER=287.1 MB HEAP_DELTA=-35.3 MB
```

`fdb gc --json` output:
```
HEAP_BEFORE=338033664
HEAP_AFTER=301020160
HEAP_DELTA=-37013504
```

## Heap snapshot (DevTools-loadable)

```bash
fdb heap dump --output leak.heapsnapshot          # capture snapshot (GC first)
fdb heap dump --output leak.heapsnapshot --no-gc  # skip pre-snapshot GC
fdb heap dump --output leak.heapsnapshot --isolate isolates/123  # specific isolate
```

`fdb heap dump` output:
```
SNAPSHOT_SAVED=leak.heapsnapshot
Wrote 47.2 MB. Open in DevTools: Memory tab -> Import snapshot
```

Open the snapshot in Chrome DevTools: `Memory` tab → `Load` (or `Import snapshot`) → select the `.heapsnapshot` file. Use the `Summary` view for retained-size trees, or the `Comparison` view to diff two snapshots.

## Leak-hunting workflow

```bash
# 1. Force GC to clear unreachable objects
fdb gc

# 2. Capture baseline
fdb mem profile --output /tmp/before.json

# 3. Navigate through the suspected-leak scenario (repeat 3+ times for clarity)
#    e.g. open ProductPage → go back, repeatedly

# 4. Force GC again to remove transient objects
fdb gc

# 5. Capture post-scenario profile
fdb mem profile --output /tmp/after.json

# 6. Diff — focus on classes with growing instance counts
fdb mem diff /tmp/before.json /tmp/after.json

# If a class is suspicious and you need the retaining path:
fdb heap dump --output /tmp/leak.heapsnapshot
# Then open in Chrome DevTools Memory tab
```

Classes whose counts keep growing proportionally to the number of navigations are strong leak indicators. `StreamSubscription`, `BLoC`, and `State` objects that don't decrease after navigating back are common culprits.
''',
  'SIMULATOR.md': r'''
## fdb skill: simulator

iOS simulator control — appearance, text size, status bar, location, push notifications, and NSUserDefaults.

`fdb simulator` commands control one iOS simulator directly, picked as described in "Which simulator these commands target". No running app is required: with one booted simulator and no session they work from any directory.

## Contents
- Which simulator these commands target
- Best practices
- Appearance (dark / light mode)
- Dynamic Type size
- Status bar
- Location simulation
- Push notifications
- NSUserDefaults
- System prompts and the software keyboard
- Output tokens

## Which simulator these commands target

Every `fdb simulator` subcommand acts on exactly one simulator, chosen in this order:

1. `--device <udid>`, accepted by every `fdb simulator` subcommand. The simulator must exist and be booted. Get UDIDs from `fdb devices` or `xcrun simctl list devices booted`.
2. The session's device (`.fdb/device.txt`, written by `fdb launch --device <udid>` / `fdb attach`), when it is a known iOS simulator. If that simulator is not booted the command fails; it never falls back to another simulator. A session device that is not an iOS simulator (Android, macOS, a physical iPhone) is ignored.
3. The only booted iOS simulator. Booted watchOS, tvOS and visionOS simulators are not counted here; they are used only when named explicitly with `--device` or by the session.

`push` and `defaults` also read the bundle ID from the session (`app_id.txt`) when `--bundle-id` is omitted. fdb does not use simctl's `booted` alias.

**Where the session comes from.** fdb finds it the way other fdb commands do:

- `fdb --session-dir <path>/.fdb simulator ...` uses that directory as given. The flag is global, so it goes BEFORE `simulator`.
- Otherwise fdb walks up from the current directory and uses the nearest `.fdb` with a live session (a running app or controller).
- If no live session exists anywhere above, the `.fdb` in the current directory is still read when present. A leftover `device.txt` from a dead session in the current directory is therefore still honored (and fails if that simulator is shut down), while the same leftover one level down in a subdirectory is skipped.

**Stale session.** If a dead session keeps pointing at the wrong simulator, run `fdb kill` (it removes `.fdb/device.txt`), delete `.fdb/`, or pass `--device <udid>`.

**`--device` position.** `--device` goes after the subcommand and action, not before them:

```bash
fdb simulator status-bar override --time 9:41 --device <udid>
fdb simulator appearance dark --device <udid>
```

`fdb simulator --device <udid> appearance dark` is not supported.

With two simulators booted, target the one your app runs on:

```bash
fdb --session-dir path/to/.fdb simulator status-bar override --time 9:41   # session's simulator
fdb simulator appearance dark --device <udid>                              # explicit simulator
```

With more than one booted simulator and neither a session simulator nor `--device`, the command fails and lists them:

```
ERROR: Multiple booted iOS simulators and no fdb session simulator to choose from. Pass --device <udid> with one of:
  <UDID> (<name>)
  <UDID> (<name>)
```

A session simulator that is not booted fails with `ERROR: The session simulator <UDID> (<name>) is not booted (state: Shutdown). Boot it, or target another booted simulator with --device <udid>.` With none booted the command fails with `ERROR: No booted iOS simulator. Boot one with: xcrun simctl boot <udid>`.

## Best practices

- **Override the status bar before every App Store screenshot.** Use `9:41`, full battery, full signal — this is the Apple-standard marketing time. Run `fdb simulator status-bar clear` to restore after.
- **Test dark mode before shipping.** Run through your key screens with `fdb simulator appearance dark`. Many colour and contrast bugs only appear in dark mode.
- **Test large text before shipping.** Run `fdb simulator text-size extra-extra-extra-large` and check for layout overflows, truncated labels, and clipped buttons. Accessibility text sizes frequently expose fixed-height containers.
- **Use `fdb simulator defaults write` to toggle feature flags during development** instead of rebuilding. Write the flag, hot-reload, verify, reset — much faster than rebuilding for each toggle.
- **Use `fdb simulator push` to test notification-deep-link flows** without needing a real push backend. Set the `deeplink` payload field to your custom URL scheme to exercise end-to-end navigation.
- **Use `fdb simulator location set` to test geo-dependent features** without physically moving. Test edge cases: international coordinates, coordinates at permission boundaries, 0,0 (null island).

## Appearance (dark / light mode)

```bash
fdb simulator appearance dark
fdb simulator appearance light
fdb simulator appearance get    # → APPEARANCE=dark
```

Changes affect all apps system-wide instantly.

## Dynamic Type size

```bash
fdb simulator text-size extra-small
fdb simulator text-size small
fdb simulator text-size medium
fdb simulator text-size large             # system default
fdb simulator text-size extra-large
fdb simulator text-size extra-extra-large
fdb simulator text-size extra-extra-extra-large
fdb simulator text-size accessibility-medium
fdb simulator text-size accessibility-large
fdb simulator text-size accessibility-extra-large
fdb simulator text-size accessibility-extra-extra-large
fdb simulator text-size accessibility-extra-extra-extra-large
fdb simulator text-size get              # → TEXT_SIZE=large
```

Affects all apps system-wide. Reset with `fdb simulator text-size large`.

## Status bar

```bash
# Override for clean screenshots
fdb simulator status-bar override \
  --time "9:41" \
  --battery-state charged \
  --battery-level 100 \
  --wifi-bars 3 \
  --cellular-bars 4 \
  --operator "Carrier"

# Restore to real status bar
fdb simulator status-bar clear
```

## Location simulation

```bash
fdb simulator location set 48.8584,2.2945    # set fixed location (Eiffel Tower)
fdb simulator location route "Freeway Drive" # animate along a named route
fdb simulator location route "City Run"
fdb simulator location clear                 # stop simulation, use real location
```

## Push notifications

Requires notification permission granted in the app.

```bash
cat > /tmp/push.apns <<'EOF'
{
  "aps": {
    "alert": { "title": "Hello", "body": "Test notification" },
    "sound": "default"
  },
  "deeplink": "myapp://some/path"
}
EOF

fdb simulator push /tmp/push.apns                               # auto-detects bundle ID from session
fdb simulator push --bundle-id com.example.app /tmp/push.apns  # explicit bundle ID
```

## NSUserDefaults

Read/write/delete app settings without rebuilding. Useful for toggling feature flags and overriding configuration during development.

```bash
fdb simulator defaults write --bundle-id com.example.app featureFlag "true"              # string (default)
fdb simulator defaults write --bundle-id com.example.app featureFlag true --type bool    # string|int|float|bool
fdb simulator defaults read  --bundle-id com.example.app featureFlag   # → true
fdb simulator defaults read  --bundle-id com.example.app               # → all defaults as JSON
fdb simulator defaults delete --bundle-id com.example.app featureFlag
```

## System prompts and the software keyboard

`fdb native-tap` taps system UI on the iOS simulator. It injects the touch through the simulator's HID stack, so it reaches SpringBoard prompts that run outside the app: permission prompts, "Open in <App>?" URL confirmations, the paste prompt. Tap a prompt button by its label:

```bash
fdb native-tap --text Allow          # notification or permission prompt
fdb native-tap --text "Don't Allow"  # curly quotes in the prompt match straight ones
fdb native-tap --text Open           # "Open in <App>?"
```

If you don't know the label, ask for one that doesn't exist with `--timeout 1`; the error lists the visible labels. `--at x,y` taps by coordinates instead: points in the current screen orientation, the same as `fdb tap --at` and `fdb describe`, in portrait or landscape. Screenshot pixels must be converted to points first (see `fdb skill interact`). `fdb tap` still injects inside the app process and can't reach these prompts.

Still, avoid the prompt when you can:

- **Permission prompts:** run `fdb grant-permission <perm>` BEFORE the app requests it (pass `--bundle` and `--device` to do it before launch). When you know the permission, this is more reliable than tapping the prompt. Covers what `xcrun simctl privacy` covers: location, location-always, photos, photos-add, camera, contacts, contacts-read, microphone, calendar, reminders, motion, media-library, siri. A grant can terminate the running app; relaunch afterwards. See `fdb skill data`.
- **Notification prompt:** `simctl privacy` has no notifications service, so `fdb grant-permission notifications` fails on the iOS simulator with `ERROR: 'notifications' on ios-simulator requires an external tool`. Tap "Allow" with `fdb native-tap --text Allow`, skip the prompt in the app's debug build, or grant it with the external tool the error names.
- **Paste prompt** ("would like to paste from CoreSimulator-Bridge"): `fdb native-tap --text "Allow Paste"` taps it, but you rarely need to paste. `fdb input` sets the field text directly.
- **System photo picker:** add a debug-only test hook in the app (e.g. a VM extension called with `fdb ext call`) that injects a picked file. Driving the picker by coordinates is fragile.
- **Photos grant:** `fdb grant-permission photos` prints `WARNING: Photos permission via simctl is unreliable on iOS simulator.` The app may still prompt or report denied; tap the prompt with `fdb native-tap` if it does.

If native-tap prints `WARNING: iOS simulator HID tap unavailable (...)`, it fell back to an in-process tap that can't reach these prompts. The reason in the warning says what failed (it needs Xcode and `xcrun swiftc`). `--text` never falls back; it fails with `ERROR: native-tap --text needs the iOS simulator accessibility API, which is not available (...)`.

**Software keyboard.** Simulator connects the Mac keyboard as a hardware keyboard by default (I/O > Keyboard > Connect Hardware Keyboard, Shift+Cmd+K). With it on, iOS shows no on-screen keyboard, so `MediaQuery.viewInsets.bottom` stays 0 and layouts that react to keyboard insets (bottom-pinned inputs, padding, scroll-into-view) don't change. Don't treat that as a device-accurate result.

- `fdb input` and `fdb input --action <name>` need no keyboard.
- To show the keyboard, use I/O > Keyboard > Toggle Software Keyboard (Cmd+K) in Simulator. fdb has no command for this. Use `fdb input` for text, not `native-tap`.

## Output tokens

- `APPEARANCE=dark|light`
- `TEXT_SIZE=<size>`
- `STATUS_BAR_OVERRIDDEN` / `STATUS_BAR_CLEARED`
- `LOCATION_SET LAT=<lat> LON=<lon>`
- `LOCATION_ROUTE=<scenario>`
- `LOCATION_CLEARED`
- `PUSH_SENT BUNDLE_ID=<id>`
- `DEFAULTS_WRITTEN KEY=<key> VALUE=<value>`
- `DEFAULTS_DELETED KEY=<key>`
''',
  'SKILL.md': r'''
---
name: using-fdb
description: Uses fdb (Flutter Debug Bridge) CLI to interact with running Flutter apps on devices and simulators. Launches or attaches to apps, hot reloads, screenshots, reads app logs (`fdb logs`) and native system logs (`fdb syslog` — Android logcat, iOS syslog, macOS log), fetches OS-level crash records (`fdb crash-report` — jetsam, LMK, native .ips), inspects widget trees, describes screens including off-screen GridView/ListView children, taps/inputs/scrolls/swipes/navigates, taps system dialogs and permission prompts (`fdb native-tap`), forces garbage collection (`fdb gc`), and grants/revokes/resets runtime permissions (`fdb grant-permission`). Use when launching or attaching to a Flutter app on device (including apps started outside fdb via Xcode/simctl/adb), hot reloading, taking screenshots, reading app or native system logs, diagnosing native crashes (jetsam, LMK), fetching post-mortem crash reports, inspecting or describing the UI, interacting with widgets via fdb, forcing a GC to disambiguate live-retained vs unreachable-but-uncollected memory, or pre-granting runtime permissions before automated tests.
license: MIT
compatibility: opencode
---

## Overview - skill version 1.15.2

> **Version check:** Run `fdb --version`. Expected: `fdb 1.15.2`. This skill may describe unreleased branch behavior.
> Update: `dart pub global activate --source git https://github.com/andrzejchm/fdb.git`

## Install

```bash
dart pub global activate --source git https://github.com/andrzejchm/fdb.git
```

Verify: `fdb status`

## fdb_helper setup (required for in-app UI/data commands)

The `describe`, `tap`, `double-tap`, `longpress`, `input`, `scroll`, `scroll-to`, `wait`, `swipe`, `swipe-path`, `back`, `clean`, and `shared-prefs` commands require `fdb_helper` in the Flutter app under test. Some platform screenshot fallbacks also use it. Adding `fdb_helper` also enables automatic VM service URI discovery for `fdb attach` on Android and iOS — no manual `--debug-url` needed.

**`pubspec.yaml`:**
```yaml
dev_dependencies:
  fdb_helper: ^1.15.2
```

**`main.dart`:**
```dart
import 'package:fdb_helper/fdb_helper.dart';
import 'package:flutter/foundation.dart';

void main() {
  if (!kReleaseMode) {
    FdbBinding.ensureInitialized();
  }
  runApp(MyApp());
}
```

After adding `fdb_helper`, run `flutter pub get` and relaunch the app.

## Command index

Run `fdb skill <topic>` to print full docs, flags, output tokens, and best practices for a topic.

| Topic | Commands | Run |
|-------|----------|-----|
| **launch** | `devices`, `launch`, `attach`, `doctor`, `reload`, `restart`, `status`, `kill`, `deeplink` | `fdb skill launch` |
| **interact** | `screenshot`, `tree`, `describe`, `select`, `selected`, `native-tap` (`--at x,y` / `--text <label>`; system dialogs and permission prompts, Android + iOS simulator), `native-swipe` (OS panels; `--from x,y --to x,y --duration ms`), `native-button` (`home` / `lock`; hardware press), `tap`, `longpress`, `double-tap`, `input` (any text input incl. flutter_quill; `--action send`), `scroll`, `scroll-to`, `swipe`, `swipe-path`, `back` | `fdb skill interact` |
| **data** | `shared-prefs`, `clean`, `ext`, `grant-permission` | `fdb skill data` |
| **diagnostics** | `logs`, `syslog`, `crash-report` + websocat fallback | `fdb skill diagnostics` |
| **memory** | `mem`, `gc`, `heap` | `fdb skill memory` |
| **simulator** | `simulator` (appearance, text-size, status-bar, location, push, defaults) | `fdb skill simulator` |

## Session directory

All state lives in `<project>/.fdb/`. fdb auto-resolves by walking up from CWD — no need to `cd` to the project root. Key files: `logs.txt`, `vm_uri.txt`, `platform.txt`, `app_id.txt`, `screenshot.png`. Full reference: `fdb skill launch`.

## Caveats

- `fdb native-button home` / `fdb native-button lock` presses one OS hardware button
  on the recorded Android device or iOS simulator, without contacting Flutter.
  Home is not universal unlock. Lock presses power/lock and may sleep or wake;
  it cannot unlock passcodes. Inspect OS state before another press. Uncertain
  delivery fails without retry. See `fdb skill interact`.

- `--session-dir` is a global option and goes BEFORE the command: `fdb --session-dir $S input "x"`. `fdb input --session-dir $S "x"` fails with `ERROR: Could not find an option named "--session-dir".` (or `ERROR: No .fdb/ session found.` if CWD has no session).
- `fdb doctor` takes no options, so no `--device`; it reads the device from the session. `fdb doctor --device X` fails with `ERROR: Could not find an option named "--device".`
- Use fdb before raw `xcrun simctl`, `idb`, or `adb`: `fdb grant-permission` (privacy grant/revoke/reset), `fdb simulator push|location|appearance|text-size|status-bar|defaults` (targets the session's simulator, else the only booted one; with several booted, pass `--device <udid>`), `fdb clean` (app files), `fdb deeplink <url>`. See `fdb skill data`, `fdb skill simulator`, `fdb skill launch`.
- `fdb native-tap --at x,y` on the iOS simulator injects a real touch through the simulator's HID stack, so it taps SpringBoard prompts (permission prompts, "Open in <App>?", the paste prompt) in any app. `fdb native-tap --text Allow` taps a prompt button by its label, with no coordinates; it reads the simulator's accessibility tree. Coordinates are points in the current screen orientation, the same as `fdb tap --at` and `fdb describe`, in portrait or landscape. `fdb screenshot` pixels are not points: the image is downscaled to 1200px on its longest side, so convert them first (see `fdb skill interact`). It can't type; use `fdb input` for text entry. If it prints `WARNING: iOS simulator HID tap unavailable`, it fell back to an in-process tap that can't reach system prompts.
- `fdb native-tap` on Android takes physical pixels. Pass the logical pixels `fdb tap`/`describe` print with `--logical`. `fdb native-tap --text "<label>"` taps a native element (a system permission button) by text, content-desc or resource-id. If it fails with `ERROR: Android blocked input injection (INJECT_EVENTS)`, the user has to turn on the Developer options switch the error names. See `fdb skill interact`.
- `fdb native-swipe --from x,y --to x,y --duration <ms>` swipes OS UI on the recorded session device, including Notification Center and Control Center, while Flutter is backgrounded or unresponsive. All flags required; duration is 1-60000 integer ms. iOS simulator coordinates are points; Android coordinates are physical pixels, in the current orientation. Success: `NATIVE_SWIPED=<platform> FROM=x,y TO=x,y DURATION_MS=ms`. Physical iOS and desktop targets are unsupported. See `fdb skill interact` for coordinate conversion and partial-delivery behavior.
- When you know which permission the app will ask for, pre-grant it with `fdb grant-permission` before the app asks instead of tapping the prompt (location, photos, camera, contacts, microphone, calendar, ...; NOT notifications, which `simctl privacy` doesn't cover). Use `fdb input` instead of pasting, and an app test hook instead of the system photo picker. Details: `fdb skill simulator`.
- The iOS simulator connects the Mac keyboard as a hardware keyboard by default, so no software keyboard appears and `MediaQuery.viewInsets.bottom` stays 0. Layouts that react to keyboard insets look different from a device. `fdb input` doesn't need a keyboard. To show it: Simulator menu I/O > Keyboard > Toggle Software Keyboard (Cmd+K).
- `@N` refs from `fdb describe` are IDs: a ref names one widget while it stays mounted, survives scrolling and rebuilds, and is never reused. When the widget is removed or replaced (navigation, a rebuilt list), the ref fails with `ERROR: @N is stale: ... Run fdb describe again.` and taps nothing. Run `fdb describe` again after navigation. Numbers are not 1..n.
- `Can't load Kernel binary: Invalid kernel binary format version` before fdb output, followed by `WARNING: fdb was activated with Dart X but 'dart' on PATH is Y`, means fdb was activated with a different Dart SDK than the `dart` on PATH (common with FVM). The command still ran; ignore the line. The user can remove it by running `dart pub global activate fdb` with the Dart they use. fdb doesn't change files in `~/.pub-cache`.
- `WARNING: App is not in the foreground (lifecycle=paused)` on `describe`/`screenshot` means another app (or the home screen) is in front. Output reflects the app's last frame, not the screen.
''',
};
