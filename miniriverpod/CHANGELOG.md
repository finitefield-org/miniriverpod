## 0.1.0

* Added `provider.select((state) => slice, {equals})` (`ProviderListenable` / `ProviderSelect`) across `ProviderContainer`, `Ref`, and `WidgetRef` for fine-grained rebuilds
* Made `WidgetRef.listen` safe to call directly inside `build()` (slot-tracked, closure hot-swapped across rebuilds, and auto-cancelled on widget unmount), keeping `WidgetRef.listenManual` for persistent manual subscriptions
* Hardened `ProviderKey` against hash collisions and `dart2js` / `dart2wasm` release minification (using reified `Type` identity, deep structural argument equality, and zero-`toString()` positional `Record` detection)
* Added parent-child hierarchy support (`ProviderContainer(parent: ...)` and automatic parent inheritance in nested `ProviderScope(overrides: [...])`, plus `ProviderScope.maybeOf`)
* Added `ProviderContainer.reset()` and epoch-based post-dispose / post-reset cancellation safety for in-flight mutations
* Fixed `AsyncValue<T>.requireValue` for nullable `AsyncData<T?>(null)`, added `AsyncValue.hasValue`, structural `AsyncValue` equality, and `ProviderBase.updateShouldNotify`

## 0.0.2

* Expanded documentation comments across public APIs
* Broadened supported Dart SDK versions

## 0.0.1

* Initial release of miniriverpod
* Lightweight reimplementation of Riverpod experience
* No code generation required
* Support for Provider and AsyncProvider
* Future/Stream integration with strict subscription/disposal management
* autoDispose support with delay option
* Concurrency control (concurrent / queue / restart / dropLatest)
* Flutter bindings with Consumer, ConsumerWidget, and ConsumerStatefulWidget
