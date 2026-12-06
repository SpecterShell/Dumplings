// SPDX-License-Identifier: MIT
namespace Dumplings.NsisHeap;

public sealed class HeapAnchor
{
    public static HeapAnchor? Current;

    public object[] Targets = [];
    public object[] Active = [];
    public object[] Queued = [];
    public object[] Terminal = [];
    public object[] LastClone = [];
    public object[] QueueContainers = [];
    public object[] TerminalContainers = [];
    public object[] Shared = [];
    public object[] Entries = [];
    public object[] StringsBlock = [];
    public object[] Sections = [];
    public object[] FileSystem = [];
    public object[] FileHandles = [];
    public object[] Registry = [];
    public object[] Diagnostics = [];
}
