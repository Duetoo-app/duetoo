import java.io.ByteArrayOutputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import javax.crypto.Cipher;
import javax.crypto.spec.IvParameterSpec;
import javax.crypto.spec.SecretKeySpec;

/**
 * Independent generator for control-v1.json (Spec 029). It assembles every
 * byte by hand and seals with the JDK ChaCha20-Poly1305 provider, so the Swift
 * and Kotlin implementations are checked against a third implementation.
 *
 * Usage: java protocol/fixtures/GenerateControlV1.java > protocol/fixtures/control-v1.json
 */
public class GenerateControlV1 {
    static final String KEY_H2D =
        "90b14399fd6033ef07654a80ddceb43827950943a89df86fe94ef51e1e3acae8";
    static final String KEY_D2H =
        "71b34f06aeecdddd996fcfedee19177b7f0d1c694fb32944b22baafffe0fc73d";
    static final String SALT_H2D = "108e21ee";
    static final String SALT_D2H = "337595ee";

    static String hex(byte[] b) {
        StringBuilder s = new StringBuilder();
        for (byte x : b) s.append(String.format("%02x", x & 0xFF));
        return s.toString();
    }

    static byte[] unhex(String s) {
        byte[] out = new byte[s.length() / 2];
        for (int i = 0; i < out.length; i++) {
            out[i] = (byte) Integer.parseInt(s.substring(i * 2, i * 2 + 2), 16);
        }
        return out;
    }

    static byte[] cat(byte[]... parts) {
        ByteArrayOutputStream o = new ByteArrayOutputStream();
        for (byte[] p : parts) o.writeBytes(p);
        return o.toByteArray();
    }

    static byte[] u8(int v) { return new byte[] {(byte) v}; }
    static byte[] u16(int v) { return new byte[] {(byte) (v >> 8), (byte) v}; }
    static byte[] u32(long v) {
        return new byte[] {(byte) (v >> 24), (byte) (v >> 16), (byte) (v >> 8), (byte) v};
    }
    static byte[] u64(long v) {
        byte[] b = new byte[8];
        for (int i = 0; i < 8; i++) b[i] = (byte) (v >> (56 - 8 * i));
        return b;
    }
    static byte[] ascii(String s) { return s.getBytes(StandardCharsets.US_ASCII); }

    static byte[] message(int hdrVer, int flags, int cap, int type, long stream, byte[] body) {
        return cat(u8(hdrVer), u8(flags), u16(cap), u16(type), u32(stream), body);
    }

    static byte[] caps(Object[][] entries) {
        List<byte[]> parts = new ArrayList<>();
        parts.add(u8(entries.length));
        for (Object[] e : entries) {
            byte[] params = (byte[]) e[3];
            parts.add(u16((Integer) e[0]));
            parts.add(u8((Integer) e[1]));
            parts.add(u8((Integer) e[2]));
            parts.add(u8(params.length));
            parts.add(params);
        }
        return cat(parts.toArray(new byte[0][]));
    }

    static byte[] core(long conn, long stream, int maxStreams) {
        return cat(u32(conn), u32(stream), u8(maxStreams));
    }

    static byte[] seal(String key, byte[] nonce, byte[] plain, byte[] aad) throws Exception {
        Cipher c = Cipher.getInstance("ChaCha20-Poly1305");
        c.init(Cipher.ENCRYPT_MODE, new SecretKeySpec(unhex(key), "ChaCha20"),
            new IvParameterSpec(nonce));
        c.updateAAD(aad);
        return c.doFinal(plain);
    }

    static StringBuilder out = new StringBuilder();

    static String q(String s) { return "\"" + s + "\""; }

    public static void main(String[] args) throws Exception {
        out.append("{\n  \"version\": 1,\n");
        out.append("  \"generator\": \"protocol/fixtures/GenerateControlV1.java (JDK ChaCha20-Poly1305)\",\n");
        out.append("  \"keys\": {\n");
        out.append("    \"keyHostToDevice\": " + q(KEY_H2D) + ",\n");
        out.append("    \"keyDeviceToHost\": " + q(KEY_D2H) + ",\n");
        out.append("    \"nonceSaltHostToDevice\": " + q(SALT_H2D) + ",\n");
        out.append("    \"nonceSaltDeviceToHost\": " + q(SALT_D2H) + "\n  },\n");

        hello();
        messages();
        capsVectors();
        negotiation();
        records();
        out.append("  \"end\": true\n}\n");
        System.out.print(out);
    }

