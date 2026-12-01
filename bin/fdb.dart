import 'dart:io';

import 'package:fdb/cli/adapters/attach_cli.dart';
import 'package:fdb/cli/adapters/launch_cli.dart';
import 'package:fdb/cli/binstub_sdk_check_cli.dart';
import 'package:fdb/cli/cli_command.dart';
import 'package:fdb/cli/command_dispatch.dart';
import 'package:fdb/cli/internal_entrypoints_cli.dart';
import 'package:fdb/constants.dart';
import 'package:fdb/core/app_died_exception.dart';

const usage = '''
Usage: fdb [--session-dir <path>] <command> [args]

Commands:
  attach      Attach to an already-running Flutter app
               --device <id>       (required) target device/simulator ID
               --project <path>    Flutter project root (default: CWD)
               --flavor <name>     Build flavor used for app id metadata
               --app-id <id>       Package name / bundle id to disambiguate
               --debug-url <url>   Dart VM service URL from Xcode/logs
               --target <file>     Entry-point file used by flutter attach
               --flutter-sdk <path> Path to Flutter SDK root
               --timeout <seconds> Wait for the app to attach (default: 300)
               --verbose           Pass --verbose to flutter attach
               -i, --interactive   Start an fdb REPL after attaching
  devices     List connected devices
  deeplink    Open a deep link URL on the device
               --device <id>       Simulator UDID or Android serial (default: session device)
  launch      Launch a Flutter app
               --device <id>       (required) target device/simulator ID
               --project <path>    Flutter project root (default: CWD)
               --flavor <name>     Build flavor
               --target <file>     Entry-point file (default: lib/main.dart)
               --flutter-sdk <path> Path to Flutter SDK root
               --timeout <seconds> Wait for the app to start (default: 600)
               --dart-define <k=v> Pass through to flutter run (repeatable)
               --dart-define-from-file <path>
                                   Pass through to flutter run (repeatable)
               --verbose           Pass --verbose to flutter run; full output
                                   is captured in .fdb/logs.txt
               -i, --interactive   Start an fdb REPL after launching
  reload      Hot reload the running app
  restart     Hot restart the running app
  screenshot  Take a device screenshot
  logs        Get filtered app logs
  syslog      Read native system logs (Android logcat, iOS syslog, macOS log)
  crash-report Fetch the most recent OS-level crash record for the app
               --app-id <id>       Bundle id / package name (auto from .fdb/app_id.txt)
               --last <duration>   Time window to search (default: 1h)
               --all               Return all crash records in the window
  tree        Get the widget tree
  describe    Describe the current screen (interactive elements + text)
  doctor      Check app, VM service, fdb_helper, platform tools, and device state
  grant-permission <perm> [--revoke] [--reset] [--reset-all] [--bundle <id>]
               Grant, revoke, or reset a runtime permission
               iOS sim: xcrun simctl privacy; Android: adb pm grant/revoke
               macOS: reset only (tccutil); physical iOS/Windows/Linux: unsupported
  native-tap  Tap native (non-Flutter) UI by coordinates or by label (Android, iOS simulator)
  native-button home|lock Press OS hardware button on session Android device / iOS simulator
               Home is not universal unlock; lock presses power/lock (may sleep or wake)
  native-swipe Swipe OS UI on the session device (Android, iOS simulator)
               --from x,y --to x,y --duration <ms> (all required; 1-60000 ms)
               iOS points / Android physical pixels, current orientation; no VM required
  tap         Tap a widget by selector, coordinates, or @N ref from describe
  longpress   Long-press a widget by selector, coordinates, or @N ref
  double-tap  Double-tap a widget by selector, coordinates, or @N ref
  input       Enter text into a field (TextField or any TextInputClient,
              e.g. flutter_quill); focused field unless a selector is given
               --action <name>     Send an IME action after the text, or alone
                                   (send, done, newline, go, search, next, ...)
  scroll      Scroll in a direction
  scroll-to   Scroll until a widget (selector or @N ref) is visible
  wait        Wait until a widget or route changes state
  swipe       Swipe a widget or screen (PageView, Dismissible)
               --precision <n>     Max pixel gap between move events (default: 8.0)
  swipe-path  Swipe along a multi-point path of screen coordinates
               --points <list>     (required) semicolon-separated x,y pairs
                                   (e.g. "10,10;15,40;40,55")
               --precision <n>     Max pixel gap between move events (default: 8.0)
  back        Navigate back (Navigator.maybePop)
  clean       Clear app cache and data directories (requires fdb_helper)
  shared-prefs get|get-all|set|remove|clear SharedPreferences (requires fdb_helper)
  ext         list|call VM service extensions registered by the running app
  select      Toggle widget selection mode
  selected    Get the currently selected widget
  mem         Inspect heap usage; subcommands: native, profile, diff
               native       Run platform-native memory tool (dumpsys / footprint / vmmap)
                              --app-id <id>    Bundle id / package name (Android; auto from .fdb/app_id.txt)
                              --pid <pid>      PID override (iOS sim / macOS; auto from .fdb/fdb.app_pid)
                              --tool <name>    Tool selection (platform default if omitted)
  gc          Force a full garbage collection across all isolates
               --json              Output KEY=value tokens (HEAP_BEFORE, HEAP_AFTER, HEAP_DELTA)
  heap        Heap operations; subcommands: dump
               heap dump --output <file>
                                   Capture a DevTools-loadable heap snapshot
                                   --no-gc     Skip pre-snapshot garbage collection
                                   --isolate <id>  Target a specific isolate
  status      Check if the app is running
  kill        Stop the running app
  simulator   iOS simulator command palette (appearance, push, location, etc.; --device <udid>)
  skill       Print the AI agent skill file (SKILL.md)

Global options:
  --session-dir <path>  Use this .fdb/ session directory instead of auto-resolving
  --version             Print the fdb version
''';

