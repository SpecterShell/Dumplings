// SPDX-License-Identifier: MIT
using System;
using System.Collections.Generic;
using System.IO;

namespace Dumplings.Experiments
{
    // Record the logical reads made by ZipArchive, not OS read-ahead.
    public sealed class ReadTrace : Stream
    {
        private readonly Stream source;
        public const int PageSize = 65536;
        public readonly SortedSet<long> Pages = new SortedSet<long>();

        public ReadTrace(Stream source) => this.source = source;
        private int Record(long start, int count)
        {
            if (count > 0)
                for (long page = start / PageSize; page <= (start + count - 1) / PageSize; ++page)
                    Pages.Add(page);
            return count;
        }
        public override int Read(byte[] data, int offset, int count)
        {
            long start = Position;
            return Record(start, source.Read(data, offset, count));
        }
        public override int Read(Span<byte> data)
        {
            long start = Position;
            return Record(start, source.Read(data));
        }
        public override long Seek(long offset, SeekOrigin origin) => source.Seek(offset, origin);
        public override long Position { get => source.Position; set => source.Position = value; }
        public override long Length => source.Length;
        public override bool CanRead => true;
        public override bool CanSeek => true;
        public override bool CanWrite => false;
        public override void SetLength(long length) => throw new NotSupportedException();
        public override void Write(byte[] data, int offset, int count) => throw new NotSupportedException();
        public override void Flush() { }
    }
}
