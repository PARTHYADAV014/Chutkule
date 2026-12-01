import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../storage/portal_prefs.dart';

/// Script used while wiping portal data to drop every registered worker.
const String _workerResetScript = r'''
(function () {
  try {
    if (navigator.serviceWorker && navigator.serviceWorker.getRegistrations) {
      navigator.serviceWorker.getRegistrations().then(function (list) {
        for (var i = 0; i < list.length; i++) {
          try { list[i].unregister(); } catch (e) {}
        }
      });
    }
  } catch (e) {}
})();
''';

/// Configuration surface for the portal triggers and access code.
///
/// Pops with `'reload'` when the page should be reloaded and `'reset'` when
/// every stored portal value has been wiped.
class PortalSettingsScreen extends StatefulWidget {
  const PortalSettingsScreen({super.key, this.controller});

  /// Live web view controller, used to drop registered workers on reset.
  final InAppWebViewController? controller;

  @override
  State<PortalSettingsScreen> createState() => _PortalSettingsScreenState();
}

class _PortalSettingsScreenState extends State<PortalSettingsScreen> {
  static const MethodChannel _guard =
      MethodChannel('com.desi.parivarik_chutkule/system_guard');

  final TextEditingController _currentPin = TextEditingController();
  final TextEditingController _newPin = TextEditingController();

  double _autoLock = PortalPrefs.defaultAutoLockSeconds.toDouble();
  double _shake = PortalPrefs.defaultShakeThreshold;
  double _dotOpacity = PortalPrefs.defaultDotOpacity;
  double _dotTop = PortalPrefs.defaultDotTopOffset;

  bool _flipLock = true;
  bool _volumeDouble = true;
  bool _twoFinger = true;
  bool _threeFinger = true;
  bool _focusLoss = true;
  bool _backLock = false;
  bool _clearCacheOnSwitch = false;

