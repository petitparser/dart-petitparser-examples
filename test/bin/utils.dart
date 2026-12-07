import 'dart:io';

/// Resolves the `dart` executable, falling back to `dart` on `PATH` when
/// tests run as standalone AOT executables (`--compiler=exe`).
final String dartExecutable = () {
  final executable = Platform.resolvedExecutable;
  final name = executable.split(RegExp(r'[/\\]')).last.toLowerCase();
  if (name == 'dart' || name == 'dart.exe') {
    return executable;
  }
  return Platform.isWindows ? 'dart.exe' : 'dart';
}();
