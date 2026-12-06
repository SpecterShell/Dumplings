// SPDX-License-Identifier: MIT
using Microsoft.Diagnostics.Runtime;
using System.Text.Json;

if (args.Length != 3)
    throw new ArgumentException("Expected: pid local-mscordaccore.dll output.json");

using var target = DataTarget.AttachToProcess(int.Parse(args[0]), suspend: true);
using var runtime = target.ClrVersions.Single().CreateRuntime(args[1]);
var heap = runtime.Heap;
if (!heap.CanWalkHeap) throw new InvalidOperationException("The suspended CLR heap cannot be walked.");
var objects = heap.EnumerateObjects().Where(o => o.IsValid && !o.IsFree).ToDictionary(o => o.Address);
var roots = heap.EnumerateRoots().Where(r => objects.ContainsKey(r.Object.Address)).ToArray();
var parents = new Dictionary<ulong, Link>();
var queue = new Queue<ulong>();
var namedStatics = new Dictionary<ulong, List<string>>();

// CLR root enumeration sees GC-static buckets, not the fields in each bucket.
// Resolve static field identities but recognize them only when reached from a CLR root.
foreach (var module in runtime.EnumerateModules().Where(m => Path.GetFileName(m.Name) is
    "System.Management.Automation.dll" or "System.Private.CoreLib.dll" or "System.Linq.Expressions.dll"))
{
    foreach (var type in module.EnumerateTypesWithStaticFields())
        foreach (var field in type.StaticFields.Where(f => f.IsObjectReference))
            foreach (var domain in runtime.AppDomains)
            {
                var obj = field.ReadObject(domain);
                if (!objects.ContainsKey(obj.Address)) continue;
                if (!namedStatics.TryGetValue(obj.Address, out var names)) namedStatics.Add(obj.Address, names = []);
                names.Add(type.Name + "." + field.Name);
            }
}

foreach (var root in roots)
{
    var address = root.Object.Address;
    var kind = root.RootKind.ToString();
    var method = (root as ClrStackRoot)?.StackFrame?.Method?.Signature;
    if (parents.TryAdd(address, new Link(0, kind, method, false))) queue.Enqueue(address);
}

while (queue.TryDequeue(out var address))
{
    var parent = parents[address];
    foreach (var reference in objects[address].EnumerateReferencesWithFields(carefully: true, considerDependantHandles: true))
    {
        var child = reference.Object.Address;
        if (!objects.ContainsKey(child)) continue;
        if (parents.TryAdd(child, new Link(address, parent.Kind, parent.Method, parent.Conditional || reference.IsDependentHandle)))
            queue.Enqueue(child);
    }
}

var typeStats = new Dictionary<string, Stat>(StringComparer.Ordinal);
var rootStats = new Dictionary<string, Stat>(StringComparer.Ordinal);
var ownerStats = new Dictionary<(string Type, string Owner, bool Conditional), Stat>();
var ownerCache = new Dictionary<ulong, string>();
foreach (var (address, link) in parents)
{
    var obj = objects[address];
    var type = obj.Type!.Name ?? "<unknown>";
    Add(typeStats, type, address, obj.Size);
    Add(rootStats, link.Kind, address, obj.Size);
    Add(ownerStats, (type, Owner(address), link.Conditional), address, obj.Size);
}

var report = new
{
    Runtime = runtime.ClrInfo.Version.ToString(),
    Rooted = new { Count = parents.Count, Bytes = typeStats.Values.Sum(s => s.Bytes) },
    Occupied = new { Count = objects.Count, Bytes = objects.Values.Sum(o => (long)o.Size) },
    RootKinds = rootStats.OrderByDescending(kv => kv.Value.Bytes)
        .Select(kv => new { Kind = kv.Key, kv.Value.Count, kv.Value.Bytes }),
    Types = typeStats.OrderByDescending(kv => kv.Value.Bytes).Select(kv => new
    {
        Type = kv.Key, kv.Value.Count, kv.Value.Bytes
    }),
    Paths = ownerStats.OrderByDescending(kv => kv.Value.Bytes).Take(3000)
        .Concat(ownerStats.Where(kv => kv.Key.Type == "System.Management.Automation.Runspaces.TypeTable"))
        .DistinctBy(kv => kv.Key).Select(kv => new
    {
        kv.Key.Type, kv.Key.Owner, kv.Key.Conditional, kv.Value.Count, kv.Value.Bytes,
        Path = Describe(kv.Value.Example)
    }),
    StaticOwners = ownerStats.Where(kv => kv.Key.Owner.StartsWith("Static field: ", StringComparison.Ordinal))
        .GroupBy(kv => kv.Key.Owner).Select(g => new { Owner = g.Key, Count = g.Sum(kv => kv.Value.Count), Bytes = g.Sum(kv => kv.Value.Bytes) })
        .OrderByDescending(x => x.Bytes)
};
File.WriteAllText(args[2], JsonSerializer.Serialize(report, new JsonSerializerOptions { WriteIndented = true }));
Console.WriteLine($"{Path.GetFileName(args[2])}: {report.Rooted.Bytes:N0} rooted bytes, {report.Rooted.Count:N0} objects.");

string Owner(ulong address)
{
    if (ownerCache.TryGetValue(address, out var owner)) return owner;
    var link = parents[address];
    if (namedStatics.TryGetValue(address, out var names))
        owner = "Static field: " + string.Join("; ", names.Distinct().Order());
    else if (link.Parent == 0)
        owner = link.Kind + ": " + objects[address].Type!.Name;
    else
        owner = Owner(link.Parent);
    ownerCache.Add(address, owner);
    return owner;
}

object Describe(ulong address)
{
    var nodes = new List<object>();
    var root = parents[address];
    for (var at = address; at != 0; at = parents[at].Parent)
    {
        var parent = parents[at].Parent;
        string? edge = null;
        if (parent != 0)
        {
            var reference = objects[parent].EnumerateReferencesWithFields(carefully: true, considerDependantHandles: true)
                .First(r => r.Object.Address == at);
            edge = reference.IsDependentHandle ? "<dependent handle>" : reference.IsField
                ? reference.Field?.Name + (reference.InnerField?.Field?.Name is { } inner ? "." + inner : "")
                : reference.IsArrayElement ? "[]" : "<reference>";
        }
        nodes.Add(new { Type = objects[at].Type!.Name, Edge = edge, StaticFields = namedStatics.GetValueOrDefault(at) });
    }
    nodes.Reverse();
    return new { RootKind = root.Kind, StackMethod = root.Method, Nodes = nodes };
}

static void Add<TKey>(Dictionary<TKey, Stat> stats, TKey key, ulong address, ulong bytes) where TKey : notnull
{
    if (!stats.TryGetValue(key, out var value)) stats.Add(key, value = new Stat(address));
    ++value.Count;
    value.Bytes += (long)bytes;
}

sealed class Stat(ulong sample)
{
    public ulong Example { get; } = sample;
    public int Count;
    public long Bytes;
}

record struct Link(ulong Parent, string Kind, string? Method, bool Conditional);
