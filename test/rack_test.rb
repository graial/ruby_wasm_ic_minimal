# frozen_string_literal: true

# Rack itself on the stand-ins, on MRI: `ruby test/rack_test.rb`, with Rack
# installed (`gem install rack -v '~> 3.1'`; skipped without it). A query
# string and a multipart body are read through Rack::Request, as a request
# would be in a `minimal` canister, with the stand-in StringIO and
# StringScanner answering Rack's requires. Run on each Ruby the CI matrix
# names, it says whether the stand-ins still serve the Rack that Ruby runs.
require "minitest/autorun"
require "open3"
require "rbconfig"

class RackTest < Minitest::Test
  STANDINS = File.expand_path("../lib/ruby_wasm_ic_minimal/standins", __dir__)

  SCRIPT = <<~'RUBY'
    module RubyWasmIcMinimal; ON_MINIMAL = true; end
    require "rack"
    require "rack/mock_request"
    body = "--AaB03x\r\nContent-Disposition: form-data; name=\"f\"; filename=\"a.txt\"\r\n" \
           "Content-Type: text/plain\r\n\r\nhello\r\n--AaB03x\r\n" \
           "Content-Disposition: form-data; name=\"t\"\r\n\r\nwörld\r\n--AaB03x--\r\n"
    env = Rack::MockRequest.env_for("/?q=%C3%A9", method: "POST", input: body,
                                    "CONTENT_TYPE" => "multipart/form-data; boundary=AaB03x")
    req = Rack::Request.new(env)
    p $LOADED_FEATURES.grep(%r{/standins/}).map { File.basename(_1) }.sort
    p [req.GET, req.POST["t"], req.POST["f"][:filename], req.POST["f"][:tempfile].read]
  RUBY

  def test_rack_reads_a_query_and_a_multipart_body_on_the_standins
    gems = Gem::Specification.find_all_by_name("rack", "~> 3.1")
    skip "Rack ~> 3.1 is not installed" if gems.empty?

    out, err, st = Open3.capture3({ "LANG" => "C.UTF-8", "LC_ALL" => "C.UTF-8" }, RbConfig.ruby,
                                  "-I", STANDINS, "-e", SCRIPT)
    assert st.success?, err
    standins, seen = out.lines
    %w[stringio.rb strscan.rb].each { assert_includes standins, _1.inspect, "Rack did not load the stand-in #{_1}" }
    assert_equal [{ "q" => "é" }, "wörld", "a.txt", "hello"].inspect, seen.chomp
  end
end
