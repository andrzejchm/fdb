import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fdb/constants.dart';
import 'package:fdb/core/commands/launch/launch_models.dart';
import 'package:fdb/core/flutter_binary.dart';
import 'package:fdb/core/process_utils.dart';
import 'package:fdb/src/controller/fdb_controller.dart'
    show
        AppDiedException,
        ControllerCommand,
        ControllerCommandFailed,
        ControllerUnavailable,
        controllerShutdownTimeout,
        getVmFromUri,
        internalControllerFlag,
        isDartVmExecutable,
        isStandaloneFdbExecutable,
        sendControllerCommand;

export 'package:fdb/core/commands/launch/launch_models.dart';

typedef ProcessRunner = Future<ProcessResult> Function(
  String executable,
  List<String> arguments,
);

// ---------------------------------------------------------------------------
// Public entry point
// ---------------------------------------------------------------------------

void _noop(String _) {}

/// Launches a Flutter app as a detached background process and waits for the
/// VM service URI to appear in the log.
///
/// Progress messages are emitted via [onProgress]. Warnings are prefixed with
/// "WARNING: " so adapters can route them to the appropriate output channel.
///
/// Never throws. All error conditions are represented as sealed result cases.
Future<LaunchResult> launchApp(
  LaunchInput input, {
  void Function(String) onProgress = _noop,
}) async {
  try {
    final device = input.device;
    final project = input.project ?? Directory.current.path;
    final flavor = input.flavor;
    final target = input.target;
    final flutterSdk = input.flutterSdk;
    final verbose = input.verbose;
    final dartDefines = input.dartDefines;
    final dartDefineFromFiles = input.dartDefineFromFiles;
    String? deviceLabel;

    if (device == null) return const LaunchMissingDevice();
    onProgress('launch: preparing session');

    initLaunchSession(project: project, sessionDir: input.sessionDir);
    // Creates (or re-secures) the .fdb/ session directory before any cleanup.
    await replacePreviousSession(stopApp: true, onProgress: onProgress);

    ensureGitignored(project);
    File(deviceFile).writeAsStringSync(device);
    writeProjectPath(project);

    // Resolve the flutter binary: explicit --flutter-sdk, FVM auto-detect, or PATH.
    final flutter = resolveFlutterBinary(
      project,
      explicitSdk: flutterSdk,
      onWarning: onProgress,
    );

    // Resolve and persist the target platform + emulator flag for this device.
    // Used by `fdb screenshot` to dispatch to the correct capture backend.
    // Non-fatal: screenshot falls back to the old heuristic if this fails.
    deviceLabel = await writePlatformInfoForLaunch(device, flutter);

    // Persist the app bundle id / package name for later use by crash-report.
    // Non-fatal: crash-report will ask the user for --app-id if this fails.
    writeAppIdFromProjectForLaunch(project, flavor: flavor);

    final controllerLaunch = resolveControllerLaunch();

    final controllerArgs = buildLaunchControllerArgs(
      controllerLaunch.arguments,
      sessionDir: ensureSessionDir(),
      project: project,
      device: device,
      flutter: flutter,
      flavor: flavor,
      target: target,
      dartDefines: dartDefines,
      dartDefineFromFiles: dartDefineFromFiles,
      verbose: verbose,
    );

    late final Process controllerProcess;
    try {
      onProgress('launch: starting controller');
      controllerProcess = await Process.start(
        controllerLaunch.executable,
        controllerArgs,
        mode: ProcessStartMode.detached,
      );
    } on ProcessException catch (e) {
      return LaunchLauncherFailed(e.toString());
    }
    File(controllerPidFile).writeAsStringSync(controllerProcess.pid.toString());

    // Guard against Ctrl-C / SIGTERM during the poll loop: kill the controller
    // so it does not linger as an orphan after the fdb process exits.
    final sigintSub = ProcessSignal.sigint.watch().listen((_) {
      try {
        Process.killPid(controllerProcess.pid, ProcessSignal.sigterm);
      } catch (_) {}
      exit(1);
    });
    // ProcessSignal.sigterm.watch() throws a synchronous SignalException on
    // Windows (sigterm/sigusr1/sigusr2/sigwinch are not watchable there).
    // Skip it on Windows; sigint (Ctrl-C) above still works.
    final sigtermSub = Platform.isWindows
        ? null
        : ProcessSignal.sigterm.watch().listen((_) {
            try {
              Process.killPid(controllerProcess.pid, ProcessSignal.sigterm);
            } catch (_) {}
            exit(1);
          });

    // Poll log file for VM service URI.
    final stopwatch = Stopwatch()..start();
    var lastHeartbeat = 0;
    var reportedLogLines = 0;
    String? vmUri;
    onProgress('launch: starting Flutter on ${deviceLabel ?? 'device $device'}');

    try {
      while (stopwatch.elapsed.inSeconds < input.timeoutSeconds) {
        await Future<void>.delayed(const Duration(milliseconds: pollIntervalMs));

        // Heartbeat so the caller knows we're not stuck.
        final elapsedSeconds = stopwatch.elapsed.inSeconds;
        if (elapsedSeconds ~/ heartbeatIntervalSeconds > lastHeartbeat) {
          lastHeartbeat = elapsedSeconds ~/ heartbeatIntervalSeconds;
          onProgress(
            'launch: still waiting for VM service (${elapsedSeconds}s elapsed)',
          );
        }

        // Check if the controller process died unexpectedly.
        if (!isProcessAlive(controllerProcess.pid)) {
          final logExists = File(logFile).existsSync();
          if (logExists) {
            return LaunchProcessDied(fullLog: readTextTolerant(logFile));
          } else {
            return const LaunchProcessDied(noLogFile: true);
          }
        }

        if (!File(logFile).existsSync()) continue;

        final lines = readLinesTolerant(logFile);
        if (lines.length > reportedLogLines) {
          for (final line in lines.skip(reportedLogLines)) {
            final progress = _progressFromLogLine(line);
            if (progress != null) {
              onProgress(progress);
            }
          }
          reportedLogLines = lines.length;
        }

        vmUri = readVmUri();
        if (vmUri != null && vmUri.isNotEmpty) break;
      }

      if (vmUri == null) {
        return LaunchTimeout(tailLogLines: readLogTail());
      }

      final pid = await resolveLaunchPid(vmUri);

      return LaunchSuccess(
        vmServiceUri: vmUri,
        pid: pid,
        logFilePath: logFile,
      );
    } finally {
      await sigintSub.cancel();
      await sigtermSub?.cancel();
    }
  } catch (e) {
    return LaunchError(e.toString());
  }
}

