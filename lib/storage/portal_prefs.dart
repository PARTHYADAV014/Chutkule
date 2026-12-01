import 'package:shared_preferences/shared_preferences.dart';

/// Persisted user preferences for the reading app.
///
/// Values are stored in `shared_preferences` and clamped to safe ranges so a
/// corrupted or hand-edited value can never break the UI.
class PortalPrefs {
  PortalPrefs._();

  /// Shared, app-wide instance.
  static final PortalPrefs instance = PortalPrefs._();

  static const String _kAccessPin = 'portal_access_pin';
  static const String _kAutoLockSeconds = 'portal_auto_lock_seconds';
  static const String _kShakeThreshold = 'portal_shake_threshold';
  static const String _kDotOpacity = 'portal_dot_opacity';
  static const String _kDotTopOffset = 'portal_dot_top_offset';
  static const String _kFlipLock = 'portal_flip_lock_enabled';
  static const String _kVolumeDouble = 'portal_volume_double_enabled';
  static const String _kTwoFinger = 'portal_two_finger_enabled';
  static const String _kThreeFinger = 'portal_three_finger_enabled';
  static const String _kFocusLoss = 'portal_focus_loss_enabled';
  static const String _kBackLock = 'portal_back_lock_enabled';
  static const String _kClearCacheOnSwitch = 'portal_clear_cache_on_switch';

  /// Default access code shown in the search box to open the portal.
  static const String defaultAccessPin = '71117';

  static const int defaultAutoLockSeconds = 60;
  static const int minAutoLockSeconds = 15;
  static const int maxAutoLockSeconds = 600;

  static const double defaultShakeThreshold = 6.0;
  static const double minShakeThreshold = 2.5;
  static const double maxShakeThreshold = 20.0;

  static const double defaultDotOpacity = 0.7;
  static const double minDotOpacity = 0.2;
  static const double maxDotOpacity = 1.0;

  static const double defaultDotTopOffset = 64.0;
  static const double minDotTopOffset = 0.0;
  static const double maxDotTopOffset = 160.0;

  SharedPreferences? _prefs;

  Future<SharedPreferences> _store() async =>
      _prefs ??= await SharedPreferences.getInstance();

  static double _clampDouble(double value, double min, double max) =>
      value.isNaN ? min : value.clamp(min, max).toDouble();

  static int _clampInt(int value, int min, int max) => value.clamp(min, max);

  // ------------------------------------------------------------- access code

  /// Returns the saved access code, or [defaultAccessPin] when none is set.
  Future<String> accessPin() async {
    final SharedPreferences prefs = await _store();
    final String? saved = prefs.getString(_kAccessPin);
    if (saved == null || saved.isEmpty) {
      return defaultAccessPin;
    }
    return saved;
  }

  Future<void> setAccessPin(String value) async {
    final SharedPreferences prefs = await _store();
    await prefs.setString(_kAccessPin, value);
  }

  // --------------------------------------------------------- numeric prefs

  /// Seconds of inactivity before the portal locks itself.
  Future<int> autoLockSeconds() async {
    final SharedPreferences prefs = await _store();
    final int raw = prefs.getInt(_kAutoLockSeconds) ?? defaultAutoLockSeconds;
    return _clampInt(raw, minAutoLockSeconds, maxAutoLockSeconds);
  }

  Future<void> setAutoLockSeconds(int value) async {
    final SharedPreferences prefs = await _store();
    await prefs.setInt(
      _kAutoLockSeconds,
      _clampInt(value, minAutoLockSeconds, maxAutoLockSeconds),
    );
  }

  /// Shake sensitivity used by the motion trigger.
  Future<double> shakeThreshold() async {
    final SharedPreferences prefs = await _store();
    final double raw =
        prefs.getDouble(_kShakeThreshold) ?? defaultShakeThreshold;
    return _clampDouble(raw, minShakeThreshold, maxShakeThreshold);
  }

  Future<void> setShakeThreshold(double value) async {
    final SharedPreferences prefs = await _store();
    await prefs.setDouble(
      _kShakeThreshold,
      _clampDouble(value, minShakeThreshold, maxShakeThreshold),
    );
  }

  /// Opacity of the floating trigger dot.
  Future<double> dotOpacity() async {
    final SharedPreferences prefs = await _store();
    final double raw = prefs.getDouble(_kDotOpacity) ?? defaultDotOpacity;
    return _clampDouble(raw, minDotOpacity, maxDotOpacity);
  }

  Future<void> setDotOpacity(double value) async {
    final SharedPreferences prefs = await _store();
    await prefs.setDouble(
      _kDotOpacity,
      _clampDouble(value, minDotOpacity, maxDotOpacity),
    );
  }

  /// Vertical offset of the floating trigger dot, in logical pixels.
  Future<double> dotTopOffset() async {
    final SharedPreferences prefs = await _store();
    final double raw = prefs.getDouble(_kDotTopOffset) ?? defaultDotTopOffset;
    return _clampDouble(raw, minDotTopOffset, maxDotTopOffset);
  }

  Future<void> setDotTopOffset(double value) async {
    final SharedPreferences prefs = await _store();
    await prefs.setDouble(
      _kDotTopOffset,
      _clampDouble(value, minDotTopOffset, maxDotTopOffset),
    );
  }

  // --------------------------------------------------------------- toggles

  Future<bool> _getBool(String key, bool fallback) async {
    final SharedPreferences prefs = await _store();
    return prefs.getBool(key) ?? fallback;
  }

  Future<void> _setBool(String key, bool value) async {
    final SharedPreferences prefs = await _store();
    await prefs.setBool(key, value);
  }

  Future<bool> flipLockEnabled() => _getBool(_kFlipLock, true);
  Future<void> setFlipLockEnabled(bool value) => _setBool(_kFlipLock, value);

  Future<bool> volumeDoubleEnabled() => _getBool(_kVolumeDouble, true);
  Future<void> setVolumeDoubleEnabled(bool value) =>
      _setBool(_kVolumeDouble, value);

  Future<bool> twoFingerEnabled() => _getBool(_kTwoFinger, true);
  Future<void> setTwoFingerEnabled(bool value) => _setBool(_kTwoFinger, value);

  Future<bool> threeFingerEnabled() => _getBool(_kThreeFinger, true);
  Future<void> setThreeFingerEnabled(bool value) =>
      _setBool(_kThreeFinger, value);

  Future<bool> focusLossEnabled() => _getBool(_kFocusLoss, true);
  Future<void> setFocusLossEnabled(bool value) => _setBool(_kFocusLoss, value);

  Future<bool> backButtonLockEnabled() => _getBool(_kBackLock, false);
  Future<void> setBackButtonLockEnabled(bool value) =>
      _setBool(_kBackLock, value);

  Future<bool> clearCacheOnSwitch() => _getBool(_kClearCacheOnSwitch, false);
  Future<void> setClearCacheOnSwitch(bool value) =>
      _setBool(_kClearCacheOnSwitch, value);
}
