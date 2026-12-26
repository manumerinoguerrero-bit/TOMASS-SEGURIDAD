// ============================================================================
// Tomass Seguridad — Arriendos: la fila "Arriendos" de la hoja "Más"
// ============================================================================
// Vive en un archivo aparte para que contenedor_guardia.dart solo necesite
// UNA línea para mostrarla (y así no choque con otros cambios de ese archivo).
// ============================================================================

import 'package:flutter/material.dart';

import '../../config/tema.dart';
import 'pantalla_arriendos.dart';

class FilaMasArriendos extends StatelessWidget {
  const FilaMasArriendos({
    super.key,
    required this.hoja,
    required this.contextoPantalla,
  });

  /// El contexto de la hoja "Más" (para cerrarla).
  final BuildContext hoja;

  /// Un contexto que siga vivo cuando la hoja ya se cerró (para navegar).
  final BuildContext contextoPantalla;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final dorado = p.noche ? Colores.doradoNoche : Colores.doradoOscuro;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Material(
        color: dorado.withValues(alpha: p.noche ? 0.16 : 0.10),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Medidas.redondeoChico),
          side: BorderSide(color: dorado.withValues(alpha: 0.7), width: 1.4),
        ),
        child: ListTile(
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Medidas.redondeoChico)),
          leading: Icon(Icons.celebration_outlined, color: dorado),
          title: Text('Arriendos',
              style: TextStyle(
                  fontSize: 15, fontWeight: FontWeight.w700, color: p.texto)),
          subtitle: Text('Quincho, piscina, salas',
              style: TextStyle(fontSize: 12.5, color: p.textoSuave)),
          trailing: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
                color: dorado, borderRadius: BorderRadius.circular(20)),
            child: Text('Nuevo',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: p.noche ? const Color(0xFF1A1405) : Colors.white)),
          ),
          onTap: () {
            Navigator.of(hoja).pop();
            Navigator.of(contextoPantalla, rootNavigator: true)
                .push(PantallaArriendos.ruta());
          },
        ),
      ),
    );
  }
}
