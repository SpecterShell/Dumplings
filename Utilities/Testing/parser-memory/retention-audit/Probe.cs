// SPDX-License-Identifier: MIT
using System;
using System.Buffers;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Runtime.CompilerServices;
using System.Threading;
using Dumplings.InstallerInfrastructure;

namespace Dumplings.RetentionAudit
{
    public static class Probe
    {
        public sealed class Marker
        {
            public readonly byte[] Bytes = new byte[256 * 1024];
        }

        private static readonly List<WeakReference> Markers = new();
        private static readonly List<WeakReference> Contexts = new();
        private static readonly List<WeakReference> Runspaces = new();
        private const BindingFlags InstanceMembers = BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic;
        private static int Returned, ReturnedWithError, Threw, ThrewWithError;
        private static int Caught, AlreadyInHistory;

        public static void CountInvoke(bool returned, int streamErrors)
        {
            if (returned)
            {
                Returned++;
                if (streamErrors > 0) ReturnedWithError++;
            }
            else
            {
                Threw++;
                if (streamErrors > 0) ThrewWithError++;
            }
        }

        public static void CountCaught(bool alreadyInHistory)
        {
            Caught++;
            if (alreadyInHistory) AlreadyInHistory++;
        }

        public static object InvokeCounts() => new { Returned, ReturnedWithError, Threw, ThrewWithError, Caught, AlreadyInHistory };

        public static Marker NewMarker(object engineIntrinsics, object runspace)
        {
            var marker = new Marker();
            Markers.Add(new WeakReference(marker));
            ObserveRunspace(engineIntrinsics, runspace);
            return marker;
        }

        public static void ObserveRunspace(object engineIntrinsics, object runspace)
        {
            var contextField = engineIntrinsics.GetType().GetField("_context", InstanceMembers)
                ?? throw new NotSupportedException("PowerShell execution context layout differs.");
            Contexts.Add(new WeakReference(contextField.GetValue(engineIntrinsics)));
            Runspaces.Add(new WeakReference(runspace));
        }

        public static int LiveMarkers() => Markers.Count(refs => refs.IsAlive);
        public static int LiveContexts() => Contexts.Count(refs => refs.IsAlive);
        public static int LiveRunspaces() => Runspaces.Count(refs => refs.IsAlive);

        public static bool CommandReferencesObservedContext(object command)
        {
            static object Read(object obj, string name) =>
                obj?.GetType().GetProperty(name, InstanceMembers)?.GetValue(obj);
            var session = Read(Read(command, "ScriptBlock"), "SessionStateInternal");
            var context = Read(session, "ExecutionContext");
            return context != null && Contexts.Any(weak => ReferenceEquals(weak.Target, context));
        }

        public static object Snapshot(bool fullGc)
        {
            if (fullGc)
            {
                GC.Collect(GC.MaxGeneration, GCCollectionMode.Forced, true, true);
                GC.WaitForPendingFinalizers();
                GC.Collect(GC.MaxGeneration, GCCollectionMode.Forced, true, true);
            }
            using var process = Process.GetCurrentProcess();
            var info = GC.GetGCMemoryInfo();
            return new
            {
                LiveOrUncollected = GC.GetTotalMemory(false),
                info.TotalCommittedBytes, info.HeapSizeBytes, info.FragmentedBytes,
                Allocated = GC.GetTotalAllocatedBytes(true),
                process.PrivateMemorySize64, process.WorkingSet64, GcIndex = info.Index
            };
        }

        private const int BufferSize = 1024 * 1024;
        private const int CopySize = 64 * 1024;
        private static readonly TimeSpan Timeout = TimeSpan.FromSeconds(30);

        private sealed class ObservedStream(byte[] input) : MemoryStream(input, writable: false)
        {
            public WeakReference BufferSeen { get; private set; }

            public override int Read(byte[] buffer, int offset, int count)
            {
                BufferSeen = new WeakReference(buffer);
                return base.Read(buffer, offset, count);
            }
        }

