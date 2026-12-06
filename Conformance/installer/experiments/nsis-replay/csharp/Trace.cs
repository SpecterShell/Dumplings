// SPDX-License-Identifier: MIT
using System.Globalization;

namespace NsisReplay;

internal readonly record struct Instruction(
    char Op, ulong State, ulong KeyOrParent = 0, ulong Value = 0, ulong[]? Sources = null);

internal static class Trace
{
    internal static Instruction[] Read(string text)
    {
        List<Instruction> events = [];
        HashSet<ulong> live = [0];
        int lineNumber = 0;
        bool ended = false;
        ReadOnlySpan<char> remaining = text;
        while (!remaining.IsEmpty)
        {
            int newline = remaining.IndexOf('\n');
            ReadOnlySpan<char> line = newline < 0 ? remaining : remaining[..newline];
            remaining = newline < 0 ? default : remaining[(newline + 1)..];
            if (newline >= 0 && !line.IsEmpty && line[^1] == '\r')
                line = line[..^1];
            lineNumber++;
            if (ended)
                throw Invalid(lineNumber, "Unexpected data after END.");
            if (line.SequenceEqual("END"))
            {
                ended = true;
                continue;
            }

            string[] f = line.ToString().Split('\t');
            if (f[0].Length != 1 || !(f[0][0] switch
                {
                    'N' => f.Length == 2,
                    'F' or 'D' => f.Length == 3,
                    'W' => f.Length == 4,
                    'M' => f.Length >= 4,
                    _ => false,
                }))
                throw Invalid(lineNumber, "Unknown operation or wrong number of fields.");

            ulong state = Number(f[1], lineNumber);
            switch (f[0][0])
            {
                case 'N':
                    AddState(live, state, lineNumber);
                    events.Add(new('N', state));
                    break;
                case 'F':
                    ulong parent = Number(f[2], lineNumber);
                    RequireState(live, parent, lineNumber);
                    AddState(live, state, lineNumber);
                    events.Add(new('F', state, parent));
                    break;
                case 'W':
                    RequireState(live, state, lineNumber);
                    events.Add(new('W', state, Number(f[2], lineNumber), Number(f[3], lineNumber)));
                    break;
                case 'D':
                    RequireState(live, state, lineNumber);
                    events.Add(new('D', state, Number(f[2], lineNumber)));
                    break;
                case 'M':
                    RequireState(live, state, lineNumber);
                    ulong[] sources = new ulong[f.Length - 2];
                    for (int i = 0; i < sources.Length; i++)
                    {
                        sources[i] = Number(f[i + 2], lineNumber);
                        RequireState(live, sources[i], lineNumber);
                    }
                    foreach (ulong source in sources)
                        if (source != state)
                            live.Remove(source);
                    events.Add(new('M', state, Sources: sources));
                    break;
            }
        }

        return events.ToArray();
    }

    internal static bool TryNumber(string text, out ulong value)
    {
        value = 0;
        foreach (char c in text)
            if (c is < '0' or > '9')
                return false;
        return ulong.TryParse(text, NumberStyles.None, CultureInfo.InvariantCulture, out value);
    }

    private static ulong Number(string token, int line) => TryNumber(token, out ulong value)
        ? value
        : throw Invalid(line, "Expected an unsigned 64-bit decimal integer.");

    private static void AddState(HashSet<ulong> states, ulong id, int line)
    {
        if (!states.Add(id))
            throw Invalid(line, $"State {id} already exists.");
    }

    private static void RequireState(HashSet<ulong> states, ulong id, int line)
    {
        if (!states.Contains(id))
            throw Invalid(line, $"Unknown state {id}.");
    }

    private static FormatException Invalid(int line, string reason) => new($"Line {line}: {reason}");
}
