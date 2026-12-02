# check_scripts.rb - compile every scripts_src/*.rb with the Ruby VM compiler.
#
#   /opt/homebrew/opt/ruby@3.2/bin/ruby port_tools/check_scripts.rb [scripts_src]
#
# Unlike `ruby -c` (parse only), RubyVM::InstructionSequence.compile also runs
# the compile phase, which is where Ruby 1.8-isms like `break`/`retry` outside a
# block/rescue are rejected ("Invalid break", "Invalid retry", ...).
# Scripts are compiled as UTF-8, the same way mkxp-z evaluates them.

dir = ARGV[0] || "scripts_src"
failures = 0
Dir[File.join(dir, "[0-9]*.rb")].sort.each do |path|
  src = File.binread(path).force_encoding("UTF-8")
  begin
    RubyVM::InstructionSequence.compile(src, File.basename(path), path, 1)
  rescue SyntaxError, ArgumentError, EncodingError => e
    failures += 1
    puts "=== #{File.basename(path)}"
    puts e.message.lines.first(8).join
  end
end
puts failures.zero? ? "all scripts compile" : "#{failures} script(s) failed to compile"
exit(failures.zero? ? 0 : 1)
