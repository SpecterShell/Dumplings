// SPDX-License-Identifier: MIT
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Text.Json;
using System.Threading;

namespace Dumplings.TaskMemory
{
    public static class Probe
    {
        private static readonly object Gate = new object();
        private static readonly List<WeakReference> Tasks = new List<WeakReference>();
        private static readonly List<WeakReference> Payloads = new List<WeakReference>();
        private static Stopwatch clock;
        private static string root;
        private static bool diagnose;
        private static int interval, size, started, disposed, completed, failed;
        private static bool[] seen;
        private static Guid[] runspaces;
        private static int[] counts;

        public static void Initialize(string path, int count, int workers, int sampleEvery, int payloadBytes, bool diagnostic)
        {
            root = path;
            interval = sampleEvery;
            size = payloadBytes;
            diagnose = diagnostic;
            seen = new bool[count];
            counts = new int[workers];
            runspaces = new Guid[workers];
            clock = Stopwatch.StartNew();
            Record("process-start");
        }

        public static void StartWorker(int id, Guid runspace)
        {
            lock (Gate)
            {
                if (runspaces[id] != Guid.Empty) throw new InvalidOperationException("Worker restarted.");
                runspaces[id] = runspace;
                Record("worker-start-" + id);
            }
        }

        public static IDisposable StartTask(object task)
        {
            var payload = new Payload(size);
            if ((Interlocked.Increment(ref started) - 1) % 16 == 0)
            {
                lock (Gate)
                {
                    Tasks.Add(new WeakReference(task));
                    Payloads.Add(new WeakReference(payload));
                }
            }
            return payload;
        }

        public static void CompleteTask(int sequence, int worker, string outcome, string error)
        {
            lock (Gate)
            {
                var index = sequence - 1;
                if (seen[index]) throw new InvalidOperationException("Scheduler executed a task twice.");
                seen[index] = true;
                ++counts[worker];
                ++completed;
                if (outcome != "Succeeded")
                {
                    ++failed;
                    if (failed <= 10)
                        File.AppendAllText(Path.Combine(root, "failures.jsonl"),
                            JsonSerializer.Serialize(new { Sequence = sequence, Worker = worker, Outcome = outcome, Error = error }) + Environment.NewLine);
                }
                if (completed % interval == 0 || completed == seen.Length || (diagnose && completed == seen.Length / 2))
                    Record("batch-" + completed);
            }
        }

        public static void Validate()
        {
            lock (Gate)
            {
                if (started != seen.Length || completed != seen.Length || disposed != seen.Length || failed != 0 ||
                    Array.Exists(counts, count => count == 0) || new HashSet<Guid>(runspaces).Count != counts.Length)
                    throw new InvalidOperationException("Unexpected task, disposal, or runspace counts; inspect samples.jsonl.");
            }
        }

        public static void Record(string phase)
        {
            lock (Gate)
            {
                using (var process = Process.GetCurrentProcess())
                {
                    var info = GC.GetGCMemoryInfo();
                    var sample = new
                    {
                        Phase = phase, Ms = clock.ElapsedMilliseconds,
                        Started = Volatile.Read(ref started), Completed = completed, Disposed = Volatile.Read(ref disposed),
                        Failed = failed, WorkerTaskCounts = counts, WorkerRunspaces = runspaces,
                        WorkingSet = process.WorkingSet64, PeakWorkingSet = process.PeakWorkingSet64,
                        PrivateBytes = process.PrivateMemorySize64, ThreadCount = process.Threads.Count,
                        ManagedEstimate = GC.GetTotalMemory(false), LastGcHeap = info.HeapSizeBytes,
                        LastGcFragmentation = info.FragmentedBytes, LastGcIndex = info.Index,
                        Allocated = GC.GetTotalAllocatedBytes(false),
                        Gen0 = GC.CollectionCount(0), Gen1 = GC.CollectionCount(1), Gen2 = GC.CollectionCount(2),
                        WeakSampleCount = Tasks.Count, WeakTasksAlive = Tasks.FindAll(x => x.IsAlive).Count,
                        WeakPayloadsAlive = Payloads.FindAll(x => x.IsAlive).Count
                    };
                    File.AppendAllText(Path.Combine(root, "samples.jsonl"), JsonSerializer.Serialize(sample) + Environment.NewLine);
                }

                if (diagnose && (phase == "planned" || phase == "batch-" + seen.Length / 2 || phase == "batch-" + seen.Length ||
                    phase == "runner-stopping" || phase == "post-gc"))
                {
                    string ready = Path.Combine(root, phase + ".ready");
                    File.WriteAllText(ready, Process.GetCurrentProcess().Id.ToString());
                    var wait = Stopwatch.StartNew();
                    while (!File.Exists(Path.Combine(root, phase + ".release")))
                    {
                        if (wait.Elapsed.TotalMinutes >= 3) throw new TimeoutException("Heap inspector did not release " + phase);
                        Thread.Sleep(100);
                    }
                }
            }
        }

        private sealed class Payload : IDisposable
        {
            // Retain the bounded array until the scope releases its last reference to the owner.
            private readonly byte[] buffer;
            private bool closed;
            public Payload(int bytes)
            {
                buffer = new byte[bytes];
                if (bytes != 0) buffer[bytes - 1] = 1;
            }
            public void Dispose()
            {
                if (closed) throw new InvalidOperationException("Scope disposed a task payload twice.");
                closed = true;
                Interlocked.Increment(ref disposed);
            }
        }
    }
}
