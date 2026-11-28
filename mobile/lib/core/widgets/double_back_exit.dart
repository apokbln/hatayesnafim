import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

/// Alt menülü ana ekranlarda Android geri tuşu davranışı:
///  - İlk sekmede değilse → ilk sekmeye döner
///  - İlk sekmedeyse → "Çıkmak için tekrar basın" uyarısı; 2 sn içinde tekrar basılırsa uygulama kapanır
class DoubleBackToExit extends StatefulWidget {
  const DoubleBackToExit({super.key, required this.shell, required this.child});

  final StatefulNavigationShell shell;
  final Widget child;

  @override
  State<DoubleBackToExit> createState() => _DoubleBackToExitState();
}

class _DoubleBackToExitState extends State<DoubleBackToExit> {
  static const _window = Duration(seconds: 2);
  DateTime? _lastPress;

  void _onBack() {
    if (widget.shell.currentIndex != 0) {
      widget.shell.goBranch(0);
      return;
    }
    final now = DateTime.now();
    if (_lastPress != null && now.difference(_lastPress!) < _window) {
      SystemNavigator.pop();
      return;
    }
    _lastPress = now;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Çıkmak için tekrar geri tuşuna basın'), duration: _window));
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack();
      },
      child: widget.child,
    );
  }
}