    static void hello() {
        out.append("  \"hello\": [\n");
        String[] rows = {
            row("avc-only", new int[][] {{100, 31}}, "null", "display"),
            row("hevc-and-control", new int[][] {{100, 31}, {0x80, 1}, {0x81, 1}}, "1", "display"),
            row("all-sentinels", new int[][] {{100, 31}, {0x80, 1}, {0x81, 1}, {0x82, 1}}, "1", "companion"),
            row("control-revision-zero", new int[][] {{77, 40}, {0x81, 0}}, "null", "display"),
            row("session-kind-unknown-level", new int[][] {{77, 40}, {0x82, 2}}, "null", "display"),
            row("session-kind-zero-level", new int[][] {{77, 40}, {0x82, 0}}, "null", "display"),
            row("session-kind-255-level", new int[][] {{77, 40}, {0x82, 255}}, "null", "display"),
            row("control-revision-2", new int[][] {{66, 30}, {0x81, 2}}, "2", "display"),
            row("reserved-sentinels", new int[][] {{100, 31}, {0x83, 1}, {0xFF, 9}}, "null", "display"),
        };
        out.append(String.join(",\n", rows)).append("\n  ],\n");
    }

    static String row(String name, int[][] profiles, String ctrl, String kind) {
        byte[] hello = cat(ascii("HELO"), u16(3), u16(1280), u16(800), u16(240),
            u8(profiles.length));
        StringBuilder avc = new StringBuilder();
        StringBuilder all = new StringBuilder();
        for (int[] p : profiles) {
            hello = cat(hello, u8(p[0]), u8(p[1]));
            all.append(all.length() > 0 ? "," : "").append("[" + p[0] + "," + p[1] + "]");
            if (p[0] < 0x80) {
                avc.append(avc.length() > 0 ? "," : "").append("[" + p[0] + "," + p[1] + "]");
            }
        }
        return "    {\"name\": " + q(name) + ", \"helloHex\": " + q(hex(hello))
            + ", \"profiles\": [" + all + "], \"avcProfiles\": [" + avc
            + "], \"controlRevision\": " + ctrl + ", \"sessionKind\": " + q(kind) + "}";
    }

    static String msg(String name, byte[] plain, int flags, int cap, int type, long stream,
                      byte[] body) {
        return "    {\"name\": " + q(name) + ", \"hex\": " + q(hex(plain))
            + ", \"flags\": " + flags + ", \"capabilityId\": " + cap
            + ", \"messageType\": " + type + ", \"streamId\": " + stream
            + ", \"bodyHex\": " + q(hex(body)) + "}";
    }

