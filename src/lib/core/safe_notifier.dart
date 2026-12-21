import 'package:flutter/foundation.dart';

/// Screen-scoped providers start a request in `create:`; if the screen closes first, the late
/// `notifyListeners()` is skipped instead of throwing on a disposed notifier.
mixin SafeNotifier on ChangeNotifier {
  bool _disposed = false;

  bool get isDisposed => _disposed;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
