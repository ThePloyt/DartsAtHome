# DARTS PUB CLUB v16 - Moteur Serveur Natif Windows 10/11 (PowerShell + .NET C#)
# Fonctionne sur 100% des PC Windows SANS Node.js et SANS Python !

$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$AppDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
$PublicDir = Join-Path $AppDir "public"

$CSharpSource = @"
using System;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Net.NetworkInformation;
using System.Text;
using System.Threading;
using System.Diagnostics;
using System.Collections.Generic;
using System.Collections.Concurrent;

public class DartsNativeServer {
    private static readonly int[][] QR_VER_L = new int[][] {
        null,
        new int[] { 21, 19, 7, 1 },
        new int[] { 25, 34, 10, 1, 6, 18 },
        new int[] { 29, 55, 15, 1, 6, 22 },
        new int[] { 33, 80, 20, 1, 6, 26 },
        new int[] { 37, 108, 26, 1, 6, 30 },
        new int[] { 41, 136, 18, 2, 6, 34 }
    };

    private static int[] GF_EXP = new int[512];
    private static int[] GF_LOG = new int[256];

    static DartsNativeServer() {
        int x = 1;
        for (int i = 0; i < 255; i++) {
            GF_EXP[i] = x;
            GF_EXP[i + 255] = x;
            GF_LOG[x] = i;
            x <<= 1;
            if ((x & 0x100) != 0) x ^= 0x11d;
        }
    }

    private static int GfMul(int x, int y) {
        if (x == 0 || y == 0) return 0;
        return GF_EXP[(GF_LOG[x] + GF_LOG[y]) % 255];
    }

    private static int[] RsEncode(List<int> data, int nsym) {
        List<int> g = new List<int> { 1 };
        for (int i = 0; i < nsym; i++) {
            int[] ng = new int[g.Count + 1];
            int root = GF_EXP[i];
            for (int j = 0; j < g.Count; j++) {
                ng[j] ^= g[j];
                ng[j + 1] ^= GfMul(g[j], root);
            }
            g = new List<int>(ng);
        }
        int[] res = new int[data.Count + nsym];
        for (int i = 0; i < data.Count; i++) res[i] = data[i];
        for (int i = 0; i < data.Count; i++) {
            int coef = res[i];
            if (coef != 0) {
                for (int j = 1; j < g.Count; j++) res[i + j] ^= GfMul(g[j], coef);
            }
        }
        int[] ecc = new int[nsym];
        Array.Copy(res, data.Count, ecc, 0, nsym);
        return ecc;
    }

