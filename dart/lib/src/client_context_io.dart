import 'dart:io';

Map<String, Object?> detectClientContext() {
  final operatingSystem = _operatingSystem(Platform.operatingSystem);
  final regionCode = _regionCode(Platform.localeName);
  return {
    'deviceType': _deviceType(operatingSystem),
    'operatingSystem': operatingSystem,
    'sdk': 'flutter',
    if (regionCode != null) 'regionCode': regionCode,
  };
}

String _operatingSystem(String value) => switch (value.toLowerCase()) {
      'android' => 'android',
      'ios' => 'ios',
      'linux' => 'linux',
      'macos' => 'macos',
      'windows' => 'windows',
      _ => 'other',
    };

String _deviceType(String operatingSystem) =>
    operatingSystem == 'android' || operatingSystem == 'ios'
        ? 'mobile'
        : operatingSystem == 'other'
            ? 'other'
            : 'desktop';

String? _regionCode(String locale) {
  final match = RegExp(r'[-_]([A-Za-z]{2})(?:$|[-_])').firstMatch(locale);
  return match?.group(1)?.toUpperCase();
}
