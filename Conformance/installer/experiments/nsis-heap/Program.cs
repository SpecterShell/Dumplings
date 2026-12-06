// SPDX-License-Identifier: MIT
using Microsoft.Diagnostics.Runtime;
using System.Text.Json;

if (args.Length != 3)
    throw new ArgumentException("Expected: pid local-mscordaccore.dll output.json");

using var target = DataTarget.AttachToProcess(int.Parse(args[0]), suspend: true);
using var runtime = target.ClrVersions.Single().CreateRuntime(args[1]);
var heap = runtime.Heap;
if (!heap.CanWalkHeap) throw new InvalidOperationException("The suspended CLR heap cannot be walked.");

var graph = new HeapGraph(heap.EnumerateObjects().Where(o => o.IsValid && !o.IsFree));
var anchor = graph.Objects.Values.Single(o => o.Type!.Name == "Dumplings.NsisHeap.HeapAnchor");
string[] names = ["Targets", "Active", "Queued", "Terminal", "LastClone", "QueueContainers", "TerminalContainers",
    "Shared", "Entries", "StringsBlock", "Sections", "FileSystem", "FileHandles", "Registry", "Diagnostics"];
var marker = new HashSet<ulong> { anchor.Address };
var groups = new Dictionary<string, ulong[]>();
foreach (var name in names)
{
    var field = anchor.ReadObjectField(name);
    marker.Add(field.Address);
    var array = field.AsArray();
    groups[name] = Enumerable.Range(0, array.Length).Select(i => array.GetObjectValue(i).Address).Distinct().ToArray();
}

var stateRoots = names.Take(5).SelectMany(name => groups[name]).Distinct().ToArray();
var states = graph.Reach(stateRoots);
var shared = graph.Reach(groups["Shared"]);
var mergeTargets = graph.Reach(groups["Targets"]);
var roots = heap.EnumerateRoots().Where(r => r.Object.IsValid).ToArray();
var rooted = graph.Reach(roots.Select(r => r.Object.Address));
var withoutAnchor = graph.Reach(roots.Select(r => r.Object.Address), marker);
var metrics = groups.ToDictionary(kv => kv.Key, kv => new
{
    RootCount = kv.Value.Length,
    RootShallowBytes = graph.Sum(kv.Value),
    RootTypes = graph.Types(kv.Value),
    Reachable = graph.Measure(graph.Reach(kv.Value))
});

string[] stackGroups = ["Targets", "Active", "Queued", "Terminal", "LastClone", "QueueContainers", "TerminalContainers"];
var wanted = stackGroups.SelectMany(name => groups[name]).ToHashSet();
var stackRoots = runtime.Threads.Where(t => t.IsAlive).SelectMany(thread =>
    thread.EnumerateStackRoots().Select(root => (thread.OSThreadId, Root: root))).ToArray();
var stackPaths = graph.FindStackPaths(stackRoots, wanted, marker);
var report = new
{
    Runtime = runtime.ClrInfo.Version.ToString(),
    ProcessId = args[0],
    RootKinds = roots.GroupBy(root => root.RootKind.ToString()).ToDictionary(g => g.Key, g => g.Count()),
    WalkedOccupied = graph.Measure(graph.Objects.Keys),
    GcRootReachable = graph.Measure(rooted),
    GcRootReachableWithoutMarker = graph.Measure(withoutAnchor),
    StateCount = stateRoots.Length,
    StateShallowBytes = graph.Sum(stateRoots),
    StateReachable = graph.Measure(states),
    StateReachableOutsideSharedFields = graph.Measure(states.Except(shared)),
    BranchReachableOutsideMergeTargets = graph.Measure(states.Except(mergeTargets)),
    StateRootsReachedWithoutMarker = stateRoots.Count(withoutAnchor.Contains),
    MarkerOnlyStateRoots = stateRoots.Where(a => !withoutAnchor.Contains(a)).Select(a => $"{a:X}").ToArray(),
    LargestStateByteArrays = states.Select(a => graph.Objects[a]).Where(o => o.Type!.Name == "System.Byte[]")
        .OrderByDescending(o => o.Size).Take(8).Select(o => new { Address = $"{o.Address:X}", o.Size, Length = o.AsArray().Length }).ToArray(),
    StackPaths = stackGroups.ToDictionary(name => name, name => new
    {
        MatchedRoots = groups[name].Count(stackPaths.ContainsKey),
        Paths = groups[name].Where(stackPaths.ContainsKey).Select(a => stackPaths[a]).ToArray()
    }),
    Groups = metrics
};
File.WriteAllText(args[2], JsonSerializer.Serialize(report, new JsonSerializerOptions { WriteIndented = true }));
Console.WriteLine($"CLR {report.Runtime}: {report.StateCount} distinct states, {report.StateReachable.Bytes:N0} state-reachable bytes, {report.GcRootReachableWithoutMarker.Bytes:N0} process-root-reachable bytes without marker.");

