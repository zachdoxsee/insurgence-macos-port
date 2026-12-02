# insurgence_port.rb - compatibility shim for running Pokemon Insurgence
# (RPG Maker XP / Pokemon Essentials, written for RGSS1's Ruby 1.8) on mkxp-z.
#
# Loaded by mkxp.json after win32_wrap.rb. It only emulates what the Windows /
# RGSS environment used to provide; game logic stays in Data/Scripts.rxdata.
# See PORT_NOTES.md for the reasoning behind each piece.

#==============================================================================
# Environment
#==============================================================================

# Scripts build temp paths from %TEMP% (GIF decoding, screenshots, wav files).
ENV["TEMP"] ||= (ENV["TMPDIR"] || "/tmp").chomp("/")

#==============================================================================
# Win32API emulation (extends win32_wrap.rb's Win32API_Impl lookup table)
#==============================================================================
# win32_wrap.rb looks up Win32API_Impl::<Dll>::<Func> (first letter upcased,
# ".dll" stripped) and calls #call(args). Anything not listed falls back to
# win32_wrap's tolerant stub (returns 0, logs once).
#
# The game window is represented by the fake handle 42, matching win32_wrap's
# FindWindowA/GetClientRect, and the game "thread" by FAKE_THREAD_ID.

module Win32API_Impl
  FAKE_HWND = 42
  FAKE_THREAD_ID = 1
  FAKE_PROCESS_ID = 1

  def self.write_bytes(buf, bytes)
    return unless buf.is_a?(String)
    bytes.each_byte.with_index { |b, i| buf.setbyte(i, b) if i < buf.bytesize }
  end

  def self.ret(value)
    Class.new { define_method(:call) { |_args| value } }
  end

  module Kernel32
    GetCurrentThreadId = Win32API_Impl.ret(Win32API_Impl::FAKE_THREAD_ID)
    GetCurrentProcess  = Win32API_Impl.ret(-1)      # pseudo-handle, as on Windows
    SetPriorityClass   = Win32API_Impl.ret(1)       # no-op
    LoadLibrary        = Win32API_Impl.ret(0)       # no Windows DLLs can load here
    FreeLibrary        = Win32API_Impl.ret(1)
    WriteProfileString = Win32API_Impl.ret(1)       # font install; no-op
    GetSystemPowerStatus = Win32API_Impl.ret(0)     # "unknown": no low-battery warning
    RtlMoveMemory      = Win32API_Impl.ret(0)       # no real pointers to copy from

    # GetPrivateProfileString(section, key, default, buffer, size, inifile)
    class GetPrivateProfileString
      def call(args)
        section, key, default, buf, size, file = args
        value = default.to_s
        path = file.to_s.tr("\\", "/")
        if key && File.file?(path)
          current = nil
          File.foreach(path, mode: "rb") do |line|
            line = line.strip
            if line =~ /\A\[(.*)\]\z/
              current = $1
            elsif current && current.casecmp?(section.to_s) && line.include?("=")
              k, v = line.split("=", 2)
              if k.strip.casecmp?(key.to_s)
                value = v.strip
                break
              end
            end
          end
        end
        value = value.b.byteslice(0, [size.to_i - 1, 0].max)
        Win32API_Impl.write_bytes(buf, value + "\0")
        value.bytesize
      end
    end
  end

  module User32
    GetForegroundWindow = Win32API_Impl.ret(Win32API_Impl::FAKE_HWND)
    SetWindowPos   = Win32API_Impl.ret(1)   # window size is handled by mkxp-z
    SetWindowLong  = Win32API_Impl.ret(0)
    ShowWindow     = Win32API_Impl.ret(1)
    RegisterHotKey = Win32API_Impl.ret(1)
    PostMessage    = Win32API_Impl.ret(1)
    SendMessage    = Win32API_Impl.ret(0)
    SetCapture     = Win32API_Impl.ret(0)
    ReleaseCapture = Win32API_Impl.ret(1)
    PeekMessage    = Win32API_Impl.ret(0)   # no pending messages
    ToUnicode      = Win32API_Impl.ret(0)   # text entry falls back to its A-Z/0-9 handling
    MapVirtualKey  = Win32API_Impl.ret(0)

    # GetWindowThreadProcessId(hwnd, out_pid) -> owning thread id
    class GetWindowThreadProcessId
      def call(args)
        return 0 unless args[0] == Win32API_Impl::FAKE_HWND
        Win32API_Impl.write_bytes(args[1], [Win32API_Impl::FAKE_PROCESS_ID].pack("l"))
        Win32API_Impl::FAKE_THREAD_ID
      end
    end

    # FindWindowEx(parent, child_after, class, title): only the game window exists.
    class FindWindowEx
      def call(args)
        (args[1] == 0 && args[2] == "RGSS Player") ? Win32API_Impl::FAKE_HWND : 0
      end
    end
    FindWindowExA = FindWindowEx

    class GetWindowRect
      def call(args)
        return 0 unless args[0] == Win32API_Impl::FAKE_HWND
        Win32API_Impl.write_bytes(args[1], [0, 0, Graphics.width, Graphics.height].pack("l4"))
        1
      end
    end

    class SetWindowTextA
      def call(args)
        System.window_title = args[1].to_s if args[0] == Win32API_Impl::FAKE_HWND
        1
      end
    end

    # GetSystemMetrics(SM_CXSCREEN=0 / SM_CYSCREEN=1)
    class GetSystemMetrics
      def call(args)
        case args[0]
        when 0 then Graphics.display_width
        when 1 then Graphics.display_height
        else 0
        end
      end
    end
  end

  module Advapi32
    # The registry is empty: every key lookup fails with ERROR_FILE_NOT_FOUND,
    # so MiniRegistry.get returns its default (no RTP paths, no font folder).
    RegOpenKeyExA    = Win32API_Impl.ret(2)
    RegQueryValueExA = Win32API_Impl.ret(2)
    RegCloseKey      = Win32API_Impl.ret(0)

    # GetUserName(buffer, in_out_size) - used for default name suggestions.
    class GetUserName
      def call(args)
        name = (System.user_name rescue "").to_s.b
        buf = args[0]
        return 0 if !buf.is_a?(String) || name.bytesize + 1 > buf.bytesize
        Win32API_Impl.write_bytes(buf, name + "\0")
        Win32API_Impl.write_bytes(args[1], [name.bytesize + 1].pack("V"))
        1
      end
    end
  end

  module Shell32
    # E_FAIL: no "Saved Games" known folder, so saves stay in the game folder
    # (the scripts' own fallback).
    SHGetKnownFolderPath       = Win32API_Impl.ret(-2147467259)
    SHGetSpecialFolderLocation = Win32API_Impl.ret(-2147467259)
    SHGetPathFromIDList        = Win32API_Impl.ret(0)
  end

  module Ole32
    CoTaskMemFree = Win32API_Impl.ret(0)
  end

  module Gdi32
    AddFontResource = Win32API_Impl.ret(0)
  end

  module Winmm
    # MCI (CD audio, .avi movies) and waveOut (generated tones) are unavailable.
    MciSendString     = Win32API_Impl.ret(263)   # MCIERR_INVALID_DEVICE_NAME
    MciGetErrorString = Win32API_Impl.ret(0)
    WaveOutGetNumDevs = Win32API_Impl.ret(0)
    WaveOutOpen       = Win32API_Impl.ret(6)     # MMSYSERR_NODRIVER
    WaveOutPrepareHeader   = Win32API_Impl.ret(6)
    WaveOutUnprepareHeader = Win32API_Impl.ret(6)
    WaveOutWrite      = Win32API_Impl.ret(6)
    WaveOutSetVolume  = Win32API_Impl.ret(6)
    WaveOutClose      = Win32API_Impl.ret(6)
  end

  # Winsock (online trade/battle/GTS server, Mystery Gift / HTTP downloads).
  # The scripts drive raw ws2_32 calls with pointers, which can't be emulated
  # here, so the network behaves as "down": socket()/connect()/... return -1
  # and WSAGetLastError reports ENETDOWN. Both socket layers (032 Sockets,
  # 185 Socket) then raise Errno::ENETDOWN, and their callers show the game's
  # own "Server is not online..." message / treat downloads as empty.
  module Ws2_32
    SOCKET_ERROR = -1
    %w[Socket Connect Bind Listen Accept Send Recv Select Setsockopt
       Closesocket Shutdown Gethostname].each do |f|
      const_set(f, Win32API_Impl.ret(SOCKET_ERROR))
    end
    Gethostbyname = Win32API_Impl.ret(0)   # NULL hostent
    Gethostbyaddr = Win32API_Impl.ret(0)
    Getservbyname = Win32API_Impl.ret(0)
    Inet_ntoa     = Win32API_Impl.ret(0)
    WSAGetLastError = Win32API_Impl.ret(Errno::ENETDOWN::Errno)

    # Byte-order helpers are pure functions; compute them like Windows (x86 LE).
    class Htons; def call(a) [a[0].to_i].pack("n").unpack1("v") end; end
    class Htonl; def call(a) [a[0].to_i].pack("N").unpack1("V") end; end
    class Inet_addr
      def call(a)
        parts = a[0].to_s.split(".")
        return -1 unless parts.size == 4 && parts.all? { |p| p =~ /\A\d+\z/ && p.to_i < 256 }
        parts.map(&:to_i).pack("C4").unpack1("V")
      end
    end
  end

  # Windows-only DLLs shipped with the game. Cosmetic features -> no-ops.
  module Rubyscreen   # screenshots (F8, snap_to_bitmap)
    TakeScreenshot = Win32API_Impl.ret(0)
    SwapRgb        = Win32API_Impl.ret(0)
  end

  module Gif          # animated GIF decoding
    GifToPngFiles         = Win32API_Impl.ret(0)
    GifToPngFilesInMemory = Win32API_Impl.ret(0)
    CopyDataString        = Win32API_Impl.ret(0)
    FreeDataString        = Win32API_Impl.ret(0)
  end
