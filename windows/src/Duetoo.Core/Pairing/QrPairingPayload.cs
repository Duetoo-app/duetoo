using System.Globalization;

namespace Duetoo.Core.Pairing;

public sealed record QrPairingPayload(
    int Version,
    string Address,
    int Port,
    string HostIdHex,
    string FingerprintHex,
    string QidHex,
    byte[] Token,
    int TtlSeconds)
{
    public string ToUriString()
    {
        var host = Address.Contains(':', StringComparison.Ordinal) && !Address.StartsWith('[')
            ? $"[{Address}]"
            : Address;
        var tokenB64Url = Convert.ToBase64String(Token)
            .TrimEnd('=')
            .Replace('+', '-')
            .Replace('/', '_');
        return string.Create(
            CultureInfo.InvariantCulture,
            $"duetoo://pair?v={Version}&a={host}&p={Port}&id={HostIdHex}&fp={FingerprintHex}&qid={QidHex}&t={tokenB64Url}&e={TtlSeconds}");
    }

    public static QrPairingPayload? Parse(string uriString)
    {
        if (!Uri.TryCreate(uriString, UriKind.Absolute, out var uri))
        {
            return null;
        }

        if (!string.Equals(uri.Scheme, "duetoo", StringComparison.OrdinalIgnoreCase) ||
            !string.Equals(uri.Host, "pair", StringComparison.OrdinalIgnoreCase))
        {
            return null;
        }

        var query = ParseQuery(uri.Query);
        if (!query.TryGetValue("v", out var vStr) || !int.TryParse(vStr, NumberStyles.None, CultureInfo.InvariantCulture, out var version) || version != 2)
        {
            return null;
        }

        if (!query.TryGetValue("a", out var address) || string.IsNullOrWhiteSpace(address) ||
            !query.TryGetValue("p", out var pStr) || !int.TryParse(pStr, NumberStyles.None, CultureInfo.InvariantCulture, out var port) || port is < 1 or > 65535 ||
            !query.TryGetValue("id", out var hostId) || string.IsNullOrWhiteSpace(hostId) ||
            !query.TryGetValue("fp", out var fp) || string.IsNullOrWhiteSpace(fp) ||
            !query.TryGetValue("qid", out var qid) || string.IsNullOrWhiteSpace(qid) ||
            !query.TryGetValue("t", out var tokenB64Url) || string.IsNullOrWhiteSpace(tokenB64Url) ||
            !query.TryGetValue("e", out var eStr) || !int.TryParse(eStr, NumberStyles.None, CultureInfo.InvariantCulture, out var ttlSec))
        {
            return null;
        }

        var token = DecodeBase64Url(tokenB64Url);
        if (token is null)
        {
            return null;
        }

        return new QrPairingPayload(version, address, port, hostId, fp, qid, token, ttlSec);
    }

    private static Dictionary<string, string> ParseQuery(string query)
    {
        var result = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        var trimmed = query.TrimStart('?');
        foreach (var part in trimmed.Split('&', StringSplitOptions.RemoveEmptyEntries))
        {
            var idx = part.IndexOf('=', StringComparison.Ordinal);
            if (idx <= 0)
            {
                continue;
            }

            var key = Uri.UnescapeDataString(part[..idx]);
            var val = Uri.UnescapeDataString(part[(idx + 1)..]);
            result[key] = val;
        }

        return result;
    }

    private static byte[]? DecodeBase64Url(string value)
    {
        var s = value.Replace('-', '+').Replace('_', '/');
        var mod = s.Length % 4;
        if (mod == 2)
        {
            s += "==";
        }
        else if (mod == 3)
        {
            s += "=";
        }
        else if (mod == 1)
        {
            return null;
        }

        try
        {
            return Convert.FromBase64String(s);
        }
        catch (FormatException)
        {
            return null;
        }
    }
}
