import 'package:path/path.dart' as path;

/// Hidden CLI flag that runs the detached session controller inside the `fdb`
/// executable when compiled as a standalone AOT binary (`dart install` /
/// `dart run fdb@` / `dart compile exe`).
const internalControllerFlag = '--internal-controller';

/// Hidden CLI flag that runs the detached VM log collector inside `fdb` or
/// `fdb-controller` when compiled as a standalone AOT binary.
const internalLogCollectorFlag = '--internal-log-collector';

/// True when [executablePath] is the JIT Dart SDK VM (`dart` or `dartvm`) capable
/// of executing `.dart` source entrypoints directly.
bool isDartVmExecutable(String executablePath) {
  final name = path.basenameWithoutExtension(executablePath).toLowerCase();
  return name == 'dart' || name == 'dartvm';
}

/// True when [executablePath] is a compiled `fdb` / `fdb-controller` standalone
/// binary rather than a Dart SDK runtime (`dart`, `dartvm`, `dartaotruntime`).
bool isStandaloneFdbExecutable(String executablePath) {
  if (executablePath.isEmpty) return false;
  final name = path.basenameWithoutExtension(executablePath).toLowerCase();
  return name != 'dart' && name != 'dartvm' && name != 'dartaotruntime';
}
