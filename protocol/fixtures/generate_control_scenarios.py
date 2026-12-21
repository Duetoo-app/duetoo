#!/usr/bin/env python3
"""Generate protocol/fixtures/control-scenarios-v1.json (Spec 029 channel scenarios).

Each scenario drives one ControlChannel with scripted steps and lists the exact
actions it must emit. Swift and Kotlin interpret the same file, so both ports
are pinned to one behavior. Usage:
    python3 protocol/fixtures/generate_control_scenarios.py > protocol/fixtures/control-scenarios-v1.json
"""
import json
import struct

CORE, FILE, CLIP, CAST = 1, 0x10, 0x11, 0x30
MUST, FLOW, END = 4, 2, 1
SEND, RECV, BOTH = 1, 2, 3


def u32(n):
    return struct.pack(">I", n)


def entry(cap, rev=1, roles=BOTH, params=b""):
    return struct.pack(">HBBB", cap, rev, roles, len(params)) + params


def core_entry(conn=262144, stream=131072, max_open=8):
    return entry(CORE, 1, BOTH, u32(conn) + u32(stream) + bytes([max_open]))


def caps_body(entries):
    return (bytes([len(entries)]) + b"".join(entries)).hex()


def msg(cap, typ, stream=0, flags=0, hex_="", length=None):
    out = {"cap": cap, "type": typ, "stream": stream, "flags": flags}
    if length is not None:
        out["len"] = length
    else:
        out["hex"] = hex_
    return out


def caps_msg(entries=None, **core_kwargs):
    if entries is None:
        entries = [core_entry(**core_kwargs), entry(FILE), entry(CLIP)]
    return msg(CORE, 1, 0, MUST, caps_body(entries))


def host_peer_caps(**kw):
    return caps_msg([core_entry(**kw), entry(FILE), entry(CLIP), entry(CAST, 1, RECV)])


def device_peer_caps(**kw):
    return caps_msg([core_entry(**kw), entry(FILE), entry(CLIP), entry(CAST, 1, SEND)])


def ping(token):
    return msg(CORE, 2, 0, MUST, u32(token).hex())


def pong(token):
    return msg(CORE, 3, 0, MUST, u32(token).hex())


def credit(stream, n):
    return msg(CORE, 5, stream, MUST, u32(n).hex())


def reset(stream, code):
    return msg(CORE, 6, stream, MUST, struct.pack(">H", code).hex())


def close(stream):
    return msg(CORE, 7, stream, MUST)


def error(code, ref_cap, ref_type, stream=0, detail=b""):
    body = struct.pack(">HHHB", code, ref_cap, ref_type, len(detail)) + detail
    return msg(CORE, 4, stream, MUST, body.hex())


def step(op, at, expect=None, **kw):
    out = {"op": op, "at": at}
    out.update(kw)
    if expect is not None:
        out["expect"] = expect
    return out


def recv(at, message, expect=None, **kw):
    return step("recv", at, expect if expect is not None else [], msg=message, **kw)


def scenario(name, side, steps, **kw):
    out = {"name": name, "side": side}
    out.update(kw)
    out["steps"] = steps
    return out


HOST_READY = [
    step("start", 0, ["send caps"]),
    recv(10, device_peer_caps(), ["negotiated 16,17,48", "state ready"]),
]
DEVICE_READY = [
    step("start", 0, []),
    recv(10, host_peer_caps(), ["send caps", "negotiated 16,17,48", "state ready"]),
]
ALL = []


def add(*args, **kwargs):
    ALL.append(scenario(*args, **kwargs))


