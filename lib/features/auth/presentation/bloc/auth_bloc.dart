import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:padel/features/auth/data/services/auth_service.dart';
import 'package:padel/features/skill_requests/data/services/skill_request_service.dart';
import 'auth_event.dart';
import 'auth_state.dart';

class AuthBloc extends Bloc<AuthEvent, AuthState> {
  final AuthService _authService;
  final SkillRequestService _skillRequestService;
  StreamSubscription? _authSubscription;

  AuthBloc({
    required AuthService authService,
    SkillRequestService? skillRequestService,
  }) : _authService = authService,
       _skillRequestService = skillRequestService ?? SkillRequestService(),
       super(const AuthInitial()) {
    on<AuthStarted>(_onStarted);
    on<AuthLoginWithEmail>(_onLoginWithEmail);
    on<AuthLoginWithPhonePassword>(_onLoginWithPhonePassword);
    on<AuthPhoneCodeRequested>(_onPhoneCodeRequested);
    on<AuthPhoneCodeConfirmed>(_onPhoneCodeConfirmed);
    on<AuthLoginWithGoogle>(_onLoginWithGoogle);
    on<AuthLoginWithApple>(_onLoginWithApple);
    on<AuthRegister>(_onRegister);
    on<AuthRegisterWithPhonePassword>(_onRegisterWithPhonePassword);
    on<AuthLoggedOut>(_onLoggedOut);
    on<AuthProfileUpdated>(_onProfileUpdated);
    on<RequestSkillLevelChange>(_onRequestSkillLevelChange);
    on<AuthPasswordResetRequested>(_onPasswordReset);
    on<ToggleFavorite>(_onToggleFavorite);
    on<TopUpWallet>(_onTopUpWallet);
    on<SaveFcmToken>(_onSaveFcmToken);
    on<RefreshCurrentUser>(_onRefreshCurrentUser);
    on<SkipPhoneVerification>(_onSkipPhoneVerification);
    on<AuthDismissError>(_onDismissError);
  }

  Future<void> _onStarted(AuthStarted event, Emitter<AuthState> emit) async {
    await emit.onEach(
      _authService.authStateChanges,
      onData: (user) {
        if (user != null) {
          emit(AuthAuthenticated(user));
        } else {
          emit(const AuthUnauthenticated());
        }
      },
      onError: (_, __) => emit(const AuthUnauthenticated()),
    );
  }

  Future<void> _onLoginWithEmail(
    AuthLoginWithEmail event,
    Emitter<AuthState> emit,
  ) async {
    emit(const AuthLoading());
    try {
      final user = await _authService.signInWithEmailAndPassword(
        event.email,
        event.password,
      );
      emit(AuthAuthenticated(user));
    } catch (e) {
      emit(AuthError(_friendlyError(e.toString())));
    }
  }

  Future<void> _onLoginWithPhonePassword(
    AuthLoginWithPhonePassword event,
    Emitter<AuthState> emit,
  ) async {
    emit(const AuthLoading());
    try {
      final user = await _authService.signInWithPhoneAndPassword(
        phoneNumber: event.phoneNumber,
        password: event.password,
      );
      emit(AuthAuthenticated(user));
    } catch (e) {
      emit(AuthError(_friendlyError(e.toString())));
    }
  }

  Future<void> _onPhoneCodeRequested(
    AuthPhoneCodeRequested event,
    Emitter<AuthState> emit,
  ) async {
    emit(const AuthLoading());
    try {
      final verificationId = await _authService.sendPhoneAuthCode(
        event.phoneNumber,
      );
      emit(
        AuthPhoneCodeSent(
          verificationId: verificationId,
          phoneNumber: event.phoneNumber,
        ),
      );
    } catch (e) {
      emit(AuthError(_friendlyError(e.toString())));
    }
  }

  Future<void> _onPhoneCodeConfirmed(
    AuthPhoneCodeConfirmed event,
    Emitter<AuthState> emit,
  ) async {
    emit(const AuthLoading());
    try {
      final user = await _authService.confirmPhoneAuthCode(
        verificationId: event.verificationId,
        smsCode: event.smsCode,
        phoneNumber: event.phoneNumber,
        displayName: event.displayName,
        skillLevel: event.skillLevel,
        preferredSide: event.preferredSide,
      );
      emit(AuthAuthenticated(user));
    } catch (e) {
      emit(AuthError(_friendlyError(e.toString())));
    }
  }

  Future<void> _onLoginWithGoogle(
    AuthLoginWithGoogle event,
    Emitter<AuthState> emit,
  ) async {
    emit(const AuthLoading());
    try {
      final user = await _authService.signInWithGoogle();
      emit(AuthAuthenticated(user));
    } catch (e) {
      emit(AuthError(_friendlyError(e.toString())));
    }
  }