    public static string GenerateQrSvg(string text) {
        byte[] raw = Encoding.UTF8.GetBytes(text);
        int ver = 1;
        while (ver <= 6 && raw.Length + 2 > QR_VER_L[ver][1]) ver++;
        if (ver > 6) return "";
        int[] spec = QR_VER_L[ver];
        int size = spec[0], cap = spec[1], eccLen = spec[2], blocks = spec[3];
        List<int> align = new List<int>();
        for (int k = 4; k < spec.Length; k++) align.Add(spec[k]);

        List<int> bits = new List<int> { 0, 1, 0, 0 };
        for (int i = 7; i >= 0; i--) bits.Add((raw.Length >> i) & 1);
        foreach (byte b in raw) for (int i = 7; i >= 0; i--) bits.Add((b >> i) & 1);
        int term = Math.Min(4, cap * 8 - bits.Count);
        for (int i = 0; i < term; i++) bits.Add(0);
        while (bits.Count % 8 != 0) bits.Add(0);

        List<int> codewords = new List<int>();
        for (int i = 0; i < bits.Count; i += 8) {
            int val = 0;
            for (int j = 0; j < 8; j++) val = (val << 1) | bits[i + j];
            codewords.Add(val);
        }
        int[] pads = new int[] { 0xec, 0x11 };
        int pidx = 0;
        while (codewords.Count < cap) { codewords.Add(pads[pidx % 2]); pidx++; }

        int blockSize = cap / blocks;
        List<List<int>> dBlocks = new List<List<int>>();
        List<int[]> eBlocks = new List<int[]>();
        for (int b = 0; b < blocks; b++) {
            List<int> db = codewords.GetRange(b * blockSize, blockSize);
            dBlocks.Add(db);
            eBlocks.Add(RsEncode(db, eccLen));
        }

        List<int> finalBytes = new List<int>();
        for (int i = 0; i < blockSize; i++) for (int b = 0; b < blocks; b++) finalBytes.Add(dBlocks[b][i]);
        for (int i = 0; i < eccLen; i++) for (int b = 0; b < blocks; b++) finalBytes.Add(eBlocks[b][i]);

        int[,] grid = new int[size, size];
        bool[,] isFunc = new bool[size, size];

        Action<int, int, bool> setFunc = (r, c, v) => {
            if (r >= 0 && r < size && c >= 0 && c < size) { grid[r, c] = v ? 1 : 0; isFunc[r, c] = true; }
        };
        Action<int, int> drawFinder = (r0, c0) => {
            for (int dr = -1; dr <= 7; dr++) {
                for (int dc = -1; dc <= 7; dc++) {
                    int r = r0 + dr, c = c0 + dc;
                    if (r >= 0 && r < size && c >= 0 && c < size) {
                        bool inOuter = dr >= 0 && dr <= 6 && dc >= 0 && dc <= 6;
                        bool border = dr == 0 || dr == 6 || dc == 0 || dc == 6;
                        bool center = dr >= 2 && dr <= 4 && dc >= 2 && dc <= 4;
                        setFunc(r, c, inOuter && (border || center));
                    }
                }
            }
        };

        drawFinder(0, 0); drawFinder(0, size - 7); drawFinder(size - 7, 0);
        foreach (int ar in align) {
            foreach (int ac in align) {
                if ((ar == 6 && ac == 6) || (ar == 6 && ac == size - 7) || (ar == size - 7 && ac == 6)) continue;
                for (int dr = -2; dr <= 2; dr++)
                    for (int dc = -2; dc <= 2; dc++)
                        setFunc(ar + dr, ac + dc, Math.Abs(dr) == 2 || Math.Abs(dc) == 2 || (dr == 0 && dc == 0));
            }
        }
        for (int i = 8; i < size - 8; i++) { setFunc(6, i, i % 2 == 0); setFunc(i, 6, i % 2 == 0); }
        setFunc(size - 8, 8, true);
        for (int i = 0; i < 9; i++) { if (!isFunc[8, i]) setFunc(8, i, false); if (!isFunc[i, 8]) setFunc(i, 8, false); }
        for (int i = 0; i < 8; i++) { if (!isFunc[8, size - 1 - i]) setFunc(8, size - 1 - i, false); if (!isFunc[size - 1 - i, 8]) setFunc(size - 1 - i, 8, false); }

        List<int> allBits = new List<int>();
        foreach (int bt in finalBytes) for (int i = 7; i >= 0; i--) allBits.Add((bt >> i) & 1);

        int bitIdx = 0; bool up = true; int col = size - 1;
        while (col > 0) {
            if (col == 6) col--;
            for (int step = 0; step < size; step++) {
                int r = up ? (size - 1 - step) : step;
                for (int d = 0; d >= -1; d--) {
                    int c = col + d;
                    if (!isFunc[r, c]) {
                        int b = bitIdx < allBits.Count ? allBits[bitIdx] : 0;
                        bitIdx++;
                        if ((r + c) % 2 == 0) b ^= 1;
                        grid[r, c] = b;
                    }
                }
            }
            up = !up; col -= 2;
        }

        int fmtData = (1 << 3) | 0;
        int rem = fmtData << 10;
        for (int i = 14; i >= 10; i--) if (((rem >> i) & 1) == 1) rem ^= (0x537 << (i - 10));
        int fmt = ((fmtData << 10) | rem) ^ 0x5412;

        int[,] tl = new int[,] { {8,0},{8,1},{8,2},{8,3},{8,4},{8,5},{8,7},{8,8},{7,8},{5,8},{4,8},{3,8},{2,8},{1,8},{0,8} };
        for (int i = 0; i < 15; i++) grid[tl[i, 0], tl[i, 1]] = (fmt >> (14 - i)) & 1;
        for (int i = 0; i < 7; i++) grid[size - 1 - i, 8] = (fmt >> (14 - i)) & 1;
        for (int i = 7; i < 15; i++) grid[8, size - 15 + i] = (fmt >> (14 - i)) & 1;

        int margin = 3, total = size + margin * 2;
        StringBuilder sb = new StringBuilder();
        sb.AppendFormat("<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 {0} {0}\" shape-rendering=\"crispEdges\"><rect width=\"{0}\" height=\"{0}\" rx=\"2\" fill=\"#FFFDF7\"/>", total);
        for (int r = 0; r < size; r++)
            for (int c = 0; c < size; c++)
                if (grid[r, c] == 1)
                    sb.AppendFormat("<rect x=\"{0}\" y=\"{1}\" width=\"1\" height=\"1\" fill=\"#18120B\"/>", c + margin, r + margin);
        sb.Append("</svg>");
        return sb.ToString();
    }

