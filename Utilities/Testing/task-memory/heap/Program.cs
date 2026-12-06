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
var roots = heap.EnumerateRoots().Where(r => r.Object.IsValid).ToArray();
var live = graph.Reach(roots.Select(r => r.Object.Address));
var sourceType = runtime.EnumerateModules().Select(m => m.GetTypeByName("System.Management.Automation.ScriptBlock"))
    .FirstOrDefault(t => t != null);
var cacheField = sourceType?.GetStaticFieldByName("s_cachedScripts");
var cacheRoots = runtime.AppDomains.Select(d => cacheField?.ReadObject(d) ?? default)
    .Where(o => o.IsValid && graph.Objects.ContainsKey(o.Address)).DistinctBy(o => o.Address).ToArray();
if (cacheRoots.Length != 1) throw new InvalidOperationException("Expected one PowerShell script cache in this host.");
var cache = cacheRoots[0];

var selections = new Dictionary<string, ulong[]>
{
    ["Scheduler"] = Match(n => n == "Dumplings.Core.ReadyTaskScheduler"),
    ["ProviderRegistry"] = Match(n => n == "Dumplings.Core.ProviderRegistry"),
    ["ResourceScopes"] = Match(n => n == "Dumplings.Core.ResourceScope"),
    ["StatusReportDictionary"] = Match(n => n.StartsWith("System.Collections.Concurrent.ConcurrentDictionary<", StringComparison.Ordinal)
        && n.EndsWith("System.Collections.IDictionary>", StringComparison.Ordinal)),
    ["ScriptCache"] = [cache.Address],
    ["ProbePayloads"] = Match(n => n == "Dumplings.TaskMemory.Probe+Payload")
};
ulong[] Match(Func<string, bool> predicate) => live.Where(a => predicate(graph.Objects[a].Type!.Name ?? "")).ToArray();
var rootPaths = graph.FindPaths(roots, selections.Values.Where(v => v.Length != 0).Select(v => v[0]).ToHashSet());
var metrics = selections.ToDictionary(kv => kv.Key, kv =>
{
    var reachable = graph.Reach(kv.Value);
    return new
    {
        Roots = kv.Value.Length,
        Entries = kv.Key is "StatusReportDictionary" or "ScriptCache"
            ? kv.Value.Select(a => CountEntries(graph.Objects[a])).ToArray() : [],
        Reachable = graph.Measure(reachable),
        RootPath = kv.Value.Length == 0 ? null : rootPaths.GetValueOrDefault(kv.Value[0])
    };
});

var taskCachePaths = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
foreach (var a in graph.Reach([cache.Address]))
{
    var obj = graph.Objects[a];
    if (obj.Type!.Name?.Replace(" ", "") != "System.Tuple<System.String,System.String>") continue;
    var first = obj.ReadObjectField("m_Item1");
    if (!first.IsValid || first.Type?.Name != "System.String") continue;
    var path = first.AsString(1024);
    if (path == null || !Path.GetFileName(path).Equals("Script.ps1", StringComparison.OrdinalIgnoreCase)) continue;
    string? folder = Path.GetFileName(Path.GetDirectoryName(path));
    if (folder is { Length: 9 } && folder.StartsWith("Task", StringComparison.Ordinal) &&
        int.TryParse(folder.AsSpan(4), out _)) taskCachePaths.Add(path);
}
var report = new
{
    Runtime = runtime.ClrInfo.Version.ToString(),
    Rooted = graph.Measure(live),
    Occupied = graph.Measure(graph.Objects.Keys),
    TaskScriptCacheKeys = taskCachePaths.Count,
    RootKinds = roots.GroupBy(r => r.RootKind.ToString()).ToDictionary(g => g.Key, g => g.Count()),
    Groups = metrics
};
File.WriteAllText(args[2], JsonSerializer.Serialize(report, new JsonSerializerOptions { WriteIndented = true }));
Console.WriteLine($"Heap {Path.GetFileNameWithoutExtension(args[2])}: {report.Rooted.Bytes:N0} rooted bytes, {report.TaskScriptCacheKeys:N0} task script cache keys.");

static long CountEntries(ClrObject dictionary)
{
    var counts = dictionary.ReadObjectField("_tables").ReadObjectField("_countPerLock").AsArray();
    return counts.ReadValues<int>(0, counts.Length)?.Sum(value => (long)value) ?? -1;
}

sealed class HeapGraph(IEnumerable<ClrObject> objects)
{
    public Dictionary<ulong, ClrObject> Objects { get; } = objects.ToDictionary(o => o.Address);
    private readonly Dictionary<ulong, ulong[]> edges = [];

    private ulong[] Edges(ulong address)
    {
        if (!edges.TryGetValue(address, out var values))
        {
            values = Objects[address].EnumerateReferences(carefully: true, considerDependantHandles: true)
                .Select(o => o.Address).Where(Objects.ContainsKey).ToArray();
            edges.Add(address, values);
        }
        return values;
    }

    public HashSet<ulong> Reach(IEnumerable<ulong> roots)
    {
        var seen = new HashSet<ulong>();
        var pending = new Queue<ulong>();
        foreach (var root in roots)
            if (Objects.ContainsKey(root) && seen.Add(root)) pending.Enqueue(root);
        while (pending.TryDequeue(out var address))
            foreach (var child in Edges(address))
                if (seen.Add(child)) pending.Enqueue(child);
        return seen;
    }

    public HeapBytes Measure(IEnumerable<ulong> members)
    {
        var types = members.Select(a => Objects[a]).GroupBy(o => o.Type!.Name ?? "<unnamed>")
            .Select(g => new TypeBytes(g.Key, g.Count(), g.Aggregate(0UL, (bytes, o) => bytes + o.Size))).ToArray();
        return new(types.Sum(row => row.Count), types.Aggregate(0UL, (bytes, row) => bytes + row.Bytes),
            types.OrderByDescending(row => row.Bytes).Take(16).ToArray());
    }

    public Dictionary<ulong, RootPath> FindPaths(IEnumerable<ClrRoot> roots, HashSet<ulong> wanted)
    {
        var results = new Dictionary<ulong, RootPath>();
        var ancestry = new Dictionary<ulong, (ulong Parent, ClrRoot Root)>();
        var pending = new Queue<ulong>();
        foreach (var root in roots)
        {
            var address = root.Object.Address;
            if (Objects.ContainsKey(address) && ancestry.TryAdd(address, (0, root))) pending.Enqueue(address);
        }
        while (results.Count < wanted.Count && pending.TryDequeue(out var address))
        {
            var entry = ancestry[address];
            if (wanted.Contains(address))
            {
                var path = new List<string>();
                for (var here = address; here != 0; here = ancestry[here].Parent) path.Add(Objects[here].Type!.Name ?? "<unnamed>");
                path.Reverse();
                results.Add(address, new(entry.Root.RootKind.ToString(), (entry.Root as ClrStackRoot)?.StackFrame?.Method?.Signature, path.ToArray()));
            }
            foreach (var child in Edges(address))
                if (ancestry.TryAdd(child, (address, entry.Root))) pending.Enqueue(child);
        }
        return results;
    }
}

record TypeBytes(string Type, int Count, ulong Bytes);
record HeapBytes(int Count, ulong Bytes, TypeBytes[] TopTypes);
record RootPath(string RootKind, string? Method, string[] Types);