sealed class HeapGraph(IEnumerable<ClrObject> objects)
{
    public Dictionary<ulong, ClrObject> Objects { get; } = objects.ToDictionary(o => o.Address);
    private readonly Dictionary<ulong, ulong[]> edges = [];

    private ulong[] Edges(ulong address)
    {
        if (!edges.TryGetValue(address, out var references))
        {
            references = Objects[address].EnumerateReferences(carefully: true, considerDependantHandles: true)
                .Select(o => o.Address).Where(Objects.ContainsKey).ToArray();
            edges.Add(address, references);
        }
        return references;
    }

    public HashSet<ulong> Reach(IEnumerable<ulong> roots, HashSet<ulong>? excluded = null)
    {
        var seen = new HashSet<ulong>();
        var pending = new Queue<ulong>();
        foreach (var root in roots)
            if (Objects.ContainsKey(root) && excluded?.Contains(root) != true && seen.Add(root)) pending.Enqueue(root);
        while (pending.TryDequeue(out var address))
            foreach (var child in Edges(address))
                if (excluded?.Contains(child) != true && seen.Add(child)) pending.Enqueue(child);
        return seen;
    }

    public ulong Sum(IEnumerable<ulong> addresses) => addresses.Aggregate(0UL, (sum, a) => sum + Objects[a].Size);

    public TypeBytes[] Types(IEnumerable<ulong> addresses) => addresses.Select(a => Objects[a])
        .GroupBy(o => o.Type!.Name ?? "<unnamed>")
        .Select(group => new TypeBytes(group.Key, group.Count(), group.Aggregate(0UL, (sum, o) => sum + o.Size)))
        .OrderByDescending(row => row.Bytes).ThenBy(row => row.Type, StringComparer.Ordinal).ToArray();

    public HeapBytes Measure(IEnumerable<ulong> addresses)
    {
        var types = Types(addresses);
        return new(types.Sum(row => row.Count), types.Aggregate(0UL, (sum, row) => sum + row.Bytes), types.Take(16).ToArray());
    }

    public Dictionary<ulong, StackPath> FindStackPaths((uint OSThreadId, ClrStackRoot Root)[] roots,
        HashSet<ulong> wanted, HashSet<ulong> excluded)
    {
        var results = new Dictionary<ulong, StackPath>();
        var initial = new Dictionary<ulong, (uint OSThreadId, ClrStackRoot Root)>();
        var parent = new Dictionary<ulong, ulong>();
        var pending = new Queue<ulong>();
        foreach (var entry in roots)
        {
            var a = entry.Root.Object.Address;
            if (Objects.ContainsKey(a) && !excluded.Contains(a) && initial.TryAdd(a, entry)) pending.Enqueue(a);
        }
        while (wanted.Count != results.Count && pending.TryDequeue(out var address))
        {
            if (wanted.Contains(address))
            {
                var path = new List<string>();
                var current = address;
                do { path.Add($"{Objects[current].Type!.Name} @{current:X}"); }
                while (parent.TryGetValue(current, out current));
                path.Reverse();
                var root = initial[address];
                results.Add(address, new(root.OSThreadId, root.Root.StackFrame?.Method?.Signature,
                    $"{root.Root.Address:X}", path.ToArray()));
            }
            foreach (var child in Edges(address))
            {
                if (excluded.Contains(child) || !initial.TryAdd(child, initial[address])) continue;
                parent.Add(child, address);
                pending.Enqueue(child);
            }
        }
        return results;
    }
}

record TypeBytes(string Type, int Count, ulong Bytes);
record HeapBytes(int Count, ulong Bytes, TypeBytes[] TopTypes);
record StackPath(uint ThreadId, string? Method, string RootAddress, string[] Objects);