List<String> buildLaunchControllerArgs(
  List<String> controllerEntrypointArgs, {
  required String sessionDir,
  required String project,
  required String device,
  required String flutter,
  String? flavor,
  String? target,
  required List<String> dartDefines,
  required List<String> dartDefineFromFiles,
  required bool verbose,
}) =>
    [
      ...controllerEntrypointArgs,
      '--session-dir',
      sessionDir,
      '--project',
      project,
      '--device',
      device,
      '--flutter',
      flutter,
      if (flavor != null) ...['--flavor', flavor],
      if (target != null) ...['--target', target],
      for (final define in dartDefines) ...['--dart-define', define],
      for (final file in dartDefineFromFiles) ...['--dart-define-from-file', file],
      if (verbose) '--verbose',
    ];

/// Reads the app or flutter-tools PID written during launch.
///
/// Returns null until one of the expected PID files holds a valid PID.
int? readLaunchPid() => readAppPid() ?? readPid();

/// Resolves the PID to report once the VM service at [vmUri] is up.
///
/// Prefers the PID files written by the controller. If none is there yet, asks
/// the VM service directly through [queryVmPid] and saves the answer to
/// [appPidFile] so `fdb status` reports the same PID. A PID of 0 or less
/// (DWDS on web reports -1) counts as unknown. Returns null when neither
/// source knows the PID.
Future<int?> resolveLaunchPid(
  String vmUri, {
  Future<int?> Function(String vmUri) queryVmPid = queryVmPidFromUri,
}) async {
  final pid = readLaunchPid();
  if (pid != null && pid > 0) return pid;

  final int? vmPid;
  try {
    vmPid = await queryVmPid(vmUri);
  } catch (_) {
    return null;
  }
  if (vmPid == null || vmPid <= 0) return null;

  try {
    File(appPidFile).writeAsStringSync(vmPid.toString());
  } catch (_) {
    // Not fatal: the PID is still reported, status just cannot reuse it.
  }
  return vmPid;
}

