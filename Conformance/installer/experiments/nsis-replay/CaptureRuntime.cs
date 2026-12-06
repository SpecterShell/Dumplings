// SPDX-License-Identifier: GPL-3.0-or-later
using System;
using System.Collections;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Management.Automation;
using System.Runtime.CompilerServices;
using System.Text;

namespace Dumplings.Conformance.NSIS
{
    public sealed class CaptureRuntime : IDisposable
    {
        private readonly record struct Key(string Root, string Path, string Name);
        private readonly record struct Origin(int Index, long Opcode, long RawOpcode, string Site);
        private sealed record State(int Id);
        private sealed class CaseInsensitiveKey : IEqualityComparer<Key>
        {
            private static readonly StringComparer Compare = StringComparer.OrdinalIgnoreCase;
            public bool Equals(Key x, Key y) =>
                Compare.Equals(x.Root, y.Root) && Compare.Equals(x.Path, y.Path) && Compare.Equals(x.Name, y.Name);
            public int GetHashCode(Key key) =>
                HashCode.Combine(Compare.GetHashCode(key.Root), Compare.GetHashCode(key.Path), Compare.GetHashCode(key.Name));
        }

        private readonly ConditionalWeakTable<IDictionary, State> states = new();
        private readonly Dictionary<Key, int> keyIds = new(new CaseInsensitiveKey());
        private readonly HashSet<Key> aliases = new();
        private readonly Dictionary<string, int> valueIds = new(StringComparer.Ordinal);
        private readonly Stack<Origin> origins = new();
        private readonly StreamWriter trace, keys, values, attribution, merges, final;
        private int count, nextState;

        public CaptureRuntime(string directory)
        {
            trace = Open(directory, "trace.tsv");
            keys = Open(directory, "keys.tsv");
            values = Open(directory, "values.tsv");
            attribution = Open(directory, "attribution.tsv");
            merges = Open(directory, "merges.tsv");
            final = Open(directory, "final.tsv");
        }

        private static StreamWriter Open(string directory, string file) =>
            new StreamWriter(File.Open(Path.Combine(directory, file), FileMode.CreateNew),
                new UTF8Encoding(false, true)) { NewLine = "\n" };

        private static string Num(long value) => value.ToString(CultureInfo.InvariantCulture);
        private static string RawUtf16(string value)
        {
            // UnicodeEncoding would replace unpaired surrogate code units.
            var bytes = new byte[checked(value.Length * 2)];
            for (var i = 0; i < value.Length; i++)
            {
                bytes[2 * i] = (byte)value[i];
                bytes[2 * i + 1] = (byte)(value[i] >> 8);
            }
            return Convert.ToBase64String(bytes);
        }

        private int KeyId(Key key)
        {
            if (!keyIds.TryGetValue(key, out var id))
                keyIds.Add(key, id = keyIds.Count);
            if (aliases.Add(key))
                keys.WriteLine(string.Join("\t", Num(id), RawUtf16(key.Root), RawUtf16(key.Path), RawUtf16(key.Name)));
            return id;
        }

        private int ValueId(string value)
        {
            if (!valueIds.TryGetValue(value, out var id))
            {
                valueIds.Add(value, id = valueIds.Count);
                values.WriteLine(string.Join("\t", Num(id), RawUtf16(value)));
            }
            return id;
        }

        private int StateId(IDictionary registry) =>
            states.TryGetValue(registry, out var state) ? state.Id :
                throw new InvalidOperationException("Trace encountered a registry without a recorded root or fork.");

        private void Emit(string tag, IEnumerable<int> fields, Origin origin)
        {
            trace.WriteLine(tag + "\t" + string.Join("\t", fields.Select(id => Num(id))));
            attribution.WriteLine(string.Join("\t", Num(++count), Num(origin.Index),
                Num(origin.Opcode), Num(origin.RawOpcode), origin.Site));
        }

        private Origin Current(string site) => origins.TryPeek(out var origin)
            ? new Origin(origin.Index, origin.Opcode, origin.RawOpcode, site)
            : new Origin(-1, -1, -1, site);

