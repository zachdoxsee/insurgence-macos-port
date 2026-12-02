# scripts_pack.rb - rebuild Data/Scripts.rxdata from scripts_src/.
#
#   ruby port_tools/scripts_pack.rb [scripts_src] [Data/Scripts.rxdata]
#
# Reads scripts_src/_index.txt (written by scripts_unpack.rb) for script order,
# ids and names, deflates each .rb file and Marshal-dumps the array in the
# format RGSS/mkxp-z expects: [[id, name, zlib(source)], ...].
# Strings are dumped as binary (ASCII-8BIT), which marshals exactly like the
# encoding-less strings RPG Maker XP itself writes.

require "zlib"

src = ARGV[0] || "scripts_src"
out = ARGV[1] || "Data/Scripts.rxdata"

lines = File.binread(File.join(src, "_index.txt")).lines.map(&:chomp)
lines.reject! { |l| l.empty? || l.start_with?("#") }

scripts = lines.map do |line|
  id, file, dumped = line.split("\t", 3)
  name = dumped.undump.b
  code = File.binread(File.join(src, file)).b
  [Integer(id), name, Zlib::Deflate.deflate(code).b]
end

tmp = out + ".tmp"
File.binwrite(tmp, Marshal.dump(scripts))
File.rename(tmp, out)
puts "packed #{scripts.size} scripts into #{out}"
