# rgssad_extract.rb - list or extract an RGSSAD v1 archive (RPG Maker XP).
#
#   ruby rgssad_extract.rb Game.rgssad --list
#   ruby rgssad_extract.rb Game.rgssad OUTPUT_DIR
#
# Format: "RGSSAD\0" + version byte (1), then repeated entries:
#   u32 name length, name bytes, u32 data size, data bytes
# Everything is XOR-encrypted with a rolling key starting at 0xDEADCAFE that
# advances key = key * 7 + 3 (mod 2**32) after every u32 / name byte. File data
# is decrypted with a copy of the key that advances once per 4-byte word.

require "fileutils"

MASK = 0xFFFFFFFF

def next_key(k)
  (k * 7 + 3) & MASK
end

def decrypt_data(data, key)
  words = data.size / 4
  ints = data.byteslice(0, words * 4).unpack("V*")
  ints.map! do |w|
    r = w ^ key
    key = next_key(key)
    r
  end
  out = ints.pack("V*")
  tail = data.byteslice(words * 4, data.size - words * 4)
  tail.each_byte.with_index do |b, i|
    out << (b ^ ((key >> (8 * i)) & 0xFF)).chr
  end
  out
end

def each_entry(path)
  File.open(path, "rb") do |f|
    magic = f.read(8)
    unless magic && magic.byteslice(0, 7) == "RGSSAD\0".b && magic.getbyte(7) == 1
      abort "#{path}: not an RGSSAD v1 archive"
    end
    key = 0xDEADCAFE
    loop do
      raw = f.read(4)
      break if raw.nil? || raw.empty?
      name_len = raw.unpack1("V") ^ key
      key = next_key(key)
      name = f.read(name_len).bytes.map { |b| r = b ^ (key & 0xFF); key = next_key(key); r }.pack("C*")
      size = f.read(4).unpack1("V") ^ key
      key = next_key(key)
      data_key = key
      data = f.read(size)
      yield name.tr("\\", "/"), data, data_key
    end
  end
end

archive, out_dir = ARGV
abort "usage: ruby rgssad_extract.rb ARCHIVE (--list | OUTPUT_DIR)" unless archive && out_dir

count = 0
bytes = 0
each_entry(archive) do |name, data, data_key|
  # Archive contents are untrusted: refuse absolute paths and traversal.
  if name.start_with?("/") || name.split("/").include?("..")
    abort "refusing unsafe path in archive: #{name.inspect}"
  end
  count += 1
  bytes += data.size
  if out_dir == "--list"
    puts "#{data.size}\t#{name}"
  else
    dest = File.join(out_dir, name)
    FileUtils.mkdir_p(File.dirname(dest))
    File.binwrite(dest, decrypt_data(data, data_key))
  end
end
warn "#{count} entries, #{bytes} bytes"
