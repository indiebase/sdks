import 'client_context_stub.dart'
    if (dart.library.io) 'client_context_io.dart'
    if (dart.library.html) 'client_context_web.dart' as implementation;

Map<String, Object?>? detectClientContext() =>
    implementation.detectClientContext();
