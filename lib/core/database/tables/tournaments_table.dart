import 'package:drift/drift.dart';

/// Réplica local de la tabla `tournaments` de Supabase, con columnas extra
/// de control para el motor de sincronización offline.
class Tournaments extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get mode => text()();
  TextColumn get status => text()();
  TextColumn get description => text().nullable()();
  DateTimeColumn get startDate => dateTime()();
  DateTimeColumn get endDate => dateTime()();
  TextColumn get createdBy => text()();
  DateTimeColumn get createdAt => dateTime().nullable()();

  /// Mesa a la que pertenece la categoría (en la UI "torneo" se muestra
  /// como "categoría"). Nullable solo por los datos anteriores a la v6;
  /// toda categoría nueva se crea dentro de una mesa y no cambia de mesa.
  TextColumn get mesaId => text().nullable()();

  /// Color de la categoría, '#RRGGBB' (ver CategoryColors). null en datos
  /// anteriores a la v7.
  TextColumn get color => text().nullable()();

  /// Cronómetro de los encuentros: duración de cada round en segundos y
  /// cantidad de rounds. null en datos anteriores a la v10 (se usan los
  /// valores por defecto de TournamentEntity).
  IntColumn get roundSeconds => integer().nullable()();
  IntColumn get rounds => integer().nullable()();

  /// Descanso entre rounds en segundos (v11). null = valor por defecto.
  IntColumn get restSeconds => integer().nullable()();

  /// true = hay cambios locales que aún no se subieron a Supabase.
  BoolColumn get dirty => boolean().withDefault(const Constant(false))();

  /// Tombstone: se borró localmente pero aún no se confirmó el borrado remoto.
  BoolColumn get deletedLocally =>
      boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}
