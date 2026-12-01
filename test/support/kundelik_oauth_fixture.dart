import 'dart:convert';
import 'package:schoolhub/data/kundelik.dart';

// Deliberately fictional UUIDs; not credentials issued by a service.
KundelikRegistration get syntheticRegistration => KundelikRegistration(
  '00000000-0000-4000-8000-000000000001',
  '00000000-0000-4000-8000-000000000002',
  Uri.parse('http://127.0.0.1:24873/schoolhub/callback'),
);
String syntheticGrant({String account = '1001', bool refresh = false}) =>
    jsonEncode({
      'accessToken': 'synthetic-kundelik-token',
      'user_str': account,
      'scope': 'CommonInfo,EducationalInfo',
      'expiresIn': 3600,
      if (refresh) 'refreshToken': 'synthetic-refresh-token',
    });
