// SPDX-License-Identifier: MIT

using System.Text.Json;
using Dumplings.SourceBuilder;

if (args is ["native-v2", var libraryPath, var stagedSource, var destination])
{
    NativeStageProbe.Build(libraryPath, stagedSource, destination);
    return;
}

var golden = Read<Golden>("incremental.v1.json");
var snapshots = Read<Dictionary<string, VersionSnapshot>>("normalized-snapshots.v1.json");
Require(golden.ContractVersion == 1, "Unsupported golden contract.");

var active = new Dictionary<string, VersionSnapshot>(StringComparer.Ordinal);
foreach (var phase in golden.Phases)
{
    var previous = active.Values.ToArray();
    if (phase.Write is { } write)
    {
        var snapshot = snapshots[write.Fixture];
        Require(snapshot.PackageVersion == write.Version, $"{phase.Id}: wrong fixture version.");
        active[write.Version] = snapshot;
    }
    else if (phase.Remove is { } remove)
        Require(active.Remove(remove), $"{phase.Id}: missing removal fixture.");

    var plan = IncrementalPlanner.Plan(previous, active.Values.ToArray());
    Require(plan.Changes.Count(change => change.Kind == VersionChangeKind.Added) == phase.Diff["added_versions"] &&
        plan.Changes.Count(change => change.Kind == VersionChangeKind.Updated) == phase.Diff["updated_versions"] &&
        plan.Changes.Count(change => change.Kind == VersionChangeKind.Removed) == phase.Diff["removed_versions"],
        $"{phase.Id}: diff counters disagree with the golden.");
    var expectedVersion = phase.Write?.Version ?? phase.Remove;
    Require(plan.Changes.All(change => change.PackageIdentifier == golden.PackageIdentifier &&
        change.PackageVersion == expectedVersion && change.InstallerChanged == (phase.Queued.Length != 0)),
        $"{phase.Id}: version identity or installer-change flag differs.");

    Require(plan.ValidationQueue.Count == phase.Diff["installer_revalidations"],
        $"{phase.Id}: validation count differs.");
    Require(plan.ValidationQueue.Select(item => item.PackageVersion).SequenceEqual(phase.Queued),
        $"{phase.Id}: validation targets differ.");
    var reason = phase.QueueReason switch
    {
        null => ValidationReason.Added,
        "installer-changed" => ValidationReason.InstallerChanged,
        _ => throw new InvalidDataException($"{phase.Id}: unknown queue reason."),
    };
    foreach (var item in plan.ValidationQueue)
    {
        Require(item.Reason == reason && item.PackageIdentifier == golden.PackageIdentifier &&
            item.VersionDirectory == active[item.PackageVersion].VersionDirectory && item.Channel == "",
            $"{phase.Id}: validation identity or reason differs.");
        Require(item.InstallerIdentitySha256 ==
            (phase.InstallerIdentitySha256Override ?? golden.InstallerIdentitySha256[item.PackageVersion]),
            $"{phase.Id}: validation digest differs.");
    }
    Console.WriteLine($"{phase.Id}: {plan.Changes.Count} change(s), {plan.ValidationQueue.Count} validation(s)");
}

var original = snapshots["initial.yaml"];
var edited = snapshots["edited.yaml"];
var installerRemoved = IncrementalPlanner.Plan([original], [edited with { InstallerIdentitySha256 = [] }]);
Require(installerRemoved.Changes is [{ Kind: VersionChangeKind.Updated, InstallerChanged: true }] &&
    installerRemoved.ValidationQueue.Count == 0, "Removing an installer must not queue validation.");

var publishedOnly = IncrementalPlanner.Plan([original], [original with
{
    PublishedManifestRelativePath = original.PublishedManifestRelativePath + ".next",
}]);
Require(publishedOnly.Changes is [{ Kind: VersionChangeKind.Updated, InstallerChanged: false }] &&
    publishedOnly.ValidationQueue.Count == 0, "A staged path change is not a new installer identity.");

var alternate = original with { VersionDirectory = "manifests/e/Example/BuilderGate/1.2.0", PackageVersion = "1.2.0" };
var first = IncrementalPlanner.Plan([], [alternate, original]);
var reversed = IncrementalPlanner.Plan([], [original, alternate]);
Require(first.Changes.SequenceEqual(reversed.Changes) && first.ValidationQueue.SequenceEqual(reversed.ValidationQueue) &&
    first.ValidationQueue.Select(item => item.PackageVersion).SequenceEqual(["1.02.0", "1.2.0"]),
    "Ordering must not depend on input order or collapse distinct version text.");

try
{
    IncrementalPlanner.Plan([], [original, edited]);
    throw new InvalidOperationException("Duplicate version directory was accepted.");
}
catch (ArgumentException error) when (error.ParamName == "current")
{
}

Console.WriteLine($"Passed {golden.Phases.Length} golden phases and 4 planner boundary checks.");

static T Read<T>(string file) where T : class =>
    JsonSerializer.Deserialize<T>(File.ReadAllText(Path.Combine(AppContext.BaseDirectory, file)),
        new JsonSerializerOptions(JsonSerializerDefaults.Web))
    ?? throw new InvalidDataException($"Missing fixture data in {file}.");

static void Require(bool condition, string message)
{
    if (!condition)
        throw new InvalidOperationException(message);
}

sealed record Golden(int ContractVersion, string PackageIdentifier, Dictionary<string, string> InstallerIdentitySha256, Phase[] Phases);
sealed record Phase(string Id, WriteFixture? Write, string? Remove, Dictionary<string, int> Diff, string[] Queued,
    string? QueueReason, string? InstallerIdentitySha256Override);
sealed record WriteFixture(string Version, string Fixture);
