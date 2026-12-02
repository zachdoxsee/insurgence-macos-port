# devtools.rb - porting aids, loaded by scripts/preload/insurgence_port.rb only
# when the INSURGENCE_DEVTOOLS environment variable is set. Inert otherwise.
#
#   INSURGENCE_DEVTOOLS=1             enable
#   INSURGENCE_SNAP_DIR=dir           save the screen as dir/snap_NNNNN.png
#   INSURGENCE_SNAP_EVERY=frames      ... every N frames (default 120)
#   INSURGENCE_KEYS="f:key,f:key..."  scripted input: at frame f, hold Win32
#                                     virtual key `key` (hex like 0x0D, or
#                                     RETURN/X/Z/C/UP/DOWN/LEFT/RIGHT/ESC) for
#                                     6 frames. Lets a test run walk past menus.
#   INSURGENCE_QUIT_AT=frame          exit cleanly at this frame
#   INSURGENCE_EVAL="frame:code"      evaluate Ruby at that frame, print result
#                                     (several: "f1:code;;;f2:code")
#
# Snapshots use mkxp-z's native Graphics.snap_to_bitmap, captured by
# scripts/preload/insurgence_port.rb before the game scripts replace it.

module InsurgenceDevtools
  VK = { "RETURN" => 0x0D, "ESC" => 0x1B, "X" => 0x58, "Z" => 0x5A, "C" => 0x43,
         "UP" => 0x26, "DOWN" => 0x28, "LEFT" => 0x25, "RIGHT" => 0x27, "SHIFT" => 0x10 }
  HOLD = 6

  @frame = 0
  @snap_dir = ENV["INSURGENCE_SNAP_DIR"]
  @snap_every = (ENV["INSURGENCE_SNAP_EVERY"] || "120").to_i
  @quit_at = ENV["INSURGENCE_QUIT_AT"] && ENV["INSURGENCE_QUIT_AT"].to_i
  # INSURGENCE_EVAL="frame:ruby code" - evaluate at that frame, print the result.
  # Several entries can be separated by ";;;".
  @evals = (ENV["INSURGENCE_EVAL"] || "").split(";;;").map { |e| f, c = e.split(":", 2); [f.to_i, c] }
  @keys = (ENV["INSURGENCE_KEYS"] || "").split(",").map do |pair|
    f, k = pair.split(":", 2)
    [f.to_i, VK[k.to_s.upcase] || Integer(k)]
  end

  class << self
    attr_reader :frame

    def held?(vk)
      @keys.any? { |f, k| k == vk && @frame >= f && @frame < f + HOLD }
    end

    def tick
      @frame += 1
      if @snap_dir && @snap_every > 0 && @frame % @snap_every == 0
        snap(format("snap_%05d.png", @frame))
      end
      @evals.each do |eval_at, eval_code|
        next unless @frame == eval_at
        @eval_code = eval_code
        r = begin
              TOPLEVEL_BINDING.eval(@eval_code).inspect
            rescue Exception => e # SyntaxError/ScriptError too
              "#{e.class}: #{e.message}\n    " + (e.backtrace || []).first(10).join("\n    ")
            end
        $stderr.puts "[devtools] eval @#{eval_at}: #{r}"
      end
      if @quit_at && @frame >= @quit_at
        $stderr.puts "[devtools] quitting at frame #{@frame}"
        exit
      end
    end

    def snap(name)
      bmp = Graphics.insurgence_native_snap_to_bitmap
      bmp.to_file(File.join(@snap_dir, name))
      bmp.dispose
    rescue => e
      $stderr.puts "[devtools] snapshot failed: #{e.class}: #{e.message}"
    end
  end
end

module Graphics
  class << self
    alias_method :insurgence_devtools_update, :update
    def update(*args)
      insurgence_devtools_update(*args)
      InsurgenceDevtools.tick
    end
  end
end

# Scripted key presses on top of win32_wrap's keyboard emulation.
alias insurgence_devtools_common_keystate common_keystate
def common_keystate(vkey)
  return 1 if InsurgenceDevtools.held?(vkey)
  insurgence_devtools_common_keystate(vkey)
end

$stderr.puts "[devtools] enabled (snap_dir=#{ENV['INSURGENCE_SNAP_DIR'].inspect}, keys=#{ENV['INSURGENCE_KEYS'].inspect})"