    static void messages() {
        List<String> rows = new ArrayList<>();
        byte[] ping = u32(42);
        rows.add(msg("ping-42", message(1, 0, 1, 2, 0, ping), 0, 1, 2, 0, ping));
        rows.add(msg("pong-42", message(1, 0, 1, 3, 0, ping), 0, 1, 3, 0, ping));
        rows.add(msg("stream-close-2", message(1, 0, 1, 7, 2, new byte[0]), 0, 1, 7, 2, new byte[0]));
        byte[] creditMax = u32(0x7FFFFFFFL);
        rows.add(msg("credit-connection-above-window",
            message(1, 0, 1, 5, 0, creditMax), 0, 1, 5, 0, creditMax));
        byte[] credit512k = u32(524288);
        rows.add(msg("credit-stream-3", message(1, 0, 1, 5, 3, credit512k), 0, 1, 5, 3, credit512k));
        byte[] err = cat(u16(4), u16(0x0011), u16(1), u8(1), ascii("x"));
        rows.add(msg("error-not-permitted", message(1, 0, 1, 4, 0, err), 0, 1, 4, 0, err));
        byte[] reset = u16(0x000A);
        rows.add(msg("stream-reset-cancelled", message(1, 0, 1, 6, 5, reset), 0, 1, 6, 5, reset));
        byte[] clip = ascii("hello");
        rows.add(msg("stream0-clipboard-text", message(1, 0, 0x11, 1, 0, clip), 0, 0x11, 1, 0, clip));
        byte[] chunk = unhex("deadbeef");
        rows.add(msg("flow-controlled-end-stream",
            message(1, 0x03, 0x10, 0x20, 1, chunk), 3, 0x10, 0x20, 1, chunk));
        byte[] offer = ascii("offer");
        rows.add(msg("bidi-device-opens-offer", message(1, 0, 0x10, 1, 1, offer), 0, 0x10, 1, 1, offer));
        byte[] accept = ascii("accept");
        rows.add(msg("bidi-host-replies-accept", message(1, 0, 0x10, 2, 1, accept), 0, 0x10, 2, 1, accept));
        rows.add(msg("bidi-host-half-close", message(1, 0, 1, 7, 1, new byte[0]), 0, 1, 7, 1, new byte[0]));
        byte[] frag = unhex("0102");
        rows.add(msg("realtime-flow-must-understand",
            message(1, 0x0E, 0x30, 0x10, 1, frag), 14, 0x30, 0x10, 1, frag));
        rows.add(msg("reserved-flag-bits-ignored",
            message(1, 0xF2, 0x11, 1, 0, clip), 2, 0x11, 1, 0, clip));
        out.append("  \"messages\": [\n").append(String.join(",\n", rows)).append("\n  ],\n");
        out.append("  \"messageUnsupportedRevision\": ")
            .append(q(hex(message(2, 0, 1, 2, 0, ping)))).append(",\n");
        out.append("  \"messageMalformed\": [")
            .append(q("0100000100020000")).append(",")
            .append(q("")).append("],\n");
    }

    static String capsRow(String name, byte[] body, Object[][] entries) {
        StringBuilder e = new StringBuilder();
        for (Object[] x : entries) {
            e.append(e.length() > 0 ? "," : "").append("{\"id\": " + x[0] + ", \"maxRevision\": "
                + x[1] + ", \"roles\": " + x[2] + ", \"paramsHex\": " + q(hex((byte[]) x[3])) + "}");
        }
        return "    {\"name\": " + q(name) + ", \"hex\": " + q(hex(body)) + ", \"entries\": ["
            + e + "]}";
    }

    static final byte[] NONE = new byte[0];

    static void capsVectors() {
        List<String> rows = new ArrayList<>();
        Object[][] hostCaps = {
            {1, 1, 3, core(262144, 131072, 8)},
            {0x10, 1, 3, unhex("0001")},
            {0x11, 1, 3, NONE},
        };
        rows.add(capsRow("host-default", caps(hostCaps), hostCaps));
        Object[][] sixteen = {
            {1, 1, 3, core(262144, 131072, 8)},
            {0x20, 2, 3, new byte[16]},
        };
        rows.add(capsRow("param-len-16-is-legal", caps(sixteen), sixteen));
        Object[][] coreOnly = {{1, 1, 3, core(1, 1, 1)}};
        rows.add(capsRow("core-only", caps(coreOnly), coreOnly));
        out.append("  \"capsValid\": [\n").append(String.join(",\n", rows)).append("\n  ],\n");

        List<String> bad = new ArrayList<>();
        bad.add(badRow("count-zero", u8(0)));
        byte[] tooMany = u8(33);
        for (int i = 0; i < 33; i++) tooMany = cat(tooMany, u16(0x100 + i), u8(1), u8(3), u8(0));
        bad.add(badRow("count-33", tooMany));
        bad.add(badRow("duplicate-id", cat(u8(2), u16(0x10), u8(1), u8(3), u8(0),
            u16(0x10), u8(1), u8(3), u8(0))));
        bad.add(badRow("revision-zero", cat(u8(1), u16(0x10), u8(0), u8(3), u8(0))));
        bad.add(badRow("roles-zero", cat(u8(1), u16(0x10), u8(1), u8(0), u8(0))));
        bad.add(badRow("param-len-17", cat(u8(1), u16(0x10), u8(1), u8(3), u8(17), new byte[17])));
        bad.add(badRow("trailing-byte", cat(u8(1), u16(0x10), u8(1), u8(3), u8(0), u8(0))));
        bad.add(badRow("truncated-entry", cat(u8(1), u16(0x10), u8(1))));
        bad.add(badRow("truncated-params", cat(u8(1), u16(0x10), u8(1), u8(3), u8(4), u8(1))));
        bad.add(badRow("empty-body", NONE));
        byte[] huge = u8(32);
        for (int i = 0; i < 32; i++) huge = cat(huge, u16(0x100 + i), u8(1), u8(3), u8(16), new byte[16]);
        bad.add(badRow("over-1024-bytes", huge));
        out.append("  \"capsMalformed\": [\n").append(String.join(",\n", bad)).append("\n  ],\n");
    }

