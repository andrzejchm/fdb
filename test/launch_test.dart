import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fdb/core/app_died_exception.dart';
import 'package:fdb/core/commands/launch/launch.dart';
import 'package:fdb/core/commands/logs/logs.dart';
import 'package:fdb/core/process_utils.dart';
import 'package:fdb/src/controller/internal_entrypoints.dart';
import 'package:fdb/src/controller/session.dart';
import 'package:test/test.dart';

void main() {
  group('launch helpers', () {
    test('writePlatformInfoForLaunch soft-fails on timeout', () async {
      final root = await _createTempSessionRoot();
      addTearDown(() async {
        await root.delete(recursive: true);
      });

      final label = await writePlatformInfoForLaunch(
        'device-id',
        'flutter',
        processRunner: (_, __) => throw TimeoutException('slow flutter devices'),
      );

      expect(label, isNull);
      expect(File(platformFile).existsSync(), isFalse);
    });

    test('cleanupLaunchSessionFiles removes stale app id file', () async {
      final root = await _createTempSessionRoot();
      addTearDown(() async {
        await root.delete(recursive: true);
      });

      File(appIdFile).writeAsStringSync('com.example.stale');
      File(platformFile).writeAsStringSync('macos false');
      File(projectPathFile).writeAsStringSync('/stale/project');

      cleanupLaunchSessionFiles();

      expect(File(appIdFile).existsSync(), isFalse);
      expect(File(platformFile).existsSync(), isFalse);
      expect(File(projectPathFile).existsSync(), isFalse);
    });

    test('log readers tolerate invalid UTF-8 in logs.txt', () async {
      final root = await _createTempSessionRoot();
      addTearDown(() async {
        await root.delete(recursive: true);
      });

      // 0xFF / 0xFE never occur in valid UTF-8; 0xC3 is a truncated sequence.
      File(logFile).writeAsBytesSync([
        ...utf8.encode('first line\n'),
        0xFF,
        0xFE,
        0xC3,
        ...utf8.encode(' binary noise\nVM service ready\n'),
      ]);
      const expected = ['first line', '\uFFFD\uFFFD\uFFFD binary noise', 'VM service ready'];

      expect(readLinesTolerant(logFile), expected);
      expect(readLogTail(count: 2), expected.sublist(1));
      expect(readLastLogLines(), expected);
      final logs = await runLogs((tag: null, last: 10, follow: false, logFilePath: logFile));
      expect(await (logs as LogsStream).lines.toList(), expected);
    });

    test('readLaunchPid ignores controller pid file fallback', () async {
      final root = await _createTempSessionRoot();
      addTearDown(() async {
        await root.delete(recursive: true);
      });

      File(controllerPidFile).writeAsStringSync('9999');

      expect(readLaunchPid(), isNull);
    });

    test('readLaunchPid prefers app pid over flutter-tools pid', () async {
      final root = await _createTempSessionRoot();
      addTearDown(() async {
        await root.delete(recursive: true);
      });

      File(pidFile).writeAsStringSync('2222');
      File(appPidFile).writeAsStringSync('1111');

      expect(readLaunchPid(), 1111);
    });

    test('readLaunchPid ignores an empty or garbled app pid file', () async {
      final root = await _createTempSessionRoot();
      addTearDown(() async {
        await root.delete(recursive: true);
      });

      File(appPidFile).writeAsStringSync('');
      expect(readLaunchPid(), isNull);

      File(appPidFile).writeAsStringSync('not-a-pid');
      expect(readLaunchPid(), isNull);
    });

    test('resolveLaunchPid uses the pid file without querying the VM', () async {
      final root = await _createTempSessionRoot();
      addTearDown(() async {
        await root.delete(recursive: true);
      });

      File(appPidFile).writeAsStringSync('1111');
      var queried = false;

      final pid = await resolveLaunchPid(
        'ws://127.0.0.1:1/ws',
        queryVmPid: (_) async {
          queried = true;
          return 2222;
        },
      );

      expect(pid, 1111);
      expect(queried, isFalse);
    });

    test('resolveLaunchPid asks the VM service when the pid file is not written yet', () async {
      final root = await _createTempSessionRoot();
      addTearDown(() async {
        await root.delete(recursive: true);
      });

      String? queriedUri;
      final pid = await resolveLaunchPid(
        'ws://127.0.0.1:1/ws',
        queryVmPid: (uri) async {
          queriedUri = uri;
          return 82633;
        },
      );

      expect(pid, 82633);
      expect(queriedUri, 'ws://127.0.0.1:1/ws');
      // Saved so `fdb status` reports the same PID.
      expect(readAppPid(), 82633);
    });

    test('resolveLaunchPid treats a pid of 0 or less (web) as unknown', () async {
      final root = await _createTempSessionRoot();
      addTearDown(() async {
        await root.delete(recursive: true);
      });

      expect(await resolveLaunchPid('ws://127.0.0.1:1/ws', queryVmPid: (_) async => -1), isNull);
      expect(await resolveLaunchPid('ws://127.0.0.1:1/ws', queryVmPid: (_) async => 0), isNull);
      expect(File(appPidFile).existsSync(), isFalse);

      // A -1 left in the pid file by an older fdb is not reported either.
      File(appPidFile).writeAsStringSync('-1');
      expect(await resolveLaunchPid('ws://127.0.0.1:1/ws', queryVmPid: (_) async => null), isNull);
    });

    test('queryVmPidFromUri gives up quickly when the VM service does not answer', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);
      // Accept connections but never complete the WebSocket handshake.
      final sockets = <Socket>[];
      server.listen(sockets.add);
      addTearDown(() async {
        for (final socket in sockets) {
          socket.destroy();
        }
      });

      final stopwatch = Stopwatch()..start();
      await expectLater(
        queryVmPidFromUri('ws://127.0.0.1:${server.port}/ws'),
        throwsA(isA<TimeoutException>()),
      );
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 3)));
    });

    test('resolveLaunchPid returns null when no source knows the pid', () async {
      final root = await _createTempSessionRoot();
      addTearDown(() async {
        await root.delete(recursive: true);
      });

      expect(await resolveLaunchPid('ws://127.0.0.1:1/ws', queryVmPid: (_) async => null), isNull);
      expect(
        await resolveLaunchPid('ws://127.0.0.1:1/ws', queryVmPid: (_) => throw const SocketException('refused')),
        isNull,
      );
      expect(File(appPidFile).existsSync(), isFalse);
    });

    test('initLaunchSession uses explicit session dir instead of project .fdb', () async {
      final root = await Directory.systemTemp.createTemp('fdb_launch_session_');
      addTearDown(() async {
        await root.delete(recursive: true);
      });

      final project = Directory('${root.path}/project')..createSync(recursive: true);
      final explicitSession = Directory('${root.path}/custom-session');

      initLaunchSession(project: project.path, sessionDir: explicitSession.path);

      expect(sessionDirPath, explicitSession.absolute.path);
    });

    test('initLaunchSession falls back to project .fdb without explicit session dir', () async {
      final root = await Directory.systemTemp.createTemp('fdb_launch_session_');
      addTearDown(() async {
        await root.delete(recursive: true);
      });

      final project = Directory('${root.path}/project')..createSync(recursive: true);

      initLaunchSession(project: project.path);

      expect(sessionDirPath, '${project.absolute.path}/.fdb');
    });

    test('buildLaunchControllerArgs keeps repeated define flags as separate arguments', () {
      expect(
        buildLaunchControllerArgs(
          ['controller.dart'],
          sessionDir: '/tmp/.fdb',
          project: '/tmp/project',
          device: 'macos',
          flutter: '/opt/flutter/bin/flutter',
          flavor: 'staging',
          target: 'lib/main_staging.dart',
          dartDefines: ['API_BASE_URL=https://example.com/v1,canary'],
          dartDefineFromFiles: ['config/dev,canary.json'],
          verbose: true,
        ),
        [
          'controller.dart',
          '--session-dir',
          '/tmp/.fdb',
          '--project',
          '/tmp/project',
          '--device',
          'macos',
          '--flutter',
          '/opt/flutter/bin/flutter',
          '--flavor',
          'staging',
          '--target',
          'lib/main_staging.dart',
          '--dart-define',
          'API_BASE_URL=https://example.com/v1,canary',
          '--dart-define-from-file',
          'config/dev,canary.json',
          '--verbose',
        ],
      );
    });

    test('resolveControllerLaunch uses local bin/controller.dart when running under dart VM in repo', () {
      final repoRoot = Directory.current.absolute.path;
      final command = resolveControllerLaunch(
        resolvedExecutable: '/opt/dart-sdk/bin/dart',
        scriptUri: Uri.file('$repoRoot/bin/fdb.dart'),
      );

      expect(command.executable, '/opt/dart-sdk/bin/dart');
      expect(command.arguments, ['$repoRoot/bin/controller.dart']);
    });

    test('resolveControllerLaunch re-invokes standalone AOT executable with internal controller flag', () {
      final repoRoot = Directory.current.absolute.path;
      // Even when the compiled binary sits inside a repo checkout, it must not
      // pass a .dart source path to a standalone AOT binary.
      final inRepoBinary = resolveControllerLaunch(
        resolvedExecutable: '$repoRoot/bin/fdb',
        scriptUri: Uri.file('$repoRoot/bin/fdb'),
      );
      expect(inRepoBinary.executable, '$repoRoot/bin/fdb');
      expect(inRepoBinary.arguments, [internalControllerFlag]);

      final installedBinary = resolveControllerLaunch(
        resolvedExecutable: '/home/user/.dart/bin/fdb',
        scriptUri: Uri.file('/home/user/.dart/bin/fdb'),
      );
      expect(installedBinary.executable, '/home/user/.dart/bin/fdb');
      expect(installedBinary.arguments, [internalControllerFlag]);

      final windowsBinary = resolveControllerLaunch(
        resolvedExecutable: '/opt/tools/FDB.exe',
        scriptUri: Uri.file('/opt/tools/FDB.exe'),
      );
      expect(windowsBinary.executable, '/opt/tools/FDB.exe');
      expect(windowsBinary.arguments, [internalControllerFlag]);

      final controllerBinary = resolveControllerLaunch(
        resolvedExecutable: '/home/user/.dart/bin/fdb-controller',
        scriptUri: Uri.file('/home/user/.dart/bin/fdb-controller'),
      );
      expect(controllerBinary.executable, '/home/user/.dart/bin/fdb-controller');
      expect(controllerBinary.arguments, [internalControllerFlag]);
    });

    test('resolveControllerLaunch falls back to fdb-controller on PATH for unknown executables', () {
      for (final executable in ['/usr/local/bin/my-tool', '/opt/dart-sdk/bin/dartaotruntime']) {
        final command = resolveControllerLaunch(
          resolvedExecutable: executable,
          scriptUri: Uri.file(executable),
        );
        expect(command.executable, 'fdb-controller', reason: executable);
        expect(command.arguments, isEmpty, reason: executable);
      }
    });

    test('isStandaloneFdbExecutable only accepts fdb and fdb-controller binaries', () {
      expect(isStandaloneFdbExecutable('/home/user/.dart/bin/fdb'), isTrue);
      expect(isStandaloneFdbExecutable('/home/user/.dart/bin/fdb-controller'), isTrue);
      expect(isStandaloneFdbExecutable('/opt/tools/fdb.exe'), isTrue);
      expect(isStandaloneFdbExecutable('/opt/tools/FDB-Controller.EXE'), isTrue);
      expect(isStandaloneFdbExecutable('/usr/local/bin/my-tool'), isFalse);
      expect(isStandaloneFdbExecutable('/usr/local/bin/fdb-helper'), isFalse);
      expect(isStandaloneFdbExecutable('/opt/dart-sdk/bin/dart'), isFalse);
      expect(isStandaloneFdbExecutable('/opt/dart-sdk/bin/dartaotruntime'), isFalse);
      expect(isStandaloneFdbExecutable(''), isFalse);
    });

    test('resolveControllerLaunch falls back to fdb-controller when running under dart VM outside repo', () {
      final command = resolveControllerLaunch(
        resolvedExecutable: '/opt/dart-sdk/bin/dart',
        scriptUri: Uri.parse('data:application/dart;charset=utf-8,void%20main()%20%7B%7D'),
      );

      expect(command.executable, 'fdb-controller');
      expect(command.arguments, isEmpty);
    });

    test('writeAppIdFromProjectForLaunch skips ambiguous app ids when platform hint is unavailable', () async {
      final root = await Directory.systemTemp.createTemp('fdb_launch_project_');
      addTearDown(() async {
        await root.delete(recursive: true);
      });

      final session = Directory('${root.path}/session')..createSync(recursive: true);
      initSessionDirFromPath(session.path);

      final project = Directory('${root.path}/project')..createSync(recursive: true);
      Directory('${project.path}/android/app').createSync(recursive: true);
      Directory('${project.path}/ios/Runner').createSync(recursive: true);
      Directory('${project.path}/ios/Runner.xcodeproj').createSync(recursive: true);

      File('${project.path}/android/app/build.gradle').writeAsStringSync('applicationId "com.example.android"');
      File('${project.path}/ios/Runner/Info.plist').writeAsStringSync('''
<plist>
  <dict>
    <key>CFBundleIdentifier</key>
    <string>\$(PRODUCT_BUNDLE_IDENTIFIER)</string>
  </dict>
</plist>
''');
      File('${project.path}/ios/Runner.xcodeproj/project.pbxproj').writeAsStringSync(
        'PRODUCT_BUNDLE_IDENTIFIER = dev.example.ios;',
      );

      writeAppIdFromProjectForLaunch(project.path);

      expect(File(appIdFile).existsSync(), isFalse);
    });

    test('writeAppIdFromProjectForLaunch keeps Android app id when it is the only candidate', () async {
      final root = await Directory.systemTemp.createTemp('fdb_launch_project_');
      addTearDown(() async {
        await root.delete(recursive: true);
      });

      final session = Directory('${root.path}/session')..createSync(recursive: true);
      initSessionDirFromPath(session.path);

      final project = Directory('${root.path}/project')..createSync(recursive: true);
      Directory('${project.path}/android/app').createSync(recursive: true);

      File('${project.path}/android/app/build.gradle').writeAsStringSync('applicationId "com.example.android"');

      writeAppIdFromProjectForLaunch(project.path);

      expect(File(appIdFile).readAsStringSync(), 'com.example.android');
    });

    test('writeAppIdFromProjectForLaunch resolves iOS flavored bundle id from Debug xcconfig', () async {
      final setup = await _createTempProjectWithSession();
      addTearDown(() async {
        await setup.root.delete(recursive: true);
      });

      writePlatformInfo('ios', false);
      _writeFile('${setup.project.path}/ios/Runner/Info.plist', '''
<plist>
  <dict>
    <key>CFBundleIdentifier</key>
    <string>\$(PRODUCT_BUNDLE_IDENTIFIER)</string>
  </dict>
</plist>
''');
      _writeFile(
        '${setup.project.path}/ios/Flutter/Debug-staging.xcconfig',
        'PRODUCT_BUNDLE_IDENTIFIER = com.example.ios.staging',
      );
      _writeFile(
        '${setup.project.path}/ios/Runner.xcodeproj/project.pbxproj',
        'PRODUCT_BUNDLE_IDENTIFIER = com.example.ios.base;',
      );

      writeAppIdFromProjectForLaunch(setup.project.path, flavor: 'staging');

      expect(File(appIdFile).readAsStringSync(), 'com.example.ios.staging');
    });

    test('writeAppIdFromProjectForLaunch resolves iOS flavored bundle id from pbxproj build config', () async {
      final setup = await _createTempProjectWithSession();
      addTearDown(() async {
        await setup.root.delete(recursive: true);
      });

      writePlatformInfo('ios', false);
      _writeFile('${setup.project.path}/ios/Runner/Info.plist', '''
<plist>
  <dict>
    <key>CFBundleIdentifier</key>
    <string>\$(PRODUCT_BUNDLE_IDENTIFIER)</string>
  </dict>
</plist>
''');
      _writeFile(
        '${setup.project.path}/ios/Runner.xcodeproj/project.pbxproj',
        '''
Debug = {
  PRODUCT_BUNDLE_IDENTIFIER = com.example.base;
};
Debug-staging-RunnerTests = {
  PRODUCT_BUNDLE_IDENTIFIER = com.example.staging.RunnerTests;
};
Debug-staging = {
  PRODUCT_BUNDLE_IDENTIFIER = com.example.staging;
};
RunnerTests = {
  PRODUCT_BUNDLE_IDENTIFIER = com.example.base.RunnerTests;
};
''',
      );

      writeAppIdFromProjectForLaunch(setup.project.path, flavor: 'staging');

      expect(File(appIdFile).readAsStringSync(), 'com.example.staging');
    });

    test('writeAppIdFromProjectForLaunch resolves macOS flavored bundle id from Flutter xcconfig', () async {
      final setup = await _createTempProjectWithSession();
      addTearDown(() async {
        await setup.root.delete(recursive: true);
      });

      writePlatformInfo('macos', false);
      _writeFile('${setup.project.path}/macos/Runner/Info.plist', '''
<plist>
  <dict>
    <key>CFBundleIdentifier</key>
    <string>\$(PRODUCT_BUNDLE_IDENTIFIER)</string>
  </dict>
</plist>
''');
      _writeFile(
        '${setup.project.path}/macos/Flutter/Debug-staging.xcconfig',
        'PRODUCT_BUNDLE_IDENTIFIER = com.example.macos.flutter-staging',
      );

      writeAppIdFromProjectForLaunch(setup.project.path, flavor: 'staging');

      expect(File(appIdFile).readAsStringSync(), 'com.example.macos.flutter-staging');
    });

    test('writeAppIdFromProjectForLaunch resolves macOS flavored bundle id from Runner config xcconfig', () async {
      final setup = await _createTempProjectWithSession();
      addTearDown(() async {
        await setup.root.delete(recursive: true);
      });

      writePlatformInfo('macos', false);
      _writeFile('${setup.project.path}/macos/Runner/Info.plist', '''
<plist>
  <dict>
    <key>CFBundleIdentifier</key>
    <string>\$(PRODUCT_BUNDLE_IDENTIFIER)</string>
  </dict>
</plist>
''');
      _writeFile(
        '${setup.project.path}/macos/Runner/Configs/Debug-staging.xcconfig',
        'PRODUCT_BUNDLE_IDENTIFIER = com.example.macos.runner-staging',
      );

      writeAppIdFromProjectForLaunch(setup.project.path, flavor: 'staging');

      expect(File(appIdFile).readAsStringSync(), 'com.example.macos.runner-staging');
    });

    test('writeAppIdFromProjectForLaunch keeps macOS AppInfo fallback without flavor', () async {
      final setup = await _createTempProjectWithSession();
      addTearDown(() async {
        await setup.root.delete(recursive: true);
      });

      writePlatformInfo('macos', false);
      _writeFile('${setup.project.path}/macos/Runner/Info.plist', '''
<plist>
  <dict>
    <key>CFBundleIdentifier</key>
    <string>\$(PRODUCT_BUNDLE_IDENTIFIER)</string>
  </dict>
</plist>
''');
      _writeFile(
        '${setup.project.path}/macos/Runner/Configs/AppInfo.xcconfig',
        'PRODUCT_BUNDLE_IDENTIFIER = com.example.macos.base',
      );

      writeAppIdFromProjectForLaunch(setup.project.path);

      expect(File(appIdFile).readAsStringSync(), 'com.example.macos.base');
    });

    test('writeAppIdFromProjectForLaunch prefers macOS flavored pbxproj over AppInfo fallback', () async {
      final setup = await _createTempProjectWithSession();
      addTearDown(() async {
        await setup.root.delete(recursive: true);
      });

      writePlatformInfo('macos', false);
      _writeFile('${setup.project.path}/macos/Runner/Info.plist', '''
<plist>
  <dict>
    <key>CFBundleIdentifier</key>
    <string>\$(PRODUCT_BUNDLE_IDENTIFIER)</string>
  </dict>
</plist>
''');
      _writeFile(
        '${setup.project.path}/macos/Runner/Configs/AppInfo.xcconfig',
        'PRODUCT_BUNDLE_IDENTIFIER = com.example.macos.base',
      );
      _writeFile(
        '${setup.project.path}/macos/Runner.xcodeproj/project.pbxproj',
        '''
Debug = {
  PRODUCT_BUNDLE_IDENTIFIER = com.example.macos.base;
};
Debug-staging = {
  PRODUCT_BUNDLE_IDENTIFIER = com.example.macos.staging;
};
''',
      );

      writeAppIdFromProjectForLaunch(setup.project.path, flavor: 'staging');

      expect(File(appIdFile).readAsStringSync(), 'com.example.macos.staging');
    });

    test('writeAppIdFromProjectForLaunch resolves Android Groovy flavor applicationId', () async {
      final setup = await _createTempProjectWithSession();
      addTearDown(() async {
        await setup.root.delete(recursive: true);
      });

      writePlatformInfo('android-arm64', false);
      _writeFile(
        '${setup.project.path}/android/app/build.gradle',
        '''
android {
  defaultConfig {
    applicationId "com.example.base"
  }
  productFlavors {
    staging {
      applicationId "com.example.staging"
    }
  }
}
''',
      );

      writeAppIdFromProjectForLaunch(setup.project.path, flavor: 'staging');

      expect(File(appIdFile).readAsStringSync(), 'com.example.staging');
    });

    test('writeAppIdFromProjectForLaunch resolves Android Kotlin flavor applicationId', () async {
      final setup = await _createTempProjectWithSession();
      addTearDown(() async {
        await setup.root.delete(recursive: true);
      });

      writePlatformInfo('android-arm64', false);
      _writeFile(
        '${setup.project.path}/android/app/build.gradle.kts',
        '''
android {
  defaultConfig {
    applicationId = "com.example.base"
  }
  productFlavors {
    create("staging") {
      applicationId = "com.example.staging"
    }
  }
}
''',
      );

      writeAppIdFromProjectForLaunch(setup.project.path, flavor: 'staging');

      expect(File(appIdFile).readAsStringSync(), 'com.example.staging');
    });

    test('writeAppIdFromProjectForLaunch appends suffixes to Android explicit flavor applicationId', () async {
      final setup = await _createTempProjectWithSession();
      addTearDown(() async {
        await setup.root.delete(recursive: true);
      });

      writePlatformInfo('android-arm64', false);
      _writeFile(
        '${setup.project.path}/android/app/build.gradle',
        '''
android {
  defaultConfig {
    applicationId "com.example.base"
  }
  productFlavors {
    staging {
      applicationId "com.example.staging"
      applicationIdSuffix ".flavor"
    }
  }
  buildTypes {
    debug {
      applicationIdSuffix ".debug"
    }
  }
}
''',
      );

      writeAppIdFromProjectForLaunch(setup.project.path, flavor: 'staging');

      expect(File(appIdFile).readAsStringSync(), 'com.example.staging.flavor.debug');
    });

    test('writeAppIdFromProjectForLaunch composes Android flavor and build-type suffixes', () async {
      final setup = await _createTempProjectWithSession();
      addTearDown(() async {
        await setup.root.delete(recursive: true);
      });

      writePlatformInfo('android-arm64', false);
      _writeFile(
        '${setup.project.path}/android/app/build.gradle',
        '''
android {
  defaultConfig {
    applicationId "com.example.base"
  }
  productFlavors {
    staging {
      applicationIdSuffix ".staging"
    }
  }
  buildTypes {
    debug {
      applicationIdSuffix ".debug"
    }
  }
}
''',
      );

      writeAppIdFromProjectForLaunch(setup.project.path, flavor: 'staging');

      expect(File(appIdFile).readAsStringSync(), 'com.example.base.staging.debug');
    });

    test('writeAppIdFromProjectForLaunch composes Android namespace with suffixes', () async {
      final setup = await _createTempProjectWithSession();
      addTearDown(() async {
        await setup.root.delete(recursive: true);
      });

      writePlatformInfo('android-arm64', false);
      _writeFile(
        '${setup.project.path}/android/app/build.gradle',
        '''
android {
  namespace "com.example.base"
  productFlavors {
    staging {
      applicationIdSuffix ".staging"
    }
  }
  buildTypes {
    debug {
      applicationIdSuffix ".debug"
    }
  }
}
''',
      );

      writeAppIdFromProjectForLaunch(setup.project.path, flavor: 'staging');

      expect(File(appIdFile).readAsStringSync(), 'com.example.base.staging.debug');
    });

    test('writeAppIdFromProjectForLaunch falls back to base app id when flavor is unresolved', () async {
      final setup = await _createTempProjectWithSession();
      addTearDown(() async {
        await setup.root.delete(recursive: true);
      });

      writePlatformInfo('android-arm64', false);
      _writeFile(
        '${setup.project.path}/android/app/build.gradle',
        '''
android {
  defaultConfig {
    applicationId "com.example.base"
  }
  productFlavors {
    production {
      applicationId "com.example.production"
    }
  }
}
''',
      );

      writeAppIdFromProjectForLaunch(setup.project.path, flavor: 'staging');

      expect(File(appIdFile).readAsStringSync(), 'com.example.base');
    });
  });
}

Future<Directory> _createTempSessionRoot() async {
  final root = await Directory.systemTemp.createTemp('fdb_launch_test_');
  final session = Directory('${root.path}/.fdb');
  session.createSync(recursive: true);
  initSessionDirFromPath(session.path);
  return root;
}

Future<({Directory root, Directory project})> _createTempProjectWithSession() async {
  final root = await Directory.systemTemp.createTemp('fdb_launch_project_');
  final session = Directory('${root.path}/session')..createSync(recursive: true);
  initSessionDirFromPath(session.path);

  final project = Directory('${root.path}/project')..createSync(recursive: true);
  return (root: root, project: project);
}

void _writeFile(String path, String content) {
  final file = File(path);
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(content);
}