Future<void> main(List<String> args) async {
  await runInternalEntrypointIfRequested(args);
  runBinstubSdkCheckCli();

  if (args.isEmpty) {
    stderr.writeln(usage);
    exit(1);
  }

  if (args[0] == '--help' || args[0] == '-h') {
    stdout.write(usage);
    exit(0);
  }

  // Strip global flags before the command word.
  var remaining = args.toList();
  String? explicitSessionDir;

  while (remaining.isNotEmpty && remaining[0].startsWith('-')) {
    if (remaining[0] == '--session-dir' && remaining.length > 1) {
      explicitSessionDir = remaining[1];
      remaining = remaining.sublist(2);
    } else if (remaining[0] == '--version' || remaining[0] == '-v') {
      stdout.writeln('fdb $version');
      exit(0);
    } else {
      // Unknown global flag — leave it for the command to handle or reject.
      break;
    }
  }

  if (remaining.isEmpty) {
    stderr.writeln(usage);
    exit(1);
  }

  final commandName = remaining[0];

  final commandArgs = remaining.sublist(1);

  // Resolve session directory.
  // `launch` and `attach` manage their own session dirs via --project; skip auto-resolution.
  // `--help` / `-h` is also session-agnostic — adapters print parser.usage
  // without needing a session.
  // All other commands benefit from walking up to find an active .fdb/.
  final wantsHelp = commandArgs.contains('--help') || commandArgs.contains('-h');
  // `fdb mem diff` is pure file I/O — no VM connection required.
  final command = CliCommand.fromWireName(commandName);
  if (command == null) {
    stderr.writeln('ERROR: Unknown command: $commandName');
    exit(1);
  }

  final isMemDiff = command == CliCommand.mem && commandArgs.isNotEmpty && commandArgs[0] == 'diff';
  // Commands that manage their own session dir or must run even on unhealthy sessions.
  const sessionResolutionExempt = {
    CliCommand.attach,
    CliCommand.launch,
    CliCommand.devices,
    CliCommand.skill,
  };
  // Commands that run against a potentially dead/missing session (soft-fail on null).
  // `simulator` is here so `--session-dir` / CWD walk-up pick the session's device
  // (`.fdb/device.txt`) when targeting a simulator, yet it still works without a session.
  // `deeplink` likewise works without a session when given `--device`; with neither,
  // its adapter reports the missing session.
  const sessionSoftFail = {
    CliCommand.nativeButton,
    CliCommand.nativeSwipe,
    CliCommand.simulator,
    CliCommand.deeplink,
    CliCommand.status,
    CliCommand.doctor,
    CliCommand.crashReport,
    CliCommand.grantPermission,
    CliCommand.kill,
  };
  if (!sessionResolutionExempt.contains(command) && !wantsHelp && !isMemDiff) {
    if (explicitSessionDir != null) {
      initSessionDirFromPath(explicitSessionDir);
      if (FileSystemEntity.typeSync(sessionDirPath, followLinks: false) != FileSystemEntityType.notFound) {
        try {
          ensureSessionDir();
        } on FileSystemException catch (e) {
          stderr.writeln('ERROR: ${e.message}');
          exit(1);
        }
      }
    } else {
      final String? resolved;
      try {
        resolved = resolveSessionDir();
      } on FileSystemException catch (e) {
        stderr.writeln('ERROR: ${e.message}');
        exit(1);
      }
      if (!sessionSoftFail.contains(command) && resolved == null) {
        stderr.writeln(
          'ERROR: No .fdb/ session found. Run from the project root or pass --session-dir <path>.',
        );
        exit(1);
      }
    }
  }

  try {
    final exitCode = switch (command) {
      CliCommand.attach => await runAttachCli(commandArgs, sessionDir: explicitSessionDir),
      CliCommand.launch => await runLaunchCli(commandArgs, sessionDir: explicitSessionDir),
      _ => await runFdbCommand(command, commandArgs),
    };
    exit(exitCode);
  } on AppDiedException catch (e) {
    formatAppDied(e);
    exit(1);
  } catch (e) {
    stderr.writeln('ERROR: $e');
    exit(1);
  }
}
