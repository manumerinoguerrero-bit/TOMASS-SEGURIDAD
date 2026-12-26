// ============================================================================
// Tomass Seguridad — Colores y estilos de toda la app
// ============================================================================
// Todos los colores del sistema salen de acá. Si algún día hay que cambiar un
// color, se cambia en este archivo y cambia en todas las pantallas.
//
// PALETA CORPORATIVA (estilo Merlyn Seguridad)
//
//   La app usa el mismo lenguaje visual de Merlyn: azul marino corporativo
//   como color principal + dorado como acento. Se abandonó el grafito
//   industrial anterior porque el cliente prefiere el look más profesional
//   y "de empresa de seguridad seria" que da el azul.
//
//   Los nombres de las constantes (Colores.grafito, Colores.grafitoClaro)
//   se mantienen a propósito, aunque los valores ahora son azul marino:
//   así el resto del código sigue funcionando sin tocar una sola pantalla.
//   Pensalo como "grafito" = "el color principal de la marca", sea cual sea.
//
// LA REGLA DEL ROJO
//
//   El ROJO se usa ÚNICAMENTE para denegar o alertar. Nunca como decoración.
//   Con el azul de base, el rojo en pantalla significa siempre una sola cosa.
// ============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

class Colores {
  const Colores._();

  // ---- Base: encabezados, botones principales, barra lateral --------------
  // Azul marino corporativo estilo Merlyn.
  static const Color grafito = Color(0xFF0D2B5E);
  static const Color grafitoClaro = Color(0xFF1A4080);
  static const Color grafitoSuave = Color(0xFF2A5AB0);

  /// Azul marino más oscuro, para gradientes y sombras.
  static const Color azulOscuro = Color(0xFF071A3E);

  /// Dorado corporativo, acento y detalles decorativos.
  static const Color dorado = Color(0xFFC9A24E);
  static const Color doradoOscuro = Color(0xFF8A6D1F);
  static const Color doradoClaro = Color(0xFFE5C988);

  // ---- Señales. Cada una significa UNA sola cosa --------------------------
  /// Solo para acceso aprobado.
  static const Color verde = Color(0xFF1B7F44);
  static const Color verdeOscuro = Color(0xFF1E7D45);

  /// Solo para acceso denegado o peligro.
  static const Color rojo = Color(0xFFC0392B);
  static const Color rojoOscuro = Color(0xFFB03225);

  /// Solo para algo que espera atención: autos en la barrera, paquetes viejos.
  static const Color naranja = Color(0xFFB45F06);
  static const Color naranjaOscuro = Color(0xFFB47409);

  // ---- Fondos y textos ----------------------------------------------------
  static const Color fondo = Color(0xFFF4F6FA);
  static const Color superficie = Colors.white;
  static const Color texto = Color(0xFF1A1A2E);
  static const Color textoSuave = Color(0xFF4B5563);
  static const Color textoTenue = Color(0xFF6B7280);
  static const Color linea = Color(0xFFE5E7EB);

  /// El rojo del aro del logo. Se usa SOLO al dibujar el logo, en ningún otro
  /// lugar de la interfaz.
  static const Color rojoDelLogo = Color(0xFFC62828);

  // ---- Tokens nuevos (rediseño visual, etapa 0) ----------------------------
  /// Borde de campos de texto: contraste >= 3:1 sobre blanco.
  static const Color bordeCampo = Color(0xFF8A93A1);

  /// Borde sutil de tarjetas (negro al 9 %).
  static const Color bordeTarjeta = Color(0x17000000);

  /// Gris de botones deshabilitados (el que tenía textoTenue antes).
  static const Color deshabilitado = Color(0xFF9CA3AF);

  // Paleta nocturna (OLED). Declarada para una etapa posterior: todavía NO
  // se usa en ninguna pantalla ni está activada.
  static const Color fondoNoche = Color(0xFF05080F);
  static const Color superficieNoche = Color(0xFF10141F);
  static const Color superficieNocheElevada = Color(0xFF171E2E);
  static const Color textoNoche = Color(0xFFF2F5FA);
  static const Color textoSuaveNoche = Color(0xFFAAB4C6);
  static const Color textoTenueNoche = Color(0xFF8A93A5);
  static const Color verdeNoche = Color(0xFF4DD887);
  static const Color naranjaNoche = Color(0xFFFFB74D);
  static const Color rojoNoche = Color(0xFFFF6B5E);
  static const Color doradoNoche = Color(0xFFE5C988);
  static const Color primarioNoche = Color(0xFF6FA3FF);
  static const Color lineaNoche = Color(0xFF2A3347);
}