    private class IpCandidate { public string Name; public string Address; public int Priority; }

    private static List<IpCandidate> GetLocalIPs() {
        List<IpCandidate> list = new List<IpCandidate>();
        try {
            foreach (NetworkInterface ni in NetworkInterface.GetAllNetworkInterfaces()) {
                if (ni.OperationalStatus != OperationalStatus.Up) continue;
                if (ni.NetworkInterfaceType == NetworkInterfaceType.Loopback) continue;
                string nName = ni.Name + " " + ni.Description;
                bool isVirt = nName.IndexOf("virtual", StringComparison.OrdinalIgnoreCase) >= 0 ||
                              nName.IndexOf("vmware", StringComparison.OrdinalIgnoreCase) >= 0 ||
                              nName.IndexOf("vbox", StringComparison.OrdinalIgnoreCase) >= 0 ||
                              nName.IndexOf("wsl", StringComparison.OrdinalIgnoreCase) >= 0 ||
                              nName.IndexOf("hyper-v", StringComparison.OrdinalIgnoreCase) >= 0 ||
                              nName.IndexOf("vethernet", StringComparison.OrdinalIgnoreCase) >= 0;
                bool isEth = ni.NetworkInterfaceType == NetworkInterfaceType.Ethernet;
                foreach (UnicastIPAddressInformation ip in ni.GetIPProperties().UnicastAddresses) {
                    if (ip.Address.AddressFamily != AddressFamily.InterNetwork) continue;
                    string addr = ip.Address.ToString();
                    if (addr.StartsWith("127.") || addr.StartsWith("169.254.")) continue;
                    int prio = 10;
                    if (isVirt) prio = 90;
                    else if (addr.StartsWith("192.168.1.")) prio = isEth ? 1 : 2;
                    else if (addr.StartsWith("192.168.0.")) prio = isEth ? 3 : 4;
                    else if (addr.StartsWith("192.168.")) prio = 5;
                    else if (addr.StartsWith("10.")) prio = 6;
                    list.Add(new IpCandidate { Name = ni.Name, Address = addr, Priority = prio });
                }
            }
        } catch {}
        list.Sort((a, b) => a.Priority.CompareTo(b.Priority));
        if (list.Count == 0) list.Add(new IpCandidate { Name = "Localhost", Address = "127.0.0.1", Priority = 99 });
        return list;
    }

    private static string JsonEscape(string s) {
        if (s == null) return "";
        return s.Replace("\\", "\\\\").Replace("\"", "\\\"").Replace("\r", "\\r").Replace("\n", "\\n");
    }

    // Parseur JSON RFC 8259 leger pour extraire room, clientId, type et la tranche JSON brute exacte de payload
    private static void ParseMessageJson(string json, out string room, out string clientId, out string msgType, out string rawPayload) {
        room = null; clientId = null; msgType = null; rawPayload = "null";
        if (string.IsNullOrEmpty(json)) return;
        int i = 0, n = json.Length;
        while (i < n && json[i] != '{') i++;
        i++;
        while (i < n) {
            while (i < n && (char.IsWhiteSpace(json[i]) || json[i] == ',')) i++;
            if (i >= n || json[i] == '}') break;
            if (json[i] != '"') break;
            string key = ReadJsonString(json, ref i);
            while (i < n && (char.IsWhiteSpace(json[i]) || json[i] == ':')) i++;
            if (i >= n) break;
            int valStart = i;
            string strVal = null;
            if (json[i] == '"') {
                strVal = ReadJsonString(json, ref i);
            } else {
                SkipJsonValue(json, ref i);
            }
            int valEnd = i;
            if (key == "room") room = strVal;
            else if (key == "clientId") clientId = strVal;
            else if (key == "type") msgType = strVal;
            else if (key == "payload") rawPayload = json.Substring(valStart, valEnd - valStart);
        }
    }