add("host-handshake", "host", HOST_READY)
add("device-handshake", "device", DEVICE_READY)
add("device-never-times-out", "device", [
    step("start", 0, []),
    step("tick", 60000, []),
])
add("host-caps-timeout", "host", [
    step("start", 0, ["send caps"]),
    step("tick", 4999, []),
    step("tick", 5000, ["state failed(capsTimeout)"]),
    step("tick", 9000, []),
    step("send", 9001, ["unavailable:failed"], msg=msg(FILE, 1)),
    recv(9002, device_peer_caps(), []),
])
add("core-missing", "host", [
    step("start", 0, ["send caps"]),
    recv(10, caps_msg([entry(FILE)]), ["state failed(coreMissing)"]),
])
add("core-params-bad", "host", [
    step("start", 0, ["send caps"]),
    recv(10, caps_msg([entry(CORE, 1, BOTH, b"\x00\x01\x02")]), ["state failed(coreParams)"]),
])
add("caps-malformed-then-valid", "host", [
    step("start", 0, ["send caps"]),
    recv(10, msg(CORE, 1, 0, MUST, "00"), ["send error 0x0003 s=0 ref=1/1"], violations=1),
    recv(20, device_peer_caps(), ["negotiated 16,17,48", "state ready"], violations=1),
])
add("caps-second-time", "host", HOST_READY + [
    recv(20, device_peer_caps(), ["send error 0x0003 s=0 ref=1/1"], violations=1),
])
add("ping-pong", "host", HOST_READY + [
    recv(20, ping(42), ["send pong 42"]),
    recv(21, pong(7), ["pong 7"]),
    step("ping", 22, ["send ping 9"], token=9),
    recv(23, msg(CORE, 9, 0, MUST), ["send error 0x0002 s=0 ref=1/9"]),
])
add("message-before-ready", "host", [
    step("start", 0, ["send caps"]),
    recv(10, ping(1), ["send error 0x0003 s=0 ref=1/2"], violations=1),
])
add("unsupported-header-version", "host", HOST_READY + [
    step("recvRaw", 20, ["send error 0x0009 s=0 ref=0/0"], hex="020000010002000000000000002a", violations=1),
    step("recvRaw", 21, [], hex="020000010002000000000000002a", violations=2),
])
add("malformed-short-plaintext", "host", HOST_READY + [
    step("recvRaw", 20, ["send error 0x0003 s=0 ref=0/0"], hex="0100", violations=1),
])
add("unknown-capability", "host", HOST_READY + [
    recv(20, msg(200, 1)),
    recv(21, msg(200, 1, 0, MUST), ["send error 0x0001 s=0 ref=200/1"]),
    recv(22, msg(200, 1, 1), ["send error 0x0001 s=1 ref=200/1"]),
    recv(23, msg(FILE, 1, 1, 0, "01"), []),
    recv(24, msg(0x20, 1, 0, MUST), ["send error 0x0001 s=0 ref=32/1"]),
])
add("deliver-stream-zero", "host", HOST_READY + [
    recv(20, msg(FILE, 5, 0, 0, "01020304"), ["deliver cap=16 type=5 s=0 f=0 len=4"]),
    recv(21, msg(FILE, 5, 0, END, "01"), ["deliver cap=16 type=5 s=0 f=1 len=1"]),
    recv(22, close(0), []),
])
add("role-denied-open", "device", DEVICE_READY + [
    recv(20, msg(CAST, 1, 0), ["send error 0x0004 s=0 ref=48/1"]),
    recv(21, msg(CAST, 1, 2), ["send error 0x0004 s=2 ref=48/1"]),
    step("alloc", 22, ["id 1"]),
    step("send", 23, ["queued", "send msg cap=48 type=1 s=1 f=0 len=2"], msg=msg(CAST, 1, 1, 0, "0102")),
    recv(24, msg(CAST, 2, 1, 0, "03"), ["deliver cap=48 type=2 s=1 f=0 len=1"]),
])
add("policy-denied-counts-after-three", "host", HOST_READY + [
    step("policy", 15, [], deny=[16]),
    recv(1000, msg(FILE, 1), ["send error 0x0004 s=0 ref=16/1"], violations=0),
    recv(2000, msg(FILE, 1), ["send error 0x0004 s=0 ref=16/1"], violations=0),
    recv(3000, msg(FILE, 1), ["send error 0x0004 s=0 ref=16/1"], violations=0),
    recv(4000, msg(FILE, 1), ["send error 0x0004 s=0 ref=16/1"], violations=1),
    recv(70000, msg(FILE, 1), ["send error 0x0004 s=0 ref=16/1"], violations=0),
    step("policy", 70001, [], deny=[]),
    recv(70002, msg(FILE, 1), ["deliver cap=16 type=1 s=0 f=0 len=0"]),
])
add("inbound-stream-lifecycle", "host", HOST_READY + [
    recv(20, msg(FILE, 1, 1, 0, "6f"), ["deliver cap=16 type=1 s=1 f=0 len=1"]),
    recv(30, msg(FILE, 2, 1, END, "00"), ["deliver cap=16 type=2 s=1 f=1 len=1"]),
    step("tick", 5029, []),
    step("tick", 5030, ["send close s=1"]),
    step("tick", 9000, []),
    recv(9001, msg(FILE, 3, 1, 0, "00"), []),
])
add("message-after-peer-half-close", "host", HOST_READY + [
    recv(20, msg(FILE, 1, 1, END, "6f"), ["deliver cap=16 type=1 s=1 f=1 len=1"]),
    recv(21, msg(FILE, 3, 1, 0, "00"), ["send error 0x000e s=1 ref=16/3", "reset s=1 0x000e local"], violations=1),
])
add("stream-close-core-message", "host", HOST_READY + [
    recv(20, msg(FILE, 1, 1, 0, "6f"), ["deliver cap=16 type=1 s=1 f=0 len=1"]),
    recv(21, close(1), []),
    step("closeStream", 22, ["send close s=1"], stream=1),
    step("closeStream", 23, [], stream=1),
    recv(24, msg(FILE, 3, 1, 0, "00"), []),
])
open_eight = [
    recv(20 + i, msg(FILE, 1, 2 * i + 1, 0, "00"), ["deliver cap=16 type=1 s=%d f=0 len=1" % (2 * i + 1)])
    for i in range(8)
]
add("inbound-stream-limit", "host", HOST_READY + open_eight + [
    recv(40, msg(FILE, 1, 17, 0, "00"), ["send error 0x0006 s=17 ref=16/1"], violations=1),
    recv(41, close(1), []),
    step("closeStream", 42, ["send close s=1"], stream=1),
    recv(43, msg(FILE, 1, 19, 0, "00"), ["deliver cap=16 type=1 s=19 f=0 len=1"]),
])
add("stream-id-rules", "host", HOST_READY + [
    recv(20, msg(FILE, 1, 5, 0, "00"), ["deliver cap=16 type=1 s=5 f=0 len=1"]),
    recv(21, msg(FILE, 1, 3, 0, "00"), []),
    recv(22, msg(FILE, 1, 4, 0, "00"), ["send error 0x0003 s=0 ref=16/1"], violations=1),
])
add("flow-control-stream-window", "host", HOST_READY + [
    recv(20, msg(FILE, 1, 1, FLOW, length=60000), ["deliver cap=16 type=1 s=1 f=2 len=60000"]),
    recv(21, msg(FILE, 1, 1, FLOW, length=60000), ["deliver cap=16 type=1 s=1 f=2 len=60000"]),
    recv(22, msg(FILE, 1, 1, FLOW, length=60000),
         ["send error 0x0005 s=1 ref=16/1", "reset s=1 0x0005 local", "send credit s=0 120000"], violations=1),
])
add("flow-control-connection-window", "host", HOST_READY + [
    recv(20, msg(FILE, 1, 1, FLOW, length=60000), ["deliver cap=16 type=1 s=1 f=2 len=60000"]),
    recv(21, msg(FILE, 1, 1, FLOW, length=60000), ["deliver cap=16 type=1 s=1 f=2 len=60000"]),
    recv(22, msg(FILE, 1, 3, FLOW, length=60000), ["deliver cap=16 type=1 s=3 f=2 len=60000"]),
    recv(23, msg(FILE, 1, 3, FLOW, length=60000), ["deliver cap=16 type=1 s=3 f=2 len=60000"]),
    recv(24, msg(FILE, 1, 5, FLOW, length=60000),
         ["send error 0x0005 s=5 ref=16/1"], violations=1),
])
add("consumed-returns-credit", "host", HOST_READY + [
    recv(20, msg(FILE, 1, 1, FLOW, length=60000), ["deliver cap=16 type=1 s=1 f=2 len=60000"]),
    step("consumed", 21, ["send credit s=1 40000", "send credit s=0 40000"], stream=1, bytes=40000),
    recv(22, msg(FILE, 1, 1, FLOW, length=60000), ["deliver cap=16 type=1 s=1 f=2 len=60000"]),
    step("consumed", 23, ["send credit s=1 80000", "send credit s=0 80000"], stream=1, bytes=130000),
    step("consumed", 24, [], stream=1, bytes=10),
    step("consumed", 25, [], stream=77, bytes=10),
])
add("late-frames-after-reset", "host", HOST_READY + [
    recv(20, msg(FILE, 1, 1, 0, "00"), ["deliver cap=16 type=1 s=1 f=0 len=1"]),
    recv(21, reset(1, 0x000A), ["reset s=1 0x000a remote"]),
    recv(22, msg(FILE, 2, 1, FLOW, length=5000), ["send credit s=0 5000"], violations=0),
    recv(23, credit(1, 100), [], violations=0),
    recv(24, reset(1, 0x000A), [], violations=0),
])
add("grow-window", "host", HOST_READY + [
    recv(20, msg(FILE, 1, 1, 0, "00"), ["deliver cap=16 type=1 s=1 f=0 len=1"]),
    step("grant", 21, ["send credit s=1 1000"], stream=1, bytes=1000),
    step("grant", 22, ["send credit s=0 4096"], stream=0, bytes=4096),
    step("grant", 23, ["send credit s=1 2147351575"], stream=1, bytes=2147483647),
    step("grant", 24, [], stream=1, bytes=5),
    step("grant", 25, [], stream=88, bytes=5),
])
add("send-credit-accounting", "host", HOST_READY + [
    step("alloc", 20, ["id 2"]),
    step("send", 21, ["queued", "send msg cap=16 type=1 s=2 f=2 len=60000"], msg=msg(FILE, 1, 2, FLOW, length=60000)),
    step("send", 22, ["queued", "send msg cap=16 type=1 s=2 f=2 len=60000"], msg=msg(FILE, 1, 2, FLOW, length=60000)),
    step("send", 23, ["unavailable:noCredit"], msg=msg(FILE, 1, 2, FLOW, length=40000)),
    recv(24, credit(2, 20000), []),
    step("send", 25, ["queued", "send msg cap=16 type=1 s=2 f=2 len=30000"], msg=msg(FILE, 1, 2, FLOW, length=30000)),
    step("send", 26, ["unavailable:noCredit"], msg=msg(FILE, 1, 2, FLOW, length=60000)),
    recv(27, credit(0, 100000), []),
    step("send", 28, ["unavailable:noCredit"], msg=msg(FILE, 1, 2, FLOW, length=60000)),
])
add("malformed-core-bodies", "host", HOST_READY + [
    recv(20, msg(CORE, 2, 0, MUST, "00"), ["send error 0x0003 s=0 ref=1/2"], violations=1),
    recv(21, msg(CORE, 3, 0, MUST, "00"), ["send error 0x0003 s=0 ref=1/3"], violations=2),
    recv(22, msg(CORE, 4, 0, MUST, "00"), ["send error 0x0003 s=0 ref=1/4"], violations=3),
    recv(23, msg(CORE, 6, 1, MUST, "00"), ["send error 0x0003 s=0 ref=1/6"], violations=4),
])
add("unknown-stream-core-messages", "host", HOST_READY + [
    recv(20, reset(1, 0x000A), ["send error 0x0003 s=0 ref=1/6"], violations=1),
    recv(21, close(3), ["send error 0x0003 s=0 ref=1/7"], violations=2),
])
add("stream-credit-overflow", "host", HOST_READY + [
    step("alloc", 20, ["id 2"]),
    step("send", 21, ["queued", "send msg cap=16 type=1 s=2 f=0 len=1"], msg=msg(FILE, 1, 2, 0, "00")),
    recv(22, credit(2, 0x7FFFFFFF), ["send error 0x0005 s=2 ref=1/5", "reset s=2 0x0005 local"], violations=1),
])
add("policy-denied-on-open-stream", "host", HOST_READY + [
    recv(20, msg(FILE, 1, 1, 0, "00"), ["deliver cap=16 type=1 s=1 f=0 len=1"]),
    step("policy", 21, [], deny=[16]),
    recv(22, msg(FILE, 1, 1, 0, "00"), ["send error 0x0004 s=1 ref=16/1", "reset s=1 0x0004 local"], violations=0),
])
add("credit-violations", "host", HOST_READY + [
    recv(20, credit(0, 0x7FFFFFFF), ["send error 0x0005 s=0 ref=1/5"], violations=1),
    recv(21, credit(99, 10), ["send error 0x0005 s=0 ref=1/5"], violations=2),
    recv(22, msg(CORE, 5, 0, MUST, u32(0).hex()), ["send error 0x0003 s=0 ref=1/5"], violations=3),
    recv(23, msg(CORE, 5, 0, MUST, "00"), ["send error 0x0003 s=0 ref=1/5"], violations=4),
])
add("send-rules", "host", [
    step("send", 0, ["unavailable:notReady"], msg=msg(FILE, 1)),
    step("start", 1, ["send caps"]),
    step("send", 2, ["unavailable:notReady"], msg=msg(FILE, 1)),
    recv(10, device_peer_caps(), ["negotiated 16,17,48", "state ready"]),
    step("send", 20, ["unavailable:notNegotiated"], msg=msg(0x20, 1)),
    step("send", 21, ["unavailable:notPermitted"], msg=msg(CAST, 1)),
    step("send", 22, ["unavailable:invalid"], msg=msg(FILE, 1, 0, 0, length=5000)),
    step("send", 23, ["unavailable:invalid"], msg=msg(FILE, 1, 0, FLOW, "00")),
    step("send", 24, ["unavailable:invalid"], msg=msg(FILE, 1, 3, 0, "00")),
    step("send", 26, ["queued", "send msg cap=16 type=1 s=0 f=0 len=1"], msg=msg(FILE, 1, 0, 0, "00")),
    step("policy", 27, [], deny=[16]),
    step("send", 28, ["unavailable:notPermitted"], msg=msg(FILE, 1)),
    step("policy", 29, [], deny=[]),
    step("alloc", 30, ["id 2"]),
    step("send", 31, ["queued", "send msg cap=16 type=1 s=2 f=1 len=1"], msg=msg(FILE, 1, 2, END, "00")),
    step("send", 32, ["unavailable:invalid"], msg=msg(FILE, 2, 2, 0, "00")),
    step("send", 33, ["unavailable:invalid"], msg=msg(FILE, 1, 0, 0, length=70000)),
])
add("outbound-stream-limit", "host", [
    step("start", 0, ["send caps"]),
    recv(10, device_peer_caps(max_open=2), ["negotiated 16,17,48", "state ready"]),
    step("alloc", 20, ["id 2"]),
    step("send", 21, ["queued", "send msg cap=16 type=1 s=2 f=0 len=1"], msg=msg(FILE, 1, 2, 0, "00")),
    step("alloc", 22, ["id 4"]),
    step("send", 23, ["queued", "send msg cap=16 type=1 s=4 f=0 len=1"], msg=msg(FILE, 1, 4, 0, "00")),
    step("alloc", 24, ["id 6"]),
    step("send", 25, ["unavailable:streamLimit"], msg=msg(FILE, 1, 6, 0, "00")),
    recv(26, reset(2, 0x000A), ["reset s=2 0x000a remote"]),
    step("send", 27, ["queued", "send msg cap=16 type=1 s=6 f=0 len=1"], msg=msg(FILE, 1, 6, 0, "00")),
])
add("outbound-stream-both-halves", "host", HOST_READY + [
    step("alloc", 20, ["id 2"]),
    step("send", 21, ["queued", "send msg cap=16 type=1 s=2 f=0 len=1"], msg=msg(FILE, 1, 2, 0, "00")),
    step("send", 22, ["queued", "send msg cap=16 type=2 s=2 f=1 len=1"], msg=msg(FILE, 2, 2, END, "00")),
    recv(23, msg(FILE, 3, 2, END, "01"), ["deliver cap=16 type=3 s=2 f=1 len=1"]),
    recv(24, msg(FILE, 4, 2, 0, "01"), []),
    step("tick", 99999, []),
])
add("device-ids-are-odd", "device", DEVICE_READY + [
    step("alloc", 20, ["id 1"]),
    step("alloc", 21, ["id 3"]),
    recv(22, msg(FILE, 1, 2, 0, "00"), ["deliver cap=16 type=1 s=2 f=0 len=1"]),
    recv(23, msg(FILE, 1, 3, 0, "00"), ["send error 0x0003 s=0 ref=16/1"], violations=1),
])
add("inbound-error-resets-stream", "host", HOST_READY + [
    recv(20, msg(FILE, 1, 1, 0, "00"), ["deliver cap=16 type=1 s=1 f=0 len=1"]),
    recv(21, error(0x000A, FILE, 1, 1), ["peerError 0x000a s=1 cap=16 type=1", "reset s=1 0x000a remote"]),
    recv(22, error(0x0004, FILE, 1, 0), ["peerError 0x0004 s=0 cap=16 type=1"]),
    recv(23, msg(CORE, 4, 0, MUST, "00"), ["send error 0x0003 s=0 ref=1/4"], violations=1),
])
add("violations-fail-channel", "host", HOST_READY + [
    recv(20, msg(FILE, 1, 1, 0, "00"), ["deliver cap=16 type=1 s=1 f=0 len=1"]),
    recv(1000, msg(CORE, 5, 0, MUST, "00"), ["send error 0x0003 s=0 ref=1/5"], violations=1),
    recv(2000, msg(CORE, 5, 0, MUST, "00"), ["send error 0x0003 s=0 ref=1/5"], violations=2),
    recv(3000, msg(CORE, 5, 0, MUST, "00"), ["send error 0x0003 s=0 ref=1/5"], violations=3),
    recv(4000, msg(CORE, 5, 0, MUST, "00"), ["send error 0x0003 s=0 ref=1/5"], violations=4),
    recv(5000, msg(CORE, 5, 0, MUST, "00"),
         ["send error 0x0003 s=0 ref=1/5", "send error 0x000c s=0 ref=1/4", "reset s=1 0x000c local",
          "state failed(violations)"], violations=5),
    recv(6000, ping(1), []),
    step("send", 6001, ["unavailable:failed"], msg=msg(FILE, 1)),
    step("tick", 99999, []),
])
add("violations-expire", "host", HOST_READY + [
    recv(1000, msg(CORE, 5, 0, MUST, "00"), ["send error 0x0003 s=0 ref=1/5"], violations=1),
    recv(2000, msg(CORE, 5, 0, MUST, "00"), ["send error 0x0003 s=0 ref=1/5"], violations=2),
    recv(3000, msg(CORE, 5, 0, MUST, "00"), ["send error 0x0003 s=0 ref=1/5"], violations=3),
    recv(4000, msg(CORE, 5, 0, MUST, "00"), ["send error 0x0003 s=0 ref=1/5"], violations=4),
    recv(34001, msg(CORE, 5, 0, MUST, "00"), ["send error 0x0003 s=0 ref=1/5"], violations=1),
    recv(34002, ping(5), ["send pong 5"]),
])
add("rate-limit", "host", HOST_READY + [
    step("recv", 100, ["send pong 1"], msg=ping(1), repeat=40),
    recv(100, ping(1), ["send pong 1"]),
    step("recv", 100, ["send pong 1"], msg=ping(1), repeat=9),
    recv(100, ping(1), ["send error 0x0007 s=0 ref=1/2"], violations=1),
    recv(100, ping(1), [], violations=2),
    recv(105, ping(1), [], violations=3),
    recv(1200, ping(1), ["send pong 1"], violations=3),
    step("recv", 1300, [], msg=credit(0, 1), repeat=200),
])
add("oversize-non-flow", "host", HOST_READY + [
    recv(20, msg(FILE, 1, 1, 0, length=4097), ["send error 0x0008 s=1 ref=16/1"], violations=1),
    recv(21, msg(FILE, 1, 3, 0, "00"), ["deliver cap=16 type=1 s=3 f=0 len=1"]),
    recv(22, msg(FILE, 2, 3, 0, length=4097),
         ["send error 0x0008 s=3 ref=16/2", "reset s=3 0x0008 local"], violations=2),
    recv(23, msg(FILE, 2, 0, 0, length=4096), ["deliver cap=16 type=2 s=0 f=0 len=4096"]),
])
add("flow-controlled-on-stream-zero", "host", HOST_READY + [
    recv(20, msg(FILE, 1, 0, FLOW, "00"), ["send error 0x0003 s=0 ref=16/1"], violations=1),
])
add("capability-mismatch-on-stream", "host", HOST_READY + [
    recv(20, msg(FILE, 1, 1, 0, "00"), ["deliver cap=16 type=1 s=1 f=0 len=1"]),
    recv(21, msg(CLIP, 1, 1, 0, "00"), ["send error 0x0003 s=1 ref=17/1", "reset s=1 0x0003 local"], violations=1),
])
add("local-reset", "host", HOST_READY + [
    step("alloc", 20, ["id 2"]),
    step("send", 21, ["queued", "send msg cap=16 type=1 s=2 f=0 len=1"], msg=msg(FILE, 1, 2, 0, "00")),
    step("reset", 22, ["send reset s=2 0x000a", "reset s=2 0x000a local"], stream=2, code=0x000A),
    step("reset", 23, [], stream=2, code=0x000A),
    recv(24, msg(FILE, 2, 2, 0, "00"), []),
    recv(25, msg(FILE, 1, 1, FLOW, length=5000), ["deliver cap=16 type=1 s=1 f=2 len=5000"]),
    step("reset", 26, ["send reset s=1 0x000b", "reset s=1 0x000b local", "send credit s=0 5000"], stream=1, code=0x000B),
])
add("reset-capability", "host", HOST_READY + [
    recv(20, msg(FILE, 1, 1, 0, "00"), ["deliver cap=16 type=1 s=1 f=0 len=1"]),
    recv(21, msg(CLIP, 1, 3, 0, "00"), ["deliver cap=17 type=1 s=3 f=0 len=1"]),
    recv(22, msg(FILE, 1, 5, 0, "00"), ["deliver cap=16 type=1 s=5 f=0 len=1"]),
    step("resetCapability", 23,
         ["send reset s=1 0x000b", "reset s=1 0x000b local", "send reset s=5 0x000b", "reset s=5 0x000b local"],
         cap=16, code=0x000B),
    step("resetCapability", 24, [], cap=16, code=0x000B),
])
add("realtime-flag-is-preserved-per-stream", "host", HOST_READY + [
    recv(20, msg(FILE, 1, 1, 8, "00"), ["deliver cap=16 type=1 s=1 f=8 len=1"]),
    step("streamClass", 21, ["realtime"], stream=1),
    recv(22, msg(FILE, 1, 3, 0, "00"), ["deliver cap=16 type=1 s=3 f=0 len=1"]),
    step("streamClass", 23, ["normal"], stream=3),
    step("streamClass", 24, ["none"], stream=9),
])


def main():
    print(json.dumps({"version": 1, "scenarios": ALL}, indent=1))


if __name__ == "__main__":
    main()
