# frozen_string_literal: true

# The stand-ins against the running MRI's own StringIO and StringScanner, with
# nothing but Ruby: `ruby test/standins_test.rb`. Each case is one snippet,
# run twice in a fresh Ruby: once with the real C extension, once with the
# stand-in (the guard told it is on a `minimal` canister, as ruby_wasm_builder's
# MRI player tells it). The two must print the same. Run on each Ruby the CI
# matrix names, this is what says whether a stand-in still matches that Ruby's
# API, for the calls Rack and Roda make and the common API the README lists.
#
# What a stand-in leaves out on purpose (README) is not asked here: encoding
# conversion in StringIO, fixed_anchor:, named_captures, scan_byte and
# peek_byte in StringScanner, and a String pattern in StringScanner#*_until,
# which keeps Ruby 3.3's TypeError (a case below pins that). Nor what differs
# on every Ruby, 3.3 included, and Rack never does: StringIO#write or #ungetc
# at a byte offset inside a multibyte character (the stand-in raises
# IndexError, the C extension splices bytes), and StringScanner#inspect's
# wording.
require "minitest/autorun"
require "open3"
require "rbconfig"

class StandinsTest < Minitest::Test
  STANDINS = File.expand_path("../lib/ruby_wasm_ic_minimal/standins", __dir__)

  # Prints each result with its encoding, or the class of what it raised.
  SHOW = <<~RUBY
    def show(label)
      v = yield
      v = [v, v.encoding.name] if v.is_a?(String)
      puts "\#{label}: \#{v.inspect}"
    rescue StandardError, NotImplementedError => e
      puts "\#{label}: raised \#{e.class}"
    end
  RUBY

  def ruby(lib, code, standin:)
    prelude = +""
    args = ["--disable-gems"]
    if standin
      prelude << "module RubyWasmIcMinimal; ON_MINIMAL = true; end\n"
      args += ["-I", STANDINS]
    end
    prelude << "require #{lib.inspect}\n"
    # Which file answered the require: the stand-in, or the C extension.
    prelude << "puts($LOADED_FEATURES.any? { _1.start_with?(#{STANDINS.inspect}) } ? 'stand-in' : 'real')\n"
    out, err, st = Open3.capture3({ "LANG" => "C.UTF-8", "LC_ALL" => "C.UTF-8" }, RbConfig.ruby, *args,
                                  "-e", prelude + SHOW + code)
    assert st.success?, err
    out
  end

  def assert_same_as_real(lib, code)
    real = ruby(lib, code, standin: false)
    standin = ruby(lib, code, standin: true)
    assert real.start_with?("real\n"), "the real #{lib} did not load: #{real}"
    assert standin.start_with?("stand-in\n"), "the stand-in did not load: #{standin}"
    assert_equal real.delete_prefix("real\n"), standin.delete_prefix("stand-in\n")
  end

  # --- StringScanner: Rack's multipart parser, and the README's common API.

  def test_strscan_content_type_parse_as_rack_reads_it
    assert_same_as_real "strscan", <<~'RUBY'
      s = StringScanner.new(%(multipart/form-data; boundary="----abc"; charset=utf-8).b)
      show(:skip_type) { s.skip(/multipart\/[!#$%&'*+\-.^_`|~0-9A-Za-z]+/ni) }
      show(:skip_semi) { s.skip(/;/n) }
      show(:skip_ows) { s.skip(/[ \t]*/n) }
      show(:name) { s.scan(/[!#$%&'*+\-.^_`|~0-9A-Za-z]+/n) }
      show(:eq) { s.skip(/=/n) }
      show(:no_ws_eq) { s.match?(/\s+=/n) }
      show(:quoted) { s.scan(/"((?:[\t \x21\x23-\x5B\x5D-\x7E\x80-\xFF]|\\[\t \x21-\x7E\x80-\xFF])*)"/n) }
      show(:capture) { s[1] }
      show(:pos) { s.pos }
      show(:eos) { s.eos? }
      show(:rest) { s.rest }
    RUBY
  end

  def test_strscan_multipart_buffer_as_rack_reads_it
    assert_same_as_real "strscan", <<~'RUBY'
      s = StringScanner.new("".dup)
      s.concat("--b\r\nContent-Disposition: form-data; name=\"a\"\r\n\r\nhello\r\n--b".b)
      s << "--\r\n".b
      show(:string) { s.string }
      show(:head) { s.scan_until(/(.*?\r\n)\r\n/m) }
      show(:head_capture) { s[1] }
      show(:check) { s.check_until(/(?:\r\n|\A)--b(?:\r\n|--)/n) }
      show(:pos_after_check) { s.pos }
      show(:body) { s.scan_until(/(?:\r\n|\A)--b(?:\r\n|--)/n) }
      show(:pre_match) { s.pre_match }
      show(:matched) { s.matched }
      show(:rest) { s.rest }
      show(:rest_size) { s.rest_size }
      show(:peek) { s.peek(4) }
      show(:no_match) { s.scan_until(/zzz/) }
      show(:matched_after_fail) { s.matched? }
      s.terminate
      show(:eos) { s.eos? }
      show(:rest_at_end) { s.rest }
    RUBY
  end

  def test_strscan_common_api
    assert_same_as_real "strscan", <<~'RUBY'
      s = StringScanner.new("héllo\nwörld")
      show(:scan_str) { s.scan("h") }
      show(:scan_str_miss) { s.scan("x") }
      show(:getch) { s.getch }
      show(:charpos) { s.charpos }
      show(:pos) { s.pos }
      show(:get_byte) { s.get_byte.bytesize }
      show(:unscan_pos) { s.unscan; s.pos }
      show(:skip_until) { s.skip_until(/\n/) }
      show(:bol) { s.beginning_of_line? }
      show(:anchor_at_pointer) { s.match?(/\Aw/) }
      show(:caret_at_pointer) { s.check(/^w/) }
      show(:exist) { s.exist?(/d/) }
      show(:search_full) { s.search_full(/r/, false, true) }
      show(:scan_full) { s.scan_full(/w/, true, false) }
      show(:groups) { s.scan(/(ö)(r)/); [s[0], s[1], s[2], s.size, s.captures, s.values_at(0, 2)] }
      show(:pre_post) { [s.pre_match, s.post_match] }
      show(:neg_pos) { s.pos = -1; s.rest }
      show(:out_of_range) { s.pos = 100 }
      show(:reset) { s.reset; s.pos }
      s.terminate
      show(:after_terminate) { [s.eos?, s.rest, s.matched?] }
      show(:unscan_nothing) { StringScanner.new("a").unscan }
    RUBY
  end

  # The stand-in keeps Ruby 3.3's rule (README). From Ruby 3.4 the C extension
  # takes a String there too, so this case is not a comparison: it pins the
  # stand-in, and Rack passes only Regexps to *_until.
  def test_strscan_string_in_until_keeps_ruby_33s_type_error
    out = ruby("strscan", "show(:until_str) { StringScanner.new('abc').scan_until('b') }", standin: true)
    assert_equal "stand-in\nuntil_str: raised TypeError\n", out
  end

  # --- StringIO: rack.input, Rack::MockRequest, Roda's mailer.

  def test_stringio_as_rack_input
    assert_same_as_real "stringio", <<~'RUBY'
      io = StringIO.new("a=1&b=2\nline two\n".b)
      show(:binmode) { io.binmode.equal?(io) }
      show(:set_encoding) { io.set_encoding(Encoding::BINARY).equal?(io) }
      show(:size) { io.size }
      show(:gets) { io.gets }
      show(:read_n) { io.read(4) }
      show(:read_rest) { io.read }
      show(:read_n_at_eof) { io.read(4) }
      show(:read_zero_at_eof) { io.read(0) }
      show(:read_all_at_eof) { io.read }
      show(:gets_at_eof) { io.gets }
      show(:rewind) { io.rewind }
      buf = +"x"
      show(:read_into) { [io.read(3, buf), buf] }
      show(:read_into_at_eof) { io.read; [io.read(3, buf), buf] }
      io.rewind
      show(:each) { a = []; io.each { a << _1 }; a }
      show(:eof) { io.eof? }
      show(:readpartial_eof) { io.readpartial(1) }
      show(:close) { io.close }
      show(:closed) { io.closed? }
      show(:read_closed) { io.read }
    RUBY
  end

  def test_stringio_for_mock_request_and_writing
    assert_same_as_real "stringio", <<~'RUBY'
      io = StringIO.new
      show(:empty_read) { io.read }
      show(:write) { io.write("héllo", 1) }
      show(:string) { io.string }
      show(:pos) { io.pos }
      show(:puts) { io.puts("x", ["y", nil]) }
      show(:print) { io.print("p") }
      show(:printf) { io.printf("%03d", 7) }
      show(:append) { (io << "z").equal?(io) }
      show(:seek) { io.seek(0) }
      show(:overwrite) { io.write("E") }
      show(:after_overwrite) { io.string }
      show(:seek_end) { io.seek(-2, IO::SEEK_END); io.read }
      show(:past_end) { io.pos = io.size + 2; io.write("!"); io.string.bytesize }
      show(:truncate) { io.truncate(3); io.string }
      show(:getc) { io.rewind; io.getc }
      show(:ungetc) { io.ungetc("Q"); io.read(2) }
      show(:lineno) { r = StringIO.new("a\nb\n"); r.gets; r.gets; r.lineno }
      show(:gets_limit) { StringIO.new("abcdef\n").gets(3) }
      show(:gets_sep) { StringIO.new("a,b,c").gets(",") }
      show(:gets_nil) { StringIO.new("a\nb").gets(nil) }
      show(:gets_chomp) { StringIO.new("a\nb").gets(chomp: true) }
      show(:readlines) { StringIO.new("a\nb\n").readlines }
      show(:readline_eof) { StringIO.new("").readline }
      show(:frozen_write) { StringIO.new("f".freeze).write("x") }
      show(:read_only) { StringIO.new(+"r", "r").write("x") }
      show(:append_mode) { a = StringIO.new(+"ab", "a"); a.write("c"); a.string }
      show(:write_mode) { w = StringIO.new(+"ab", "w"); w.string }
      show(:open_block) { StringIO.open(+"o") { |o| o.read } }
      show(:sync) { [io.sync, io.fileno, io.isatty, io.tty?, io.pid] }
      show(:neg_pos) { io.pos = -1 }
      show(:neg_read) { io.read(-1) }
    RUBY
  end

  # --- date: a stub, so nothing to compare; its refusals are what it promises.

  def test_date_stub_refuses_loudly
    out = ruby("date", <<~'RUBY', standin: true)
      show(:new) { Date.new(2026, 1, 1) }
      show(:today) { Date.today }
      show(:parse) { Date.parse("2026-01-01") }
      show(:_parse) { Date._parse("2026-01-01") }
      show(:_strptime) { Date._strptime("2026", "%Y") }
    RUBY
    assert_equal "stand-in\n" + %w[new today parse _parse _strptime].map { "#{_1}: raised NotImplementedError\n" }.join, out
  end
end
