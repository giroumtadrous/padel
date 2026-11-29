import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

const _genericMessage = 'Something went wrong. Please try again.';

/// True for the "permission denied" error that live Firestore listeners
/// throw right after the user signs out. It's expected — the screen is about
/// to go away — so it should never be shown to the user.
bool isSignedOutError(Object error) =>
    error is FirebaseException &&
    error.code == 'permission-denied' &&
    FirebaseAuth.instance.currentUser == null;

/// Turns an exception into a short message that's safe to show users,
/// instead of raw text like
/// "[cloud_firestore/permission-denied] The caller does not have permission…".
String friendlyError(Object error) {
  if (error is FirebaseException) {
    switch (error.code) {
      case 'permission-denied':
      case 'unauthenticated':
        return FirebaseAuth.instance.currentUser == null
            ? 'Please sign in to continue.'
            : "You don't have access to this.";
      case 'unavailable':
      case 'network-request-failed':
        return 'No internet connection. Check your connection and try again.';
      case 'deadline-exceeded':
        return 'This is taking too long. Please try again.';
      case 'not-found':
        return "We couldn't find that. It may have been removed.";
      case 'resource-exhausted':
      case 'too-many-requests':
        return 'Too many attempts. Please wait a moment and try again.';
      case 'failed-precondition':
      case 'internal':
      case 'unknown':
      case 'aborted':
        return _genericMessage;
    }
    return error.message?.trim().isNotEmpty == true ? error.message! : _genericMessage;
  }

  // Our own `throw Exception('Slot already taken')` messages are already
  // written for users — just drop the "Exception: " prefix.
  final text = error.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
  return text.isEmpty ? _genericMessage : text;
}