    static String badRow(String name, byte[] body) {
        return "    {\"name\": " + q(name) + ", \"hex\": " + q(hex(body)) + "}";
    }

    static String negRow(String name, Object[][] local, Object[][] peer, String failure,
                         String expected) {
        return "    {\"name\": " + q(name) + ", \"localHex\": " + q(hex(caps(local)))
            + ", \"peerHex\": " + q(hex(caps(peer))) + ", \"failure\": " + failure
            + ", \"negotiated\": [" + expected + "]}";
    }

    static String neg(int id, int rev, boolean send, boolean recv, String params) {
        return "{\"id\": " + id + ", \"revision\": " + rev + ", \"canSend\": " + send
            + ", \"canReceive\": " + recv + ", \"peerParamsHex\": " + q(params) + "}";
    }

    static void negotiation() {
        Object[] coreEntry = {1, 1, 3, core(262144, 131072, 8)};
        List<String> rows = new ArrayList<>();
        rows.add(negRow("both-send-receive",
            new Object[][] {coreEntry, {0x10, 1, 3, NONE}, {0x11, 1, 3, unhex("aa")}},
            new Object[][] {coreEntry, {0x10, 1, 3, unhex("0102")}, {0x11, 1, 3, NONE}},
            "null", neg(0x10, 1, true, true, "0102") + "," + neg(0x11, 1, true, true, "")));
        rows.add(negRow("reverse-cast-phone-side",
            new Object[][] {coreEntry, {0x30, 1, 1, NONE}},
            new Object[][] {coreEntry, {0x30, 1, 2, NONE}},
            "null", neg(0x30, 1, true, false, "")));
        rows.add(negRow("reverse-cast-mac-side",
            new Object[][] {coreEntry, {0x30, 1, 2, NONE}},
            new Object[][] {coreEntry, {0x30, 1, 1, NONE}},
            "null", neg(0x30, 1, false, true, "")));
        rows.add(negRow("notifications-both-originate",
            new Object[][] {coreEntry, {0x20, 1, 3, unhex("01")}},
            new Object[][] {coreEntry, {0x20, 1, 3, unhex("02")}},
            "null", neg(0x20, 1, true, true, "02")));
        rows.add(negRow("one-sided-ids-ignored",
            new Object[][] {coreEntry, {0x10, 1, 3, NONE}, {0x40, 1, 3, NONE}},
            new Object[][] {coreEntry, {0x10, 1, 3, NONE}, {0x50, 1, 3, NONE}},
            "null", neg(0x10, 1, true, true, "")));
        rows.add(negRow("min-revision",
            new Object[][] {coreEntry, {0x10, 3, 3, NONE}},
            new Object[][] {coreEntry, {0x10, 2, 3, NONE}},
            "null", neg(0x10, 2, true, true, "")));
        rows.add(negRow("receive-only-both-sides-negotiated-but-disabled",
            new Object[][] {coreEntry, {0x10, 1, 2, NONE}},
            new Object[][] {coreEntry, {0x10, 1, 2, NONE}},
            "null", neg(0x10, 1, false, false, "")));
        rows.add(negRow("peer-core-missing",
            new Object[][] {coreEntry, {0x10, 1, 3, NONE}},
            new Object[][] {{0x10, 1, 3, NONE}},
            q("coreMissing"), ""));
        rows.add(negRow("peer-core-params-bad",
            new Object[][] {coreEntry, {0x10, 1, 3, NONE}},
            new Object[][] {{1, 1, 3, new byte[4]}, {0x10, 1, 3, NONE}},
            q("coreParams"), ""));
        out.append("  \"negotiation\": [\n").append(String.join(",\n", rows)).append("\n  ],\n");
    }

