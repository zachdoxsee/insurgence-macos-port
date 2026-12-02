# scripts_unpack.rb - explode Data/Scripts.rxdata into one .rb file per script.
#
#   ruby port_tools/scripts_unpack.rb [Data/Scripts.rxdata] [scripts_src]
#
# Scripts.rxdata is a Marshal'd Array of [id, name, zlib-deflated source].
# Output:
#   scripts_src/NNN_Name.rb   - source of script NNN (NNN = mkxp-z's script index,
#                               the "062" in "062:AudioUtilities" error messages)
#   scripts_src/_index.txt    - order, original id and exact name of every script,
#                               so scripts_pack.rb can rebuild the array faithfully
#
# CRLF line endings are converted to LF. Ruby's lexer (1.8 and 3.x alike)
# already reads "\r\n" as "\n" everywhere, string literals included, so this
# does not change behaviour - it just makes the files diff/edit cleanly.
# Source bytes are otherwise written untouched.

require "zlib"
require "fileutils"

src = ARGV[0] || "Data/Scripts.rxdata"
out = ARGV[1] || "scripts_src"

scripts = Marshal.load(File.binread(src))
abort "#{out} already exists; refusing to overwrite edited sources" if File.exist?(out)
FileUtils.mkdir_p(out)

index = []
scripts.each_with_index do |(id, name, deflated), i|
  code = Zlib::Inflate.inflate(deflated).b.gsub("\r\n", "\n")
  safe = name.b.gsub(/[^A-Za-z0-9_.\-]+/n, "_").sub(/\A_+/, "").sub(/_+\z/, "")
  safe = "unnamed" if safe.empty?
  file = format("%03d_%s.rb", i, safe)
  File.binwrite(File.join(out, file), code)
  # String#dump escapes any non-ASCII/control bytes; scripts_pack undumps it.
  index << [id, file, name.b.dump].join("\t")
end

File.binwrite(File.join(out, "_index.txt"),
  "# id<TAB>file<TAB>name (String#dump form). Order of lines = script order.\n" +
  index.join("\n") + "\n")
puts "unpacked #{scripts.size} scripts into #{out}/"
