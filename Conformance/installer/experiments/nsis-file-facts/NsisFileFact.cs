// SPDX-License-Identifier: GPL-3.0-or-later
namespace Dumplings.InstallerParsers.NSIS
{
    // Matches the PowerShell virtual file record's property surface. Values
    // here are immutable and the existing branch copier can share the instance.
    public sealed class NsisFileFact
    {
        public string Path { get; }
        public bool Exists { get; }
        public bool IsDirectory { get; }
        public object Content => null;
        public string FileVersion { get; }
        public string ProductVersion { get; }
        public uint LastWriteTimeHigh { get; }
        public uint LastWriteTimeLow { get; }

        public NsisFileFact(string path, bool exists, bool isDirectory, string fileVersion,
            string productVersion, uint lastWriteTimeHigh, uint lastWriteTimeLow)
        {
            Path = path;
            Exists = exists;
            IsDirectory = isDirectory;
            FileVersion = fileVersion;
            ProductVersion = productVersion;
            LastWriteTimeHigh = lastWriteTimeHigh;
            LastWriteTimeLow = lastWriteTimeLow;
        }
    }
}