/// Reads the app process PID from the VM service at [vmUri].
///
/// Runs after launch / attach already saw the VM service come up, so it uses
/// a short timeout (1 s each for connect and `getVM`) to avoid running far past
/// `--timeout` when the VM service hangs.
Future<int?> queryVmPidFromUri(String vmUri) async {
  final vm = await getVmFromUri(vmUri, timeout: const Duration(seconds: 1));
  return vm?.pid;
}

/// Removes launch-owned session files before starting a new launch.
void cleanupLaunchSessionFiles() {
  for (final path in [
    pidFile,
    appPidFile,
    controllerPidFile,
    controllerPortFile,
    controllerTokenFile,
    logFile,
    logCollectorPidFile,
    logCollectorScript,
    vmUriFile,
    launcherScript,
    deviceFile,
    platformFile,
    appIdFile,
    projectPathFile,
  ]) {
    final file = File(path);
    if (file.existsSync()) {
      file.deleteSync();
    }
  }
}

/// Returns the last [count] lines of the session log, decoded tolerantly.
List<String> readLogTail({int count = 10}) {
  final lines = readLinesTolerant(logFile);
  return lines.length > count ? lines.sublist(lines.length - count) : lines;
}

/// Stops what the previous session in the current session dir left behind and
/// removes its files, so a new `launch` / `attach` can start cleanly.
///
/// A dead session (see [isPreviousSessionStale]) has its leftover controller,
/// flutter tool and log collector processes terminated and waited for, and a
/// single `WARNING:` line is reported through [onProgress]. A live session is
/// replaced: with [stopApp] its app is first stopped through the controller
/// (the `app.stop` path `fdb kill` uses), then its controller and log
/// collector receive SIGTERM.
///
/// On SIGTERM the controller stops its `flutter run` / `flutter attach` child
/// before exiting (on mobile targets the app keeps running, verified on the
/// iOS simulator; desktop and web are not verified), so it gets
/// [controllerShutdownTimeout] before SIGKILL. `fdb launch` passes
/// [stopApp] because it starts the app again anyway; `fdb attach` does not,
/// as it may be attaching to the very app the previous session ran.
///
/// Stopping a hung session can take up to about 30 s, so progress lines
/// prefixed with [progressPrefix] (`launch` / `attach`) are reported through
/// [onProgress] before each wait.
Future<void> replacePreviousSession({
  bool stopApp = false,
  String progressPrefix = 'launch',
  void Function(String) onProgress = _noop,
}) async {
  ensureSessionDir();
  if (await isPreviousSessionStale()) {
    final controllerPid = readControllerPid();
    if (controllerPid != null) {
      if (isProcessAlive(controllerPid)) onProgress('$progressPrefix: stopping previous session');
      await terminateProcess(controllerPid, timeout: controllerShutdownTimeout);
    }
    final pids = {readPid(), readLogCollectorPid()}.whereType<int>().where((pid) => pid != controllerPid);
    for (final pid in pids) {
      await terminateProcess(pid, timeout: const Duration(seconds: 3));
    }
    cleanupLaunchSessionFiles();
    onProgress('WARNING: Cleaned up a stale session (previous app or controller was no longer running)');
    return;
  }

  onProgress('$progressPrefix: stopping previous session');
  if (stopApp) {
    try {
      await sendControllerCommand(ControllerCommand.kill, timeout: const Duration(seconds: killTimeoutSeconds));
    } catch (_) {
      // Best effort: the controller is signalled below either way.
    }
  }

  final logCollectorPid = readLogCollectorPid();
  if (logCollectorPid != null && isProcessAlive(logCollectorPid)) {
    try {
      Process.killPid(logCollectorPid, ProcessSignal.sigterm);
    } catch (_) {}
  }
  final controllerPid = readControllerPid();
  if (controllerPid != null && isProcessAlive(controllerPid)) {
    onProgress('$progressPrefix: waiting for the previous session to exit');
    await terminateProcess(controllerPid, timeout: controllerShutdownTimeout);
  }
  cleanupLaunchSessionFiles();
}

