// SPDX-License-Identifier: MIT
using System.Diagnostics;
using System.Globalization;
using System.Text;

namespace NsisReplay;

internal static class Program
{
    private static readonly UTF8Encoding Utf8 = new(false, true);

    private static int Main(string[] args)
    {
        try
        {
            if (args is ["--self-test"])
            {
                SelfTest.Run();
                Console.WriteLine("NSIS replay self-test passed.");
                return 0;
            }

            if (args is not [string tracePath, "eager" or "shared", string count, string outputPath] ||
                !Trace.TryNumber(count, out ulong runs) || runs == 0)
            {
                Console.Error.WriteLine("Usage: NsisReplay <tracePath> <eager|shared> <positive repeatCount> <outputPath>");
                return 2;
            }

            tracePath = Path.GetFullPath(tracePath);
            outputPath = Path.GetFullPath(outputPath);
            var pathComparison = OperatingSystem.IsWindows() ? StringComparison.OrdinalIgnoreCase : StringComparison.Ordinal;
            if (string.Equals(tracePath, outputPath, pathComparison))
                throw new ArgumentException("The trace and output paths must be distinct.");

            Instruction[] trace;
            using (var input = new StreamReader(tracePath, Utf8, detectEncodingFromByteOrderMarks: false))
                trace = Trace.Read(input.ReadToEnd());

            bool shared = args[1] == "shared";
            long ticks = 0;
            for (ulong run = 1; run < runs; run++)
                ticks += Replay.Run(trace, shared, null);

            using (var output = new StreamWriter(outputPath, append: false, Utf8) { NewLine = "\n" })
                ticks += Replay.Run(trace, shared, output);

            double kernelMs = ticks * 1000d / Stopwatch.Frequency;
            Console.WriteLine(string.Create(CultureInfo.InvariantCulture,
                $"{{\"Runs\":{runs},\"Events\":{trace.Length},\"KernelMs\":{kernelMs:F6}}}"));
            Console.Out.Flush();
            if (Environment.GetEnvironmentVariable("DUMPLINGS_BENCH_WAIT") == "1")
                _ = Console.ReadLine();
            return 0;
        }
        catch (Exception ex) when (ex is FormatException or ArgumentException or IOException or
            UnauthorizedAccessException or NotSupportedException)
        {
            Console.Error.WriteLine(ex.Message);
            return 2;
        }
    }
}
