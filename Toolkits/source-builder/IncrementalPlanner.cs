// SPDX-License-Identifier: MIT

namespace Dumplings.SourceBuilder;

/// <summary>A normalized version directory and its already-computed manifest and installer digests.</summary>
/// <remarks>
/// Paths are repository-relative with forward slashes. Version and channel text is preserved
/// exactly, with an empty channel for the default. Digests are 64 hexadecimal characters.
/// Installer identities cover effective installer metadata, not just downloaded artifact bytes.
/// </remarks>
public sealed record VersionSnapshot(
    string VersionDirectory,
    string PackageIdentifier,
    string PackageVersion,
    string Channel,
    string ContentSha256,
    string PublishedManifestSha256,
    string PublishedManifestRelativePath,
    IReadOnlyCollection<string> InstallerIdentitySha256);

public enum VersionChangeKind { Added, Updated, Removed }
public enum ValidationReason { Added, InstallerChanged }

public sealed record VersionChange(string VersionDirectory, string PackageIdentifier, string PackageVersion,
    string Channel, VersionChangeKind Kind, bool InstallerChanged);

public sealed record InstallerValidation(string VersionDirectory, string PackageIdentifier, string PackageVersion,
    string Channel, string InstallerIdentitySha256, ValidationReason Reason);

public sealed record IncrementalPlan(IReadOnlyList<VersionChange> Changes, IReadOnlyList<InstallerValidation> ValidationQueue);

public static class IncrementalPlanner
{
    /// <summary>Compare two complete snapshots of the same scope without doing I/O or modifying either input.</summary>
    /// <remarks>
    /// Version directories are unique and compared ordinally. Unchanged versions are omitted.
    /// New versions queue every installer; updated versions queue only newly present identities.
    /// An empty current snapshot means removal of the entire previous scope.
    /// </remarks>
    public static IncrementalPlan Plan(IReadOnlyCollection<VersionSnapshot> previous, IReadOnlyCollection<VersionSnapshot> current)
    {
        var before = Index(previous, nameof(previous));
        var after = Index(current, nameof(current));
        var changes = new List<VersionChange>();
        var queue = new List<InstallerValidation>();

        foreach (var directory in before.Keys.Union(after.Keys, StringComparer.Ordinal).Order(StringComparer.Ordinal))
        {
            before.TryGetValue(directory, out var old);
            if (!after.TryGetValue(directory, out var next))
            {
                changes.Add(Change(old!.Snapshot, VersionChangeKind.Removed, false));
                continue;
            }

            var snapshot = next.Snapshot;
            if (old is not null && !ManifestDiffers(old.Snapshot, snapshot))
                continue;

            var added = old is null
                ? next.Hashes
                : next.Hashes.Where(hash => !old.Hashes.Contains(hash));
            var newIdentities = added.ToArray();
            changes.Add(Change(snapshot, old is null ? VersionChangeKind.Added : VersionChangeKind.Updated,
                newIdentities.Length != 0 || (old is not null && old.Hashes.Count != next.Hashes.Count)));

            foreach (var hash in newIdentities)
                queue.Add(new(directory, snapshot.PackageIdentifier, snapshot.PackageVersion, snapshot.Channel,
                    hash.ToLowerInvariant(), old is null ? ValidationReason.Added : ValidationReason.InstallerChanged));
        }

        return new(changes.AsReadOnly(), queue
            .OrderBy(item => item.PackageIdentifier, StringComparer.Ordinal)
            .ThenBy(item => item.PackageVersion, StringComparer.Ordinal)
            .ThenBy(item => item.Channel, StringComparer.Ordinal)
            .ThenBy(item => item.InstallerIdentitySha256, StringComparer.Ordinal)
            .ToList().AsReadOnly());
    }

    private static VersionChange Change(VersionSnapshot snapshot, VersionChangeKind kind, bool installerChanged) =>
        new(snapshot.VersionDirectory, snapshot.PackageIdentifier, snapshot.PackageVersion, snapshot.Channel, kind, installerChanged);

    private static bool ManifestDiffers(VersionSnapshot old, VersionSnapshot current) =>
        old.PackageIdentifier != current.PackageIdentifier ||
        old.PackageVersion != current.PackageVersion ||
        old.Channel != current.Channel ||
        old.PublishedManifestRelativePath != current.PublishedManifestRelativePath ||
        !StringComparer.OrdinalIgnoreCase.Equals(old.ContentSha256, current.ContentSha256) ||
        !StringComparer.OrdinalIgnoreCase.Equals(old.PublishedManifestSha256, current.PublishedManifestSha256);

    private static Dictionary<string, Entry> Index(IReadOnlyCollection<VersionSnapshot> snapshots, string parameter)
    {
        ArgumentNullException.ThrowIfNull(snapshots, parameter);
        var index = new Dictionary<string, Entry>(snapshots.Count, StringComparer.Ordinal);
        foreach (var snapshot in snapshots)
        {
            if (snapshot is null || string.IsNullOrWhiteSpace(snapshot.VersionDirectory) ||
                string.IsNullOrWhiteSpace(snapshot.PackageIdentifier) || string.IsNullOrWhiteSpace(snapshot.PackageVersion) ||
                snapshot.Channel is null || string.IsNullOrWhiteSpace(snapshot.PublishedManifestRelativePath) ||
                !IsSha256(snapshot.ContentSha256) || !IsSha256(snapshot.PublishedManifestSha256) ||
                snapshot.InstallerIdentitySha256 is null)
                throw new ArgumentException("Expected a complete normalized version snapshot.", parameter);

            var hashes = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (var hash in snapshot.InstallerIdentitySha256)
                if (!IsSha256(hash) || !hashes.Add(hash))
                    throw new ArgumentException($"Invalid or duplicate installer digest in '{snapshot.VersionDirectory}'.", parameter);

            if (!index.TryAdd(snapshot.VersionDirectory, new(snapshot, hashes)))
                throw new ArgumentException($"Duplicate version directory '{snapshot.VersionDirectory}'.", parameter);
        }

        return index;
    }

    private static bool IsSha256(string? digest) => digest is { Length: 64 } && digest.All(Uri.IsHexDigit);

    private sealed record Entry(VersionSnapshot Snapshot, HashSet<string> Hashes);
}
