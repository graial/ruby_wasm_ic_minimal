# ruby_wasm_ic_minimal

Pure-Ruby stand-ins for four things a **`minimal`** Ruby canister lacks, for
canisters packed by [ruby_wasm_builder](https://gitlab.com/phrug/ruby_wasm_builder)
on its `minimal` Build. That Build links no C extension and defines no
`Encoding` constant, and Rack and Roda need all four:

| file (in `lib/ruby_wasm_ic_minimal/standins/`) | stands in for | why Rack needs it |
| --- | --- | --- |
| `encoding_constants.rb` | `Encoding::UTF_8`, `US_ASCII`, `ASCII_8BIT` (and `BINARY`, `ASCII`) | it decodes every query parameter as UTF-8 |
| `stringio.rb` | `StringIO` (a C extension in CRuby) | `rack.input`, `Rack::MockRequest` |
| `strscan.rb` | `StringScanner` (a C extension) | the multipart parser, loaded by `Rack::Request` |
| `date.rb` | `date` (its work is the C extension `date_core`) | only because `time` requires it; **a stub** |

`stringio.rb` and `strscan.rb` are checked against CRuby's C extensions on
MRI, operation by operation, and `StringScanner` keeps Ruby 3.3's meaning (a
`String` in `scan_until` is a `TypeError`). `date.rb` is a stub: Rack only
formats and reads HTTP dates, which need nothing from `Date`; `Time.parse`,
`Time.strptime` and `Date` itself raise `NotImplementedError` when called.

## Only in a `minimal` canister

**Do not put this gem in a Gemfile on `full`.** Each file shadows a real
library by its name, and `date.rb` is a stub. So the gem refuses to load,
raising `LoadError`, unless both hold:

1. it is a canister: the builder's wrapper gem has defined `IC::DATA_DIR`;
2. none of `stringio`, `strscan` and `date` is linked. Before defining
   anything the gem tries `require` on each, with its own stand-ins left off
   `$LOAD_PATH`. If any loads, it refuses and names it. One real and two
   missing is a refusal too: a real extension is never mixed with stand-ins
   for its neighbours.

**On `full`, remove this gem** (from your Gemfile): all three are real there,
and the error says so. On `minimal` all three raise `LoadError` and the gem
loads. Supported: ruby_wasm_builder 0.7.0 through 0.13.0's `minimal`. (0.1.4
and earlier counted encoding aliases instead, and refuse on 0.13.0's
`minimal`, which links the encoding database.)

The Encoding constants are defined only where missing: before 0.13.0, the
Encoding constants; from 0.13.0 `minimal` has them and they are untouched.

## Carrying it

Copy its `lib/` into your Application, and require it first, before Rack:

```bash
gem fetch ruby_wasm_ic_minimal && gem unpack ruby_wasm_ic_minimal-*.gem
cp -r ruby_wasm_ic_minimal-*/lib my_app/vendor/ruby_wasm_ic_minimal
```

```ruby
# app.rb
here = __dir__
$LOAD_PATH.unshift(File.join(here, "vendor/ruby_wasm_ic_minimal"), File.join(here, "vendor/rack"))
require "ruby_wasm_ic_minimal"   # puts the stand-ins first on $LOAD_PATH and loads all four
require "rack"
```

The stand-ins live in `lib/ruby_wasm_ic_minimal/standins/`, not in `lib/`
itself, so having the gem installed, or in a Gemfile, shadows nothing on MRI.
`require "ruby_wasm_ic_minimal"` is what puts them on the load path, and only
in a `minimal` canister. After it, Rack's own `require "strscan"` and `time`'s
`require "date"` find them by name.

## Development

Each test runs on MRI with plain Ruby, in fresh Rubies of its own:

```bash
ruby test/guard_test.rb      # the guard's rule
ruby test/standins_test.rb   # each stand-in against this Ruby's own StringIO and StringScanner
ruby test/rack_test.rb       # Rack reading a request on the stand-ins (needs `gem install rack -v '~> 3.1'`)
```

`standins_test.rb` runs the same calls once on the C extension and once on
the stand-in, and wants the same answers: Rack's and Roda's calls and the
common API above. CI (`.github/workflows/test.yml`) runs all three on Ruby
3.3, which the Base Modules carry today, and on 4.0, which ruby_wasm_builder
plans to carry alongside it from 0.18.0. Both must pass. It also runs them on
`head` (ruby/ruby's master), weekly as well as on each push, where a failure
is reported but fails nothing. These say whether a stand-in still matches a
Ruby's API; whether a `minimal` canister on that Ruby still lacks `stringio`,
`strscan` and `date` only a canister can say.

More comprehensive testing is done on this gem's primary consumer:
[ruby_wasm_builder](https://gitlab.com/phrug/ruby_wasm_builder) (in `spec/gems/`): the guard on MRI

## Changes

- **0.1.5:** the guard asks whether `date`, `stringio` and `strscan` are
  linked, not how the encoding table looks; 0.1.4 refuses on builder
  0.13.0's `minimal`. Refuses on `full` with the fix. **Use 0.1.5 or later.**
- **0.1.4:** the guard leaves the pseudo-names `locale`, `external`,
  `filesystem` and `internal` out of its count. 0.1.3 counted them, so it
  refused a canister where `Encoding.default_external` had been set before
  the first stand-in loaded (as an Application or Rails may do), and it
  refuses every canister of ruby_wasm_builder's 0.9.0, whose Base Module sets
  it at boot. **Use 0.1.4 or later.**
- **0.1.3:** the stand-ins moved under `lib/ruby_wasm_ic_minimal/standins/`,
  put on `$LOAD_PATH` by `require "ruby_wasm_ic_minimal"`, so a Gemfile that
  lists the gem shadows nothing; the guard's rule is "no aliases". **Use
  0.1.3 or later in a Gemfile:** with 0.1.2 or earlier listed, any
  `require "stringio"` on MRI finds the stand-in and raises.
- **0.1.2:** the guard asks for `ISO-8859-1` by name, and loads on a
  `minimal` canister. The stand-ins are still at the top of `lib/`.

MIT licensed.
