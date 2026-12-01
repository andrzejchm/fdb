import 'dart:io';
import 'dart:isolate';

import 'package:fdb/src/controller/internal_entrypoints.dart';
import 'package:fdb/src/controller/process_utils.dart';
import 'package:fdb/src/controller/session.dart';

typedef ControllerLogSink = void Function(String line);

typedef LogCollectorLaunchCommand = ({
  String executable,
  List<String> arguments,
});

class LogCollectorManager {
  LogCollectorManager({required ControllerLogSink logWarning}) : _logWarning = logWarning;

  final ControllerLogSink _logWarning;
  String? _vmUri;

  /// PID of the collector this manager started. Tracked in memory so [stop]
  /// still finds it if the PID file was removed or overwritten.
  int? _pid;

  Future<void> start(String wsUri) async {
    final existingCollectorPid = _pid;
    if (_vmUri == wsUri && existingCollectorPid != null && isProcessAlive(existingCollectorPid)) {
      return;
    }

    final launchCommand = await resolveLaunchCommand(
      wsUri,
      logPath: logFile,
      pidPath: logCollectorPidFile,
    );
    if (launchCommand == null) {
      _logWarning(
        'WARNING: Log collector entrypoint not found; developer.log() events may be missing',
      );
      return;
    }

    await stop();
    try {
      final process = await Process.start(
        launchCommand.executable,
        launchCommand.arguments,
        mode: ProcessStartMode.detached,
      );
      _pid = process.pid;
      // Written here as well as by the collector itself, so `fdb kill` can
      // find it even before the collector has booted.
      File(logCollectorPidFile).writeAsStringSync('${process.pid}');
      _vmUri = wsUri;
    } catch (e) {
      _logWarning('WARNING: Log collector failed to start: $e');
    }
  }

  /// Stops the collector this manager started and waits for it to exit.
  ///
  /// Uses the in-memory PID rather than the PID file: by the time a replaced
  /// controller shuts down, the file may already belong to a newer session.
  Future<void> stop() async {
    final collectorPid = _pid;
    _pid = null;
    _vmUri = null;
    if (collectorPid == null) return;

    if (!await terminateProcess(collectorPid, timeout: const Duration(seconds: 3))) {
      _logWarning('WARNING: Failed to stop log collector process with PID $collectorPid');
    }
    try {
      if (readLogCollectorPid() == collectorPid) File(logCollectorPidFile).deleteSync();
    } on FileSystemException catch (_) {
      // The collector removed its own PID file in the meantime.
    }
  }

  /// Resolves how to launch the detached log collector for the current runtime.
  ///
  /// When running inside a standalone AOT executable (`fdb` or `fdb-controller`
  /// installed via `dart install` / `dart run fdb@`), re-invokes
  /// [resolvedExecutable] with [internalLogCollectorFlag]. When running under
  /// the Dart VM, resolves `bin/log_collector.dart` on disk.
  Future<LogCollectorLaunchCommand?> resolveLaunchCommand(
    String wsUri, {
    required String logPath,
    required String pidPath,
    String? resolvedExecutable,
    Uri? scriptUri,
    bool allowPackageLookup = true,
  }) async {
    final executable = resolvedExecutable ?? Platform.resolvedExecutable;

    if (isStandaloneFdbExecutable(executable)) {
      return (
        executable: executable,
        arguments: [internalLogCollectorFlag, wsUri, logPath, pidPath],
      );
    }

    if (!isDartVmExecutable(executable)) {
      return null;
    }

    final collectorEntrypoint = await _resolveEntrypoint(
      scriptUri: scriptUri ?? Platform.script,
      allowPackageLookup: allowPackageLookup,
    );
    if (collectorEntrypoint == null) {
      return null;
    }

    return (
      executable: executable,
      arguments: [collectorEntrypoint, wsUri, logPath, pidPath],
    );
  }

  Future<String?> _resolveEntrypoint({
    required Uri scriptUri,
    required bool allowPackageLookup,
  }) async {
    const relativePath = 'bin/log_collector.dart';

    if (allowPackageLookup) {
      try {
        final packageUri = Uri.parse('package:fdb/constants.dart');
        final resolved = await Isolate.resolvePackageUri(packageUri);
        if (resolved != null && resolved.isScheme('file')) {
          var current = File.fromUri(resolved).parent;
          while (true) {
            final candidate = File('${current.path}/$relativePath');
            if (candidate.existsSync()) {
              return candidate.path;
            }
            if (current.parent.path == current.path) {
              break;
            }
            current = current.parent;
          }
        }
      } catch (_) {}
    }

    if (scriptUri.isScheme('file')) {
      try {
        final scriptDir = Directory.fromUri(scriptUri).parent;
        final packageRoot = scriptDir.parent;
        final fallback = File('${packageRoot.path}/$relativePath');
        if (fallback.existsSync()) {
          return fallback.path;
        }
      } catch (_) {}
    }

    return null;
  }
}
