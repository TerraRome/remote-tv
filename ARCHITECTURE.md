# Architecture

## Overview

Feature-First Clean Architecture for Smart TV Remote application.

## Layer Structure

```
lib/
├── app/           # Application shell (bootstrap, router, theme)
├── core/          # Cross-cutting concerns (constants, errors, network, storage, logger, discovery, drivers)
├── di/            # Dependency injection (get_it + injectable)
├── features/      # Feature modules (discovery, pairing, remote, favorites, settings)
│   ├── data/      # Data sources, repositories, DTOs
│   ├── domain/    # Entities, use cases, repository interfaces
│   └── presentation/ # BLoC, pages, widgets
└── shared/        # Shared widgets, dialogs, models
```

## State Management

- flutter_bloc (one BLoC per feature)
- Cubit for simple state, Bloc for complex flows

## Dependency Injection

- get_it (service locator)
- injectable (code generation)
- All services annotated with @singleton, @lazySingleton, @factoryParam

## Routing

- go_router with declarative route configuration
- `/` redirects to `/remote` when there is a saved TV, otherwise `/discovery`

## Connection Ownership

- `AutoConnectEngine` is the only thing that opens a remote connection
- `RemoteBloc` mirrors its state and sends keys; the app lifecycle observer
  suspends and resumes it

## Local Storage

- Hive CE (Community Edition)
- Boxes: settings, paired_tvs, favorites, last_connected, tokens

## TV Driver System

- `abstract interface class TvDriver` — core driver contract with methods: `supports`, `discover`, `connect`, `pair`, `disconnect`, `sendCommand`, `sendText`, `sendTouch`
- `DriverRegistry` — resolves driver for a device, lists supported drivers
- `DriverRegistryImpl` — injectable implementation registered via `drivers_module`
- `AndroidTvDriver` — skeleton with capabilities declared, methods throw `DriverNotImplementedException`
- Driver models: `DriverCapability` (enum), `DriverInfo`, `DriverDevice`, `DriverConnection`, `DriverPairingSession`, `DriverTouchInput` (all freezed)
- `DriverException` hierarchy: `DriverNotImplementedException`, `DriverConnectionException`, `DriverPairingException`, `DriverCommandException`, `DriverDiscoveryException`
- SamsungTizenDriver (stub), LgWebOsDriver (stub), CoocaaDriver (stub) — skeleton stubs, methods throw `DriverNotImplementedException`
- `DriverDeviceMapper` — maps `DriverDevice` → `TvDevice` entity, injectable

## Discovery

- `abstract interface class DiscoveryProvider` — abstraction for TV discovery; methods: `discover()`, `isSupported()`, `protocols`, `dispose()`
- `MdnsDiscoveryProvider`, `SsdpDiscoveryProvider`, `ManualDiscoveryProvider` — implemented, return empty streams
- `DiscoveryRegistry` — manages list of providers, queries `supportedProviders()` per platform
- `DiscoveryRegistryImpl` — injection-registered implementation
- `DiscoveryService` — merges all providers, deduplicates by MAC/UUID/IP via `DiscoveryServiceImpl`
- `DiscoveryResult` — freezed model with `device`, `protocol`, `discoveredAt`
- `DiscoveryDatasource` — wraps `DiscoveryService`, exposes structured stream
- `DiscoveryRepositoryImpl` — injectable impl, bridges datasource + driver registry + mapper, emits `TvDevice` stream

## DI

- `@module` classes for each subsystem
- `drivers_module.dart` — registers `AndroidTvDriver`, driver list, and `DriverRegistry`
- `auto_register: false` in build.yaml — explicit module registration required
- `injection.dart` contains `@InjectableInit` entry point

## Code Generation

- injectable_generator (DI)
- freezed (immutable models)
- json_serializable (serialization)
- hive_ce_generator (type adapters)

## Theme

- Material 3
- Light + Dark mode
- Responsive (phone, tablet, landscape, portrait)
