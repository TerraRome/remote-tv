import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:injectable/injectable.dart';

@module
abstract class StorageModule {
  @lazySingleton
  FlutterSecureStorage secureStorage() => FlutterSecureStorage(
    // Android keeps the defaults: RSA-OAEP + AES-GCM, backed by the Keystore.
    // Do not add `aOptions` here — Android behaviour must stay untouched.
    //
    // macOS only: opt out of the data-protection keychain and use the legacy
    // file-based keychain. `kSecUseDataProtectionKeychain` (the plugin default)
    // needs the `keychain-access-groups` entitlement, which in turn needs signing
    // with a development certificate + provisioning profile; without it every
    // write fails with `errSecMissingEntitlement (-34018)`. The legacy keychain
    // needs no entitlement, so it works with ad-hoc signing.
    // Verified against flutter_secure_storage 10.3.4 /
    // flutter_secure_storage_darwin 0.3.2: `MacOsOptions.usesDataProtectionKeychain`
    // maps to `kSecUseDataProtectionKeychain`, which is macOS-only.
    mOptions: defaultTargetPlatform == TargetPlatform.macOS
        ? const MacOsOptions(usesDataProtectionKeychain: false)
        : MacOsOptions.defaultOptions,
  );
}