        [MethodImpl(MethodImplOptions.NoInlining)]
        private static WeakReference Copy(bool pooled, byte[] input, byte[] output)
        {
            using var src = new ObservedStream(input);
            using var dst = new MemoryStream(output);
            if (pooled)
            {
                if (BinaryIO.CopyXor(src, dst, 0xff, input.Length) != input.Length)
                    throw new InvalidOperationException("Unexpected production copy length.");
            }
            else
            {
                var buffer = new byte[BufferSize];
                if (src.Read(buffer, 0, input.Length) != input.Length)
                    throw new InvalidOperationException("Unexpected control copy length.");
                for (int i = 0; i < input.Length; i++) buffer[i] ^= 0xff;
                dst.Write(buffer, 0, input.Length);
            }
            if (dst.Position != input.Length || output.AsSpan().IndexOfAnyExcept((byte)0xa5) >= 0)
                throw new InvalidOperationException("Unexpected copy data.");
            return src.BufferSeen;
        }

        [MethodImpl(MethodImplOptions.NoInlining)]
        private static bool IsWorkerPoolSlot(WeakReference seen)
        {
            var tls = ArrayPool<byte>.Shared.GetType().GetField("t_tlsBuckets", BindingFlags.Static | BindingFlags.NonPublic)
                ?? throw new NotSupportedException("SharedArrayPool TLS layout differs on this runtime.");
            if (tls.GetValue(null) is not Array buckets) return false;
            var field = buckets.GetType().GetElementType().GetField("Array", BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic)
                ?? throw new NotSupportedException("SharedArrayPool bucket layout differs on this runtime.");
            return seen.Target is byte[] target &&
                buckets.Cast<object>().Any(bucket => ReferenceEquals(field.GetValue(bucket), target));
        }

        public static object MeasurePool(bool pooled, int workerCount, int repetitions)
        {
            using var barrier = new Barrier(workerCount + 1);
            using var release = new ManualResetEventSlim();
            var warm = new WeakReference[workerCount];
            var last = new WeakReference[workerCount];
            var tlsHits = new bool[workerCount];
            var workers = new Thread[workerCount];
            var failures = new Exception[workerCount];
            var stages = new List<object>();
            var input = new byte[CopySize];
            Array.Fill(input, (byte)0x5a);

            void Checkpoint()
            {
                if (!barrier.SignalAndWait(Timeout)) throw new TimeoutException("Probe threads did not reach the checkpoint.");
            }
            void Sample(string phase, WeakReference[] refs, int confirmedSlots)
            {
                var natural = Snapshot(false);
                var collected = Snapshot(true);
                stages.Add(new { Phase = phase, Natural = natural, FullGc = collected,
                    SurvivingBuffers = refs.Count(reference => reference?.IsAlive == true), ConfirmedTlsSlots = confirmedSlots });
            }

            Sample("before", warm, 0);
            for (int i = 0; i < workerCount; i++)
            {
                int index = i;
                workers[i] = new Thread(() =>
                {
                    try
                    {
                        var output = new byte[CopySize];
                        warm[index] = Copy(pooled, input, output);
                        Checkpoint();
                        Checkpoint();
                        for (int n = 0; n < repetitions; n++) last[index] = Copy(pooled, input, output);
                        tlsHits[index] = IsWorkerPoolSlot(last[index]);
                        Checkpoint();
                        release.Wait(Timeout);
                    }
                    catch (Exception exception) { failures[index] = exception; }
                }) { IsBackground = true };
                workers[i].Start();
            }

            try
            {
                Checkpoint();
                Sample("workers-warm", warm, 0);
                Checkpoint();
                Checkpoint();
                Sample("workers-parked", last, tlsHits.Count(hit => hit));
            }
            finally
            {
                release.Set();
                foreach (var worker in workers)
                    if (!worker.Join(Timeout)) throw new TimeoutException("Probe worker did not exit.");
            }
            if (failures.Any(failure => failure != null)) throw new AggregateException(failures.Where(failure => failure != null));
            Sample("workers-joined", last, 0);
            return stages;
        }
    }
}
