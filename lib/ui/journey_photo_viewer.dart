import 'dart:io';

import 'package:material_ui/material_ui.dart';

/// Großansicht der Fotos eines Logbuch-Eintrags: seitlich wischen zum
/// Blättern, mit zwei Fingern zoomen.
class JourneyPhotoViewer extends StatefulWidget {
  final List<File> files;
  final int initialIndex;

  const JourneyPhotoViewer({super.key, required this.files, this.initialIndex = 0});

  @override
  State<JourneyPhotoViewer> createState() => _JourneyPhotoViewerState();
}

class _JourneyPhotoViewerState extends State<JourneyPhotoViewer> {
  late final PageController _controller = PageController(initialPage: widget.initialIndex);
  late int _index = widget.initialIndex;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text('${_index + 1} / ${widget.files.length}'),
      ),
      body: PageView.builder(
        controller: _controller,
        itemCount: widget.files.length,
        onPageChanged: (index) => setState(() => _index = index),
        itemBuilder: (context, index) => InteractiveViewer(
          minScale: 1,
          maxScale: 5,
          child: Center(
            child: Image.file(
              widget.files[index],
              fit: BoxFit.contain,
              errorBuilder: (context, error, stackTrace) => const Icon(
                Icons.broken_image_outlined,
                color: Colors.white54,
                size: 64,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
