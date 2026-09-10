// ignore_for_file: deprecated_member_use

import 'dart:html' as html;

Map<String, Object?> detectClientContext() {
  final userAgent = html.window.navigator.userAgent.toLowerCase();
  final operatingSystem = _operatingSystem(userAgent);
  final regionCode = _regionCode(html.window.navigator.language);
  return {
    'deviceType': _deviceType(userAgent, operatingSystem),
    'operatingSystem': operatingSystem,
    'sdk': 'flutter',
    if (regionCode != null) 'regionCode': regionCode,
  };
}

String _operatingSystem(String userAgent) {
  if (RegExp(r'iphone|ipad|ipod').hasMatch(userAgent)) return 'ios';
  if (userAgent.contains('android')) return 'android';
  if (userAgent.contains('cros')) return 'chromeos';
  if (userAgent.contains('windows')) return 'windows';
  if (userAgent.contains('mac os')) return 'macos';
  if (userAgent.contains('linux')) return 'linux';
  return 'other';
}

String _deviceType(String userAgent, String operatingSystem) {
  if (userAgent.contains('ipad') ||
      (operatingSystem == 'android' && !userAgent.contains('mobile'))) {
    return 'tablet';
  }
  if (operatingSystem == 'ios' ||
      operatingSystem == 'android' ||
      userAgent.contains('mobile')) {
    return 'mobile';
  }
  return operatingSystem == 'other' ? 'other' : 'desktop';
}

String? _regionCode(String locale) {
  final match = RegExp(r'[-_]([A-Za-z]{2})(?:$|[-_])').firstMatch(locale);
  return match?.group(1)?.toUpperCase();
}