end

# Mouse buttons. The game replaces Input.update/press? with its own Win32
# GetAsyncKeyState polling (145:PokemonControls), so win32_wrap's answer for
# VK_LBUTTON etc. (which asks Input.press?(Input::MOUSELEFT)) would reach the
# game's keyboard-only press? and always be "up" - DexNav's mouse controls
# would never fire. Keep mkxp-z's native input state updated once per frame
# and answer mouse-button queries from it.
module Input
  class << self
    alias_method :insurgence_native_update, :update
    alias_method :insurgence_native_press?, :press?
  end
end

module Graphics
  class << self
    alias_method :insurgence_port_update, :update
    def update(*args)
      insurgence_port_update(*args)
      Input.insurgence_native_update
    end
  end
end

INSURGENCE_PORT_MOUSE_VK = { 0x01 => Input::MOUSELEFT, 0x02 => Input::MOUSERIGHT,
                             0x04 => Input::MOUSEMIDDLE }.freeze

# Screen capture as rubyscreen.dll did it: a grab of what the WINDOW shows.
# Used by 037:SpriteResizer's Graphics.snap_to_bitmap (screen-break / mosaic /
# zoom ... battle-intro transitions). mkxp-z's native snap_to_bitmap renders
# the current scene instead, which after Graphics.freeze may already be
# covered (pbBattleAnimation blacks out a viewport before transitioning). While
# frozen, the window shows the frame captured at freeze time - which is
# exactly what mkxp-z's freeze stores - so keep a copy of it.
module Graphics
  class << self
    alias_method :insurgence_native_snap_to_bitmap, :snap_to_bitmap
    alias_method :insurgence_port_freeze, :freeze
    alias_method :insurgence_port_transition, :transition

    def freeze(*args)
      @insurgence_frozen_frame.dispose if @insurgence_frozen_frame && !@insurgence_frozen_frame.disposed?
      @insurgence_frozen_frame = insurgence_native_snap_to_bitmap
      insurgence_port_freeze(*args)
    end

    def transition(*args)
      insurgence_port_transition(*args)
    ensure
      @insurgence_frozen_frame.dispose if @insurgence_frozen_frame && !@insurgence_frozen_frame.disposed?
      @insurgence_frozen_frame = nil
    end

    # The image currently shown in the game window, as a new Bitmap.
    def insurgence_window_snapshot
      if @insurgence_frozen_frame && !@insurgence_frozen_frame.disposed?
        @insurgence_frozen_frame.clone
      else
        insurgence_native_snap_to_bitmap
      end
    end
  end
