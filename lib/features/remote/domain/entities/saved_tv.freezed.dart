// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'saved_tv.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

T _$identity<T>(T value) => value;

final _privateConstructorUsedError = UnsupportedError(
  'It seems like you constructed your class using `MyClass._()`. This constructor is only meant to be used by freezed and you are not supposed to need it nor use it.\nPlease check the documentation here for more information: https://github.com/rrousselGit/freezed#adding-getters-and-methods-to-our-models',
);

SavedTv _$SavedTvFromJson(Map<String, dynamic> json) {
  return _SavedTv.fromJson(json);
}

/// @nodoc
mixin _$SavedTv {
  /// Stable identity — survives a DHCP change. See `androidTvDeviceId`.
  String get id => throw _privateConstructorUsedError;
  String get name => throw _privateConstructorUsedError;

  /// Last known address. Refreshed by a short mDNS scan when it goes stale.
  String get host => throw _privateConstructorUsedError;
  int get port => throw _privateConstructorUsedError;
  bool get paired => throw _privateConstructorUsedError;
  DateTime? get lastConnectedAt => throw _privateConstructorUsedError;

  /// Serializes this SavedTv to a JSON map.
  Map<String, dynamic> toJson() => throw _privateConstructorUsedError;

  /// Create a copy of SavedTv
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  $SavedTvCopyWith<SavedTv> get copyWith => throw _privateConstructorUsedError;
}

/// @nodoc
abstract class $SavedTvCopyWith<$Res> {
  factory $SavedTvCopyWith(SavedTv value, $Res Function(SavedTv) then) =
      _$SavedTvCopyWithImpl<$Res, SavedTv>;
  @useResult
  $Res call({
    String id,
    String name,
    String host,
    int port,
    bool paired,
    DateTime? lastConnectedAt,
  });
}

/// @nodoc
class _$SavedTvCopyWithImpl<$Res, $Val extends SavedTv>
    implements $SavedTvCopyWith<$Res> {
  _$SavedTvCopyWithImpl(this._value, this._then);

  // ignore: unused_field
  final $Val _value;
  // ignore: unused_field
  final $Res Function($Val) _then;

  /// Create a copy of SavedTv
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? id = null,
    Object? name = null,
    Object? host = null,
    Object? port = null,
    Object? paired = null,
    Object? lastConnectedAt = freezed,
  }) {
    return _then(
      _value.copyWith(
            id: null == id
                ? _value.id
                : id // ignore: cast_nullable_to_non_nullable
                      as String,
            name: null == name
                ? _value.name
                : name // ignore: cast_nullable_to_non_nullable
                      as String,
            host: null == host
                ? _value.host
                : host // ignore: cast_nullable_to_non_nullable
                      as String,
            port: null == port
                ? _value.port
                : port // ignore: cast_nullable_to_non_nullable
                      as int,
            paired: null == paired
                ? _value.paired
                : paired // ignore: cast_nullable_to_non_nullable
                      as bool,
            lastConnectedAt: freezed == lastConnectedAt
                ? _value.lastConnectedAt
                : lastConnectedAt // ignore: cast_nullable_to_non_nullable
                      as DateTime?,
          )
          as $Val,
    );
  }
}

/// @nodoc
abstract class _$$SavedTvImplCopyWith<$Res> implements $SavedTvCopyWith<$Res> {
  factory _$$SavedTvImplCopyWith(
    _$SavedTvImpl value,
    $Res Function(_$SavedTvImpl) then,
  ) = __$$SavedTvImplCopyWithImpl<$Res>;
  @override
  @useResult
  $Res call({
    String id,
    String name,
    String host,
    int port,
    bool paired,
    DateTime? lastConnectedAt,
  });
}

