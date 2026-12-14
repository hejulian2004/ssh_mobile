import 'package:material_ui/material_ui.dart';

import 'screen_share_annotation_codec.dart';
import 'screen_share_annotation_palette.dart';
import 'screen_share_annotation_session.dart';

/// Receiver controls for one annotation session. The bar sits outside the video.
final class ScreenShareAnnotationToolbar extends StatelessWidget {
  const ScreenShareAnnotationToolbar({
    required this.session,
    required this.painting,
    required this.tool,
    required this.color,
    required this.onPainting,
    required this.onTool,
    required this.onColor,
    super.key,
  });

  final ScreenShareAnnotationSession session;
  final bool painting;
  final ScreenShareAnnotationTool tool;
  final ScreenShareAnnotationColor color;
  final ValueChanged<bool> onPainting;
  final ValueChanged<ScreenShareAnnotationTool> onTool;
  final ValueChanged<ScreenShareAnnotationColor> onColor;

  @override
  Widget build(BuildContext context) {
    final chinese = Localizations.localeOf(context).languageCode == 'zh';
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final ready = session.canPaint;
        return Material(
          color: ScreenShareAnnotationPalette.toolbarSurface,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _toolRow(chinese: chinese, ready: ready),
                if (painting) _colorRow(chinese: chinese, ready: ready),
                _statusLine(chinese: chinese, ready: ready),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _toolRow({required bool chinese, required bool ready}) {
    final canUseTool = ready && painting;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: chinese ? '标注' : 'Annotate',
          color: painting
              ? ScreenShareAnnotationPalette.selectedTool
              : ScreenShareAnnotationPalette.toolbarForeground,
          onPressed: ready ? () => onPainting(!painting) : null,
          icon: const Icon(Icons.edit_outlined),
        ),
        IconButton(
          tooltip: chinese ? '画笔' : 'Pen',
          color: tool == ScreenShareAnnotationTool.pen
              ? ScreenShareAnnotationPalette.selectedTool
              : ScreenShareAnnotationPalette.toolbarForeground,
          onPressed: canUseTool
              ? () => onTool(ScreenShareAnnotationTool.pen)
              : null,
          icon: const Icon(Icons.gesture),
        ),
        IconButton(
          tooltip: chinese ? '激光笔' : 'Laser',
          color: tool == ScreenShareAnnotationTool.laser
              ? ScreenShareAnnotationPalette.selectedTool
              : ScreenShareAnnotationPalette.toolbarForeground,
          onPressed: canUseTool
              ? () => onTool(ScreenShareAnnotationTool.laser)
              : null,
          icon: const Icon(Icons.highlight_alt),
        ),
        IconButton(
          tooltip: chinese ? '撤销' : 'Undo',
          color: ScreenShareAnnotationPalette.toolbarForeground,
          onPressed: canUseTool ? session.undo : null,
          icon: const Icon(Icons.undo),
        ),
        IconButton(
          tooltip: chinese ? '清空' : 'Clear',
          color: ScreenShareAnnotationPalette.toolbarForeground,
          onPressed: canUseTool ? session.clear : null,
          icon: const Icon(Icons.delete_outline),
        ),
      ],
    );
  }

  Widget _colorRow({required bool chinese, required bool ready}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final entry in ScreenShareAnnotationColor.values)
          IconButton(
            tooltip: _colorLabel(entry, chinese),
            onPressed: ready ? () => onColor(entry) : null,
            icon: Icon(
              entry == color ? Icons.circle : Icons.circle_outlined,
              color: ScreenShareAnnotationPalette.swatch(entry),
            ),
          ),
      ],
    );
  }

  Widget _statusLine({required bool chinese, required bool ready}) {
    final message = !ready
        ? (chinese ? '标注通道未就绪' : 'Annotation channel is not ready')
        : session.remoteDisplayReady == false
        ? (chinese ? '对方看不见标记' : 'The other device cannot show marks')
        : null;
    if (message == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
      child: Text(
        message,
        style: const TextStyle(
          color: ScreenShareAnnotationPalette.toolbarForeground,
          fontSize: 12,
        ),
      ),
    );
  }
}

String _colorLabel(ScreenShareAnnotationColor color, bool chinese) =>
    switch (color) {
      ScreenShareAnnotationColor.red => chinese ? '红色' : 'Red',
      ScreenShareAnnotationColor.amber => chinese ? '黄色' : 'Amber',
      ScreenShareAnnotationColor.green => chinese ? '绿色' : 'Green',
      ScreenShareAnnotationColor.blue => chinese ? '蓝色' : 'Blue',
    };
