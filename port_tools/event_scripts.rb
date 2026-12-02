# event_scripts.rb - extract and compile-check the Ruby code embedded in event
# data (map events, common events, troop events).
#
#   /opt/homebrew/opt/ruby@3.2/bin/ruby port_tools/event_scripts.rb [out.txt]
#
# Collected snippets:
#   * Script commands       (code 355 + following 655/355 lines, joined the
#                            way Interpreter#command_355 joins them)
#   * Conditional branches  (code 111, type 12 = script condition)
#   * Move route scripts    (MoveCommand code 45, in Set Move Route commands
#                            and in event pages' autonomous move routes)
# Each snippet is compiled with the Ruby 3 compiler (as the Interpreter evals
# it); failures are listed first. The full dump goes to out.txt for grepping.

module RPG
  class Map; end
  class MapInfo; end
  class Event; class Page; class Condition; end; class Graphic; end; end; end
  class EventCommand; end
  class MoveRoute; end
  class MoveCommand; end
  class AudioFile; end
  class CommonEvent; end
  class Troop; class Member; end; class Page; class Condition; end; end; end
end
class Table; def self._load(_s) new end; end
class Color; def self._load(_s) new end; end
class Tone;  def self._load(_s) new end; end

def u(s)
  s.to_s.dup.force_encoding("UTF-8")
end

Snippet = Struct.new(:where, :kind, :code)

def scan_list(list, where, out)
  return unless list
  i = 0
  while i < list.size
    cmd = list[i]
    code = cmd.instance_variable_get(:@code)
    params = cmd.instance_variable_get(:@parameters) || []
    case code
    when 355
      lines = [u(params[0])]
      # Same rule as Interpreter#command_355: consecutive 355/655 commands form one script.
      while list[i + 1] && [655, 355].include?(list[i + 1].instance_variable_get(:@code))
        i += 1
        lines << u(list[i].instance_variable_get(:@parameters)[0])
      end
      out << Snippet.new("#{where} cmd##{i}", "script", lines.join("\n"))
    when 111
      out << Snippet.new("#{where} cmd##{i}", "condition", u(params[1])) if params[0] == 12
    when 209
      scan_route(params[1], "#{where} cmd##{i} move route", out)
    end
    i += 1
  end
end

def scan_route(route, where, out)
  return unless route
  (route.instance_variable_get(:@list) || []).each_with_index do |mc, j|
    next unless mc.instance_variable_get(:@code) == 45
    out << Snippet.new("#{where} step##{j}", "move script", u(mc.instance_variable_get(:@parameters)[0]))
  end
end

snippets = []
infos = Marshal.load(File.binread("Data/MapInfos.rxdata"))
Dir["Data/[Mm]ap[0-9]*.rxdata"].sort.each do |path|
  id = path[/\d+/].to_i
  map = Marshal.load(File.binread(path))
  name = infos[id] ? u(infos[id].instance_variable_get(:@name)) : "?"
  (map.instance_variable_get(:@events) || {}).sort.each do |eid, ev|
    (ev.instance_variable_get(:@pages) || []).each_with_index do |page, pi|
      where = "Map#{'%03d' % id} (#{name}) ev#{eid} '#{u(ev.instance_variable_get(:@name))}' p#{pi + 1}"
      scan_list(page.instance_variable_get(:@list), where, snippets)
      scan_route(page.instance_variable_get(:@move_route), "#{where} autonomous route", snippets)
    end
  end
end
(Marshal.load(File.binread("Data/CommonEvents.rxdata")) || []).each do |ce|
  next unless ce
  scan_list(ce.instance_variable_get(:@list), "CommonEvent#{ce.instance_variable_get(:@id)} '#{u(ce.instance_variable_get(:@name))}'", snippets)
end
(Marshal.load(File.binread("Data/Troops.rxdata")) || []).each do |tr|
  next unless tr
  (tr.instance_variable_get(:@pages) || []).each_with_index do |page, pi|
    scan_list(page.instance_variable_get(:@list), "Troop#{tr.instance_variable_get(:@id)} p#{pi + 1}", snippets)
  end
end

failures = []
snippets.each do |s|
  src = s.kind == "condition" ? "(#{s.code}\n)" : s.code
  begin
    RubyVM::InstructionSequence.compile(src, "event")
  rescue SyntaxError, ArgumentError, EncodingError => e
    failures << [s, e.message.lines.first(3).join]
  end
end

out = ARGV[0] || "port_tools/event_scripts.txt"
File.open(out, "w") do |f|
  snippets.each { |s| f.puts "### #{s.where} [#{s.kind}]", s.code, "" }
end
puts "#{snippets.size} snippets (#{snippets.count { |s| s.kind == 'script' }} scripts, " \
     "#{snippets.count { |s| s.kind == 'condition' }} conditions, #{snippets.count { |s| s.kind == 'move script' }} move scripts) -> #{out}"
puts "#{failures.size} fail to compile under Ruby 3:"
failures.each { |s, msg| puts "--- #{s.where} [#{s.kind}]", s.code, "    => #{msg.strip}" }