class Medidas {
  const Medidas._();

  static const double margen = 16;
  static const double margenChico = 10;

  /// Radio grande, para cards y bottom sheets (estilo Merlyn).
  static const double redondeo = 18;

  /// Radio mediano, para botones e inputs.
  static const double redondeoChico = 14;

  /// Alto mínimo de un botón que el guardia toca con guantes o el residente
  /// desde el auto. Más grande que el mínimo recomendado, a propósito.
  static const double altoBoton = 52;
  static const double altoBotonGigante = 72;

  /// Tamaños táctiles de referencia para el rediseño (aún sin uso).
  static const double altoIcono = 56;
  static const double altoTexto = 48;
}


/// Colores que cambian entre el modo DÍA y el modo NOCHE.
///
/// Las pantallas rediseñadas leen sus colores de acá (según el tema que les
/// toca) en vez de usar `Colores.*` fijos. Las pantallas que todavía no se
/// rediseñaron siguen siempre en modo día.
class Paleta {
  const Paleta._({
    required this.noche,
    required this.fondo,
    required this.superficie,
    required this.superficieElevada,
    required this.texto,
    required this.textoSuave,
    required this.linea,
    required this.acento,
    required this.verde,
    required this.naranja,
    required this.rojo,
  });

  final bool noche;
  final Color fondo;
  final Color superficie;
  final Color superficieElevada;
  final Color texto;
  final Color textoSuave;
  final Color linea;
  final Color acento;
  final Color verde;
  final Color naranja;
  final Color rojo;

  static const _dia = Paleta._(
    noche: false,
    fondo: Color(0xFFFFFFFF),
    superficie: Color(0xFFF6F8FB),
    superficieElevada: Color(0xFFFFFFFF),
    texto: Color(0xFF0F172A),
    textoSuave: Color(0xFF5B6679),
    linea: Color(0xFFE3E8EF),
    acento: Color(0xFF0E7490),
    verde: Color(0xFF0B7A45),
    naranja: Color(0xFFB45F06),
    rojo: Color(0xFFC0392B),
  );

  static const _noche = Paleta._(
    noche: true,
    fondo: Colores.fondoNoche,
    superficie: Colores.superficieNoche,
    superficieElevada: Colores.superficieNocheElevada,
    texto: Colores.textoNoche,
    textoSuave: Colores.textoSuaveNoche,
    linea: Colores.lineaNoche,
    acento: Color(0xFF22D3EE),
    verde: Colores.verdeNoche,
    naranja: Colores.naranjaNoche,
    rojo: Colores.rojoNoche,
  );

  /// La paleta que corresponde al tema que rodea a [context].
  static Paleta de(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? _noche : _dia;
}

class Tema {
  const Tema._();

