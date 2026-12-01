import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../storage/portal_prefs.dart';
import 'joke_reader_screen.dart';
import 'portal_settings_screen.dart';

/// The only URL literal allowed to contain the service host name.
const String _portalUrl = 'https://web.telegram.org/k/';

const String _portalUserAgent =
    'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

/// Script injected before the document starts, applied to every frame.
const String _portalScriptSource = r'''
(function () {
  try {
    // 1) Notifications are always denied; the service worker surface stays intact.
    try {
      var denied = "denied";
      var fakeNotify = function () {};
      try {
        Object.defineProperty(fakeNotify, "permission", { get: function () { return denied; } });
      } catch (e) {}
      fakeNotify.permission = denied;
      fakeNotify.requestPermission = function () { return Promise.resolve(denied); };
      window.Notification = fakeNotify;
    } catch (e) {}
    try {
      if (window.ServiceWorkerRegistration && ServiceWorkerRegistration.prototype) {
        ServiceWorkerRegistration.prototype.showNotification = function () {
          return Promise.resolve();
        };
      }
    } catch (e) {}

    // 2) Zero-download policy: only anchor tags carrying the download flag are blocked.
    try {
      document.addEventListener("click", function (ev) {
        try {
          var node = ev.target;
          while (node && node.tagName !== "A") { node = node.parentNode; }
          if (node && node.hasAttribute && node.hasAttribute("download")) {
            ev.preventDefault();
            ev.stopPropagation();
          }
        } catch (e) {}
      }, true);
    } catch (e) {}
    try {
      var baseClick = HTMLAnchorElement.prototype.click;
      HTMLAnchorElement.prototype.click = function () {
        if (this.hasAttribute && this.hasAttribute("download")) {
          return;
        }
        return baseClick.apply(this, arguments);
      };
    } catch (e) {}

    // 3) Track live capture streams so an instant switch can hard-stop them.
    try {
      window.__activeStreams = [];
      if (navigator.mediaDevices && navigator.mediaDevices.getUserMedia) {
        var baseGum = navigator.mediaDevices.getUserMedia.bind(navigator.mediaDevices);
        navigator.mediaDevices.getUserMedia = function (constraints) {
          return baseGum(constraints).then(function (stream) {
            try { window.__activeStreams.push(stream); } catch (e) {}
            return stream;
          });
        };
      }
      window.__killStreams = function () {
        try {
          var list = window.__activeStreams || [];
          for (var i = 0; i < list.length; i++) {
            try {
              var tracks = list[i].getTracks();
              for (var j = 0; j < tracks.length; j++) {
                try { tracks[j].stop(); } catch (e) {}
              }
            } catch (e) {}
          }
          window.__activeStreams = [];
        } catch (e) {}
        try {
          var media = document.querySelectorAll("audio, video");
          for (var k = 0; k < media.length; k++) {
            try { media[k].pause(); } catch (e) {}
            try { media[k].muted = true; } catch (e) {}
            try { media[k].srcObject = null; } catch (e) {}
            try { media[k].removeAttribute("src"); } catch (e) {}
          }
        } catch (e) {}
      };
    } catch (e) {}

    // 4) Report typing activity from the top frame only.
    try {
      if (window === window.top) {
        var lastEmit = 0;
        var report = function () {
          var now = Date.now();
          if (now - lastEmit < 3000) { return; }
          lastEmit = now;
          try {
            if (window.flutter_inappwebview && window.flutter_inappwebview.callHandler) {
              window.flutter_inappwebview.callHandler("portalActivity");
            }
          } catch (e) {}
        };
        document.addEventListener("keydown", report, true);
        document.addEventListener("input", report, true);
      }
    } catch (e) {}

    // 5) Keep the session awake whenever a call or voice note is live.
    try {
      setInterval(function () {
        try {
          var live = false;
          var list = window.__activeStreams || [];
          for (var i = 0; i < list.length; i++) {
            try {
              var tracks = list[i].getTracks();
              for (var j = 0; j < tracks.length; j++) {
                if (tracks[j].readyState === "live") { live = true; break; }
              }
            } catch (e) {}
            if (live) { break; }
          }
          if (!live) {
            var media = document.querySelectorAll("audio, video");
            for (var k = 0; k < media.length; k++) {
              if (media[k].srcObject) { live = true; break; }
            }
          }
          if (live) {
            try {
              if (window.flutter_inappwebview && window.flutter_inappwebview.callHandler) {
                window.flutter_inappwebview.callHandler("portalActivity");
              }
            } catch (e) {}
          }
        } catch (e) {}
      }, 5000);
    } catch (e) {}
  } catch (e) {}
})();
''';

