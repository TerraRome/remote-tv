import 'package:injectable/injectable.dart';
import '../../../../core/enums/remote_command.dart';
import '../../domain/repositories/remote_repository.dart';
import '../datasources/remote_datasource.dart';
import '../../../discovery/domain/entities/tv_device.dart';

@LazySingleton(as: RemoteRepository)
final class RemoteRepositoryImpl implements RemoteRepository {
  final RemoteDatasource _datasource;

  RemoteRepositoryImpl(this._datasource);

  @override
  Future<void> connect(TvDevice device) => _datasource.connect(device);

  @override
  Future<void> sendCommand(TvDevice device, RemoteCommand command) async {
    await _datasource.sendCommand(device, command);
  }
}
