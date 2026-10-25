import 'package:logger/logger.dart';

final class AppLogger {
  AppLogger._();

  /// Release builds only surface warnings and errors; debug/profile builds show
  /// everything.
  ///
  /// `DevelopmentFilter` would be the obvious choice, but it gates on `assert`
  /// being enabled, which silently swallows every log under `dart run` — that
  /// breaks the CLI tools in `tool/`. `dart.vm.product` is set only in AOT
  /// release builds, so it works in both contexts and keeps `AppLogger` free of
  /// Flutter imports.
  static final Logger _logger = Logger(
    filter: ProductionFilter(),
    level: const bool.fromEnvironment('dart.vm.product')
        ? Level.warning
        : Level.debug,
    printer: PrettyPrinter(
      methodCount: 2,
      errorMethodCount: 8,
      lineLength: 120,
      colors: true,
      printEmojis: true,
      dateTimeFormat: DateTimeFormat.dateAndTime,
    ),
  );

  static void v(dynamic message, [Object? error, StackTrace? stackTrace]) =>
      _logger.t(message, error: error, stackTrace: stackTrace);

  static void d(dynamic message, [Object? error, StackTrace? stackTrace]) =>
      _logger.d(message, error: error, stackTrace: stackTrace);

  static void i(dynamic message, [Object? error, StackTrace? stackTrace]) =>
      _logger.i(message, error: error, stackTrace: stackTrace);

  static void w(dynamic message, [Object? error, StackTrace? stackTrace]) =>
      _logger.w(message, error: error, stackTrace: stackTrace);

  static void e(dynamic message, [Object? error, StackTrace? stackTrace]) =>
      _logger.e(message, error: error, stackTrace: stackTrace);
}
