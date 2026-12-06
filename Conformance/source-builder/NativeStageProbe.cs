// SPDX-License-Identifier: MIT

using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

// Conformance-only adapter. The DLL is supplied explicitly and writes only a scratch index.
internal static class NativeStageProbe
{
    private const string Library = "WinGetUtil.dll";

    public static void Build(string libraryPath, string stagedSource, string destination)
    {
        if (!OperatingSystem.IsWindows())
            throw new PlatformNotSupportedException("The WinGetUtil probe requires Windows.");

        var source = Path.GetFullPath(stagedSource);
        var output = Path.GetFullPath(destination);
        if (Path.Exists(output) || !Path.GetRelativePath(source, output).StartsWith(".." + Path.DirectorySeparatorChar, StringComparison.Ordinal))
            throw new IOException("The probe requires a new output directory outside the input stage.");

        var manifests = Path.Combine(source, "manifests");
        var paths = Directory.GetFiles(manifests, "*.yaml", SearchOption.AllDirectories);
        if (paths.Length == 0)
            throw new InvalidDataException("The Rust stage contains no manifests.");
        Array.Sort(paths, StringComparer.Ordinal);

        var module = NativeLibrary.Load(Path.GetFullPath(libraryPath));
        try
        {
            NativeLibrary.SetDllImportResolver(typeof(NativeStageProbe).Assembly, (name, _, _) => name == Library ? module : 0);
            Directory.CreateDirectory(output);
            var created = Create(Path.Combine(output, "index.db"), 2, 0, out var index);
            using (index)
            {
                Check(created, "create v2 index");
                foreach (var path in paths)
                {
                    var relative = Path.GetRelativePath(source, path).Replace(Path.DirectorySeparatorChar, '/');
                    Check(AddManifest(index, path, relative), $"add {relative}");
                }

                // WinGetUtil calls this operation packaging preparation. It writes only the
                // index tables and sidecars here; it does not package or publish a source.
                Check(PrepareForPackaging(index), "prepare local v2 tables");
                Check(CheckConsistency(index, out var consistent), "check native index consistency");
                if (!consistent)
                    throw new InvalidDataException("WinGetUtil rejected its scratch index.");
            }
        }
        finally
        {
            NativeLibrary.Free(module);
        }
    }

    private static void Check(int result, string operation)
    {
        if (result < 0)
            throw new InvalidOperationException($"WinGetUtil could not {operation} (HRESULT 0x{result:X8}).", Marshal.GetExceptionForHR(result));
    }

    private sealed class IndexHandle : SafeHandleZeroOrMinusOneIsInvalid
    {
        public IndexHandle() : base(ownsHandle: true) { }
        protected override bool ReleaseHandle() => NativeStageProbe.Close(handle) >= 0;
    }

    [DllImport(Library, EntryPoint = "WinGetSQLiteIndexCreate", ExactSpelling = true, CharSet = CharSet.Unicode)]
    private static extern int Create(string filePath, uint majorVersion, uint minorVersion, out IndexHandle index);

    [DllImport(Library, EntryPoint = "WinGetSQLiteIndexAddManifest", ExactSpelling = true, CharSet = CharSet.Unicode)]
    private static extern int AddManifest(IndexHandle index, string manifestPath, string relativePath);

    [DllImport(Library, EntryPoint = "WinGetSQLiteIndexPrepareForPackaging", ExactSpelling = true)]
    private static extern int PrepareForPackaging(IndexHandle index);

    [DllImport(Library, EntryPoint = "WinGetSQLiteIndexCheckConsistency", ExactSpelling = true)]
    private static extern int CheckConsistency(IndexHandle index, [MarshalAs(UnmanagedType.Bool)] out bool succeeded);

    [DllImport(Library, EntryPoint = "WinGetSQLiteIndexClose", ExactSpelling = true)]
    private static extern int Close(nint index);
}