/// True when the session dir records a previous run whose app PID is no
/// longer alive or whose controller does not answer a status request.
///
/// A session dir without PID / port / VM URI files is not considered stale:
/// there is nothing left running to clean up.
Future<bool> isPreviousSessionStale({
  Duration controllerTimeout = const Duration(seconds: 3),
}) async {
  final hasRuntimeState = [
    controllerPidFile,
    controllerPortFile,
    controllerTokenFile,
    pidFile,
    appPidFile,
    logCollectorPidFile,
    vmUriFile,
  ].any((path) => File(path).existsSync());
  if (!hasRuntimeState) return false;

  final appPid = readAppPid();
  if (appPid != null && !isAppPidAlive(appPid)) return true;

  try {
    await sendControllerCommand(ControllerCommand.status, timeout: controllerTimeout);
    return false;
  } on ControllerCommandFailed {
    // The controller answered, just not with success: it is alive.
    return false;
  } on ControllerUnavailable {
    return true;
  } on AppDiedException {
    return true;
  } on SocketException {
    return true;
  }
}

class ControllerLaunchCommand {
  const ControllerLaunchCommand(this.executable, this.arguments);

  final String executable;
  final List<String> arguments;
}

ControllerLaunchCommand resolveControllerLaunch({
  String? resolvedExecutable,
  Uri? scriptUri,
}) {
  final executable = resolvedExecutable ?? Platform.resolvedExecutable;

  if (isDartVmExecutable(executable)) {
    final localController = _findLocalControllerEntrypoint(
      scriptUri: scriptUri ?? Platform.script,
    );
    if (localController != null) {
      return ControllerLaunchCommand(
        executable,
        [localController],
      );
    }
    return const ControllerLaunchCommand('fdb-controller', []);
  }

  if (isStandaloneFdbExecutable(executable)) {
    return ControllerLaunchCommand(
      executable,
      const [internalControllerFlag],
    );
  }

  return const ControllerLaunchCommand('fdb-controller', []);
}

void initLaunchSession({
  required String project,
  String? sessionDir,
}) {
  if (sessionDir != null) {
    initSessionDirFromPath(sessionDir);
  } else {
    initSessionDir(project);
  }
}

String? _progressFromLogLine(String line) {
  final trimmed = line.trim();
  if (trimmed.isEmpty) return null;

  const prefixes = [
    'Resolving dependencies',
    'Downloading packages',
    'Got dependencies',
    'Launching ',
    'Running Gradle task',
    'Building Linux application',
    'Building macOS application',
    'Building Windows application',
    'Installing ',
    'Syncing files',
  ];

  for (final prefix in prefixes) {
    if (trimmed.startsWith(prefix)) {
      return 'flutter: $trimmed';
    }
  }

  if (trimmed.startsWith('✓ Built ')) {
    return 'flutter: $trimmed';
  }

  return null;
}

String? _findLocalControllerEntrypoint({required Uri scriptUri}) {
  if (!scriptUri.isScheme('file')) {
    return null;
  }

  final scriptDir = Directory.fromUri(scriptUri).parent;
  final packageRoot = scriptDir.parent;
  final controller = File('${packageRoot.path}/bin/controller.dart');
  final pubspec = File('${packageRoot.path}/pubspec.yaml');

  if (!controller.existsSync() || !pubspec.existsSync()) {
    return null;
  }

  try {
    final content = pubspec.readAsStringSync();
    if (!content.contains('name: fdb')) {
      return null;
    }
    return controller.path;
  } catch (_) {
    return null;
  }
}

// ---------------------------------------------------------------------------
// Platform info
// ---------------------------------------------------------------------------

/// Queries flutter devices --machine to find the targetPlatform, emulator flag,
/// and friendly name for [device].
///
/// Silently no-ops on any failure — screenshot falls back gracefully if the
/// platform file is absent.
Future<String?> writePlatformInfoForLaunch(
  String device,
  String flutter, {
  ProcessRunner processRunner = runProcessTolerant,
}) async {
  try {
    final result = await processRunner(flutter, ['devices', '--machine']);
    if (result.exitCode != 0) return null;

    final json = extractDevicesJson(result.stdout as String);
    if (json == null) return null;

    final List<dynamic> devices;
    try {
      devices = jsonDecode(json) as List<dynamic>;
    } catch (_) {
      return null;
    }

    for (final d in devices) {
      final map = d as Map<String, dynamic>;
      if (map['id'] == device) {
        final platform = map['targetPlatform'] as String?;
        final emulator = map['emulator'] as bool? ?? false;
        if (platform != null) writePlatformInfo(platform, emulator);
        return map['name'] as String? ?? device;
      }
    }
    return null;
  } on TimeoutException {
    return null;
  } catch (_) {
    // Non-fatal: screenshot will work without platform info.
    return null;
  }
}

