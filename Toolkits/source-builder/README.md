# Source builder planner

`Dumplings.SourceBuilder.IncrementalPlanner.Plan(previous, current)` is a dependency-free .NET 10 library operation. Supply complete normalized snapshots for the same scan scope. An empty current snapshot removes every previous version in scope.

The planner keys versions by their exact repository-relative directory. It compares the package, textual version and channel, semantic content digest, staged manifest digest, and staged manifest path. Callers supply those fields and consistent effective installer identity digests. No-op versions do not appear in the result. Adding a version queues all its installers. Updating a version queues only identities not present before. Removing an installer or a version does not queue validation. Digest comparisons are case-insensitive and queued digests use lowercase.

See the [source-builder conformance replay](../../Conformance/source-builder/README.md) for the measured comparison. The planner does not scan files, parse YAML, compute hashes, write indexes, resolve package-wide collisions, or publish.