end

alias insurgence_port_common_keystate common_keystate
def common_keystate(vkey)
  button = INSURGENCE_PORT_MOUSE_VK[vkey]
  return(Input.insurgence_native_press?(button) ? 1 : 0) if button
  insurgence_port_common_keystate(vkey)
end

class Win32API
  # win32_wrap turns the DLL name into a constant name; a path prefix such as
  # "./rubyscreen.dll" would raise NameError ("wrong constant name").
  alias_method :insurgence_port_initialize, :initialize
  def initialize(dll, func, *args)
    insurgence_port_initialize(File.basename(dll.to_s.tr("\\", "/")), func, *args)
  end
end

#==============================================================================
# RGSS semantics that differ in mkxp-z
#==============================================================================

class Bitmap
  # RGSS reports a failed image load as a StandardError (Errno::ENOENT /
  # RGSSError), and the scripts catch it with a bare `rescue` (e.g. an event
  # with no graphic loads "Graphics/Characters/" and falls back to a blank
  # bitmap). mkxp-z raises SDLError/PHYSFSError, which derive from Exception
  # and slip past bare rescues - translate them.
  alias_method :insurgence_port_initialize, :initialize
  def initialize(*args)
    insurgence_port_initialize(*args)
  rescue SDLError, PHYSFSError => e
    raise unless args.length == 1
    path = args[0].to_s
    if path.empty? || path.end_with?("/", "\\") || File.directory?(path)
      raise Errno::ENOENT, path
    end
    raise RGSSError, e.message
  end

  # RGSS's draw_text/text_size accept any object and call #to_s on it;
  # mkxp-z raises TypeError for non-Strings (e.g. an Integer amount).
  alias_method :insurgence_port_draw_text, :draw_text
  def draw_text(*args)
    i = args[0].is_a?(Rect) ? 1 : 4
    args[i] = args[i].to_s if args.length > i && !args[i].is_a?(String)
    insurgence_port_draw_text(*args)
  end

  alias_method :insurgence_port_text_size, :text_size
  def text_size(str)
    insurgence_port_text_size(str.is_a?(String) ? str : str.to_s)
  end
