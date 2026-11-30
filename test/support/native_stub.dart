import 'package:flutter/services.dart';

/// Every test receives a new in-memory OS store; never reads the real keyring.
class NativeStub {
  final secrets = <String, String>{};
  Future<dynamic> call(MethodCall call) async {
    final slot =
        (call.arguments is Map ? call.arguments['slot'] : null) as String? ??
        'legacy';
    switch (call.method) {
      case 'appearance':
        return <String, dynamic>{};
      case 'secretRead':
        return secrets[slot];
      case 'secretWrite':
        secrets[slot] = call.arguments['token'] as String;
        return null;
      case 'secretClear':
        secrets.remove(slot);
        return null;
      default:
        return null;
    }
  }
}
