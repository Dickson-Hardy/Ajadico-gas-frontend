import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ajadico_gas/core/widgets/ajadico_logo.dart';

// Export the existing code-drawn emblem; never replaces or invents the brand.
void main() {
  testWidgets('export existing Ajadico emblem as PWA icons', (tester) async {
    tester.view.physicalSize = const Size(512, 512);
    tester.view.devicePixelRatio = 1;
    final key = GlobalKey();
    await tester.pumpWidget(MaterialApp(
        home: Center(
            child: RepaintBoundary(
                key: key,
                child: Container(
                    width: 512,
                    height: 512,
                    color: const Color(0xFF0D5C52),
                    child:
                        const Center(child: AjadicoLogo.emblem(size: 320)))))));
    await tester.pumpAndSettle();
    final boundary =
        key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    await tester.runAsync(() async {
      await Directory('web/icons').create(recursive: true);
      for (final size in [180, 192, 512]) {
        final image = await boundary.toImage(pixelRatio: size / 512);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('web/icons/icon-$size.png')
            .writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      }
    });
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}
