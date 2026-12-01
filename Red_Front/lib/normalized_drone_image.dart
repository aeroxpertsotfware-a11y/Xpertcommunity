import 'package:flutter/material.dart';

class NormalizedDroneAsset extends StatelessWidget {
  const NormalizedDroneAsset({
    super.key,
    required this.assetPath,
    this.width,
    this.height,
  });

  final String assetPath;
  final double? width;
  final double? height;

  double get _visualScale {
    final path = assetPath.toLowerCase();
    if (path.contains('phantom-3-professional')) return 2.15;
    if (path.contains('dji professional')) return 1.65;
    return 1;
  }

  @override
  Widget build(BuildContext context) => ClipRect(
        child: SizedBox(
          width: width,
          height: height,
          child: Center(
            child: Transform.scale(
              scale: _visualScale,
              child: Image.asset(assetPath, fit: BoxFit.contain),
            ),
          ),
        ),
      );
}