  static ThemeData claro() {
    final base = ColorScheme.fromSeed(
      seedColor: Colores.grafito,
      brightness: Brightness.light,
      primary: Colores.grafito,
      onPrimary: Colors.white,
      secondary: Colores.dorado,
      onSecondary: Colors.white,
      surface: Colores.superficie,
      onSurface: Colores.texto,
      error: Colores.rojo,
      onError: Colors.white,
    );

    final tipografia = GoogleFonts.interTextTheme();

    return ThemeData(
      useMaterial3: true,
      colorScheme: base,
      scaffoldBackgroundColor: Colores.fondo,

      // AppBar azul marino, título centrado, estilo Merlyn.
      appBarTheme: AppBarTheme(
        backgroundColor: Colores.grafito,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
        systemOverlayStyle: const SystemUiOverlayStyle(
          statusBarColor: Colores.grafito,
          statusBarIconBrightness: Brightness.light,
          statusBarBrightness: Brightness.dark,
        ),
        titleTextStyle: GoogleFonts.inter(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
          color: Colors.white,
        ),
        iconTheme: const IconThemeData(color: Colors.white),
      ),

      cardTheme: CardThemeData(
        color: Colores.superficie,
        elevation: 0,
        margin: EdgeInsets.zero,
        shadowColor: Colors.black.withValues(alpha: 0.08),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Medidas.redondeo),
          side: const BorderSide(color: Colores.bordeTarjeta),
        ),
      ),

      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: Colores.grafito,
          foregroundColor: Colors.white,
          disabledBackgroundColor: Colores.deshabilitado,
          minimumSize: const Size.fromHeight(Medidas.altoBoton),
          elevation: 2,
          shadowColor: Colores.grafito.withValues(alpha: 0.4),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Medidas.redondeoChico),
          ),
          textStyle: GoogleFonts.inter(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.3,
          ),
        ),
      ),

      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: Colores.grafito,
          minimumSize: const Size.fromHeight(Medidas.altoBoton),
          side: const BorderSide(color: Colores.grafito, width: 1.5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Medidas.redondeoChico),
          ),
          textStyle: GoogleFonts.inter(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),

      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(Medidas.altoBoton),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Medidas.redondeoChico),
          ),
          textStyle: GoogleFonts.inter(
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),

      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: Colores.grafito,
          textStyle: GoogleFonts.inter(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),

      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colores.superficie,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Medidas.redondeoChico),
          borderSide: const BorderSide(color: Colores.bordeCampo),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Medidas.redondeoChico),
          borderSide: const BorderSide(color: Colores.bordeCampo),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Medidas.redondeoChico),
          borderSide: const BorderSide(color: Colores.grafito, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Medidas.redondeoChico),
          borderSide: const BorderSide(color: Colores.rojo, width: 1.5),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Medidas.redondeoChico),
          borderSide: const BorderSide(color: Colores.rojo, width: 2),
        ),
        labelStyle: GoogleFonts.inter(color: Colores.textoSuave),
        hintStyle: GoogleFonts.inter(color: Colores.textoTenue),
      ),

      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colores.superficie,
        indicatorColor: Colores.grafito.withValues(alpha: 0.12),
        elevation: 4,
        shadowColor: Colors.black.withValues(alpha: 0.05),
        height: 68,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith((estados) {
          final activo = estados.contains(WidgetState.selected);
          return GoogleFonts.inter(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: activo ? Colores.grafito : Colores.textoSuave,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((estados) {
          final activo = estados.contains(WidgetState.selected);
          return IconThemeData(
            size: 24,
            color: activo ? Colores.grafito : Colores.textoSuave,
          );
        }),
      ),

      drawerTheme: const DrawerThemeData(
        backgroundColor: Colores.grafito,
        width: 290,
      ),

      chipTheme: ChipThemeData(
        backgroundColor: Colores.grafito.withValues(alpha: 0.08),
        labelStyle: GoogleFonts.inter(
          fontSize: 12,
          color: Colores.grafito,
          fontWeight: FontWeight.w600,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
        ),
        side: BorderSide.none,
      ),

      dividerTheme: const DividerThemeData(
        color: Colores.linea,
        thickness: 1,
        space: 1,
      ),

      dialogTheme: DialogThemeData(
        backgroundColor: Colores.superficie,
        surfaceTintColor: Colores.superficie,
        elevation: 10,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        titleTextStyle: GoogleFonts.inter(
          color: Colores.grafito,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
        contentTextStyle: GoogleFonts.inter(
          color: Colores.texto,
          fontSize: 14,
          height: 1.45,
        ),
      ),

      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colores.superficie,
        surfaceTintColor: Colores.superficie,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),

      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: Colores.grafito,
        contentTextStyle: GoogleFonts.inter(
          color: Colors.white,
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),

      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: Colores.grafito,
        foregroundColor: Colors.white,
        elevation: 4,
      ),

      textTheme: tipografia.copyWith(
        headlineLarge: GoogleFonts.inter(
          fontSize: 30,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.6,
          color: Colores.grafito,
        ),
        headlineMedium: GoogleFonts.inter(
          fontSize: 24,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.4,
          color: Colores.grafito,
        ),
        titleLarge: GoogleFonts.inter(
          fontSize: 19,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
          color: Colores.texto,
        ),
        titleMedium: GoogleFonts.inter(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: Colores.texto,
        ),
        bodyLarge: GoogleFonts.inter(
          fontSize: 15,
          color: Colores.texto,
          height: 1.45,
        ),
        bodyMedium: GoogleFonts.inter(
          fontSize: 14,
          color: Colores.texto,
          height: 1.45,
        ),
        bodySmall: GoogleFonts.inter(
          fontSize: 12.5,
          color: Colores.textoSuave,
          height: 1.4,
        ),
        labelSmall: GoogleFonts.inter(
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.0,
          color: Colores.textoSuave,
        ),
      ),
    );
  }

  /// Modo DÍA del diseño B: igual que el claro, con la barra de arriba blanca
  /// y una línea fina abajo (como en Inicio). Para las pantallas ya rediseñadas.
  static ThemeData diaB() {
    final claro = Tema.claro();
    return claro.copyWith(
      scaffoldBackgroundColor: Colors.white,
      appBarTheme: claro.appBarTheme.copyWith(
        backgroundColor: Colors.white,
        foregroundColor: Colores.texto,
        surfaceTintColor: Colors.transparent,
        shape: const Border(
          bottom: BorderSide(color: Colores.dorado, width: 2),
        ),
        systemOverlayStyle: const SystemUiOverlayStyle(
          statusBarColor: Colors.white,
          statusBarIconBrightness: Brightness.dark,
          statusBarBrightness: Brightness.light,
        ),
        titleTextStyle: GoogleFonts.inter(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
          color: Colores.texto,
        ),
        iconTheme: const IconThemeData(color: Colores.texto),
      ),
    );
  }

  /// Modo NOCHE (azul noche, ahorra batería y no encandila). Parte del tema
  /// claro y solo cambia colores: tamaños, formas y tipografía son los mismos.
  static ThemeData noche() {
    final claro = Tema.claro();
    final esquema = ColorScheme.fromSeed(
      seedColor: Colores.grafito,
      brightness: Brightness.dark,
      primary: const Color(0xFF22D3EE),
      onPrimary: const Color(0xFF04111A),
      secondary: Colores.doradoNoche,
      surface: Colores.superficieNoche,
      onSurface: Colores.textoNoche,
      error: Colores.rojoNoche,
      onError: Colors.black,
    );
    const borde = BorderSide(color: Colores.lineaNoche);
    return claro.copyWith(
      brightness: Brightness.dark,
      colorScheme: esquema,
      scaffoldBackgroundColor: Colores.fondoNoche,
      canvasColor: Colores.superficieNoche,
      appBarTheme: claro.appBarTheme.copyWith(
        backgroundColor: Colores.fondoNoche,
        foregroundColor: Colores.textoNoche,
        systemOverlayStyle: const SystemUiOverlayStyle(
          statusBarColor: Colores.fondoNoche,
          statusBarIconBrightness: Brightness.light,
          statusBarBrightness: Brightness.dark,
        ),
        titleTextStyle: GoogleFonts.inter(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
          color: Colores.textoNoche,
        ),
        iconTheme: const IconThemeData(color: Colores.textoNoche),
      ),
      cardTheme: claro.cardTheme.copyWith(
        color: Colores.superficieNoche,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Medidas.redondeo),
          side: borde,
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: Colores.lineaNoche,
        thickness: 1,
        space: 1,
      ),
      navigationBarTheme: claro.navigationBarTheme.copyWith(
        backgroundColor: Colores.fondoNoche,
        indicatorColor: const Color(0xFF12303A),
        elevation: 0,
        labelTextStyle: WidgetStateProperty.resolveWith((estados) {
          final activo = estados.contains(WidgetState.selected);
          return GoogleFonts.inter(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: activo ? const Color(0xFF22D3EE) : Colores.textoSuaveNoche,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((estados) {
          final activo = estados.contains(WidgetState.selected);
          return IconThemeData(
            size: 24,
            color: activo ? const Color(0xFF22D3EE) : Colores.textoSuaveNoche,
          );
        }),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colores.superficieNoche,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      textTheme: claro.textTheme.apply(
        bodyColor: Colores.textoNoche,
        displayColor: Colores.textoNoche,
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: const Color(0xFF22D3EE),
          textStyle: GoogleFonts.inter(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(foregroundColor: Colores.textoNoche),
      ),
      chipTheme: claro.chipTheme.copyWith(
        backgroundColor: Colores.textoNoche.withValues(alpha: 0.10),
        labelStyle: GoogleFonts.inter(
          fontSize: 12,
          color: Colores.textoNoche,
          fontWeight: FontWeight.w600,
        ),
        iconTheme: const IconThemeData(color: Colores.textoNoche),
      ),
      inputDecorationTheme: claro.inputDecorationTheme.copyWith(
        fillColor: Colores.superficieNoche,
        border: _bordeCampoNoche(Colores.lineaNoche, 1),
        enabledBorder: _bordeCampoNoche(Colores.lineaNoche, 1),
        focusedBorder: _bordeCampoNoche(const Color(0xFF22D3EE), 2),
        errorBorder: _bordeCampoNoche(Colores.rojoNoche, 1.5),
        focusedErrorBorder: _bordeCampoNoche(Colores.rojoNoche, 2),
        labelStyle: GoogleFonts.inter(color: Colores.textoSuaveNoche),
        hintStyle: GoogleFonts.inter(color: Colores.textoTenueNoche),
        prefixIconColor: Colores.textoSuaveNoche,
        suffixIconColor: Colores.textoSuaveNoche,
      ),
    );
  }

  static OutlineInputBorder _bordeCampoNoche(Color color, double ancho) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(Medidas.redondeoChico),
        borderSide: BorderSide(color: color, width: ancho),
      );
}
