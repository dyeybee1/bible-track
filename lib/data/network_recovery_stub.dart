import 'dart:async';

class NetworkRecoveryListener {
  const NetworkRecoveryListener();
  Stream<void> get online => const Stream<void>.empty();
  void dispose() {}
}
