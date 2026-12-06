// SPDX-License-Identifier: GPL-3.0-or-later
using System;
using System.Collections;
using System.Collections.Generic;
using System.Management.Automation;
using System.Runtime.CompilerServices;

namespace Dumplings.InstallerParsers.NSIS
{
    public static class RegistryCow
    {
        private enum Count
        {
            Forks, EagerCopies, EnumGuardForks, SkippedCopies, Detaches, RootClones, HiveClones, KeyClones,
            Sets, Removes, Creates, Clears, Merges, Enumerations, EnumerationsAfterFork
        }

        private static readonly long[] Counts = new long[Enum.GetValues<Count>().Length];
        private static readonly bool Enabled = Environment.GetEnvironmentVariable("DUMPLINGS_NSIS_REGISTRY_COW") == "1";
        private static readonly bool ObservedEnumFree = Environment.GetEnvironmentVariable("DUMPLINGS_NSIS_COW_OBSERVED_ENUM_FREE") == "1";
        private static readonly ConditionalWeakTable<Hashtable, object> Shared = new();
        private static readonly ConditionalWeakTable<object, EnumerationPolicy> Policies = new();
        private static readonly object Marker = new();

        public static void Reset() => Array.Clear(Counts);

        public static Dictionary<string, long> Snapshot()
        {
            var result = new Dictionary<string, long>();
            foreach (var counter in Enum.GetValues<Count>())
                result.Add(counter.ToString(), Counts[(int)counter]);
            return result;
        }

        internal static bool ShouldShare(PSObject state, object value, int enumOpcode)
        {
            Increment(Count.Forks);
            if (Enabled)
            {
                var entries = Unwrap(state.Properties["Entries"]?.Value);
                // Hashtable.Clone can reorder buckets. Keep eager copies if script code can observe that order.
                if (ObservedEnumFree || (entries is IEnumerable source &&
                    !Policies.GetValue(entries, _ => new EnumerationPolicy(source, enumOpcode)).UsesRegistryEnumeration))
                {
                    Mark(Map(value));
                    Increment(Count.SkippedCopies);
                    return true;
                }
                Increment(Count.EnumGuardForks);
            }
            Increment(Count.EagerCopies);
            return false;
        }

        public static void BeforeSet(PSObject state, string root, string key)
        {
            Increment(Count.Sets);
            EnsureWritable(state, root, key, true);
        }

        public static void BeforeRemove(PSObject state, string root, string key, string name)
        {
            Increment(Count.Removes);
            EnsureWritable(state, root, key, !string.IsNullOrEmpty(name));
        }

        public static void BeforeCreate(PSObject state, string root, string key)
        {
            Increment(Count.Creates);
            EnsureWritable(state, root, key, false);
        }

        public static void BeforeClear(PSObject state)
        {
            Increment(Count.Clears);
            if (!Enabled) return;
            var property = state.Properties["Registry"];
            var registry = Map(property.Value);
            if (!Shared.TryGetValue(registry, out _)) return;

            // Keep the existing key comparer. The cleared clone has no live children.
            property.Value = registry.Clone();
            Increment(Count.RootClones);
            Increment(Count.Detaches);
        }

        public static void AfterMerge() => Increment(Count.Merges);

        public static void BeforeEnumerate()
        {
            Increment(Count.Enumerations);
            if (Counts[(int)Count.Forks] != 0) Increment(Count.EnumerationsAfterFork);
            if (Counts[(int)Count.SkippedCopies] != 0)
                throw new InvalidOperationException("Registry enumeration after a shared fork invalidates this experiment.");
        }

        private static void EnsureWritable(PSObject state, string root, string key, bool leaf)
        {
            if (!Enabled) return;
            var property = state.Properties["Registry"];
            var registry = Map(property.Value);
            bool detached = false;
            if (Shared.TryGetValue(registry, out _))
            {
                registry = CloneParent(registry);
                property.Value = registry;
                Increment(Count.RootClones);
                detached = true;
            }

            if (Unwrap(registry[root]) is Hashtable hive)
            {
                if (Shared.TryGetValue(hive, out _))
                {
                    hive = CloneParent(hive);
                    registry[root] = hive;
                    Increment(Count.HiveClones);
                    detached = true;
                }
                if (leaf && Unwrap(hive[key]) is Hashtable names && Shared.TryGetValue(names, out _))
                {
                    hive[key] = names.Clone();
                    Increment(Count.KeyClones);
                    detached = true;
                }
            }
            if (detached) Increment(Count.Detaches);
        }

        private static Hashtable CloneParent(Hashtable table)
        {
            foreach (var child in table.Values)
                Mark(Map(child));
            return (Hashtable)table.Clone();
        }

        private static void Mark(Hashtable table) => Shared.GetValue(table, static _ => Marker);
        private static object Unwrap(object value) => value is PSObject wrapper ? wrapper.BaseObject : value;
        private static Hashtable Map(object value) => (Hashtable)Unwrap(value);
        private static void Increment(Count kind) => Counts[(int)kind]++;

        private sealed class EnumerationPolicy
        {
            public bool UsesRegistryEnumeration { get; }

            public EnumerationPolicy(IEnumerable entries, int enumOpcode)
            {
                foreach (var entry in entries)
                {
                    var code = PSObject.AsPSObject(entry).Properties["Opcode"]?.Value;
                    if (code is null || LanguagePrimitives.ConvertTo<int>(code) == enumOpcode)
                    {
                        UsesRegistryEnumeration = true;
                        break;
                    }
                }
            }
        }
    }
}