// ---------------------------------------------------------------------------
// App id
// ---------------------------------------------------------------------------

/// Reads the app bundle id (iOS/macOS) or application id (Android) from the
/// project's native config files and persists it to [appIdFile].
///
/// Silently no-ops on any failure — crash-report falls back to --app-id flag.
void writeAppIdFromProjectForLaunch(String projectPath, {String? flavor}) {
  try {
    final platformInfo = readPlatformInfo();
    final platform = platformInfo?.platform ?? '';
    final isIos = platform.startsWith('ios');
    final isMacos = platform == 'macos' || platform.startsWith('darwin');
    final hasPlatformHint = isIos || isMacos || platform.startsWith('android');

    if (!hasPlatformHint) {
      final candidates = {
        ...[
          _readIosAppId(projectPath, flavor: flavor),
          _readMacosAppId(projectPath, flavor: flavor),
          _readAndroidAppId(projectPath, flavor: flavor),
        ].whereType<String>(),
      };

      if (candidates.length == 1) {
        writeAppId(candidates.single);
      }
      return;
    }

    final extractors = <String? Function()>[
      if (isIos) () => _readIosAppId(projectPath, flavor: flavor),
      if (isMacos) () => _readMacosAppId(projectPath, flavor: flavor),
      if (!isIos && !isMacos) () => _readAndroidAppId(projectPath, flavor: flavor),
      if (!isIos) () => _readIosAppId(projectPath, flavor: flavor),
      if (!isMacos) () => _readMacosAppId(projectPath, flavor: flavor),
    ];

    for (final extractor in extractors) {
      final id = extractor();
      if (id != null) {
        writeAppId(id);
        return;
      }
    }
  } catch (_) {
    // Non-fatal: crash-report will prompt for --app-id.
  }
}

String? _readIosAppId(String projectPath, {String? flavor}) {
  final file = File('$projectPath/ios/Runner/Info.plist');
  if (!file.existsSync()) return null;

  final id = _extractPlistBundleId(file.readAsStringSync());
  if (id != null) return id;

  if (flavor != null) {
    final flavoredXcconfig = _resolveXcconfigBundleId(
      '$projectPath/ios/Flutter/Debug-$flavor.xcconfig',
    );
    if (flavoredXcconfig != null) {
      return flavoredXcconfig;
    }
  }

  return _resolvePbxprojBundleId(
    '$projectPath/ios/Runner.xcodeproj/project.pbxproj',
    flavor: flavor,
  );
}

String? _readMacosAppId(String projectPath, {String? flavor}) {
  final file = File('$projectPath/macos/Runner/Info.plist');
  if (!file.existsSync()) return null;

  final id = _extractPlistBundleId(file.readAsStringSync());
  if (id != null) return id;

  if (flavor != null) {
    for (final path in [
      '$projectPath/macos/Flutter/Debug-$flavor.xcconfig',
      '$projectPath/macos/Runner/Configs/Debug-$flavor.xcconfig',
    ]) {
      final flavoredXcconfig = _resolveXcconfigBundleId(path);
      if (flavoredXcconfig != null) {
        return flavoredXcconfig;
      }
    }

    final flavoredPbxproj = _resolvePbxprojBundleId(
      '$projectPath/macos/Runner.xcodeproj/project.pbxproj',
      flavor: flavor,
    );
    if (flavoredPbxproj != null) {
      return flavoredPbxproj;
    }
  }

  return _resolveXcconfigBundleId('$projectPath/macos/Runner/Configs/AppInfo.xcconfig') ??
      _resolvePbxprojBundleId(
        '$projectPath/macos/Runner.xcodeproj/project.pbxproj',
        flavor: flavor,
      );
}

String? _readAndroidAppId(String projectPath, {String? flavor}) {
  for (final path in ['$projectPath/android/app/build.gradle.kts', '$projectPath/android/app/build.gradle']) {
    final file = File(path);
    if (!file.existsSync()) {
      continue;
    }

    final appId = _extractApplicationId(file.readAsStringSync(), flavor: flavor);
    if (appId != null) {
      return appId;
    }
  }

  return null;
}

