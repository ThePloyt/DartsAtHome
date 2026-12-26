#!/usr/bin/env ruby
# frozen_string_literal: true
# DARTS PUB CLUB v16 - Serveur Local Natif macOS / Linux (Ruby Standard Library)
# Zero installation requise sur Mac (/usr/bin/ruby inclus par defaut dans macOS !)

require 'socket'
require 'json'
require 'uri'
require 'net/http'

BASE_DIR = File.expand_path(__dir__)
PUBLIC_DIR = File.join(BASE_DIR, 'public')
DEFAULT_PORT = (ENV['PORT'] || '3000').to_i

# --- 1. Detection des adresses IP locales ---
def get_local_ips
  candidates = []
  seen = {}

  [['192.168.1.1', 'Reseau Principal Box', 1], ['8.8.8.8', 'Interface Locale', 2]].each do |dest, label, prio|
    begin
      UDPSocket.open do |s|
        s.connect(dest, 80)
        ip = s.addr.last
        if ip && !ip.start_with?('127.') && !ip.start_with?('169.254.') && !seen[ip]
          seen[ip] = true
          candidates << { 'name' => label, 'address' => ip, 'priority' => prio }
        end
      end
    rescue StandardError
      nil
    end
  end

  begin
    Socket.ip_address_list.each do |addr|
      next unless addr.ipv4? && !addr.ipv4_loopback?
      ip = addr.ip_address
      next if ip.start_with?('169.254.') || seen[ip]
      seen[ip] = true
      prio = ip.start_with?('192.168.1.') ? 3 : (ip.start_with?('192.168.') ? 4 : 7)
      candidates << { 'name' => "Carte (#{ip})", 'address' => ip, 'priority' => prio }
    end
  rescue StandardError
    nil
  end

  candidates.sort_by! { |c| c['priority'] }
  candidates << { 'name' => 'Localhost', 'address' => '127.0.0.1', 'priority' => 99 } if candidates.empty?
  candidates
end

# --- 2. Generateur QR Code SVG 100% Hors-Ligne (Reed-Solomon ECC Level L, v1..6) ---
QR_VERSIONS_L = {
  1 => [21, 19, 7, 1, []],
  2 => [25, 34, 10, 1, [6, 18]],
  3 => [29, 55, 15, 1, [6, 22]],
  4 => [33, 80, 20, 1, [6, 26]],
  5 => [37, 108, 26, 1, [6, 30]],
  6 => [41, 136, 18, 2, [6, 34]]
}.freeze

GF_EXP = Array.new(512, 0)
GF_LOG = Array.new(256, 0)
begin
  x = 1
  255.times do |i|
    GF_EXP[i] = x
    GF_EXP[i + 255] = x
    GF_LOG[x] = i
    x <<= 1
    x ^= 0x11d if (x & 0x100) != 0
  end
end

def gf_mul(x, y)
  return 0 if x == 0 || y == 0
  GF_EXP[(GF_LOG[x] + GF_LOG[y]) % 255]
end

def rs_encode(data, nsym)
  g = [1]
  nsym.times do |i|
    ng = Array.new(g.length + 1, 0)
    root = GF_EXP[i]
    g.each_with_index do |gv, j|
      ng[j] ^= gv
      ng[j + 1] ^= gf_mul(gv, root)
    end
    g = ng
  end
  res = data.dup + Array.new(nsym, 0)
  data.length.times do |i|
    coef = res[i]
    next if coef == 0
    (1...g.length).each do |j|
      res[i + j] ^= gf_mul(g[j], coef)
    end
  end
  res[data.length, nsym]
end