/// @nodoc
class __$$SavedTvImplCopyWithImpl<$Res>
    extends _$SavedTvCopyWithImpl<$Res, _$SavedTvImpl>
    implements _$$SavedTvImplCopyWith<$Res> {
  __$$SavedTvImplCopyWithImpl(
    _$SavedTvImpl _value,
    $Res Function(_$SavedTvImpl) _then,
  ) : super(_value, _then);

  /// Create a copy of SavedTv
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? id = null,
    Object? name = null,
    Object? host = null,
    Object? port = null,
    Object? paired = null,
    Object? lastConnectedAt = freezed,
  }) {
    return _then(
      _$SavedTvImpl(
        id: null == id
            ? _value.id
            : id // ignore: cast_nullable_to_non_nullable
                  as String,
        name: null == name
            ? _value.name
            : name // ignore: cast_nullable_to_non_nullable
                  as String,
        host: null == host
            ? _value.host
            : host // ignore: cast_nullable_to_non_nullable
                  as String,
        port: null == port
            ? _value.port
            : port // ignore: cast_nullable_to_non_nullable
                  as int,
        paired: null == paired
            ? _value.paired
            : paired // ignore: cast_nullable_to_non_nullable
                  as bool,
        lastConnectedAt: freezed == lastConnectedAt
            ? _value.lastConnectedAt
            : lastConnectedAt // ignore: cast_nullable_to_non_nullable
                  as DateTime?,
      ),
    );
  }
}

/// @nodoc
@JsonSerializable()
class _$SavedTvImpl implements _SavedTv {
  const _$SavedTvImpl({
    required this.id,
    required this.name,
    required this.host,
    required this.port,
    required this.paired,
    this.lastConnectedAt,
  });

  factory _$SavedTvImpl.fromJson(Map<String, dynamic> json) =>
      _$$SavedTvImplFromJson(json);

  /// Stable identity — survives a DHCP change. See `androidTvDeviceId`.
  @override
  final String id;
  @override
  final String name;

  /// Last known address. Refreshed by a short mDNS scan when it goes stale.
  @override
  final String host;
  @override
  final int port;
  @override
  final bool paired;
  @override
  final DateTime? lastConnectedAt;

  @override
  String toString() {
    return 'SavedTv(id: $id, name: $name, host: $host, port: $port, paired: $paired, lastConnectedAt: $lastConnectedAt)';
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is _$SavedTvImpl &&
            (identical(other.id, id) || other.id == id) &&
            (identical(other.name, name) || other.name == name) &&
            (identical(other.host, host) || other.host == host) &&
            (identical(other.port, port) || other.port == port) &&
            (identical(other.paired, paired) || other.paired == paired) &&
            (identical(other.lastConnectedAt, lastConnectedAt) ||
                other.lastConnectedAt == lastConnectedAt));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode =>
      Object.hash(runtimeType, id, name, host, port, paired, lastConnectedAt);

  /// Create a copy of SavedTv
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  @pragma('vm:prefer-inline')
  _$$SavedTvImplCopyWith<_$SavedTvImpl> get copyWith =>
      __$$SavedTvImplCopyWithImpl<_$SavedTvImpl>(this, _$identity);

  @override
  Map<String, dynamic> toJson() {
    return _$$SavedTvImplToJson(this);
  }
}

abstract class _SavedTv implements SavedTv {
  const factory _SavedTv({
    required final String id,
    required final String name,
    required final String host,
    required final int port,
    required final bool paired,
    final DateTime? lastConnectedAt,
  }) = _$SavedTvImpl;

  factory _SavedTv.fromJson(Map<String, dynamic> json) = _$SavedTvImpl.fromJson;

  /// Stable identity — survives a DHCP change. See `androidTvDeviceId`.
  @override
  String get id;
  @override
  String get name;

  /// Last known address. Refreshed by a short mDNS scan when it goes stale.
  @override
  String get host;
  @override
  int get port;
  @override
  bool get paired;
  @override
  DateTime? get lastConnectedAt;

  /// Create a copy of SavedTv
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  _$$SavedTvImplCopyWith<_$SavedTvImpl> get copyWith =>
      throw _privateConstructorUsedError;
}