end

#==============================================================================
# RGSS script semantics
#==============================================================================

class Object
  # In RGSS, methods defined at the top level of a script section are PUBLIC;
  # under mkxp-z's Ruby they are private (normal Ruby toplevel semantics).
  # The scripts depend on RGSS's behaviour: e.g. battle code calls
  # Kernel.pbPushRecent / Kernel.pbGetMegaSpeciesList (top-level defs), and
  # 147:PokemonSystem only keeps SpriteResizer's pbSetResizeFactor when
  # Kernel.respond_to?("pbSetResizeFactor") is true. So make every method that
  # is def'd at a script's top level public again. Methods made private inside
  # an explicit `class Object ... end` body are left alone.
  def self.method_added(name)
    super
    return unless equal?(Object) && private_method_defined?(name)
    loc = caller_locations(1, 1).first
    public(name) if loc && (loc.label == "<main>" || loc.label == "<top (required)>")
  end
end

#==============================================================================
# Ruby 1.8 core APIs that were removed
#==============================================================================

class Thread
  # Thread.critical / Thread.critical= (removed in Ruby 1.9). The scripts use it
  # (directly and via their own Thread.exclusive) only to guard bookkeeping
  # against thread switches. Game code runs on a single Ruby thread, so a plain
  # flag behaves the same.
  class << self
    unless method_defined?(:critical)
      def critical; @insurgence_port_critical || false; end
      def critical=(value); @insurgence_port_critical = value; end
    end
  end
end

class Array
  # Array#nitems (removed in Ruby 1.9): number of non-nil elements. Used by the
  # PC storage boxes (119:PokemonStorage) and party-full checks.
  unless method_defined?(:nitems)
    def nitems; count { |x| !x.nil? }; end
  end
end

#==============================================================================
# Ruby 1.8 data files
#==============================================================================

module Marshal
  # Strings in files written by Ruby 1.8 (messages.dat, save files, ...) carry
  # no encoding, so Ruby 3 loads them as ASCII-8BIT; mixing those with the
  # scripts' UTF-8 literals raises Encoding::CompatibilityError. mkxp-z's own
  # load_data already returns UTF-8, so do the same for Marshal.load from IO:
  # tag strings that are valid UTF-8 as UTF-8 (bytes are unchanged).
  # In-memory loads (Marshal.load(Marshal.dump(x)) deep copies) are left as-is.
  INSURGENCE_PORT_UTF8 = lambda do |obj|
    if obj.is_a?(String) && obj.encoding == Encoding::ASCII_8BIT && !obj.frozen?
      obj.force_encoding(Encoding::UTF_8)
      obj.force_encoding(Encoding::ASCII_8BIT) unless obj.valid_encoding?
    end
    obj
  end

  class << self
    alias_method :insurgence_port_load, :load
    def load(source, proc = nil, **kw)
      unless source.is_a?(String)
        user_proc = proc
        proc = user_proc ? lambda { |o| user_proc.call(INSURGENCE_PORT_UTF8.call(o)) } : INSURGENCE_PORT_UTF8
      end
      insurgence_port_load(source, proc, **kw)
    end
    alias_method :restore, :load
  end
end

#==============================================================================
# Porting aids (screen snapshots, scripted input) - only with INSURGENCE_DEVTOOLS
#==============================================================================
load File.join(Dir.pwd, "port_tools", "devtools.rb") if ENV["INSURGENCE_DEVTOOLS"]
