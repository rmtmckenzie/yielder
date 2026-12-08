import 'dart:io';

/// Builds the `yielder` DevTools extension web app, copies the compiled assets
/// into `../yielder/extension/devtools/build/`, and runs official DevTools
/// extension validation against `../yielder`.
///
/// Run from `yielder_devtools_extension/`:
///   dart run tool/build_and_validate.dart
Future<void> main(List<String> args) async {
  Future<void> runStep(String executable, List<String> arguments) async {
    stdout.writeln('>>> $executable ${arguments.join(' ')}');
    final process = await Process.start(
      executable,
      arguments,
      mode: ProcessStartMode.inheritStdio,
    );
    final code = await process.exitCode;
    if (code != 0) {
      stderr.writeln('Command failed with exit code $code.');
      exit(code);
    }
  }

  await runStep('dart', <String>[
    'run',
    'devtools_extensions',
    'build_and_copy',
    '--source=.',
    '--dest=../yielder/extension/devtools',
  ]);

  await runStep('dart', <String>[
    'run',
    'devtools_extensions',
    'validate',
    '--package=../yielder',
  ]);

  stdout.writeln('\nDevTools extension built, copied, and validated!');
}
