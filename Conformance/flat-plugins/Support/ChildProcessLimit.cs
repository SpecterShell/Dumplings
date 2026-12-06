// SPDX-License-Identifier: MIT
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;

namespace Dumplings.Conformance
{
    public static class ChildProcessLimit
    {
        [StructLayout(LayoutKind.Sequential)]
        private struct BasicLimits
        {
            public long PerProcessUserTimeLimit, PerJobUserTimeLimit;
            public uint LimitFlags;
            public UIntPtr MinimumWorkingSetSize, MaximumWorkingSetSize;
            public uint ActiveProcessLimit;
            public UIntPtr Affinity;
            public uint PriorityClass, SchedulingClass;
        }

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern IntPtr CreateJobObjectW(IntPtr attributes, IntPtr name);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool SetInformationJobObject(IntPtr job, int infoClass, ref BasicLimits info, uint size);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);
        [DllImport("kernel32.dll")]
        private static extern IntPtr GetCurrentProcess();
        [DllImport("kernel32.dll")]
        private static extern bool CloseHandle(IntPtr handle);

        public static void BlockInCurrentProcess()
        {
            IntPtr job = CreateJobObjectW(IntPtr.Zero, IntPtr.Zero);
            if (job == IntPtr.Zero) throw new Win32Exception();
            try
            {
                // JobObjectBasicLimitInformation; JOB_OBJECT_LIMIT_ACTIVE_PROCESS.
                var limits = new BasicLimits { LimitFlags = 0x8, ActiveProcessLimit = 1 };
                if (!SetInformationJobObject(job, 2, ref limits, (uint)Marshal.SizeOf<BasicLimits>()))
                    throw new Win32Exception();
                if (!AssignProcessToJobObject(job, GetCurrentProcess()))
                    throw new Win32Exception();
            }
            finally { CloseHandle(job); }
        }
    }
}
