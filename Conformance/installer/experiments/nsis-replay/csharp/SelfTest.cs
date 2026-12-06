// SPDX-License-Identifier: MIT
using System.Globalization;

namespace NsisReplay;

internal static class SelfTest
{
    internal static void Run()
    {
        const string input =
            "W\t0\t10\t100\nW\t0\t2\t0\nF\t5\t0\nF\t3\t0\nD\t5\t10\nW\t5\t8\t9\n" +
            "W\t0\t10\t101\nF\t7\t5\nD\t5\t2\nW\t7\t10\t100\nM\t5\t7\t5\t3\n" +
            "N\t3\nW\t3\t2\t0\nM\t0\t3\t0\t3\nW\t0\t11\t12\nW\t0\t4\t5\n" +
            "N\t2\nM\t2\t0\t2\nN\t0\nW\t0\t18446744073709551615\t18446744073709551615\nW\t0\t10\t3\nW\t0\t02\t4\n" +
            "N\t20\nN\t9\nF\t8\t0\nD\t8\t10\nW\t8\t2\t3\nM\t20\t8\t0\n" +
            "N\t0\nW\t0\t10\t3\nW\t0\t02\t4\nEND";
        const string expected =
            "M\t5\nM\t0\t2=0\nM\t2\nM\t20\t18446744073709551615=18446744073709551615\n" +
            "S\t0\t2=4\t10=3\nS\t2\nS\t5\nS\t9\nS\t20\t18446744073709551615=18446744073709551615\n";

        Instruction[] trace = Trace.Read(input.Replace("\n", "\r\n", StringComparison.Ordinal));
        if (trace.Length != 31)
            throw new InvalidOperationException("Self-test event count differs.");
        foreach (bool shared in new[] { false, true })
        {
            _ = Replay.Run(trace, shared, null);
            using var output = new StringWriter(CultureInfo.InvariantCulture);
            _ = Replay.Run(trace, shared, output);
            if (output.ToString() != expected)
                throw new InvalidOperationException($"Self-test output differs (shared={shared}).");
        }

        foreach (string invalid in new[]
        {
            "\n", "Q\t0", "N\t0", "F\t5\t9", "W\t9\t1\t0", "D\t7\t8",
            "M\t1\t0\t0", "M\t0\t0\t3", "M\t0\t0",
            "F\t1\t0\nM\t0\t1\t0\nW\t1\t2\t3",
            "W\t0\t-1\t3", "W\t0\t1\t+3", "N\t18446744073709551616", "W\t0\t 1\t3",
            "W\t0\t1\t3\t", "END\nN\t2", "\uFEFFN\t2", "N\t2\r",
        })
        {
            try
            {
                _ = Trace.Read(invalid);
            }
            catch (FormatException)
            {
                continue;
            }
            throw new InvalidOperationException("Self-test unexpectedly accepted a malformed trace.");
        }
    }
}
