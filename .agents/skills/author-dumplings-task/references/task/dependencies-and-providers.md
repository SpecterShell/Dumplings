# Task dependencies and shared providers

## Using a registered source reader

Select the owning `Source.*` plugin in the trusted root preset so its `RunnerStarting` hook can register the provider. In the task config, set the registered reader ID in `Source.Provider` and the source-specific parameters in `Source.Options`. Then call `Invoke-DumplingsTaskSource` without arguments inside `Script.ps1`. It uses the worker's binding and resource scope and passes through the provider's output. It does not share a response across tasks. Standalone calls require explicit `-Binding` and `-Scope`. See [preset loading](../../../use-dumplings-functions/references/plugin-loading.md#load-a-checkout-preset) and [Core provider registration](../../../../../Core/README.md#providers-and-resource-ownership).

## Share vendor data explicitly

<a id="6-share-vendor-data-explicitly"></a>

Use a `SimpleTask` whose name begins with `#` when at least three package tasks would fetch the same upstream source. With one or two consumers, keep retrieval in the package tasks. Store normalized, preferably immutable data in `$Global:DumplingsStorage` and declare the provider in every consumer:

```yaml
Type: PackageTask
DependsOn:
- '#Vendor'
WinGetIdentifier: Vendor.Package
Skip: false
```

`#Argente` fetches architecture-specific catalogs for `Argente.*`. `#JetBrains` batches product and channel requests. These are scheduled tasks; do not register them as `Source.Provider` entries. Core includes declared dependencies and blocks consumers when a dependency fails or skips. `$Global:DumplingsSessionStorage` is runspace-local and is not the shared catalog. Sharing a publisher alone is insufficient: the tasks must reuse the same source response or catalog.
