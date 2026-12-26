import 'package:injectable/injectable.dart';
import '../../../../core/enums/remote_command.dart';
import '../../domain/repositories/remote_repository.dart';
import '../datasources/remote_datasource.dart';

@LazySingleton(as: RemoteRepository)
final class RemoteRepositoryImpl implements RemoteRepository {
  final RemoteDatasource _datasource;

  RemoteRepositoryImpl(this._datasource);

  @override
  Future<void> sendCommand(RemoteCommand command) =>
      _datasource.sendCommand(command);
}
