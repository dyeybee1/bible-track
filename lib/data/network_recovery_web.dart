import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

class NetworkRecoveryListener {
  NetworkRecoveryListener() {
    _callback = ((web.Event _) => _online.add(null)).toJS;
    web.window.addEventListener('online', _callback);
  }

  final StreamController<void> _online = StreamController<void>.broadcast();
  late final JSFunction _callback;

  Stream<void> get online => _online.stream;

  void dispose() {
    web.window.removeEventListener('online', _callback);
    _online.close();
  }
}
