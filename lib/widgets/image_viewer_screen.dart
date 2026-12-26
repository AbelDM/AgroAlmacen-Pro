import 'dart:io';

import 'package:material_ui/material_ui.dart';

/// Visor de imágenes en pantalla completa con zoom táctil (pinch-to-zoom y doble toque)
/// y soporte para galería deslizable cuando un producto tiene múltiples fotos/presentaciones.
class ImageViewerScreen extends StatefulWidget {
  final List<String> imagePaths;
  final int initialIndex;
  final String title;
  final String? subtitle;

  const ImageViewerScreen({
    super.key,
    required this.imagePaths,
    this.initialIndex = 0,
    required this.title,
    this.subtitle,
  });

  static Future<void> show(
    BuildContext context, {
    required String imagePath,
    required String title,
    String? subtitle,
  }) async {
    await showGallery(
      context,
      imagePaths: [imagePath],
      initialIndex: 0,
      title: title,
      subtitle: subtitle,
    );
  }

  static Future<void> showGallery(
    BuildContext context, {
    required List<String> imagePaths,
    int initialIndex = 0,
    required String title,
    String? subtitle,
  }) async {
    final validPaths = imagePaths
        .where((p) => p.trim().isNotEmpty && File(p).existsSync())
        .toList();
    if (validPaths.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('La imagen ya no está disponible en el dispositivo.'),
        ),
      );
      return;
    }
    final safeIndex = initialIndex.clamp(0, validPaths.length - 1);
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ImageViewerScreen(
          imagePaths: validPaths,
          initialIndex: safeIndex,
          title: title,
          subtitle: subtitle,
        ),
      ),
    );
  }

  @override
  State<ImageViewerScreen> createState() => _ImageViewerScreenState();
}

class _ImageViewerScreenState extends State<ImageViewerScreen> {
  late final PageController _pageController;
  final Map<int, TransformationController> _zoomControllers = {};
  late int _currentIndex;
  bool _zoomedIn = false;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _pageController = PageController(initialPage: _currentIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    for (final c in _zoomControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  TransformationController _controllerFor(int index) {
    return _zoomControllers.putIfAbsent(index, TransformationController.new);
  }

  void _toggleZoom() {
    final ctrl = _controllerFor(_currentIndex);
    setState(() {
      if (_zoomedIn) {
        ctrl.value = Matrix4.identity();
        _zoomedIn = false;
      } else {
        ctrl.value = Matrix4.diagonal3Values(2.4, 2.4, 1.0);
        _zoomedIn = true;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.imagePaths.length;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black87,
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              total > 1
                  ? '${widget.title} (${_currentIndex + 1}/$total)'
                  : widget.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            if (widget.subtitle != null && widget.subtitle!.isNotEmpty)
              Text(
                widget.subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: Colors.white70),
              ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: _zoomedIn ? 'Restablecer zoom' : 'Ampliar',
            icon: Icon(_zoomedIn ? Icons.zoom_out_rounded : Icons.zoom_in_rounded),
            onPressed: _toggleZoom,
          ),
        ],
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: PageView.builder(
              controller: _pageController,
              itemCount: total,
              onPageChanged: (idx) {
                setState(() {
                  _currentIndex = idx;
                  _zoomedIn = false;
                });
              },
              itemBuilder: (_, idx) {
                final path = widget.imagePaths[idx];
                final ctrl = _controllerFor(idx);
                return GestureDetector(
                  onDoubleTap: _toggleZoom,
                  child: InteractiveViewer(
                    transformationController: ctrl,
                    minScale: 0.8,
                    maxScale: 5.0,
                    boundaryMargin: const EdgeInsets.all(40),
                    child: Center(
                      child: Image.file(
                        File(path),
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) => const Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.broken_image_outlined,
                                color: Colors.white54, size: 56),
                            SizedBox(height: 10),
                            Text(
                              'No se pudo cargar la imagen',
                              style: TextStyle(color: Colors.white70),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 20,
            child: IgnorePointer(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (total > 1) ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List.generate(total, (i) {
                        final active = i == _currentIndex;
                        return Container(
                          width: active ? 18 : 7,
                          height: 7,
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          decoration: BoxDecoration(
                            color: active ? Colors.white : Colors.white38,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        );
                      }),
                    ),
                    const SizedBox(height: 8),
                  ],
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      total > 1
                          ? 'Deslice para ver otras fotos • Pellizque o doble toque para zoom'
                          : 'Pellizque o toque dos veces para hacer zoom',
                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