  String? _feedback;
  Timer? _feedbackTimer;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _feedbackTimer?.cancel();
    _currentPin.dispose();
    _newPin.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final PortalPrefs prefs = PortalPrefs.instance;
    final double autoLock = (await prefs.autoLockSeconds()).toDouble();
    final double shake = await prefs.shakeThreshold();
    final double dotOpacity = await prefs.dotOpacity();
    final double dotTop = await prefs.dotTopOffset();
    final bool flip = await prefs.flipLockEnabled();
    final bool volume = await prefs.volumeDoubleEnabled();
    final bool two = await prefs.twoFingerEnabled();
    final bool three = await prefs.threeFingerEnabled();
    final bool focus = await prefs.focusLossEnabled();
    final bool back = await prefs.backButtonLockEnabled();
    final bool clear = await prefs.clearCacheOnSwitch();
    if (!mounted) {
      return;
    }
    setState(() {
      _autoLock = autoLock;
      _shake = shake;
      _dotOpacity = dotOpacity;
      _dotTop = dotTop;
      _flipLock = flip;
      _volumeDouble = volume;
      _twoFinger = two;
      _threeFinger = three;
      _focusLoss = focus;
      _backLock = back;
      _clearCacheOnSwitch = clear;
    });
  }

  void _showFeedback(String message) {
    _feedbackTimer?.cancel();
    setState(() => _feedback = message);
    _feedbackTimer = Timer(const Duration(milliseconds: 2200), () {
      if (mounted) {
        setState(() => _feedback = null);
      }
    });
  }

  Future<void> _updateAccessPin() async {
    final String current = _currentPin.text;
    final String next = _newPin.text.trim();
    final String saved = await PortalPrefs.instance.accessPin();
    if (current != saved) {
      _showFeedback('Purana PIN galat hai.');
      return;
    }
    if (next.length < 4) {
      _showFeedback('Naya PIN kam se kam 4 characters ka ho.');
      return;
    }
    await PortalPrefs.instance.setAccessPin(next);
    if (!mounted) {
      return;
    }
    _currentPin.clear();
    _newPin.clear();
    _showFeedback('Access PIN update ho gaya.');
  }

  Future<void> _resetAllData() async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) {
        return AlertDialog(
          title: const Text('Reset All Portal Data'),
          content: const Text(
            'Portal ke saare cookies, storage aur cache hata diye jayenge. '
            'Aage badhna chahte hain?',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Reset'),
            ),
          ],
        );
      },
    );
    if (confirmed != true) {
      return;
    }

    try {
      await CookieManager.instance().deleteAllCookies();
    } catch (_) {}
    try {
      await _guard.invokeMethod<void>('flushCookies');
    } catch (_) {}
    try {
      await WebStorageManager.instance().deleteAllData();
    } catch (_) {}
    try {
      await InAppWebViewController.clearAllCache();
    } catch (_) {}
    try {
      await widget.controller?.evaluateJavascript(source: _workerResetScript);
    } catch (_) {}

    if (!mounted) {
      return;
    }
    Navigator.of(context).pop('reset');
  }

  void _reloadPage() {
    Navigator.of(context).pop('reload');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Portal Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: <Widget>[
          if (_feedback != null) _buildFeedback(),
          _sectionTitle('Access PIN'),
          _buildPinCard(),
          const SizedBox(height: 20),
          _sectionTitle('Triggers'),
          _buildSliders(),
          const SizedBox(height: 8),
          _buildToggles(),
          const SizedBox(height: 20),
          _sectionTitle('Data'),
          _buildDataButtons(),
        ],
      ),
    );
  }

  Widget _buildFeedback() {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF3E0),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFFB74D)),
      ),
      child: Text(
        _feedback!,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
    );
  }

  Widget _sectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
      child: Text(
        title,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    );
  }

  Widget _buildPinCard() {
    return Card(
      elevation: 0,
      color: const Color(0xFFFFFBF3),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0x33F57C00)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: <Widget>[
            TextField(
              controller: _currentPin,
              obscureText: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Current PIN',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _newPin,
              obscureText: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'New PIN (min 4)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _updateAccessPin,
                child: const Text('Update Access PIN'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSliders() {
    return Card(
      elevation: 0,
      color: const Color(0xFFFFFBF3),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0x33F57C00)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 16),
        child: Column(
          children: <Widget>[
            _slider(
              label: 'Auto-Lock Timeout',
              valueLabel: '${_autoLock.round()}s',
              value: _autoLock,
              min: PortalPrefs.minAutoLockSeconds.toDouble(),
              max: PortalPrefs.maxAutoLockSeconds.toDouble(),
              divisions: 117,
              onChanged: (double v) => setState(() => _autoLock = v),
              onChangeEnd: (double v) =>
                  PortalPrefs.instance.setAutoLockSeconds(v.round()),
            ),
            _slider(
              label: 'Shake Sensitivity',
              valueLabel: '${_shake.toStringAsFixed(1)} m/s²',
              value: _shake,
              min: PortalPrefs.minShakeThreshold,
              max: PortalPrefs.maxShakeThreshold,
              divisions: 35,
              onChanged: (double v) => setState(() => _shake = v),
              onChangeEnd: (double v) =>
                  PortalPrefs.instance.setShakeThreshold(v),
            ),
            _slider(
              label: 'Dot Opacity',
              valueLabel: _dotOpacity.toStringAsFixed(1),
              value: _dotOpacity,
              min: PortalPrefs.minDotOpacity,
              max: PortalPrefs.maxDotOpacity,
              divisions: 8,
              onChanged: (double v) => setState(() => _dotOpacity = v),
              onChangeEnd: (double v) => PortalPrefs.instance.setDotOpacity(v),
            ),
            _slider(
              label: 'Dot Top Offset',
              valueLabel: '${_dotTop.round()} px',
              value: _dotTop,
              min: PortalPrefs.minDotTopOffset,
              max: PortalPrefs.maxDotTopOffset,
              divisions: 32,
              onChanged: (double v) => setState(() => _dotTop = v),
              onChangeEnd: (double v) => PortalPrefs.instance.setDotTopOffset(v),
            ),
          ],
        ),
      ),
    );
  }

  Widget _slider({
    required String label,
    required String valueLabel,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required ValueChanged<double> onChanged,
    required ValueChanged<double> onChangeEnd,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
              Text(valueLabel),
            ],
          ),
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          label: valueLabel,
          onChanged: onChanged,
          onChangeEnd: onChangeEnd,
        ),
      ],
    );
  }

  Widget _buildToggles() {
    return Card(
      elevation: 0,
      color: const Color(0xFFFFFBF3),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0x33F57C00)),
      ),
      child: Column(
        children: <Widget>[
          SwitchListTile(
            title: const Text('Face-Down Flip Lock'),
            value: _flipLock,
            onChanged: (bool v) {
              setState(() => _flipLock = v);
              PortalPrefs.instance.setFlipLockEnabled(v);
            },
          ),
          SwitchListTile(
            title: const Text('Double-Press Volume Down Lock'),
            value: _volumeDouble,
            onChanged: (bool v) {
              setState(() => _volumeDouble = v);
              PortalPrefs.instance.setVolumeDoubleEnabled(v);
            },
          ),
          SwitchListTile(
            title: const Text('Two-Finger Swipe Lock'),
            value: _twoFinger,
            onChanged: (bool v) {
              setState(() => _twoFinger = v);
              PortalPrefs.instance.setTwoFingerEnabled(v);
            },
          ),
          SwitchListTile(
            title: const Text('Three-Finger Tap Lock'),
            value: _threeFinger,
            onChanged: (bool v) {
              setState(() => _threeFinger = v);
              PortalPrefs.instance.setThreeFingerEnabled(v);
            },
          ),
          SwitchListTile(
            title: const Text('Notification Shade / Focus-Loss Lock'),
            value: _focusLoss,
            onChanged: (bool v) {
              setState(() => _focusLoss = v);
              PortalPrefs.instance.setFocusLossEnabled(v);
            },
          ),
          SwitchListTile(
            title: const Text('System Back Button Lock'),
            value: _backLock,
            onChanged: (bool v) {
              setState(() => _backLock = v);
              PortalPrefs.instance.setBackButtonLockEnabled(v);
            },
          ),
          SwitchListTile(
            title: const Text('Clear media cache on quick-switch'),
            value: _clearCacheOnSwitch,
            onChanged: (bool v) {
              setState(() => _clearCacheOnSwitch = v);
              PortalPrefs.instance.setClearCacheOnSwitch(v);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildDataButtons() {
    return Column(
      children: <Widget>[
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: _reloadPage,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Reload Portal Page'),
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade600),
            onPressed: _resetAllData,
            icon: const Icon(Icons.delete_forever_rounded),
            label: const Text('Reset All Portal Data'),
          ),
        ),
      ],
    );
  }
}
