# make_patch.rb - write patches/scripts.patch: the port's changes to the game's
# scripts, as a unified diff against the scripts in the original Game.rgssad.
#
#   /opt/homebrew/opt/ruby@3.2/bin/ruby port_tools/make_patch.rb [ARCHIVE]
#
# ARCHIVE defaults to Game.rgssad.disabled (or Game.rgssad). The original
# scripts are extracted to a temporary directory and compared with
# scripts_src/, so the repository only carries the changes, not the game.
# Apply with:  patch -p1 < patches/scripts.patch   (from the game folder)

require "tmpdir"
require "fileutils"

root = File.expand_path("..", __dir__)
archive = ARGV[0] || %w[Game.rgssad.disabled Game.rgssad].map { |f| File.join(root, f) }.find { |f| File.file?(f) }
abort "original Game.rgssad not found" unless archive && File.file?(archive)
ruby = RbConfig.ruby

Dir.mktmpdir("insurgence-patch") do |tmp|
  extracted = File.join(tmp, "extracted")
  system(ruby, File.join(__dir__, "rgssad_extract.rb"), archive, extracted, exception: true)
  FileUtils.mkdir_p(File.join(tmp, "a"))
  FileUtils.mkdir_p(File.join(tmp, "b"))
  system(ruby, File.join(__dir__, "scripts_unpack.rb"),
         File.join(extracted, "Data", "Scripts.rxdata"), File.join(tmp, "a", "scripts_src"), exception: true)
  FileUtils.cp_r(File.join(root, "scripts_src"), File.join(tmp, "b", "scripts_src"))
  diff = Dir.chdir(tmp) { IO.popen(["diff", "-ruN", "a/scripts_src", "b/scripts_src"], "rb", &:read) }
  out = File.join(root, "patches", "scripts.patch")
  FileUtils.mkdir_p(File.dirname(out))
  File.binwrite(out, diff)
  files = diff.scan(/^\+\+\+ b\/(\S+)/).size
  puts "wrote #{out} (#{files} files, #{diff.bytesize} bytes)"
end
