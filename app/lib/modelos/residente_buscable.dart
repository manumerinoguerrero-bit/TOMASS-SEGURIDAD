// ============================================================================
// Tomass Seguridad — Residente "buscable" para la lupa de Arriendos
// ============================================================================
// Un residente/propietario de la instalación, con su depto, armado a partir de
// lo que la portería ya registró (residentes dados de alta, destinatarios de
// encomiendas y quién autorizó cada ingreso de visita). Lógica pura (sin red):
// se prueba sola.
// ============================================================================

/// Pasa a minúsculas, saca tildes y junta espacios: "María  Núñez" → "maria nunez".
String normalizarBusqueda(String? t) {
  if (t == null) return '';
  const con = 'áàäâãéèëêíìïîóòöôõúùüûñç';
  const sin = 'aaaaaeeeeiiiiooooouuuunc';
  final b = StringBuffer();
  for (final r in t.toLowerCase().runes) {
    final c = String.fromCharCode(r);
    final i = con.indexOf(c);
    b.write(i >= 0 ? sin[i] : c);
  }
  return b.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// ¿El texto parece un depto/casa ("304", "12B", "12 B")? Descarta textos
/// libres como "Administración" o "Sala de ventas".
bool pareceDepto(String? t) =>
    t != null && RegExp(r'^\d{1,5}\s?[A-Za-z]?$').hasMatch(t.trim());

/// ¿El texto parece el nombre de una persona? (al menos 3 letras, sin ser
/// solo números).
bool pareceNombre(String? t) {
  final s = (t ?? '').trim();
  return s.length >= 3 && RegExp(r'[A-Za-zÁÉÍÓÚáéíóúÑñ]{2}').hasMatch(s);
}

class ResidenteBuscable {
  ResidenteBuscable({
    required this.nombre,
    required this.depto,
    this.registrado = false,
    this.usos = 1,
  })  : claveNombre = normalizarBusqueda(nombre),
        claveDepto = normalizarBusqueda(depto);

  final String nombre;
  final String depto;

  /// true si está dado de alta como residente en la instalación.
  final bool registrado;

  /// Cuántas veces aparece en encomiendas e ingresos (para ordenar).
  int usos;

  final String claveNombre;
  final String claveDepto;
}

/// Junta las tres fuentes en una sola lista sin repetidos.
///
/// Dos filas son la misma persona si tienen el mismo nombre y el mismo depto
/// (sin tildes ni mayúsculas). Si un nombre aparece una vez con depto y otra
/// sin depto, la fila sin depto se suma a la que sí lo tiene.
List<ResidenteBuscable> unirResidentes({
  required Iterable<ResidenteBuscable> registrados,
  required Iterable<ResidenteBuscable> aMano,
}) {
  final mapa = <String, ResidenteBuscable>{};
  void agregar(ResidenteBuscable r) {
    if (r.claveNombre.isEmpty) return;
    final k = '${r.claveNombre}|${r.claveDepto}';
    final ya = mapa[k];
    if (ya == null) {
      mapa[k] = r;
    } else {
      ya.usos += r.usos;
      // Si hay dos escrituras, queda la dada de alta o la más completa.
      if (r.registrado && !ya.registrado) {
        mapa[k] = ResidenteBuscable(
            nombre: r.nombre,
            depto: r.depto,
            registrado: true,
            usos: ya.usos);
      }
    }
  }

  registrados.forEach(agregar);
  aMano.forEach(agregar);

  // Las filas sin depto se pliegan a la única fila del mismo nombre que sí
  // tiene depto (si hay varias, quedan como están).
  final sinDepto = mapa.values.where((r) => r.claveDepto.isEmpty).toList();
  for (final s in sinDepto) {
    final con = mapa.values
        .where((r) => r.claveNombre == s.claveNombre && r.claveDepto.isNotEmpty)
        .toList();
    if (con.length == 1) {
      con.first.usos += s.usos;
      mapa.remove('${s.claveNombre}|');
    }
  }

  final l = mapa.values.toList()
    ..sort((a, b) {
      if (a.registrado != b.registrado) return a.registrado ? -1 : 1;
      final u = b.usos.compareTo(a.usos);
      return u != 0 ? u : a.claveNombre.compareTo(b.claveNombre);
    });
  return l;
}

/// Filtra por lo escrito: cada palabra debe estar en el nombre o en el depto,
/// sin importar tildes ni mayúsculas ("rojas 304", "304", "ana").
List<ResidenteBuscable> filtrarResidentes(
    List<ResidenteBuscable> todos, String texto,
    {int limite = 40}) {
  final palabras =
      normalizarBusqueda(texto).split(' ').where((p) => p.isNotEmpty).toList();
  if (palabras.isEmpty) return todos.take(limite).toList();
  final r = todos.where((x) => palabras.every(
      (p) => x.claveNombre.contains(p) || x.claveDepto.contains(p)));
  return r.take(limite).toList();
}