    static String rec(String name, String kind, int direction, long counter, String saltHex,
                      byte[] plain, byte[] aad, byte[] wire) {
        return "    {\"name\": " + q(name) + ", \"kind\": " + q(kind) + ", \"direction\": "
            + direction + ", \"counter\": " + counter + ", \"plaintextHex\": "
            + q(hex(plain)) + ", \"aadHex\": " + q(hex(aad)) + ", \"wireHex\": " + q(hex(wire)) + "}";
    }

    static byte[] sealed(String kind, int dir, long counter, byte[] plain, int dautType,
                         String key, String salt, byte[] aad) throws Exception {
        byte[] nonce = cat(unhex(salt), u64(counter));
        byte[] sealed = seal(key, nonce, plain, aad);
        byte[] blob = cat(nonce, sealed);
        switch (kind) {
            case "VIDF": return cat(ascii("VIDF"), u32(blob.length), blob);
            case "CTRL": return cat(ascii("CTRL"), u32(blob.length), blob);
            case "ETCH": return cat(ascii("ETCH"), u16(blob.length), blob);
            default: return cat(ascii("DAUT"), u8(dautType), u16(blob.length), blob);
        }
    }

    static void records() throws Exception {
        List<String> h2d = new ArrayList<>();
        byte[] vid = unhex("000000016742001eaa");
        byte[] aadVidf = cat(ascii("VIDF"), u8(0));
        h2d.add(rec("vidf-0", "VIDF", 0, 0, SALT_H2D, vid, aadVidf,
            sealed("VIDF", 0, 0, vid, 0, KEY_H2D, SALT_H2D, aadVidf)));
        byte[] pingPlain = message(1, 0, 1, 2, 0, u32(42));
        byte[] aadCtrl = cat(ascii("CTRL"), u8(0));
        h2d.add(rec("ctrl-ping-1", "CTRL", 0, 1, SALT_H2D, pingPlain, aadCtrl,
            sealed("CTRL", 0, 1, pingPlain, 0, KEY_H2D, SALT_H2D, aadCtrl)));
        byte[] perm = unhex("01");
        byte[] aadDaut = cat(ascii("DAUT"), u8(0x15), u8(0));
        h2d.add(rec("daut-permission-update-2", "DAUT", 0, 2, SALT_H2D, perm, aadDaut,
            sealed("DAUT", 0, 2, perm, 0x15, KEY_H2D, SALT_H2D, aadDaut)));
        Object[][] hostCaps = {{1, 1, 3, core(262144, 131072, 8)}, {0x10, 1, 3, NONE}};
        byte[] capsPlain = message(1, 0x04, 1, 1, 0, caps(hostCaps));
        h2d.add(rec("ctrl-caps-3", "CTRL", 0, 3, SALT_H2D, capsPlain, aadCtrl,
            sealed("CTRL", 0, 3, capsPlain, 0, KEY_H2D, SALT_H2D, aadCtrl)));
        out.append("  \"hostToDevice\": [\n").append(String.join(",\n", h2d)).append("\n  ],\n");

        List<String> d2h = new ArrayList<>();
        byte[] touch = unhex("003f0000003e8000003f800000");
        byte[] aadEtch = cat(ascii("ETCH"), u8(1));
        d2h.add(rec("etch-0", "ETCH", 1, 0, SALT_D2H, touch, aadEtch,
            sealed("ETCH", 1, 0, touch, 0, KEY_D2H, SALT_D2H, aadEtch)));
        byte[] pongPlain = message(1, 0, 1, 3, 0, u32(42));
        byte[] aadCtrlD = cat(ascii("CTRL"), u8(1));
        d2h.add(rec("ctrl-pong-1", "CTRL", 1, 1, SALT_D2H, pongPlain, aadCtrlD,
            sealed("CTRL", 1, 1, pongPlain, 0, KEY_D2H, SALT_D2H, aadCtrlD)));
        out.append("  \"deviceToHost\": [\n").append(String.join(",\n", d2h)).append("\n  ],\n");
    }
}
