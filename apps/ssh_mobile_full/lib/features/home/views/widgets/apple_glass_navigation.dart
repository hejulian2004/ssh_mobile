import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

/// Hosts the system glass navigation when the Apple runner provides it.
class AppleGlassNavigation extends StatefulWidget {
  const AppleGlassNavigation({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.vertical,
    required this.fallback,
    this.width,
    this.settingsLabel,
    this.onSelected,
    this.onSettings,
  });

  final List<String> labels;
  final int selectedIndex;
  final bool vertical;
  final Widget fallback;
  final double? width;
  final String? settingsLabel;
  final ValueChanged<int>? onSelected;
  final VoidCallback? onSettings;

  @override
  State<AppleGlassNavigation> createState() => _AppleGlassNavigationState();
}

class _AppleGlassNavigationState extends State<AppleGlassNavigation> {
  static const _viewType = 'ssh_mobile/apple_glass_navigation';
  static const _availability = MethodChannel(_viewType);
  MethodChannel? _viewChannel;
  bool _available = false;
  bool _dark = false;

  @override
  void initState() {
    super.initState();
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.macOS)) {
      unawaited(_loadAvailability());
    }
  }

  Future<void> _loadAvailability() async {
    try {
      if (await _availability.invokeMethod<bool>('isAvailable') == true &&
          mounted) {
        setState(() => _available = true);
      }
    } on MissingPluginException {
      // Older Apple runners do not register the native view.
    } on PlatformException {
      // Continue with the Flutter navigation when the system view is unavailable.
    }
  }

  Map<String, Object?> get _configuration => {
    'labels': widget.labels,
    'selected': widget.selectedIndex,
    'vertical': widget.vertical,
    'showLabels': !widget.vertical || (widget.width ?? 0) >= 160,
    'settingsLabel': widget.vertical ? widget.settingsLabel : null,
    'dark': _dark,
  };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (dark != _dark) {
      _dark = dark;
      unawaited(_sync());
    }
  }

  @override
  void didUpdateWidget(AppleGlassNavigation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedIndex != widget.selectedIndex ||
        oldWidget.width != widget.width ||
        oldWidget.settingsLabel != widget.settingsLabel ||
        !listEquals(oldWidget.labels, widget.labels)) {
      unawaited(_sync());
    }
  }

  void _onCreated(int id) {
    if (!mounted) return;
    final channel = MethodChannel('$_viewType/$id');
    _viewChannel = channel;
    channel.setMethodCallHandler((call) async {
      if (!mounted || _viewChannel != channel) return;
      final index = call.arguments;
      if (call.method == 'select' &&
          index is int &&
          index >= 0 &&
          index < widget.labels.length) {
        widget.onSelected?.call(index);
      } else if (call.method == 'settings' && widget.vertical) {
        widget.onSettings?.call();
      }
    });
    unawaited(_sync());
  }

  Future<void> _sync() async {
    final channel = _viewChannel;
    if (channel == null) return;
    try {
      await channel.invokeMethod<void>('update', _configuration);
    } on MissingPluginException {
      _restoreFallback(channel);
    } on PlatformException {
      _restoreFallback(channel);
    }
  }

  void _restoreFallback(MethodChannel channel) {
    if (!mounted || _viewChannel != channel) return;
    channel.setMethodCallHandler(null);
    _viewChannel = null;
    setState(() => _available = false);
  }

  @override
  void dispose() {
    _viewChannel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_available) return widget.fallback;
    final Widget view = defaultTargetPlatform == TargetPlatform.iOS
        ? UiKitView(
            viewType: _viewType,
            creationParams: _configuration,
            creationParamsCodec: const StandardMessageCodec(),
            onPlatformViewCreated: _onCreated,
          )
        : AppKitView(
            viewType: _viewType,
            creationParams: _configuration,
            creationParamsCodec: const StandardMessageCodec(),
            onPlatformViewCreated: _onCreated,
          );
    if (widget.vertical) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
        child: SizedBox(width: widget.width ?? 68, child: view),
      );
    }
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: SizedBox(height: 62, width: double.infinity, child: view),
    );
  }
}
