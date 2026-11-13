import 'dart:js_interop';

@JS('ajadicoInstall')
external void _install();

void installWebApp() => _install();
