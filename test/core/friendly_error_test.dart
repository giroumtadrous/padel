import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:padel/core/errors/friendly_error.dart';

void main() {
  test('drops the "Exception: " prefix from our own messages', () {
    expect(friendlyError(Exception('Slot already taken')), 'Slot already taken');
  });

  test('maps Firebase network errors to plain language', () {
    final e = FirebaseException(plugin: 'cloud_firestore', code: 'unavailable', message: 'raw');
    expect(friendlyError(e), contains('No internet connection'));
  });

  test('never shows internal Firebase wording for generic failures', () {
    final e = FirebaseException(plugin: 'cloud_firestore', code: 'internal', message: 'INTERNAL ASSERTION FAILED');
    expect(friendlyError(e), 'Something went wrong. Please try again.');
  });
}
