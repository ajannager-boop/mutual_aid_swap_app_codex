import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/core/constants.dart';

void main() {
  test('About version matches pubspec unless explicitly overridden', () {
    if (const bool.hasEnvironment('APP_VERSION')) return;
    final version = File('pubspec.yaml')
        .readAsLinesSync()
        .singleWhere((line) => line.startsWith('version:'));
    expect(kAppVersion, version.substring('version:'.length).trim());
  });
}