def generate_qr_svg(text)
  raw = text.encode('UTF-8').bytes
  ver = 1
  ver += 1 while ver <= 6 && (raw.length + 2 > QR_VERSIONS_L[ver][1])
  raise 'QR too long' if ver > 6
  size, cap, ecc_len, blocks, align = QR_VERSIONS_L[ver]

  bits = [0, 1, 0, 0]
  7.downto(0) { |i| bits << ((raw.length >> i) & 1) }
  raw.each { |b| 7.downto(0) { |i| bits << ((b >> i) & 1) } }
  term = [4, cap * 8 - bits.length].min
  term.times { bits << 0 }
  bits << 0 while (bits.length % 8) != 0

  codewords = []
  (0...bits.length).step(8) do |i|
    val = 0
    8.times { |j| val = (val << 1) | bits[i + j] }
    codewords << val
  end
  pads = [0xec, 0x11]
  pidx = 0
  while codewords.length < cap
    codewords << pads[pidx % 2]
    pidx += 1
  end

  block_size = cap / blocks
  data_blocks = []
  ecc_blocks = []
  blocks.times do |b|
    db = codewords[b * block_size, block_size]
    data_blocks << db
    ecc_blocks << rs_encode(db, ecc_len)
  end

  final_bytes = []
  block_size.times { |i| blocks.times { |b| final_bytes << data_blocks[b][i] } }
  ecc_len.times { |i| blocks.times { |b| final_bytes << ecc_blocks[b][i] } }

  grid = Array.new(size) { Array.new(size, 0) }
  is_func = Array.new(size) { Array.new(size, false) }

  set_func = lambda do |r, c, val|
    if r >= 0 && r < size && c >= 0 && c < size
      grid[r][c] = val ? 1 : 0
      is_func[r][c] = true
    end
  end

  draw_finder = lambda do |r0, c0|
    (-1..7).each do |dr|
      (-1..7).each do |dc|
        r = r0 + dr
        c = c0 + dc
        next unless r >= 0 && r < size && c >= 0 && c < size
        in_outer = dr >= 0 && dr <= 6 && dc >= 0 && dc <= 6
        border = dr == 0 || dr == 6 || dc == 0 || dc == 6
        center = dr >= 2 && dr <= 4 && dc >= 2 && dc <= 4
        set_func.call(r, c, in_outer && (border || center))
      end
    end
  end

  draw_finder.call(0, 0)
  draw_finder.call(0, size - 7)
  draw_finder.call(size - 7, 0)

  align.each do |ar|
    align.each do |ac|
      next if (ar == 6 && ac == 6) || (ar == 6 && ac == size - 7) || (ar == size - 7 && ac == 6)
      (-2..2).each do |dr|
        (-2..2).each do |dc|
          set_func.call(ar + dr, ac + dc, dr.abs == 2 || dc.abs == 2 || (dr == 0 && dc == 0))
        end
      end
    end
  end

  (8...(size - 8)).each do |i|
    set_func.call(6, i, i.even?)
    set_func.call(i, 6, i.even?)
  end

  set_func.call(size - 8, 8, true)
  9.times do |i|
    set_func.call(8, i, false) unless is_func[8][i]
    set_func.call(i, 8, false) unless is_func[i][8]
  end
  8.times do |i|
    set_func.call(8, size - 1 - i, false) unless is_func[8][size - 1 - i]
    set_func.call(size - 1 - i, 8, false) unless is_func[size - 1 - i][8]
  end

  all_bits = []
  final_bytes.each { |byte| 7.downto(0) { |i| all_bits << ((byte >> i) & 1) } }

  bit_idx = 0
  up = true
  col = size - 1
  while col > 0
    col -= 1 if col == 6
    size.times do |step|
      r = up ? (size - 1 - step) : step
      [0, -1].each do |dc|
        c = col + dc
        next if is_func[r][c]
        b = bit_idx < all_bits.length ? all_bits[bit_idx] : 0
        bit_idx += 1
        b ^= 1 if ((r + c) % 2) == 0
        grid[r][c] = b
      end
    end
    up = !up
    col -= 2
  end

  fmt_data = (0b01 << 3) | 0b000
  rem = fmt_data << 10
  14.downto(10) { |i| rem ^= (0x537 << (i - 10)) if ((rem >> i) & 1) == 1 }
  fmt = ((fmt_data << 10) | rem) ^ 0x5412

  tl_coords = [
    [8,0],[8,1],[8,2],[8,3],[8,4],[8,5],[8,7],[8,8],
    [7,8],[5,8],[4,8],[3,8],[2,8],[1,8],[0,8]
  ]
  tl_coords.each_with_index { |(r, c), i| grid[r][c] = (fmt >> (14 - i)) & 1 }
  7.times { |i| grid[size - 1 - i][8] = (fmt >> (14 - i)) & 1 }
  (7...15).each { |i| grid[8][size - 15 + i] = (fmt >> (14 - i)) & 1 }

  margin = 3
  total = size + margin * 2
  rects = +''
  size.times do |r|
    size.times do |c|
      rects << %(<rect x="#{c + margin}" y="#{r + margin}" width="1" height="1" fill="#18120B"/>) if grid[r][c] == 1
    end
  end
  %(<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 #{total} #{total}" shape-rendering="crispEdges"><rect width="#{total}" height="#{total}" rx="2" fill="#FFFDF7"/>#{rects}</svg>)
end

# --- 3. Salons SSE Temps Reel ---
ROOMS_MUTEX = Mutex.new
ROOMS = {}
DEFAULT_ROOM = rand(1000..9999).to_s

def get_or_create_room(code)
  clean = (code.nil? || code.strip.empty?) ? DEFAULT_ROOM : code.strip
  ROOMS_MUTEX.synchronize do
    ROOMS[clean] ||= { code: clean, state: nil, clients: [] }
  end
end

def count_remotes(room)
  room[:clients].count { |c| c[:role] == 'remote' }
end

def broadcast_to_room(room, ev_type, payload, exclude_id = nil)
  msg_str = nil
  targets = []
  ROOMS_MUTEX.synchronize do
    rem_n = count_remotes(room)
    msg_str = "data: #{JSON.generate({ type: ev_type, payload: payload, remotesCount: rem_n, ts: (Time.now.to_f * 1000).to_i })}\n\n"
    targets = room[:clients].reject { |c| exclude_id && c[:clientId] == exclude_id }
  end
  targets.each { |c| c[:queue].push(msg_str) }
end

MIME_TYPES = {
  '.html' => 'text/html; charset=utf-8',
  '.js'   => 'application/javascript; charset=utf-8',
  '.css'  => 'text/css; charset=utf-8',
  '.json' => 'application/json; charset=utf-8',
  '.svg'  => 'image/svg+xml',
  '.png'  => 'image/png',
  '.ico'  => 'image/x-icon'
}.freeze

def check_already_running(port)
  uri = URI("http://127.0.0.1:#{port}/api/info")
  http = Net::HTTP.new(uri.host, uri.port)
  http.open_timeout = 0.5
  http.read_timeout = 0.5
  res = http.get(uri.request_uri)
  if res.code == '200'
    info = JSON.parse(res.body)
    return info if info['defaultRoom'] && info['qrSvg']
  end
  nil
rescue StandardError
  nil
end

existing = check_already_running(DEFAULT_PORT)
if existing
  url = "http://localhost:#{DEFAULT_PORT}/?role=host&room=#{existing['defaultRoom']}"
  puts "🎯 Darts Pub Club est deja actif ! Reouverture de #{url} ..."
  system('open', url) if RUBY_PLATFORM.include?('darwin') && !ENV['NO_OPEN']
  exit 0
end

server = nil
active_port = DEFAULT_PORT
(DEFAULT_PORT..(DEFAULT_PORT + 10)).each do |p|
  begin
    server = TCPServer.new('0.0.0.0', p)
    active_port = p
    break
  rescue Errno::EADDRINUSE, Errno::EACCES
    next
  end
end

if server.nil?
  warn '❌ Impossible d\'ouvrir un port local entre 3000 et 3010.'
  exit 1
end

# Thread ping SSE toutes les 20s
Thread.new do
  loop do
    sleep 20
    ROOMS_MUTEX.synchronize do
      ROOMS.each_value do |room|
        room[:clients].each { |c| c[:queue].push(": ping\n\n") }
      end
    end
  end
end

def handle_client(sock, active_port)
  req_line = sock.gets
  return unless req_line
  method, full_path, = req_line.strip.split(' ', 3)
  return unless method && full_path

  headers = {}
  while (line = sock.gets)
    line = line.strip
    break if line.empty?
    k, v = line.split(':', 2)
    headers[k.downcase] = v.strip if k && v
  end

  if method == 'OPTIONS'
    sock.write("HTTP/1.1 204 No Content\r\nAccess-Control-Allow-Origin: *\r\nAccess-Control-Allow-Methods: GET, POST, OPTIONS\r\nAccess-Control-Allow-Headers: Content-Type\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
    return
  end

  path_part, query_part = full_path.split('?', 2)
  params = query_part ? URI.decode_www_form(query_part).to_h : {}

  if method == 'GET' && path_part == '/api/info'
    ips = get_local_ips
    room_code = params['room'] || DEFAULT_ROOM
    selected_ip = params['ip'] || ips[0]['address']
    remote_url = "http://#{selected_ip}:#{active_port}/?role=remote&room=#{room_code}"
    qr_svg = (generate_qr_svg(remote_url) rescue '')
    room = get_or_create_room(room_code)
    rem_n = ROOMS_MUTEX.synchronize { count_remotes(room) }
    body = JSON.generate({
      app: 'darts-pub-club',
      engine: 'ruby',
      port: active_port,
      defaultRoom: DEFAULT_ROOM,
      room: room_code,
      ips: ips,
      selectedIp: selected_ip,
      hostname: Socket.gethostname,
      remoteUrl: remote_url,
      qrSvg: qr_svg,
      remotesCount: rem_n
    })
    sock.write("HTTP/1.1 200 OK\r\nAccess-Control-Allow-Origin: *\r\nContent-Type: application/json; charset=utf-8\r\nCache-Control: no-store\r\nContent-Length: #{body.bytesize}\r\nConnection: close\r\n\r\n#{body}")
    return
  end

  if method == 'GET' && path_part == '/api/events'
    room_code = params['room'] || DEFAULT_ROOM
    role = params['role'] || 'host'
    client_id = params['clientId'] || rand.to_s
    room = get_or_create_room(room_code)
    q = Queue.new
    client_obj = { queue: q, role: role, clientId: client_id }

    init_json = nil
    ROOMS_MUTEX.synchronize do
      room[:clients] << client_obj
      init_json = JSON.generate({ type: 'INIT', payload: room[:state], room: room_code, remotesCount: count_remotes(room) })
    end

    sock.write("HTTP/1.1 200 OK\r\nAccess-Control-Allow-Origin: *\r\nContent-Type: text/event-stream; charset=utf-8\r\nCache-Control: no-cache, no-transform\r\nConnection: keep-alive\r\nX-Accel-Buffering: no\r\n\r\ndata: #{init_json}\n\n")
    sock.flush
    broadcast_to_room(room, 'PRESENCE', { role: role, event: 'joined' }, client_id)

    begin
      loop do
        chunk = q.pop
        sock.write(chunk)
        sock.flush
      end
    rescue StandardError
      nil
    ensure
      ROOMS_MUTEX.synchronize { room[:clients].delete(client_obj) }
      broadcast_to_room(room, 'PRESENCE', { role: role, event: 'left' })
    end
    return
  end

  if method == 'POST' && path_part == '/api/message'
    len = (headers['content-length'] || '0').to_i
    raw_body = len > 0 ? sock.read([len, 10 * 1024 * 1024].min) : '{}'
    data = JSON.parse(raw_body || '{}')
    room_code = data['room'] || DEFAULT_ROOM
    room = get_or_create_room(room_code)
    if data['type'] == 'STATE_SYNC'
      ROOMS_MUTEX.synchronize { room[:state] = data['payload'] }
      broadcast_to_room(room, 'STATE_SYNC', data['payload'], data['clientId'])
    elsif data['type'] == 'REMOTE_ACTION'
      broadcast_to_room(room, 'REMOTE_ACTION', data['payload'], data['clientId'])
    end
    rem_n = ROOMS_MUTEX.synchronize { count_remotes(room) }
    resp = JSON.generate({ ok: true, remotesCount: rem_n })
    sock.write("HTTP/1.1 200 OK\r\nAccess-Control-Allow-Origin: *\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: #{resp.bytesize}\r\nConnection: close\r\n\r\n#{resp}")
    return
  end

  # Static files
  rel = (path_part == '/' || path_part.empty?) ? 'index.html' : path_part.sub(%r{^/+}, '')
  safe_path = File.expand_path(rel, PUBLIC_DIR)
  safe_path = File.join(PUBLIC_DIR, 'index.html') unless safe_path.start_with?(PUBLIC_DIR) && File.file?(safe_path)
  content = File.binread(safe_path)
  ctype = MIME_TYPES[File.extname(safe_path).downcase] || 'application/octet-stream'
  sock.write("HTTP/1.1 200 OK\r\nAccess-Control-Allow-Origin: *\r\nContent-Type: #{ctype}\r\nContent-Length: #{content.bytesize}\r\nConnection: close\r\n\r\n")
  sock.write(content)
rescue StandardError
  nil
ensure
  sock.close rescue nil
end

ips = get_local_ips
main_ip = ips[0]['address']
host_url = "http://localhost:#{active_port}/?role=host&room=#{DEFAULT_ROOM}"
iphone_url = "http://#{main_ip}:#{active_port}/?role=remote&room=#{DEFAULT_ROOM}"

puts "\n============================================================"
puts '   🎯 DARTS PUB CLUB v16 - SERVEUR WI-FI ACTIF (NATIF MAC)'
puts '============================================================'
puts " 🖥️  Grand Ecran Mac           : #{host_url}"
puts " 📱 Telecommande iPhone Wi-Fi : #{iphone_url}"
puts " 🔑 Code Salon actif          : #{DEFAULT_ROOM}"
puts '------------------------------------------------------------'
puts ' 💡 Scanne le QR Code a l\'ecran avec ton iPhone en Wi-Fi.'
puts '    (Garde cette fenetre ouverte pendant la partie)'
puts "============================================================\n"

if !ENV['NO_OPEN']
  Thread.new do
    sleep 0.4
    if RUBY_PLATFORM.include?('darwin')
      system('open', host_url)
    else
      system('xdg-open', host_url)
    end
  end
end

trap('INT') do
  puts "\n👋 Fermeture du serveur Darts Pub Club. A bientot !"
  exit 0
end

loop do
  client = server.accept
  Thread.new(client) { |c| handle_client(c, active_port) }
end