/// Extracts `applicationId` or `namespace` from a Gradle build file.
String? _extractApplicationId(String content, {String? flavor}) {
  final defaultConfig = _extractGradleBlock(content, RegExp(r'\bdefaultConfig\b\s*\{'));
  final baseAppId = _extractGradleStringValue(defaultConfig ?? content, 'applicationId');
  final namespace = _extractGradleStringValue(content, 'namespace');
  if (flavor == null) {
    return baseAppId ?? namespace;
  }

  final productFlavors = _extractGradleBlock(content, RegExp(r'\bproductFlavors\b\s*\{'));
  final flavorBlock = productFlavors == null ? null : _extractFlavorGradleBlock(productFlavors, flavor);
  if (flavorBlock == null) {
    return baseAppId ?? namespace;
  }

  final buildTypes = _extractGradleBlock(content, RegExp(r'\bbuildTypes\b\s*\{'));
  final debugBlock = buildTypes == null ? null : _extractGradleBlock(buildTypes, RegExp(r'\bdebug\b\s*\{'));
  final buildTypeSuffix = debugBlock == null ? null : _extractGradleStringValue(debugBlock, 'applicationIdSuffix');

  final explicitFlavorAppId = _extractGradleStringValue(flavorBlock, 'applicationId');
  final flavorSuffix = _extractGradleStringValue(flavorBlock, 'applicationIdSuffix');
  if (explicitFlavorAppId != null) {
    final suffixes = [flavorSuffix, buildTypeSuffix].whereType<String>().join();
    return '$explicitFlavorAppId$suffixes';
  }

  final baseId = baseAppId ?? namespace;
  if (baseId == null) {
    return null;
  }

  final suffixes = [flavorSuffix, buildTypeSuffix].whereType<String>().join();
  return '$baseId$suffixes';
}

/// Extracts `CFBundleIdentifier` from an Info.plist file.
///
/// Returns the literal bundle ID when present. Returns null when the value is
/// an Xcode variable substitution (e.g. `$(PRODUCT_BUNDLE_IDENTIFIER)`) —
/// callers should then resolve via `_resolvePbxprojBundleId` or
/// `_resolveXcconfigBundleId`.
String? _extractPlistBundleId(String content) {
  final match = RegExp(
    r'<key>CFBundleIdentifier</key>\s*<string>([^<]+)</string>',
  ).firstMatch(content);
  if (match == null) return null;
  final value = match.group(1)!;
  // Skip unresolved Xcode variable substitutions like $(VAR) or ${VAR}.
  if (value.contains(r'$(') || value.contains(r'${')) return null;
  return value;
}

/// Reads `PRODUCT_BUNDLE_IDENTIFIER` for the main Runner target from an Xcode
/// `project.pbxproj` file.
///
/// Scans every `PRODUCT_BUNDLE_IDENTIFIER = ...` assignment and returns the
/// shortest value found. In standard Flutter projects the main app target's
/// bundle ID is shorter than test targets (which append suffixes such as
/// `.RunnerTests`), so the shortest value is the main app bundle ID.
/// Returns null when the file does not exist or contains no matching entry.
String? _resolvePbxprojBundleId(String pbxprojPath, {String? flavor}) {
  final f = File(pbxprojPath);
  if (!f.existsSync()) return null;
  final content = f.readAsStringSync();

  if (flavor != null) {
    final flavoredBundleId = _resolveFlavoredPbxprojBundleId(content, flavor);
    if (flavoredBundleId != null) {
      return flavoredBundleId;
    }
  }

  final matches = RegExp(
    r'PRODUCT_BUNDLE_IDENTIFIER\s*=\s*([A-Za-z0-9._-]+)\s*;',
  ).allMatches(content);

  String? best;
  for (final m in matches) {
    final id = m.group(1)!;
    // Prefer the shortest ID; in standard Flutter projects the main app target's bundle ID is shorter than test targets (which append .RunnerTests or similar).
    if (best == null || id.length < best.length) {
      best = id;
    }
  }
  return best;
}

