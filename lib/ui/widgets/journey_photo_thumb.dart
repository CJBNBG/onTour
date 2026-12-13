import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../util/app_tooltips.dart';

/// Kleine Vorschau eines Fotos (quadratisch zugeschnitten). Mit [onRemove]
/// erscheint oben rechts ein Kreuz zum Entfernen, mit [onTap] öffnet ein
/// Antippen z. B. die Großansicht.
class JourneyPhotoThumb extends StatelessWidget {
  final File file;
  final double size;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;

  const JourneyPhotoThumb({
    super.key,
    required this.file,
    this.size = 96,
    this.onTap,
    this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final thumb = ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.file(
        file,
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: (size * 3).round(),
        errorBuilder: (context, error, stackTrace) => Container(
          width: size,
          height: size,
          color: scheme.surfaceContainerHighest,
          child: Icon(Icons.broken_image_outlined, color: scheme.onSurfaceVariant),
        ),
      ),
    );

    return Stack(
      clipBehavior: Clip.none,
      children: [
        GestureDetector(onTap: onTap, child: thumb),
        if (onRemove != null)
          Positioned(
            top: -6,
            right: -6,
            child: Tooltip(
              message: AppTooltips.photoRemove,
              child: GestureDetector(
                onTap: onRemove,
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    shape: BoxShape.circle,
                    border: Border.all(color: scheme.outline),
                  ),
                  child: Icon(Icons.close, size: 16, color: scheme.onSurface),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
