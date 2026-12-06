// SPDX-License-Identifier: GPL-3.0-or-later
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

namespace NsisIntegration
{
    public static class RegistryProjection
    {
        [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
        private delegate int SelectNative([In] int[] rows, int count, [Out] int[] output);
        private static SelectNative native;

        public static void LoadRust(string path)
        {
            // The experiment child owns this library for its lifetime.
            var library = NativeLibrary.Load(path);
            native = Marshal.GetDelegateForFunctionPointer<SelectNative>(NativeLibrary.GetExport(library, "select_registry_writes"));
        }

        public static int[] Pack(string[] rootless, string[] full, bool[] unresolved)
        {
            int count = rootless.Length;
            if (full.Length != count || unresolved.Length != count) throw new ArgumentException("Mismatched columns.");
            var rootlessIds = new Dictionary<string, int>(count, StringComparer.OrdinalIgnoreCase);
            var fullIds = new Dictionary<string, int>(count, StringComparer.OrdinalIgnoreCase);
            var rows = new int[checked(count * 3)];
            for (int i = 0; i < count; i++)
            {
                rows[3 * i] = Intern(rootlessIds, rootless[i]);
                rows[3 * i + 1] = Intern(fullIds, full[i]);
                rows[3 * i + 2] = unresolved[i] ? 1 : 0;
            }
            return rows;
        }

        private static int Intern(Dictionary<string, int> ids, string value)
        {
            if (ids.TryGetValue(value, out int id)) return id;
            id = ids.Count;
            ids.Add(value, id);
            return id;
        }

        public static int[] Managed(int[] rows)
        {
            int count = rows.Length / 3;
            var concrete = new bool[count];
            var seen = new bool[count];
            var output = new int[count];
            for (int i = 0; i < count; i++)
                if (rows[3 * i + 2] == 0) concrete[rows[3 * i]] = true;

            int length = 0;
            for (int i = 0; i < count; i++)
            {
                int row = 3 * i;
                int id = rows[row + 1];
                if ((rows[row + 2] != 0 && concrete[rows[row]]) || seen[id]) continue;
                seen[id] = true;
                output[length++] = i;
            }
            Array.Resize(ref output, length);
            return output;
        }

        public static int[] Rust(int[] rows)
        {
            int count = rows.Length / 3;
            if (count == 0) return Array.Empty<int>();
            var output = new int[count];
            int length = native(rows, count, output);
            if (length < 0 || length > count) throw new InvalidOperationException("Invalid Rust result length.");
            Array.Resize(ref output, length);
            return output;
        }
    }
}