        public void Enter(int index, long opcode, long rawOpcode) =>
            origins.Push(new Origin(index, opcode, rawOpcode, "instruction"));

        public void Leave() => origins.Pop();

        public void Root(IDictionary registry)
        {
            if (registry.Count != 0)
                throw new InvalidOperationException("An independent root must have an empty registry.");
            var child = nextState++;
            states.Add(registry, new State(child));
            if (child != 0)
                Emit("N", new[] { child }, Current("initialize"));
        }

        public void Fork(IDictionary child, IDictionary parent, int index, long opcode, long rawOpcode)
        {
            var id = nextState++;
            states.Add(child, new State(id));
            Emit("F", new[] { id, StateId(parent) }, new Origin(index, opcode, rawOpcode, "copy"));
        }

        public void Write(IDictionary registry, string root, string path, string name, string value) =>
            Emit("W", new[] { StateId(registry), KeyId(new Key(root, path, name)), ValueId(value) },
                Current(origins.Count == 0 ? "outside-opcode" : "registry-set"));

        public void Delete(IDictionary registry, string root, string path, string name)
        {
            var entries = (IDictionary)Unwrap(((IDictionary)Unwrap(registry[root]))[path]);
            if (name.Length != 0)
            {
                if (entries.Contains(name))
                    Emit("D", new[] { StateId(registry), KeyId(new Key(root, path, name)) }, Current("value-delete"));
                return;
            }
            foreach (var valueName in entries.Keys.Cast<object>().Select(Text).OrderBy(s => s, StringComparer.Ordinal))
                Emit("D", new[] { StateId(registry), KeyId(new Key(root, path, valueName)) }, Current("key-delete"));
        }

        public void Clear(IDictionary registry)
        {
            foreach (var leaf in Leaves(registry))
                Emit("D", new[] { StateId(registry), KeyId(leaf.Key) }, Current("target-reset"));
        }

        private static object Unwrap(object value) => value is PSObject wrapper ? wrapper.BaseObject : value;
        private static string Text(object value) => (string)Unwrap(value);
        private static IEnumerable<object> OrderedKeys(IDictionary table) =>
            table.Keys.Cast<object>().OrderBy(Text, StringComparer.Ordinal);

        private static IEnumerable<(Key Key, string Value)> Leaves(IDictionary registry) =>
            from root in OrderedKeys(registry)
            let paths = (IDictionary)Unwrap(registry[root])
            from path in OrderedKeys(paths)
            let values = (IDictionary)Unwrap(paths[path])
            from name in OrderedKeys(values)
            select (new Key(Text(root), Text(path), Text(name)), Text(values[name]));

        private void Snapshot(StreamWriter file, IDictionary registry)
        {
            // This oracle reads the implementation dictionary, not the operation stream.
            var entries = Leaves(registry).Select(leaf => (Key: KeyId(leaf.Key), Value: ValueId(leaf.Value)))
                .OrderBy(pair => pair.Key);
            file.Write(Num(count));
            file.Write("\t" + Num(StateId(registry)));
            foreach (var pair in entries)
                file.Write("\t" + Num(pair.Key) + ":" + Num(pair.Value));
            file.WriteLine();
        }

        public void Merge(IDictionary oldTarget, IDictionary result, IDictionary[] sources, int segmentStart)
        {
            var target = StateId(oldTarget);
            var fields = new[] { target }.Concat(sources.Select(StateId)).ToArray();
            states.Remove(oldTarget);
            states.Add(result, new State(target));
            Emit("M", fields, new Origin(segmentStart, -1, -1, "segment-merge"));
            Snapshot(merges, result);
        }

        public void Complete(IDictionary registry) => Snapshot(final, registry);

        public void Dispose()
        {
            trace.Dispose();
            keys.Dispose();
            values.Dispose();
            attribution.Dispose();
            merges.Dispose();
            final.Dispose();
        }
    }
}