    private static string ReadJsonString(string s, ref int i) {
        i++; // skip opening "
        StringBuilder sb = new StringBuilder();
        while (i < s.Length) {
            char c = s[i++];
            if (c == '"') break;
            if (c == '\\' && i < s.Length) {
                char esc = s[i++];
                if (esc == '"' || esc == '\\' || esc == '/') sb.Append(esc);
                else if (esc == 'n') sb.Append('\n');
                else if (esc == 'r') sb.Append('\r');
                else if (esc == 't') sb.Append('\t');
                else if (esc == 'u' && i + 4 <= s.Length) {
                    int code;
                    if (int.TryParse(s.Substring(i, 4), System.Globalization.NumberStyles.HexNumber, null, out code))
                        sb.Append((char)code);
                    i += 4;
                }
            } else sb.Append(c);
        }
        return sb.ToString();
    }

    private static void SkipJsonValue(string s, ref int i) {
        if (i >= s.Length) return;
        char c = s[i];
        if (c == '{' || c == '[') {
            int depth = 0;
            while (i < s.Length) {
                char ch = s[i];
                if (ch == '"') { ReadJsonString(s, ref i); continue; }
                if (ch == '{' || ch == '[') depth++;
                else if (ch == '}' || ch == ']') { depth--; if (depth == 0) { i++; break; } }
                i++;
            }
        } else {
            while (i < s.Length && s[i] != ',' && s[i] != '}' && s[i] != ']' && !char.IsWhiteSpace(s[i])) i++;
        }
    }

    private class SseClient { public BlockingCollection<string> Queue = new BlockingCollection<string>(); public string Role; public string ClientId; }
    private class Room { public string Code; public string RawStateJson = "null"; public List<SseClient> Clients = new List<SseClient>(); }

    private static readonly object RoomsLock = new object();
    private static Dictionary<string, Room> Rooms = new Dictionary<string, Room>();
    private static string DefaultRoom = new Random().Next(1000, 9999).ToString();
    private static int ActivePort = 3000;
    private static string PublicRoot = "";

    private static Room GetOrCreateRoom(string code) {
        string clean = string.IsNullOrWhiteSpace(code) ? DefaultRoom : code.Trim();
        lock (RoomsLock) {
            Room r;
            if (!Rooms.TryGetValue(clean, out r)) {
                r = new Room { Code = clean };
                Rooms[clean] = r;
            }
            return r;
        }
    }

    private static int CountRemotes(Room r) {
        int n = 0;
        foreach (var c in r.Clients) if (c.Role == "remote") n++;
        return n;
    }

