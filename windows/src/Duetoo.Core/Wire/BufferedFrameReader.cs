using System.Buffers.Binary;

namespace Duetoo.Core.Wire;

/// <summary>
/// Single buffered reader over a byte stream so bytes coalesced after <c>HELLO</c>
/// (such as <c>IDENT</c> flushed in the same TCP write) are never dropped (Wizzo B1).
/// </summary>
public sealed class BufferedFrameReader
{
    private readonly Stream _stream;
    private readonly List<byte> _buffer = new(1024);
    private readonly byte[] _scratch = new byte[1024];

    public BufferedFrameReader(Stream stream)
    {
        _stream = stream ?? throw new ArgumentNullException(nameof(stream));
    }

    public int BufferedCount => _buffer.Count;

    public async Task<HelloMessage?> ReadHelloAsync(CancellationToken ct)
    {
        while (_buffer.Count < 540)
        {
            var span = _buffer.ToArray();
            var decoded = HandshakeWire.DecodeHello(span);
            if (decoded.Status == HelloDecodeStatus.Ready)
            {
                _buffer.RemoveRange(0, decoded.Consumed);
                return decoded.Message;
            }

            if (decoded.Status == HelloDecodeStatus.Rejected)
            {
                return null;
            }

            if (!await FillAsync(ct).ConfigureAwait(false))
            {
                return null;
            }
        }

        return null;
    }

    public async Task<DautFrame?> ReadDautFrameAsync(CancellationToken ct)
    {
        while (true)
        {
            if (_buffer.Count >= 4)
            {
                var header = _buffer.Take(4).ToArray();
                if (BinaryPrimitives.ReadUInt32BigEndian(header) != AuthFrameWire.Magic)
                {
                    return null;
                }
            }

            if (_buffer.Count >= 7)
            {
                var h = _buffer.Take(7).ToArray();
                var len = BinaryPrimitives.ReadUInt16BigEndian(h.AsSpan(5, 2));
                if (len > AuthFrameWire.MaxPayload)
                {
                    return null;
                }

                var total = 7 + len;
                if (_buffer.Count >= total)
                {
                    var full = _buffer.Take(total).ToArray();
                    _buffer.RemoveRange(0, total);
                    var decoded = AuthFrameWire.Decode(full);
                    return decoded.Status == DautDecodeStatus.Ready ? decoded.Frame : null;
                }
            }

            if (!await FillAsync(ct).ConfigureAwait(false))
            {
                return null;
            }
        }
    }

    private async Task<bool> FillAsync(CancellationToken ct)
    {
        var n = await _stream.ReadAsync(_scratch, ct).ConfigureAwait(false);
        if (n <= 0)
        {
            return false;
        }

        for (var i = 0; i < n; i++)
        {
            _buffer.Add(_scratch[i]);
        }

        return true;
    }
}
