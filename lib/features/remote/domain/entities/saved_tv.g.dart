// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'saved_tv.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_$SavedTvImpl _$$SavedTvImplFromJson(Map<String, dynamic> json) =>
    _$SavedTvImpl(
      id: json['id'] as String,
      name: json['name'] as String,
      host: json['host'] as String,
      port: (json['port'] as num).toInt(),
      paired: json['paired'] as bool,
      lastConnectedAt: json['last_connected_at'] == null
          ? null
          : DateTime.parse(json['last_connected_at'] as String),
    );

Map<String, dynamic> _$$SavedTvImplToJson(_$SavedTvImpl instance) =>
    <String, dynamic>{
      'id': instance.id,
      'name': instance.name,
      'host': instance.host,
      'port': instance.port,
      'paired': instance.paired,
      'last_connected_at': instance.lastConnectedAt?.toIso8601String(),
    };