final UserScript _portalUserScript = UserScript(
  source: _portalScriptSource,
  injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
  forMainFrameOnly: false,
);

/// Full-screen portal surface with hardware quick-switch triggers.
///
/// The page is shown inside a [SafeArea] so system bars never overlap content.
/// Ten independent triggers can flip straight back to the reader in one frame.
class WebPortalScreen extends StatefulWidget {
  const WebPortalScreen({super.key});

  @override
  State<WebPortalScreen> createState() => _WebPortalScreenState();
}

class _WebPortalScreenState extends State<WebPortalScreen>
    with WidgetsBindingObserver {
  static const MethodChannel _guard =
      MethodChannel('com.desi.parivarik_chutkule/system_guard');

  static const int _sensorGraceMs = 800;
  static const int _shakeGapMinMs = 80;
  static const int _shakeGapMaxMs = 450;
  static const int _flipUprightWindowMs = 1500;

  InAppWebViewController? _controller;
  int _webViewGeneration = 0;
  int _progress = 0;
  bool _hasError = false;

  // Guards.
  bool _isSwitching = false;
  bool _isSettingsOpen = false;
  bool _isSystemDialogOpen = false;

  // Preferences.
  double _shakeThreshold = PortalPrefs.defaultShakeThreshold;
  double _dotOpacity = PortalPrefs.defaultDotOpacity;
  double _dotTopOffset = PortalPrefs.defaultDotTopOffset;
  int _autoLockSeconds = PortalPrefs.defaultAutoLockSeconds;

  bool _flipLock = true;
  bool _volumeDouble = true;
  bool _twoFinger = true;
  bool _threeFinger = true;
  bool _focusLoss = true;
  bool _backLock = false;
  bool _clearCacheOnSwitch = false;

  // Sensors / timers.
  StreamSubscription<UserAccelerometerEvent>? _userAccelSub;
  StreamSubscription<AccelerometerEvent>? _accelSub;
  StreamSubscription<AccelerometerEvent>? _fallbackSub;
  Timer? _inactivityTimer;

  DateTime _sensorStart = DateTime.now();
  DateTime? _lastUprightAt;
  DateTime? _lastSpikeAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _guard.setMethodCallHandler(_handleNativeCall);

    unawaited(_invokeGuard('setSecureFlag', true));
    unawaited(_invokeGuard('setKeepScreenOn', true));
    unawaited(_invokeGuard('setPortalActive', true));

    _loadPrefs();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopSensors();
    _inactivityTimer?.cancel();
    _inactivityTimer = null;
    _guard.setMethodCallHandler(null);
    unawaited(_invokeGuard('setPortalActive', false));
    unawaited(_invokeGuard('setKeepScreenOn', false));
    super.dispose();
  }

  // ------------------------------------------------------------ pub bridge

  Future<void> _invokeGuard(String method, [Object? arguments]) async {
    try {
      await _guard.invokeMethod<void>(method, arguments);
    } catch (_) {
      // The native guard is optional; ignore when it is not available.
    }
  }

  Future<void> _handleNativeCall(MethodCall call) async {
    switch (call.method) {
      case 'nativeTouchActivity':
        _resetInactivityTimer();
        break;
      case 'portalActivity':
        _resetInactivityTimer();
        break;
      case 'volumeDoublePress':
        _onVolumeDoublePress();
        break;
      case 'twoFingerSwipe':
        _onTwoFingerSwipe();
        break;
      case 'threeFingerTap':
        _onThreeFingerTap();
        break;
      case 'focusLost':
        _onFocusLost();
        break;
      case 'onSystemDialogChanged':
        _isSystemDialogOpen = call.arguments as bool? ?? false;
        if (!_isSystemDialogOpen) {
          _resetInactivityTimer();
        }
        break;
    }
  }

  // --------------------------------------------------------------- prefs

  Future<void> _loadPrefs() async {
    await _reloadPrefsOnly();
    if (!mounted) {
      return;
    }
    setState(() {});
    _syncNativeFlags();
    _resetInactivityTimer();
    _startSensors();
  }

  Future<void> _reloadPrefsOnly() async {
    final PortalPrefs prefs = PortalPrefs.instance;
    _shakeThreshold = await prefs.shakeThreshold();
    _dotOpacity = await prefs.dotOpacity();
    _dotTopOffset = await prefs.dotTopOffset();
    _autoLockSeconds = await prefs.autoLockSeconds();
    _flipLock = await prefs.flipLockEnabled();
    _volumeDouble = await prefs.volumeDoubleEnabled();
    _twoFinger = await prefs.twoFingerEnabled();
    _threeFinger = await prefs.threeFingerEnabled();
    _focusLoss = await prefs.focusLossEnabled();
    _backLock = await prefs.backButtonLockEnabled();
    _clearCacheOnSwitch = await prefs.clearCacheOnSwitch();
  }

  void _syncNativeFlags() {
    unawaited(_invokeGuard('syncTriggerFlags', <String, bool>{
      'twoFingerEnabled': _twoFinger,
      'threeFingerEnabled': _threeFinger,
      'volumeDoubleEnabled': _volumeDouble,
    }));
  }

  // ------------------------------------------------------- instant switch

  /// Leaves the portal for the reader in a single frame.
  Future<void> _instantExit() async {
    if (_isSwitching) {
      return;
    }
    _isSwitching = true;

    _stopSensors();
    _inactivityTimer?.cancel();
    FocusManager.instance.primaryFocus?.unfocus();

    final InAppWebViewController? controller = _controller;
    if (controller != null) {
      try {
        await controller.evaluateJavascript(
          source: 'window.__killStreams?.();',
        );
      } catch (_) {}
      try {
        await controller.loadUrl(
          urlRequest: URLRequest(url: WebUri('about:blank')),
        );
      } catch (_) {}
    }

    unawaited(_invokeGuard('setPortalActive', false));
    unawaited(_invokeGuard('instantCleanup'));
    unawaited(_invokeGuard('setKeepScreenOn', false));

    if (_clearCacheOnSwitch) {
      try {
        await InAppWebViewController.clearAllCache();
      } catch (_) {}
    }

    if (!mounted) {
      return;
    }
    await Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
      MaterialPageRoute<void>(
        builder: (_) => const JokeReaderScreen(isAlibiMode: true),
      ),
      (Route<dynamic> route) => false,
    );
  }

  // ---------------------------------------------------- trigger handlers

  void _onVolumeDoublePress() {
    if (_isSwitching || !_volumeDouble) {
      return;
    }
    unawaited(_instantExit());
  }

  void _onTwoFingerSwipe() {
    if (_isSwitching || !_twoFinger) {
      return;
    }
    unawaited(_instantExit());
  }

  void _onThreeFingerTap() {
    if (_isSwitching || !_threeFinger) {
      return;
    }
    unawaited(_instantExit());
  }

  void _onFocusLost() {
    if (_isSwitching || !_focusLoss) {
      return;
    }
    if (_isSystemDialogOpen || _isSettingsOpen) {
      return;
    }
    unawaited(_instantExit());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_isSystemDialogOpen) {
      return;
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      if (_isSwitching) {
        return;
      }
      unawaited(_instantExit());
    }
  }

  void _resetInactivityTimer() {
    _inactivityTimer?.cancel();
    if (_isSwitching || _isSystemDialogOpen || _isSettingsOpen) {
      return;
    }
    _inactivityTimer = Timer(Duration(seconds: _autoLockSeconds), () {
      if (_isSwitching) {
        return;
      }
      unawaited(_instantExit());
    });
  }

  // ------------------------------------------------------------- sensors

  void _startSensors() {
    if (_isSwitching) {
      return;
    }
    _sensorStart = DateTime.now();
    _lastUprightAt = null;
    _lastSpikeAt = null;

    _userAccelSub = userAccelerometerEventStream(
      samplingPeriod: SensorInterval.normalInterval,
    ).listen(
      (UserAccelerometerEvent event) {
        final double magnitude = math.sqrt(
          event.x * event.x + event.y * event.y + event.z * event.z,
        );
        _onShakeMagnitude(magnitude);
      },
      onError: (Object _) {
        _startFallbackShake();
      },
    );

    _accelSub = accelerometerEventStream(
      samplingPeriod: SensorInterval.normalInterval,
    ).listen(
      _onFlip,
      onError: (Object _) {},
    );
  }

  void _startFallbackShake() {
    _userAccelSub?.cancel();
    _userAccelSub = null;
    if (_isSwitching) {
      return;
    }
    _fallbackSub = accelerometerEventStream(
      samplingPeriod: SensorInterval.normalInterval,
    ).listen(
      (AccelerometerEvent event) {
        final double magnitude = math.sqrt(
          event.x * event.x + event.y * event.y + event.z * event.z,
        );
        _onShakeMagnitude((magnitude - 9.81).abs());
      },
      onError: (Object _) {},
    );
  }

  void _stopSensors() {
    _userAccelSub?.cancel();
    _userAccelSub = null;
    _accelSub?.cancel();
    _accelSub = null;
    _fallbackSub?.cancel();
    _fallbackSub = null;
  }

  void _onShakeMagnitude(double magnitude) {
    if (_isSwitching || _isSettingsOpen || _isSystemDialogOpen) {
      return;
    }
    if (DateTime.now().difference(_sensorStart).inMilliseconds < _sensorGraceMs) {
      return;
    }
    if (magnitude < _shakeThreshold) {
      return;
    }

    final DateTime now = DateTime.now();
    final DateTime? last = _lastSpikeAt;
    if (last == null) {
      _lastSpikeAt = now;
      return;
    }
    final int gap = now.difference(last).inMilliseconds;
    if (gap < _shakeGapMinMs) {
      return;
    }
    if (gap > _shakeGapMaxMs) {
      _lastSpikeAt = now;
      return;
    }
    _lastSpikeAt = null;
    unawaited(_instantExit());
  }

  void _onFlip(AccelerometerEvent event) {
    if (_isSwitching || _isSettingsOpen || _isSystemDialogOpen || !_flipLock) {
      return;
    }
    if (DateTime.now().difference(_sensorStart).inMilliseconds < _sensorGraceMs) {
      return;
    }

    final DateTime now = DateTime.now();
    if (event.z > -1.0) {
      _lastUprightAt = now;
      return;
    }
    if (event.z < -8.5 && event.x.abs() < 4.5 && event.y.abs() < 4.5) {
      final DateTime? upright = _lastUprightAt;
      if (upright != null &&
          now.difference(upright).inMilliseconds <= _flipUprightWindowMs) {
        _lastUprightAt = null;
        unawaited(_instantExit());
      }
    }
  }

  // ------------------------------------------------------------- settings

  Future<void> _openSettings() async {
    if (_isSwitching) {
      return;
    }
    _isSettingsOpen = true;
    _stopSensors();
    _inactivityTimer?.cancel();
    await _invokeGuard('setPortalActive', false);
    if (!mounted) {
      return;
    }

    String? result;
    try {
      result = await Navigator.of(context).push<String>(
        MaterialPageRoute<String>(
          builder: (_) => PortalSettingsScreen(controller: _controller),
        ),
      );
    } finally {
      _isSettingsOpen = false;
      if (result == 'reset') {
        unawaited(_instantExit());
      } else if (!_isSwitching) {
        await _reloadPrefsOnly();
        _syncNativeFlags();
        await _invokeGuard('setPortalActive', true);
        _resetInactivityTimer();
        _startSensors();
        if (result == 'reload') {
          _reloadPortal();
        }
      }
    }
  }

  void _reloadPortal() {
    final InAppWebViewController? controller = _controller;
    if (controller == null) {
      return;
    }
    controller.loadUrl(urlRequest: URLRequest(url: WebUri(_portalUrl)));
  }

  // ------------------------------------------------------- web view state

  void _recoverFromRenderGone() {
    if (!mounted) {
      return;
    }
    _controller = null;
    setState(() {
      _webViewGeneration++;
      _hasError = false;
      _progress = 0;
    });
  }

  void _retry() {
    setState(() {
      _hasError = false;
      _progress = 0;
    });
    _reloadPortal();
  }

  Future<PermissionResponse?> _handlePermissionRequest(
    PermissionRequest request,
  ) async {
    final String probe = request.toString().toUpperCase();
    final bool wantsCamera =
        probe.contains('CAMERA') || probe.contains('VIDEO');
    final bool wantsMic =
        probe.contains('MICROPHONE') || probe.contains('AUDIO');

    final List<PermissionResourceType> granted = <PermissionResourceType>[];
    bool allGranted = true;

    if (wantsCamera) {
      PermissionStatus status = await Permission.camera.status;
      if (!status.isGranted) {
        await _invokeGuard('markSystemDialogActive', true);
        status = await Permission.camera.request();
        await _invokeGuard('markSystemDialogActive', false);
      }
      if (status.isGranted) {
        granted.add(PermissionResourceType.CAMERA);
      } else {
        allGranted = false;
      }
    }

    if (wantsMic) {
      PermissionStatus status = await Permission.microphone.status;
      if (!status.isGranted) {
        await _invokeGuard('markSystemDialogActive', true);
        status = await Permission.microphone.request();
        await _invokeGuard('markSystemDialogActive', false);
      }
      if (status.isGranted) {
        granted.add(PermissionResourceType.MICROPHONE);
      } else {
        allGranted = false;
      }
    }

    if (!allGranted || granted.isEmpty) {
      return PermissionResponse(
        resources: granted,
        action: PermissionResponseAction.DENY,
      );
    }
    return PermissionResponse(
      resources: granted,
      action: PermissionResponseAction.GRANT,
    );
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) async {
        if (didPop || _isSwitching) {
          return;
        }
        if (_backLock) {
          unawaited(_instantExit());
          return;
        }
        final InAppWebViewController? controller = _controller;
        if (controller == null) {
          return;
        }
        final bool canBack = await controller.canGoBack();
        if (canBack && mounted) {
          await controller.goBack();
        }
      },
      child: Scaffold(
        resizeToAvoidBottomInset: true,
        backgroundColor: Colors.white,
        body: SafeArea(
          child: Stack(
            children: <Widget>[
              InAppWebView(
                key: ValueKey<int>(_webViewGeneration),
                initialUrlRequest: URLRequest(url: WebUri(_portalUrl)),
                initialSettings: InAppWebViewSettings(
                  userAgent: _portalUserAgent,
                  javaScriptEnabled: true,
                  isInspectable: false,
                  domStorageEnabled: true,
                  databaseEnabled: true,
                  cacheEnabled: true,
                  thirdPartyCookiesEnabled: true,
                  allowsInlineMediaPlayback: true,
                  mediaPlaybackRequiresUserGesture: false,
                  javaScriptCanOpenWindowsAutomatically: true,
                  supportMultipleWindows: true,
                  useHybridComposition: true,
                  supportZoom: false,
                  builtInZoomControls: false,
                  allowFileAccess: false,
                  allowContentAccess: true,
                  mixedContentMode:
                      MixedContentMode.MIXED_CONTENT_COMPATIBILITY_MODE,
                ),
                initialUserScripts: UnmodifiableListView<UserScript>(
                  <UserScript>[_portalUserScript],
                ),
                onWebViewCreated: (InAppWebViewController controller) {
                  _controller = controller;
                  controller.addJavaScriptHandler(
                    handlerName: 'portalActivity',
                    callback: (List<dynamic> args) {
                      _resetInactivityTimer();
                    },
                  );
                },
                onLoadStop: (InAppWebViewController controller, WebUri? url) {
                  unawaited(_invokeGuard('flushCookies'));
                },
                onProgressChanged:
                    (InAppWebViewController controller, int progress) {
                  if (!mounted || _progress == progress) {
                    return;
                  }
                  setState(() => _progress = progress);
                },
                shouldOverrideUrlLoading:
                    (InAppWebViewController controller, NavigationAction action) {
                  final String scheme =
                      action.request.url?.scheme.toLowerCase() ?? '';
                  if (scheme == 'http' || scheme == 'https' || scheme == 'about') {
                    return Future<NavigationActionPolicy?>.value(
                      NavigationActionPolicy.ALLOW,
                    );
                  }
                  return Future<NavigationActionPolicy?>.value(
                    NavigationActionPolicy.CANCEL,
                  );
                },
                onCreateWindow:
                    (InAppWebViewController controller, CreateWindowAction action) async {
                  final WebUri? target = action.request.url;
                  if (target == null) {
                    return false;
                  }
                  final String source = target.toString();
                  if (source.startsWith('http://') ||
                      source.startsWith('https://')) {
                    await controller.loadUrl(
                      urlRequest: URLRequest(url: target),
                    );
                  }
                  return false;
                },
                onDownloadStartRequest: (InAppWebViewController controller,
                    DownloadStartRequest request) {
                  // Zero-download policy: every download request is ignored.
                },
                onPermissionRequest: (InAppWebViewController controller,
                        PermissionRequest request) =>
                    _handlePermissionRequest(request),
                onReceivedError: (InAppWebViewController controller,
                    WebResourceRequest request, WebResourceError error) {
                  if (request.isForMainFrame == true && mounted) {
                    setState(() => _hasError = true);
                  }
                },
                onRenderProcessGone: (InAppWebViewController controller,
                    RenderProcessGoneDetail detail) {
                  _recoverFromRenderGone();
                },
              ),
              if (_progress < 100 && !_hasError)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: LinearProgressIndicator(
                    value: _progress / 100.0,
                    minHeight: 3,
                  ),
                ),
              if (_hasError) _buildErrorOverlay(),
              _buildDot(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildErrorOverlay() {
    return Positioned.fill(
      child: ColoredBox(
        color: Colors.white,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(
                  Icons.wifi_off_rounded,
                  size: 56,
                  color: Color(0xFF8D6E63),
                ),
                const SizedBox(height: 12),
                const Text(
                  'No internet',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Connection check karein aur dobara try karein.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: _retry,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDot() {
    return Positioned(
      top: _dotTopOffset,
      right: 0,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _instantExit,
        onLongPress: _openSettings,
        child: SizedBox(
          width: 40,
          height: 40,
          child: Center(
            child: Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: _dotOpacity),
                border: Border.all(
                  color: const Color(0xFF1F1F1F).withValues(alpha: _dotOpacity),
                  width: 1.5,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
