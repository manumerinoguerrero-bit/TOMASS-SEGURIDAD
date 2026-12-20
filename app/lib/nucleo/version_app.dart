// ============================================================================
// Tomass Seguridad — Qué versión de la app es esta
// ============================================================================
// El número lo pone la compilación en GitHub (--dart-define=APK_NUMERO=...) y
// coincide con el release "APK #N". En una compilación local queda "dev".
// ============================================================================

const String kApkNumero = String.fromEnvironment('APK_NUMERO', defaultValue: 'dev');

/// Texto para mostrar: "APK #155" o "APK de desarrollo".
String get etiquetaVersionApp =>
    kApkNumero == 'dev' ? 'APK de desarrollo' : 'APK #$kApkNumero';
