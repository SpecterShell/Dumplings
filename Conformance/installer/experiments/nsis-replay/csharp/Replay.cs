// SPDX-License-Identifier: MIT
using System.Diagnostics;
using System.Globalization;

namespace NsisReplay;

internal static class Replay
{
    internal static long Run(Instruction[] trace, bool shared, TextWriter? output)
    {
        long start = Stopwatch.GetTimestamp();
        long outputTicks = 0;
        Dictionary<ulong, IState> states = new() { [0] = Create(shared, []) };
        foreach (Instruction e in trace)
        {
            switch (e.Op)
            {
                case 'N':
                    states.Add(e.State, Create(shared, []));
                    break;
                case 'F':
                    states.Add(e.State, states[e.KeyOrParent].Fork());
                    break;
                case 'W':
                    states[e.State].Write(e.KeyOrParent, e.Value);
                    break;
                case 'D':
                    states[e.State].Delete(e.KeyOrParent);
                    break;
                case 'M':
                    ulong[] ids = e.Sources!;
                    var sources = new IState[ids.Length];
                    for (int i = 0; i < ids.Length; i++)
                        sources[i] = states[ids[i]];

                    Dictionary<ulong, ulong> merged = Merge(sources);
                    foreach (ulong id in ids)
                        if (id != e.State)
                            states.Remove(id);
                    states[e.State] = Create(shared, merged);

                    if (output is not null)
                    {
                        long pause = Stopwatch.GetTimestamp();
                        Emit(output, 'M', e.State, merged);
                        outputTicks += Stopwatch.GetTimestamp() - pause;
                    }
                    break;
            }
        }

        long kernelTicks = Stopwatch.GetTimestamp() - start - outputTicks;
        if (output is not null)
            foreach (ulong id in states.Keys.Order())
                Emit(output, 'S', id, states[id].Entries());
        return kernelTicks;
    }

    private static IState Create(bool shared, Dictionary<ulong, ulong> values) =>
        shared ? new SharedState(values) : new EagerState(values);

    private static Dictionary<ulong, ulong> Merge(IState[] sources)
    {
        Dictionary<ulong, ulong> result = [];
        foreach (var (key, value) in sources[0].Entries())
        {
            int i = 1;
            for (; i < sources.Length; i++)
                if (!sources[i].TryGetValue(key, out ulong other) || other != value)
                    break;
            if (i == sources.Length)
                result.Add(key, value);
        }
        return result;
    }

    private static void Emit(TextWriter writer, char prefix, ulong id, IEnumerable<KeyValuePair<ulong, ulong>> values)
    {
        writer.Write(prefix);
        writer.Write('\t');
        writer.Write(id.ToString(CultureInfo.InvariantCulture));
        foreach (var (key, value) in values.OrderBy(static pair => pair.Key))
        {
            writer.Write('\t');
            writer.Write(key.ToString(CultureInfo.InvariantCulture));
            writer.Write('=');
            writer.Write(value.ToString(CultureInfo.InvariantCulture));
        }
        writer.Write('\n');
    }

    private interface IState
    {
        IState Fork();
        void Write(ulong key, ulong value);
        void Delete(ulong key);
        bool TryGetValue(ulong key, out ulong value);
        IEnumerable<KeyValuePair<ulong, ulong>> Entries();
    }

    private sealed class EagerState(Dictionary<ulong, ulong> values) : IState
    {
        public IState Fork() => new EagerState(new Dictionary<ulong, ulong>(values));
        public void Write(ulong key, ulong value) => values[key] = value;
        public void Delete(ulong key) => values.Remove(key);
        public bool TryGetValue(ulong key, out ulong value) => values.TryGetValue(key, out value);
        public IEnumerable<KeyValuePair<ulong, ulong>> Entries() => values;
    }

    private sealed class SharedState(Dictionary<ulong, ulong> basis) : IState
    {
        // A present override with a null value hides the key from the base.
        private Dictionary<ulong, ulong?>? overrides;

        public IState Fork()
        {
            if (overrides is not null)
            {
                var snapshot = new Dictionary<ulong, ulong>(basis);
                foreach (var (key, value) in overrides)
                    if (value is ulong written)
                        snapshot[key] = written;
                    else
                        snapshot.Remove(key);
                basis = snapshot;
                overrides = null;
            }
            return new SharedState(basis);
        }

        public void Write(ulong key, ulong value) => (overrides ??= [])[key] = value;
        public void Delete(ulong key) => (overrides ??= [])[key] = null;

        public bool TryGetValue(ulong key, out ulong value)
        {
            if (overrides is not null && overrides.TryGetValue(key, out ulong? changed))
            {
                value = changed.GetValueOrDefault();
                return changed.HasValue;
            }
            return basis.TryGetValue(key, out value);
        }

        public IEnumerable<KeyValuePair<ulong, ulong>> Entries() =>
            overrides is null ? basis : OverlayEntries(overrides);

        private IEnumerable<KeyValuePair<ulong, ulong>> OverlayEntries(Dictionary<ulong, ulong?> changes)
        {
            foreach (var pair in basis)
                if (!changes.ContainsKey(pair.Key))
                    yield return pair;
            foreach (var (key, value) in changes)
                if (value is ulong written)
                    yield return new(key, written);
        }
    }
}
