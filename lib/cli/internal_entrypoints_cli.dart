import 'dart:io';

import 'package:fdb/src/controller/controller.dart';
import 'package:fdb/src/controller/internal_entrypoints.dart';
import 'package:fdb/src/controller/log_collector.dart';

/// Dispatches internal background daemon invocations (`--internal-controller`,
/// `--internal-log-collector`) before regular CLI flag and session handling.
Future<void> runInternalEntrypointIfRequested(List<String> args) async {
  if (args.isEmpty) return;

  if (args.first == internalControllerFlag) {
    await runController(args.sublist(1));
    exit(exitCode);
  }

  if (args.first == internalLogCollectorFlag) {
    await runLogCollector(args.sublist(1));
    exit(exitCode);
  }
}
