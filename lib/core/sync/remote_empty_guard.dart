import 'package:supabase_flutter/supabase_flutter.dart';

import '../constants/supabase_constants.dart';

/// Decide si una traída VACÍA de Supabase es real (de verdad no queda
/// nada en la tabla) o un falso vacío.
///
/// Por qué existe: justo al abrir la app, antes de restaurar la sesión,
/// Supabase a veces responde listas vacías sin error (las políticas RLS
/// ocultan las filas a un usuario sin sesión). Tomar eso como "borraron
/// todo" vaciaba la base local. Por eso los adapters no propagaban
/// borrados ante una lista vacía... pero así, borrar lo ÚLTIMO que
/// quedaba (todos los encuentros de la única categoría, la última
/// categoría, etc.) nunca llegaba al otro dispositivo.
///
/// Un vacío se acepta como real solo si:
/// 1. hay sesión iniciada (o la tabla es de lectura pública, así que la
///    sesión no cambia lo que se ve), y
/// 2. una segunda consulta, un momento después, también viene vacía.
class RemoteEmptyGuard {
  RemoteEmptyGuard._();

  /// Tablas que también puede leer un usuario sin sesión (la web).
  static const _publicRead = {
    SupabaseConstants.tournamentsTable,
    SupabaseConstants.matchesTable,
  };

  static Future<bool> confirmEmpty(String table) async {
    try {
      final client = Supabase.instance.client;
      if (client.auth.currentSession == null && !_publicRead.contains(table)) {
        return false;
      }
      await Future<void>.delayed(const Duration(milliseconds: 800));
      final rows = await client.from(table).select().limit(1);
      return (rows as List).isEmpty;
    } catch (_) {
      // Sin red, Supabase sin inicializar (tests), etc.: ante la duda no
      // se borra nada.
      return false;
    }
  }
}