  Future<void> _onLoginWithApple(
    AuthLoginWithApple event,
    Emitter<AuthState> emit,
  ) async {
    emit(const AuthLoading());
    try {
      final user = await _authService.signInWithApple();
      emit(AuthAuthenticated(user));
    } catch (e) {
      // Silently absorb deliberate cancellations — no error snackbar needed.
      final msg = e.toString();
      if (msg.contains('canceled') ||
          msg.contains('cancelled') ||
          msg.contains('AuthorizationErrorCode.canceled')) {
        emit(const AuthUnauthenticated());
        return;
      }
      emit(AuthError(_friendlyError(msg)));
    }
  }

  Future<void> _onRefreshCurrentUser(
    RefreshCurrentUser event,
    Emitter<AuthState> emit,
  ) async {
    if (state is! AuthAuthenticated) return;
    try {
      final refreshed = await _authService.currentUser;
      if (refreshed != null) emit(AuthAuthenticated(refreshed));
    } catch (_) {
      // Keep the current state if the refresh fails.
    }
  }

  Future<void> _onSkipPhoneVerification(
    SkipPhoneVerification event,
    Emitter<AuthState> emit,
  ) async {
    final current = state;
    if (current is! AuthAuthenticated) return;
    try {
      final updated = await _authService.skipPhoneVerification(
        current.user.uid,
      );
      emit(AuthAuthenticated(updated));
    } catch (_) {
      // Keep the current state if this fails — the verify-phone screen just
      // won't be able to leave yet, no worse than before.
    }
  }

  Future<void> _onRegister(AuthRegister event, Emitter<AuthState> emit) async {
    emit(const AuthLoading());
    try {
      final user = await _authService.signUpWithEmailAndPassword(
        email: event.email,
        password: event.password,
        displayName: event.displayName,
        skillLevel: event.skillLevel,
        preferredSide: event.preferredSide,
      );
      emit(AuthAuthenticated(user));
    } catch (e) {
      emit(AuthError(_friendlyError(e.toString())));
    }
  }

  Future<void> _onRegisterWithPhonePassword(
    AuthRegisterWithPhonePassword event,
    Emitter<AuthState> emit,
  ) async {
    emit(const AuthLoading());
    try {
      final user = await _authService.signUpWithPhoneAndPassword(
        phoneNumber: event.phoneNumber,
        password: event.password,
        displayName: event.displayName,
        skillLevel: event.skillLevel,
        preferredSide: event.preferredSide,
      );
      emit(AuthAuthenticated(user));
    } catch (e) {
      emit(AuthError(_friendlyError(e.toString())));
    }
  }

  Future<void> _onLoggedOut(
    AuthLoggedOut event,
    Emitter<AuthState> emit,
  ) async {
    try {
      await _authService.signOut();
    } catch (_) {
      // Best-effort — even if the Google/Firebase sign-out call itself fails
      // (e.g. no network), still drop local auth state so the router sends
      // the user back to /login instead of leaving them stuck on the
      // current screen with no way forward.
    }
    emit(const AuthUnauthenticated());
  }

  Future<void> _onProfileUpdated(
    AuthProfileUpdated event,
    Emitter<AuthState> emit,
  ) async {
    final current = state;
    if (current is! AuthAuthenticated) return;

    emit(const AuthLoading());
    try {
      final updated = await _authService.updateProfile(
        uid: current.user.uid,
        displayName: event.displayName,
        photoUrl: event.photoUrl,
        preferredSide: event.preferredSide,
        phone: event.phone,
        skillLevel: event.skillLevel,
      );
      emit(AuthAuthenticated(updated));
    } catch (e) {
      emit(AuthError(e.toString()));
      emit(current);
    }
  }

  Future<void> _onRequestSkillLevelChange(
    RequestSkillLevelChange event,
    Emitter<AuthState> emit,
  ) async {
    final current = state;
    if (current is! AuthAuthenticated) return;

    try {
      await _skillRequestService.submitRequest(
        userId: current.user.uid,
        userName: current.user.displayName,
        currentLevel: current.user.skillLevel,
        requestedLevel: event.requestedLevel,
      );
      final refreshed = await _authService.currentUser;
      if (refreshed != null) emit(AuthAuthenticated(refreshed));
    } catch (e) {
      emit(AuthError(e.toString()));
      emit(current);
    }
  }

  Future<void> _onPasswordReset(
    AuthPasswordResetRequested event,
    Emitter<AuthState> emit,
  ) async {
    try {
      await _authService.sendPasswordResetEmail(event.email);
      emit(const AuthPasswordResetSent());
    } catch (e) {
      emit(AuthError(_friendlyError(e.toString())));
    }
  }

