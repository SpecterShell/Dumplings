// SPDX-License-Identifier: MIT
using System;
using System.Diagnostics;

namespace Dumplings.Testing.ParserMemory
{
    public static class Sampler
    {
        public static object Snapshot(Process process)
        {
            var gc = GC.GetGCMemoryInfo();
            process.Refresh();
            return new
            {
                ManagedBytes = GC.GetTotalMemory(false),
                AllocatedBytes = GC.GetTotalAllocatedBytes(true),
                GcIndex = gc.Index,
                GcHeapBytes = gc.HeapSizeBytes,
                GcFragmentedBytes = gc.FragmentedBytes,
                GcCommittedBytes = gc.TotalCommittedBytes,
                Gen0 = GC.CollectionCount(0),
                Gen1 = GC.CollectionCount(1),
                Gen2 = GC.CollectionCount(2),
                PrivateBytes = process.PrivateMemorySize64,
                WorkingSetBytes = process.WorkingSet64,
                LifetimePeakWorkingSetBytes = process.PeakWorkingSet64,
                AssemblyCount = AppDomain.CurrentDomain.GetAssemblies().Length,
                HandleCount = process.HandleCount
            };
        }

        public static void Collect()
        {
            GC.Collect(GC.MaxGeneration, GCCollectionMode.Forced, true, true);
            GC.WaitForPendingFinalizers();
            GC.Collect(GC.MaxGeneration, GCCollectionMode.Forced, true, true);
        }
    }
}
