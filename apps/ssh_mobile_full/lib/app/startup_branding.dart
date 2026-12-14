import 'package:app_ui/app_ui.dart' show AppLoadingIndicator;
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Runtime-independent branding shared by the bootstrap and initial route.
class StartupBranding extends StatelessWidget {
  const StartupBranding({super.key});

  static const productName = 'SSH Mobile';
  // ui-consistency: allow — matches the operating-system splash before themes load.
  static const background = Colors.white;
  // ui-consistency: allow — startup artwork colors match the native launch assets.
  static const _wordmark = Color(0xFF1E293B);
  // ui-consistency: allow — startup artwork colors match the native launch assets.
  static const _progress = Color(0xFF2563EB);
  // ui-consistency: allow — startup artwork colors match the native launch assets.
  static const _progressTrack = Color(0xFFEFF6FF);
  // ui-consistency: allow — bootstrap can report a failure before theme settings exist.
  static const failure = Color(0xFFB42318);

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final shortSide = math.min(
            constraints.maxWidth,
            constraints.maxHeight,
          );
          final logoSize = (shortSide * .25).clamp(64.0, 128.0);
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: constraints.maxWidth,
                minHeight: constraints.maxHeight,
              ),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SvgPicture.asset(
                      'assets/app_icon.svg',
                      width: logoSize,
                      height: logoSize,
                      fit: BoxFit.contain,
                      excludeFromSemantics: true,
                    ),
                    const SizedBox(height: 20),
                    const Text(
                      productName,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: _wordmark,
                        fontSize: 22,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -.4,
                      ),
                    ),
                    const SizedBox(height: 28),
                    const SizedBox.square(
                      dimension: 28,
                      child: AppLoadingIndicator(
                        size: 28,
                        color: _progress,
                        backgroundColor: _progressTrack,
                        strokeWidth: 2.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