  Future<void> _onToggleFavorite(
    ToggleFavorite event,
    Emitter<AuthState> emit,
  ) async {
    final current = state;
    if (current is! AuthAuthenticated) return;

    try {
      final updated = await _authService.toggleFavorite(
        current.user.uid,
        event.venueId,
      );
      emit(AuthAuthenticated(updated));
    } catch (e) {
      // Silently fail — don't change state on favorite error
    }
  }

  Future<void> _onTopUpWallet(
    TopUpWallet event,
    Emitter<AuthState> emit,
  ) async {
    final current = state;
    if (current is! AuthAuthenticated) return;

    try {
      final updated = await _authService.topUpWallet(
        current.user.uid,
        event.amount,
      );
      emit(AuthAuthenticated(updated));
    } catch (e) {
      emit(AuthError(e.toString()));
      emit(current);
    }
  }

  Future<void> _onSaveFcmToken(
    SaveFcmToken event,
    Emitter<AuthState> emit,
  ) async {
    final current = state;
    if (current is! AuthAuthenticated) return;

    try {
      await _authService.saveFcmToken(current.user.uid, event.token);
    } catch (_) {
      // Non-critical — ignore
    }
  }

  String _friendlyError(String raw) {
    // Phone sign-in: Firebase checks the app with Play Integrity, then falls
    // back to a reCAPTCHA page. Say which check failed — the fix differs.
    if (raw.contains('missing-client-identifier') || raw.contains('play_integrity') ||
        raw.contains('invalid-app-credential') || raw.contains('app-not-authorized')) {
      return 'This app could not be verified for SMS sign-in (Play Integrity / reCAPTCHA failed). '
          'Please update the app from Google Play and try again. [${_code(raw)}]';
    }
    if (raw.contains('captcha-check-failed') || raw.contains('web-internal-error') ||
        raw.contains('web-context-cancelled') || raw.contains('web-network-request-failed')) {
      return 'The security check (reCAPTCHA) didn\'t finish. Open it in Chrome, complete it, '
          'and come back to the app. [${_code(raw)}]';
    }
    if (raw.contains('invalid-phone-number')) return 'That phone number doesn\'t look right.';
    if (raw.contains('quota-exceeded')) return 'SMS limit reached for today. Please try again later.';
    if (raw.contains('invalid-verification-code')) return 'Wrong code. Check the SMS and try again.';
    if (raw.contains('session-expired') || raw.contains('code-expired')) {
      return 'The code expired. Please request a new one.';
    }
    if (raw.contains('user-not-found') || raw.contains('wrong-password')) {
      return 'Incorrect email or password.';
    }
    if (raw.contains('invalid-credential')) {
      if (raw.contains('apple'))
        return 'Apple sign-in failed. Please check your Firebase Apple configuration (invalid-credential).';
      return 'Invalid credential. Please try again.';
    }
    if (raw.contains('email-already-in-use'))
      return 'An account with this email already exists.';
    if (raw.contains('account-exists-with-different-credential')) {
      final email = _authService.pendingLinkEmail;
      return 'An account already exists for ${email ?? 'this email'} using a different sign-in '
          'method. Sign in with that method once — we\'ll link this one automatically for next time.';
    }
    if (raw.contains('weak-password'))
      return 'Password must be at least 6 characters.';
    if (raw.contains('network-request-failed'))
      return 'No internet connection.';
    if (raw.contains('cancelled')) return 'Sign-in was cancelled.';
    if (raw.contains('only available on iOS'))
      return 'Apple Sign-In is only available on iOS.';
    if (raw.contains('permission-denied') ||
        raw.contains('PERMISSION_DENIED')) {
      return 'Database permission error. Please check your Firestore security rules.';
    }
    if (raw.contains('unavailable'))
      return 'Service temporarily unavailable. Please try again.';
    if (raw.contains('too-many-requests'))
      return 'Too many attempts. Please wait a moment.';
    assert(() {
      // ignore: avoid_print
      print('[AuthBloc] Unhandled error: $raw');
      return true;
    }());
    // Keep the Firebase code visible so a failure can be diagnosed from a screenshot.
    return 'Something went wrong. Please try again. [${_code(raw)}]';
  }

  /// The Firebase error code inside [raw], e.g. "missing-client-identifier".
  static String _code(String raw) =>
      RegExp(r'\[?firebase_auth/([a-z-]+)\]?').firstMatch(raw)?.group(1) ??
      RegExp(r'([a-z]+(?:-[a-z]+)+)').firstMatch(raw)?.group(1) ??
      'unknown';

  Future<void> _onDismissError(
    AuthDismissError event,
    Emitter<AuthState> emit,
  ) async {
    if (state is AuthError) {
      emit(const AuthUnauthenticated());
    }
  }

  @override
  Future<void> close() {
    _authSubscription?.cancel();
    return super.close();
  }
}