    private static long NowMs() {
        return (long)(DateTime.UtcNow - new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc)).TotalMilliseconds;
    }

    private static void Broadcast(Room r, string evType, string rawPayloadJson, string excludeId) {
        List<SseClient> targets;
        string msg;
        lock (RoomsLock) {
            int rem = CountRemotes(r);
            msg = string.Format("data: {{\"type\":\"{0}\",\"payload\":{1},\"remotesCount\":{2},\"ts\":{3}}}\n\n",
                JsonEscape(evType), string.IsNullOrEmpty(rawPayloadJson) ? "null" : rawPayloadJson, rem, NowMs());
            targets = new List<SseClient>();
            foreach (var c in r.Clients) if (excludeId == null || c.ClientId != excludeId) targets.Add(c);
        }
        foreach (var t in targets) { try { t.Queue.Add(msg); } catch {} }
    }

    private static Dictionary<string, string> ParseQuery(string q) {
        var d = new Dictionary<string, string>();
        if (string.IsNullOrEmpty(q)) return d;
        foreach (string part in q.Split('&')) {
            if (string.IsNullOrEmpty(part)) continue;
            int eq = part.IndexOf('=');
            if (eq > 0) d[Uri.UnescapeDataString(part.Substring(0, eq))] = Uri.UnescapeDataString(part.Substring(eq + 1));
        }
        return d;
    }

    private static void HandleClient(object obj) {
        TcpClient tcp = (TcpClient)obj;
        try {
            NetworkStream ns = tcp.GetStream();
            List<byte> headerBytes = new List<byte>();
            int b;
            while ((b = ns.ReadByte()) != -1) {
                headerBytes.Add((byte)b);
                int cnt = headerBytes.Count;
                if (cnt >= 4 && headerBytes[cnt-4] == 13 && headerBytes[cnt-3] == 10 && headerBytes[cnt-2] == 13 && headerBytes[cnt-1] == 10)
                    break;
                if (cnt > 32768) return;
            }
            if (headerBytes.Count == 0) return;
            string headerText = Encoding.ASCII.GetString(headerBytes.ToArray());
            string[] lines = headerText.Split(new string[] { "\r\n" }, StringSplitOptions.None);
            string[] reqParts = lines[0].Split(' ');
            if (reqParts.Length < 2) return;
            string method = reqParts[0];
            string fullUrl = reqParts[1];

            int contentLen = 0;
            for (int i = 1; i < lines.Length; i++) {
                int colon = lines[i].IndexOf(':');
                if (colon > 0) {
                    string hk = lines[i].Substring(0, colon).Trim();
                    if (hk.Equals("Content-Length", StringComparison.OrdinalIgnoreCase))
                        int.TryParse(lines[i].Substring(colon + 1).Trim(), out contentLen);
                }
            }

            if (method == "OPTIONS") {
                byte[] opt = Encoding.ASCII.GetBytes("HTTP/1.1 204 No Content\r\nAccess-Control-Allow-Origin: *\r\nAccess-Control-Allow-Methods: GET, POST, OPTIONS\r\nAccess-Control-Allow-Headers: Content-Type\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
                ns.Write(opt, 0, opt.Length);
                return;
            }

            string pathOnly = fullUrl, queryStr = "";
            int qPos = fullUrl.IndexOf('?');
            if (qPos >= 0) { pathOnly = fullUrl.Substring(0, qPos); queryStr = fullUrl.Substring(qPos + 1); }
            var qs = ParseQuery(queryStr);

            if (method == "GET" && pathOnly == "/api/info") {
                var ips = GetLocalIPs();
                string roomCode = qs.ContainsKey("room") && !string.IsNullOrEmpty(qs["room"]) ? qs["room"] : DefaultRoom;
                string selIp = qs.ContainsKey("ip") && !string.IsNullOrEmpty(qs["ip"]) ? qs["ip"] : ips[0].Address;
                string remoteUrl = string.Format("http://{0}:{1}/?role=remote&room={2}", selIp, ActivePort, roomCode);
                string qrSvg = GenerateQrSvg(remoteUrl);
                Room r = GetOrCreateRoom(roomCode);
                int remN; lock (RoomsLock) { remN = CountRemotes(r); }

                StringBuilder ipsJson = new StringBuilder("[");
                for (int k = 0; k < ips.Count; k++) {
                    if (k > 0) ipsJson.Append(",");
                    ipsJson.AppendFormat("{{\"name\":\"{0}\",\"address\":\"{1}\",\"priority\":{2}}}",
                        JsonEscape(ips[k].Name), JsonEscape(ips[k].Address), ips[k].Priority);
                }
                ipsJson.Append("]");

                string jsonBody = string.Format(
                    "{{\"app\":\"darts-pub-club\",\"engine\":\"windows-native\",\"port\":{0},\"defaultRoom\":\"{1}\",\"room\":\"{2}\",\"ips\":{3},\"selectedIp\":\"{4}\",\"hostname\":\"{5}\",\"remoteUrl\":\"{6}\",\"qrSvg\":\"{7}\",\"remotesCount\":{8}}}",
                    ActivePort, JsonEscape(DefaultRoom), JsonEscape(roomCode), ipsJson.ToString(),
                    JsonEscape(selIp), JsonEscape(Dns.GetHostName()), JsonEscape(remoteUrl), JsonEscape(qrSvg), remN
                );
                byte[] bodyBytes = Encoding.UTF8.GetBytes(jsonBody);
                byte[] hdr = Encoding.ASCII.GetBytes("HTTP/1.1 200 OK\r\nAccess-Control-Allow-Origin: *\r\nContent-Type: application/json; charset=utf-8\r\nCache-Control: no-store\r\nContent-Length: " + bodyBytes.Length + "\r\nConnection: close\r\n\r\n");
                ns.Write(hdr, 0, hdr.Length);
                ns.Write(bodyBytes, 0, bodyBytes.Length);
                return;
            }

            if (method == "GET" && pathOnly == "/api/events") {
                string roomCode = qs.ContainsKey("room") && !string.IsNullOrEmpty(qs["room"]) ? qs["room"] : DefaultRoom;
                string role = qs.ContainsKey("role") ? qs["role"] : "host";
                string clientId = qs.ContainsKey("clientId") ? qs["clientId"] : Guid.NewGuid().ToString();
                Room r = GetOrCreateRoom(roomCode);
                SseClient client = new SseClient { Role = role, ClientId = clientId };
                string initMsg;
                lock (RoomsLock) {
                    r.Clients.Add(client);
                    initMsg = string.Format("data: {{\"type\":\"INIT\",\"payload\":{0},\"room\":\"{1}\",\"remotesCount\":{2}}}\n\n",
                        r.RawStateJson, JsonEscape(roomCode), CountRemotes(r));
                }

                byte[] hdr = Encoding.ASCII.GetBytes("HTTP/1.1 200 OK\r\nAccess-Control-Allow-Origin: *\r\nContent-Type: text/event-stream; charset=utf-8\r\nCache-Control: no-cache, no-transform\r\nConnection: keep-alive\r\nX-Accel-Buffering: no\r\n\r\n");
                ns.Write(hdr, 0, hdr.Length);
                byte[] initBytes = Encoding.UTF8.GetBytes(initMsg);
                ns.Write(initBytes, 0, initBytes.Length);
                ns.Flush();

                Broadcast(r, "PRESENCE", string.Format("{{\"role\":\"{0}\",\"event\":\"joined\"}}", JsonEscape(role)), clientId);

                try {
                    while (true) {
                        string chunk;
                        if (client.Queue.TryTake(out chunk, 20000)) {
                            byte[] cb = Encoding.UTF8.GetBytes(chunk);
                            ns.Write(cb, 0, cb.Length);
                            ns.Flush();
                        } else {
                            byte[] ping = Encoding.ASCII.GetBytes(": ping\n\n");
                            ns.Write(ping, 0, ping.Length);
                            ns.Flush();
                        }
                    }
                } catch {} finally {
                    lock (RoomsLock) { r.Clients.Remove(client); }
                    Broadcast(r, "PRESENCE", string.Format("{{\"role\":\"{0}\",\"event\":\"left\"}}", JsonEscape(role)), null);
                }
                return;
            }

            if (method == "POST" && pathOnly == "/api/message") {
                int toRead = Math.Min(contentLen, 10 * 1024 * 1024);
                byte[] buf = new byte[toRead];
                int readTotal = 0;
                while (readTotal < toRead) {
                    int got = ns.Read(buf, readTotal, toRead - readTotal);
                    if (got <= 0) break;
                    readTotal += got;
                }
                string bodyStr = Encoding.UTF8.GetString(buf, 0, readTotal);
                string roomCode, clientId, msgType, rawPayload;
                ParseMessageJson(bodyStr, out roomCode, out clientId, out msgType, out rawPayload);
                Room r = GetOrCreateRoom(roomCode);

                if (msgType == "STATE_SYNC") {
                    lock (RoomsLock) { r.RawStateJson = string.IsNullOrEmpty(rawPayload) ? "null" : rawPayload; }
                    Broadcast(r, "STATE_SYNC", rawPayload, clientId);
                } else if (msgType == "REMOTE_ACTION") {
                    Broadcast(r, "REMOTE_ACTION", rawPayload, clientId);
                }

                int remN; lock (RoomsLock) { remN = CountRemotes(r); }
                byte[] resp = Encoding.UTF8.GetBytes("{\"ok\":true,\"remotesCount\":" + remN + "}");
                byte[] hdr = Encoding.ASCII.GetBytes("HTTP/1.1 200 OK\r\nAccess-Control-Allow-Origin: *\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: " + resp.Length + "\r\nConnection: close\r\n\r\n");
                ns.Write(hdr, 0, hdr.Length);
                ns.Write(resp, 0, resp.Length);
                return;
            }

            // Static file serving
            string rel = (pathOnly == "/" || string.IsNullOrEmpty(pathOnly)) ? "index.html" : pathOnly.TrimStart('/').Replace('/', Path.DirectorySeparatorChar);
            string fullFile = Path.GetFullPath(Path.Combine(PublicRoot, rel));
            if (!fullFile.StartsWith(PublicRoot, StringComparison.OrdinalIgnoreCase) || !File.Exists(fullFile))
                fullFile = Path.Combine(PublicRoot, "index.html");

            byte[] fileBytes = File.ReadAllBytes(fullFile);
            string ext = Path.GetExtension(fullFile).ToLowerInvariant();
            string mime = "application/octet-stream";
            if (ext == ".html") mime = "text/html; charset=utf-8";
            else if (ext == ".js") mime = "application/javascript; charset=utf-8";
            else if (ext == ".css") mime = "text/css; charset=utf-8";
            else if (ext == ".json") mime = "application/json; charset=utf-8";
            else if (ext == ".svg") mime = "image/svg+xml";
            else if (ext == ".png") mime = "image/png";

            byte[] fHdr = Encoding.ASCII.GetBytes("HTTP/1.1 200 OK\r\nAccess-Control-Allow-Origin: *\r\nContent-Type: " + mime + "\r\nContent-Length: " + fileBytes.Length + "\r\nConnection: close\r\n\r\n");
            ns.Write(fHdr, 0, fHdr.Length);
            ns.Write(fileBytes, 0, fileBytes.Length);
        } catch {} finally {
            try { tcp.Close(); } catch {}
        }
    }

    public static void StartServer(string publicDir, int startPort) {
        PublicRoot = Path.GetFullPath(publicDir);

        // Verifie si une instance Darts Pub Club tourne deja sur startPort
        try {
            HttpWebRequest probe = (HttpWebRequest)WebRequest.Create("http://127.0.0.1:" + startPort + "/api/info");
            probe.Timeout = 500;
            using (HttpWebResponse resp = (HttpWebResponse)probe.GetResponse()) {
                using (StreamReader sr = new StreamReader(resp.GetResponseStream())) {
                    string txt = sr.ReadToEnd();
                    if (txt.Contains("defaultRoom") && txt.Contains("qrSvg")) {
                        string existingUrl = "http://localhost:" + startPort + "/?role=host";
                        Console.WriteLine("🎯 Darts Pub Club est deja actif ! Reouverture du navigateur...");
                        Process.Start(new ProcessStartInfo(existingUrl) { UseShellExecute = true });
                        return;
                    }
                }
            }
        } catch {}

        TcpListener listener = null;
        for (int p = startPort; p <= startPort + 10; p++) {
            try {
                listener = new TcpListener(IPAddress.Any, p);
                listener.Start();
                ActivePort = p;
                break;
            } catch { listener = null; }
        }
        if (listener == null) {
            Console.WriteLine("Impossible d'ouvrir un port local entre 3000 et 3010.");
            return;
        }

        var ips = GetLocalIPs();
        string hostUrl = "http://localhost:" + ActivePort + "/?role=host&room=" + DefaultRoom;
        string iphoneUrl = "http://" + ips[0].Address + ":" + ActivePort + "/?role=remote&room=" + DefaultRoom;

        Console.WriteLine("");
        Console.WriteLine("============================================================");
        Console.WriteLine("   DARTS PUB CLUB v16 - SERVEUR WI-FI ACTIF (NATIF WINDOWS)");
        Console.WriteLine("============================================================");
        Console.WriteLine("   Grand Ecran PC             : " + hostUrl);
        Console.WriteLine("   Telecommande iPhone Wi-Fi  : " + iphoneUrl);
        Console.WriteLine("   Code Salon actif           : " + DefaultRoom);
        Console.WriteLine("------------------------------------------------------------");
        Console.WriteLine("   Scanne le QR Code a l'ecran avec ton iPhone en Wi-Fi !");
        Console.WriteLine("   (Garde cette fenetre ouverte pendant votre partie)");
        Console.WriteLine("============================================================");
        Console.WriteLine("");

        try { Process.Start(new ProcessStartInfo(hostUrl) { UseShellExecute = true }); } catch {}

        while (true) {
            TcpClient client = listener.AcceptTcpClient();
            ThreadPool.QueueUserWorkItem(HandleClient, client);
        }
    }
}
"@

Add-Type -TypeDefinition $CSharpSource -Language CSharp
[DartsNativeServer]::StartServer($PublicDir, 3000)
