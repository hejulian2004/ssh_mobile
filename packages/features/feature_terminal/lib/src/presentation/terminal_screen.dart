import 'terminal_palette.dart';

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:xterm/xterm.dart';
import 'package:animations/animations.dart';

import 'package:app_core/app_core.dart' as app_core;
import 'package:app_ui/app_ui.dart';

import '../application/terminal_session_viewmodel.dart';
import '../domain/terminal_models.dart';
import '../domain/terminal_ports.dart';
import '../domain/terminal_strings.dart';
import 'terminal_app_bar.dart';
import 'terminal_connection_overlay.dart';
import 'terminal_copy_screen.dart';
import 'terminal_shortcut_panel.dart';
import 'terminal_view_area.dart';
import 'terminal_settings_screen.dart';

part 'terminal_settings_models.dart';
part 'terminal_windows_input.dart';
part 'terminal_dialogs.dart';

class TerminalScreen extends StatefulWidget {
  final String connectionId;
  final String sessionId;

  const TerminalScreen({
    super.key,
    required this.connectionId,
    required this.sessionId,
  });

  @override
  State<TerminalScreen> createState() => _TerminalScreenState();
}

class _TerminalScreenState extends State<TerminalScreen>
    with WidgetsBindingObserver {
  static const double _minTerminalFontSize =
      TerminalSessionViewModel.minFontSize;
  static const double _maxTerminalFontSize =
      TerminalSessionViewModel.maxFontSize;

  final GlobalKey<TerminalViewState> _terminalViewKey =
      GlobalKey<TerminalViewState>();
  Offset _lastLongPressPosition = Offset.zero;
  Timer? _longPressTimer;
  Timer? _resizeTimer;
  int _activePointers = 0;
  bool _terminalMenuOpen = false;
  TerminalTheme? _cachedTerminalTheme;
  bool? _cachedTerminalThemeIsDark;
  Color? _cachedTerminalThemeBackground;
  String? _cachedTerminalThemeId;

  String? _serverName;
  String? _serverEndpoint;

  bool get _isWindowsTerminalTarget {
    return !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
  }

  bool get _useWindowsBottomShortcutPanel {
    return _isWindowsTerminalTarget;
  }

  TerminalStrings _strings(BuildContext context) {
    return TerminalStrings(context.read<TerminalSettingsPort>().language);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadServerInfo();
  }

  void _loadServerInfo() {
    final config = context.read<TerminalConnectionPort>().getConnection(
      widget.connectionId,
    );
    if (config != null) {
      _serverName = config.name;
      _serverEndpoint = '${config.username}@${config.host}:${config.port}';
    }
  }

  void _replaceWithTerminalSession(
    TerminalWindowSnapshot session, {
    bool animated = false,
  }) {
    Navigator.of(context).pushAndRemoveUntil(
      animated ? _fadeTerminalRoute(session) : _instantTerminalRoute(session),
      (route) => route.isFirst,
    );
  }

  Route<void> _instantTerminalRoute(TerminalWindowSnapshot session) {
    return PageRouteBuilder<void>(
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      pageBuilder: (_, _, _) => TerminalScreen(
        connectionId: session.connectionId,
        sessionId: session.id,
      ),
    );
  }

  Route<void> _fadeTerminalRoute(TerminalWindowSnapshot session) {
    return PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 300),
      reverseTransitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (context, animation, secondaryAnimation) =>
          SharedAxisTransition(
            animation: animation,
            secondaryAnimation: secondaryAnimation,
            transitionType: SharedAxisTransitionType.scaled,
            child: TerminalScreen(
              connectionId: session.connectionId,
              sessionId: session.id,
            ),
          ),
    );
  }

  Color _getThemeBackground(String themeId, bool isDark) =>
      terminalPaletteBackground(
        themeId,
        isDark,
        context.read<TerminalSettingsPort>().oledDark,
      );

  TerminalTheme _terminalTheme(bool isDark, Color background, String themeId) {
    final cached = _cachedTerminalTheme;
    if (cached != null &&
        _cachedTerminalThemeIsDark == isDark &&
        _cachedTerminalThemeBackground == background &&
        _cachedTerminalThemeId == themeId) {
      return cached;
    }

    final theme = buildTerminalPalette(isDark, background, themeId);
    _cachedTerminalTheme = theme;
    _cachedTerminalThemeIsDark = isDark;
    _cachedTerminalThemeBackground = background;
    _cachedTerminalThemeId = themeId;
    return theme;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // App cycle resumed handled by session init/attaching, no additional action needed here
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<TerminalSessionViewModel>(
      create: (context) => TerminalSessionViewModel.fromContext(
        context,
        sessionId: widget.sessionId,
        connectionId: widget.connectionId,
      ),
      child: Consumer<TerminalSessionViewModel>(
        builder: (context, viewModel, child) {
          final ctrlActive = viewModel.ctrlActive;
          final altActive = viewModel.altActive;
          final terminalFontSize = viewModel.fontSize;

          final appSettings = context
              .select<TerminalSettingsPort, _TerminalSettingsSnapshot>(
                _TerminalSettingsSnapshot.from,
              );
          final strings = TerminalStrings(appSettings.language);
          final isConnected = viewModel.isConnected;
          final connectionState = viewModel.connectionState;
          final isDark = Theme.of(context).brightness == Brightness.dark;
          final terminalBackground = _getThemeBackground(
            appSettings.terminalThemeId,
            isDark,
          );
          final toolbarColor = terminalBackground;
          final useWideDesktopSideShortcutPanel =
              !_useWindowsBottomShortcutPanel &&
              MediaQuery.sizeOf(context).width >= AppBreakpoints.wideDesktop;

          final terminalView = TerminalViewArea(
            terminalViewKey: _terminalViewKey,
            terminal: viewModel.terminal,
            controller: viewModel.terminalController,
            focusNode: viewModel.terminalFocusNode,
            theme: _terminalTheme(
              isDark,
              terminalBackground,
              appSettings.terminalThemeId,
            ),
            fontSize: terminalFontSize,
            minFontSize: _minTerminalFontSize,
            maxFontSize: _maxTerminalFontSize,
            onFontSizeChanged: (size) => viewModel.setFontSize(size),
            onScaleEnd: () => _syncTerminalSize(viewModel),
            onPointerDown: (event) =>
                _handleTerminalPointerDown(event, viewModel),
            onPointerMove: _handleTerminalPointerMove,
            onPointerUp: _handleTerminalPointerUp,
            onPointerCancel: _handleTerminalPointerCancel,
            useWindowsCommandInput: _isWindowsTerminalTarget,
            onSecondaryTapUp: (details) {
              _lastLongPressPosition = details.globalPosition;
              _requestWindowsAwareTerminalFocus(viewModel);
              unawaited(_showTerminalEditMenu(viewModel));
            },
          );

          final complexInputController = _isWindowsTerminalTarget
              ? viewModel.commandInputController
              : viewModel.complexInputController;

          final shortcutPanel = TerminalShortcutPanel(
            strings: strings,
            toolbarColor: toolbarColor,
            complexInputController: complexInputController,
            onSendData: viewModel.sendData,
            onSendComplexInput: (text) {
              viewModel.submitCommandText(text);
              _requestWindowsAwareTerminalFocus(viewModel);
            },
            onTerminalStroke: viewModel.sendTerminalKeyboardStroke,
            terminalFocusNode: _isWindowsTerminalTarget
                ? viewModel.commandInputFocusNode
                : viewModel.terminalFocusNode,
            ctrlActive: ctrlActive,
            altActive: altActive,
            onToggleCtrl: () {
              viewModel.toggleCtrl();
              if (viewModel.ctrlActive) {
                viewModel.setAltActive(false);
              }
              _requestWindowsAwareTerminalFocus(viewModel);
            },
            onToggleAlt: () {
              viewModel.toggleAlt();
              if (viewModel.altActive) {
                viewModel.setCtrlActive(false);
              }
              _requestWindowsAwareTerminalFocus(viewModel);
            },
          );

          return Scaffold(
            appBar: TerminalScreenAppBar(
              strings: strings,
              displayName: viewModel.displayName,
              serverName: _serverName,
              serverEndpoint: _serverEndpoint,
              connectionState: connectionState,
              isDarkMode: appSettings.isDarkMode,
              reconnectInProgress: viewModel.reconnectInProgress,
              onReconnect: viewModel.reconnect,
              onToggleTheme: context.read<TerminalSettingsPort>().toggleTheme,
              onOpenSettings: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const TerminalSettingsScreen(),
                  ),
                );
              },
              onSwitchWindow: () => _showSessionSwitcher(context),
              onCloseWindow: () => _confirmDisconnect(context),
              onOpenSiblingSession: () => _openSiblingSession(context),
              onSmallerFont: () {
                viewModel.setFontSize(terminalFontSize - 1);
                _syncTerminalSize(viewModel);
              },
              onLargerFont: () {
                viewModel.setFontSize(terminalFontSize + 1);
                _syncTerminalSize(viewModel);
              },
            ),
            body: Stack(
              children: [
                Container(
                  color: terminalBackground,
                  child: useWideDesktopSideShortcutPanel
                      ? Row(
                          children: [
                            Expanded(child: terminalView),
                            SizedBox(
                              width: 360,
                              child: Align(
                                alignment: Alignment.topCenter,
                                child: shortcutPanel,
                              ),
                            ),
                          ],
                        )
                      : Column(
                          children: [
                            Expanded(child: terminalView),
                            if (_isWindowsTerminalTarget)
                              _buildWindowsCommandInput(
                                context,
                                viewModel,
                                toolbarColor,
                                strings,
                              ),
                            shortcutPanel,
                          ],
                        ),
                ),
                if (viewModel.loadingBufferedOutput && isConnected)
                  Positioned.fill(
                    child: AppTerminalSkeleton(
                      backgroundColor: terminalBackground,
                    ),
                  ),
                if (viewModel.loadingBufferedOutput && isConnected)
                  TerminalBufferedOutputIndicator(strings: strings),
                if (!isConnected || viewModel.reconnectInProgress)
                  TerminalConnectionOverlay(
                    strings: strings,
                    connectionState: connectionState,
                    reconnectInProgress: viewModel.reconnectInProgress,
                    terminalBackground: terminalBackground,
                    endpoint: _serverEndpoint ?? _serverName,
                    errorMessage: viewModel.connectionError,
                    onReconnect: viewModel.reconnect,
                    onSwitchWindow: () => _showSessionSwitcher(context),
                    onCloseWindow: () => _confirmDisconnect(context),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _syncTerminalSize(TerminalSessionViewModel viewModel) {
    _resizeTimer?.cancel();
    _resizeTimer = Timer(const Duration(milliseconds: 150), () {
      if (!mounted) return;
      final width = viewModel.terminal.viewWidth;
      final height = viewModel.terminal.viewHeight;
      viewModel.syncTerminalSize(width, height);
      _requestWindowsAwareTerminalFocus(viewModel);
    });
  }

  void _handleTerminalPointerDown(
    PointerDownEvent event,
    TerminalSessionViewModel viewModel,
  ) {
    _activePointers += 1;
    _lastLongPressPosition = event.position;
    _requestWindowsAwareTerminalFocus(viewModel);

    _longPressTimer?.cancel();
    _longPressTimer = Timer(const Duration(milliseconds: 550), () {
      if (!mounted || _activePointers != 1 || _terminalMenuOpen) return;
      viewModel.selectWordAtPosition(_lastLongPressPosition, _terminalViewKey);
      unawaited(_showTerminalEditMenu(viewModel));
    });
  }

  void _handleTerminalPointerMove(PointerMoveEvent event) {
    if ((event.position - _lastLongPressPosition).distance > 8) {
      _longPressTimer?.cancel();
    }
  }

  void _handleTerminalPointerUp(PointerUpEvent event) {
    _activePointers = (_activePointers - 1).clamp(0, 10);
    _longPressTimer?.cancel();
  }

  void _handleTerminalPointerCancel(PointerCancelEvent event) {
    _activePointers = 0;
    _longPressTimer?.cancel();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _longPressTimer?.cancel();
    _resizeTimer?.cancel();
    super.dispose();
  }
}
