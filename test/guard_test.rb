# frozen_string_literal: true

# The guard's rule, on MRI, with nothing but Ruby: `ruby test/guard_test.rb`.
# Each case runs in a fresh Ruby, because the guard decides once. MRI's
# extensions are real; a canister that links none is faked by stubbing
# `require` of the named libraries to raise LoadError.
require "minitest/autorun"
require "open3"
require "rbconfig"

class GuardTest < Minitest::Test
  LIB = File.expand_path("../lib", __dir__)

  CANISTER = "module IC; DATA_DIR = '/data'; end\n"

  # Make `require` of these libraries raise LoadError, as on a minimal canister.
  def missing(*libs)
    "module Kernel; alias_method :__req, :require; $__gone = #{libs.inspect}.dup; " \
      "def require(n) = $__gone.delete(n) ? raise(LoadError, n) : __req(n); end\n"
  end
  ALL = %w[stringio strscan date].freeze

  def ruby(before, code, flags = [])
    out, err, st = Open3.capture3({ "LANG" => "C.UTF-8", "LC_ALL" => "C.UTF-8" }, RbConfig.ruby,
                                  "--disable-gems", *flags, "-I", LIB, "-e", before + code)
    assert st.success?, err
    [out, err]
  end

  def entry(before) = ruby(before, "begin; require 'ruby_wasm_ic_minimal'; puts 'loaded'; rescue LoadError => e; puts e.message; end")

  def test_it_refuses_outside_a_canister
    out, = entry(missing(*ALL))
    assert_equal "ruby_wasm_ic_minimal is only for a minimal canister, and this is not one\n", out
  end

  def test_it_refuses_where_the_extensions_are_real
    out, = entry(CANISTER)
    assert_match(/links stringio, strscan, date/, out)
    assert_match(/Remove ruby_wasm_ic_minimal/, out)
  end

  def test_it_loads_where_none_is_linked_and_the_standins_are_the_gems
    out, = ruby(CANISTER + missing(*ALL),
                "require 'ruby_wasm_ic_minimal'; " \
                "puts [StringIO.instance_method(:read), StringScanner.instance_method(:scan), Date.method(:parse)]" \
                ".map { _1.source_location[0].include?('/standins/') }.inspect")
    assert_equal "[true, true, true]\n", out
  end

  def test_a_later_require_is_a_no_op
    out, = ruby(CANISTER + missing(*ALL),
                "require 'ruby_wasm_ic_minimal'; " \
                "p [require('stringio'), require('strscan'), require('date')]")
    assert_equal "[false, false, false]\n", out
  end

  def test_one_real_extension_is_a_refusal
    ALL.each do |real|
      out, = entry(CANISTER + missing(*(ALL - [real])))
      assert_match(/links #{real}\)?[ ,]/, out)
      assert_match(/Remove ruby_wasm_ic_minimal/, out)
    end
  end

  def test_encoding_constants_are_not_redefined_where_present
    _, err = ruby(CANISTER + missing(*ALL), "require 'ruby_wasm_ic_minimal'", ["-W"])
    assert_equal "", err
  end

  def test_missing_encoding_constants_are_defined
    out, = ruby(CANISTER + missing(*ALL) + "class Encoding; remove_const(:BINARY); remove_const(:ASCII); end\n",
                "require 'ruby_wasm_ic_minimal'; p [Encoding::BINARY, Encoding::ASCII]")
    assert_equal "[Encoding::ASCII_8BIT, Encoding::US_ASCII]", out.gsub(/#<Encoding:ASCII-8BIT>|#<Encoding:BINARY \(ASCII-8BIT\)>/, "Encoding::ASCII_8BIT").gsub("#<Encoding:US-ASCII>", "Encoding::US_ASCII").chomp
  end

  def test_it_decides_once
    out, = ruby(CANISTER + missing(*ALL), "require 'ruby_wasm_ic_minimal/guard'; load 'ruby_wasm_ic_minimal/guard.rb'; p RubyWasmIcMinimal::ON_MINIMAL")
    assert_equal "true\n", out
  end
end
