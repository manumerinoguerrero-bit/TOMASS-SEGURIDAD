import 'package:flutter/material.dart';

import '../../config/tema.dart';
import '../guardia/acciones_de_turno.dart';

/// El menú ⋮ del guardia, siempre armado con el tema de día para que su
/// lista y sus diálogos se lean bien también de noche. Solo el ícono toma el
/// color de la barra de arriba.
class MenuSiempreClaro extends StatelessWidget {
  const MenuSiempreClaro({super.key});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).appBarTheme.foregroundColor ??
        Theme.of(context).colorScheme.onSurface;
    return Theme(
      data: Tema.claro().copyWith(
        popupMenuTheme: PopupMenuThemeData(iconColor: color),
        iconButtonTheme: IconButtonThemeData(
          style: IconButton.styleFrom(foregroundColor: color),
        ),
      ),
      child: const MenuDelGuardia(),
    );
  }
}