/// Resolves the flavor-specific `PRODUCT_BUNDLE_IDENTIFIER` from a pbxproj
/// file.
///
/// Scans each `... = { ... }` block and keeps the shortest bundle id whose
/// block header contains the flavor name (case-insensitive). The header is
/// the line that opens the block, which in Xcode-generated pbxproj has the
/// form `XYZ /* Debug-<flavor> */ = {` and in trimmed fixtures has the form
/// `Debug-<flavor> = {`.
///
/// Wrapper blocks like `objects = { ... }` are correctly ignored: their
/// header does not contain the flavor, and the nested `name = "Debug-..."`
/// lines from child blocks are deliberately not consulted to avoid
/// matching the wrapper.
String? _resolveFlavoredPbxprojBundleId(String content, String flavor) {
  final flavorLower = flavor.toLowerCase();
  final blockStarts = RegExp(r'=\s*\{').allMatches(content);
  String? best;

  for (final blockStart in blockStarts) {
    final headerStart = content.lastIndexOf('\n', blockStart.start);
    final header = content.substring(headerStart == -1 ? 0 : headerStart + 1, blockStart.start).toLowerCase();
    if (!header.contains(flavorLower)) {
      continue;
    }

    final body = _extractBraceBody(content, blockStart.end - 1);
    if (body == null) {
      continue;
    }

    final bundleIdMatch = RegExp(
      r'PRODUCT_BUNDLE_IDENTIFIER\s*=\s*([A-Za-z0-9._-]+)\s*;',
    ).firstMatch(body);
    if (bundleIdMatch != null) {
      final id = bundleIdMatch.group(1)!;
      if (best == null || id.length < best.length) {
        best = id;
      }
    }
  }

  return best;
}

/// Reads `PRODUCT_BUNDLE_IDENTIFIER` from an Xcode `.xcconfig` file.
///
/// Used for macOS targets where the bundle ID is typically stored in
/// `macos/Runner/Configs/AppInfo.xcconfig` rather than in `project.pbxproj`.
/// Returns null when the file does not exist or contains no matching entry.
String? _resolveXcconfigBundleId(String xcconfigPath) {
  final f = File(xcconfigPath);
  if (!f.existsSync()) return null;
  final match = RegExp(
    r'^\s*PRODUCT_BUNDLE_IDENTIFIER\s*=\s*(.+)$',
    multiLine: true,
  ).firstMatch(f.readAsStringSync());
  final raw = match?.group(1)?.trim();
  if (raw == null) return null;
  // Strip inline // comments (e.g. "com.example.app // comment" or "com.example.app//comment").
  final commentIndex = raw.indexOf('//');
  if (commentIndex == -1) return raw.isEmpty ? null : raw;
  final stripped = raw.substring(0, commentIndex).trim();
  return stripped.isEmpty ? null : stripped;
}

String? _extractGradleStringValue(String content, String propertyName) {
  final match = RegExp(
    '$propertyName\\s*[=\\s]\\s*["\\x27]([a-zA-Z0-9._-]+)["\\x27]',
  ).firstMatch(content);
  return match?.group(1);
}

String? _extractFlavorGradleBlock(String content, String flavor) {
  final escapedFlavor = RegExp.escape(flavor);

  for (final pattern in [
    RegExp('\\b$escapedFlavor\\b\\s*\\{'),
    RegExp('create\\(\\s*["\\x27]$escapedFlavor["\\x27]\\s*\\)\\s*\\{'),
  ]) {
    final block = _extractGradleBlock(content, pattern);
    if (block != null) {
      return block;
    }
  }

  return null;
}

String? _extractGradleBlock(String content, RegExp startPattern) {
  final match = startPattern.firstMatch(content);
  if (match == null) {
    return null;
  }

  final openBraceIndex = content.indexOf('{', match.start);
  if (openBraceIndex == -1) {
    return null;
  }

  return _extractBraceBody(content, openBraceIndex);
}

String? _extractBraceBody(String content, int openBraceIndex) {
  var depth = 0;

  for (var index = openBraceIndex; index < content.length; index++) {
    final char = content[index];
    if (char == '{') {
      depth++;
    } else if (char == '}') {
      depth--;
      if (depth == 0) {
        return content.substring(openBraceIndex + 1, index);
      }
    }
  }

  return null;
}

// ---------------------------------------------------------------------------
// Gitignore
// ---------------------------------------------------------------------------

/// Append .fdb/ to the project's .gitignore if not already present.
void ensureGitignored(String projectPath) {
  final gitignore = File('$projectPath/.gitignore');
  if (gitignore.existsSync()) {
    final content = gitignore.readAsStringSync();
    if (content.contains('.fdb/') || content.contains('.fdb')) return;
    gitignore.writeAsStringSync(
      '\n# fdb session state\n.fdb/\n',
      mode: FileMode.append,
    );
  } else {
    gitignore.writeAsStringSync('# fdb session state\n.fdb/\n');
  }
}
