import 'dart:io';

import 'package:material_ui/material_ui.dart';

/// Visor de imágenes en pantalla completa con zoom táctil (pinch-to-zoom y doble toque).
/// Usado para ampliar fotos de productos y fotos de guías / facturas / solicitudes.
class ImageViewerScreen extends StatefulWidget {
  final String imagePath;
  final String title;
  final String? subtitle;

  const ImageViewerScreen({
    super.key,
    required this.imagePath,
    required this.title,
    this.subtitle,
  });

  static Future<void> show(
    BuildContext context, {
    required String imagePath,
    required String title,
    String? subtitle,
  }) async {
    final file = File(imagePath);
    if (!file.existsSync()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('La imagen ya no está disponible en el dispositivo.')),
      );
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ImageViewerScreen(
          imagePath: imagePath,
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
  final TransformationController _controller = TransformationController();
  bool _zoomedIn = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _toggleZoom() {
    setState(() {
      if (_zoomedIn) {
        _controller.value = Matrix4.identity();
        _zoomedIn = false;
      } else {
        _controller.value = Matrix4.diagonal3Values(2.4, 2.4, 1.0);
        _zoomedIn = true;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black87,
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.title,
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
            child: GestureDetector(
              onDoubleTap: _toggleZoom,
              child: InteractiveViewer(
                transformationController: _controller,
                minScale: 0.8,
                maxScale: 5.0,
                boundaryMargin: const EdgeInsets.all(40),
                child: Center(
                  child: Image.file(
                    File(widget.imagePath),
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
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 20,
            child: IgnorePointer(
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Text(
                    'Pellizque o toque dos veces para hacer zoom',
                    style: TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
