// SPDX-License-Identifier: MIT
using System.Globalization;
using System.Text.Json;

namespace Dumplings.ManifestSdk;

// Compare JSON decimal values without rounding 64-bit integers or tiny fractions through double.
internal readonly record struct SchemaNumber(int Sign, int Magnitude, string Digits) : IComparable<SchemaNumber>
{
    public bool IsInteger => Sign == 0 || Magnitude >= Digits.Length;

    public static bool TryRead(JsonElement element, out SchemaNumber result)
    {
        result = default;
        if (element.ValueKind != JsonValueKind.Number)
            return false;
        string text = element.GetRawText();
        if (text.Length > 512)
            return false;

        ReadOnlySpan<char> token = text.AsSpan();
        bool negative = token[0] == '-';
        if (negative)
            token = token[1..];
        int exponent = 0;
        int marker = token.IndexOfAny('e', 'E');
        if (marker >= 0)
        {
            if (!int.TryParse(token[(marker + 1)..], NumberStyles.AllowLeadingSign, CultureInfo.InvariantCulture, out exponent) ||
                exponent is < -1_000_000 or > 1_000_000)
                return false;
            token = token[..marker];
        }
        int dot = token.IndexOf('.');
        string digits = dot < 0 ? token.ToString() : string.Concat(token[..dot], token[(dot + 1)..]);
        int beforePoint = dot < 0 ? digits.Length : dot;
        int leading = digits.Length - digits.AsSpan().TrimStart('0').Length;
        result = leading == digits.Length ? new(0, 0, "") :
            new(negative ? -1 : 1, beforePoint - leading + exponent, digits[leading..].TrimEnd('0'));
        return true;
    }

    public int CompareTo(SchemaNumber other)
    {
        int sign = Sign.CompareTo(other.Sign);
        if (sign != 0 || Sign == 0)
            return sign;
        int magnitude = Magnitude.CompareTo(other.Magnitude);
        if (magnitude != 0)
            return Sign * magnitude;
        for (int i = 0; i < Math.Max(Digits.Length, other.Digits.Length); i++)
        {
            char left = i < Digits.Length ? Digits[i] : '0';
            char right = i < other.Digits.Length ? other.Digits[i] : '0';
            if (left != right)
                return Sign * left.CompareTo(right);
        }
        return 0;
    }
}
