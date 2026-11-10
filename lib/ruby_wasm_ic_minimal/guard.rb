# The guard the entry file and every stand-in in ruby_wasm_ic_minimal require
# first. The stand-ins replace `date`, `stringio` and `strscan`. They are right
# where those C extensions are not linked, and wrong (they shadow the real
# ones, and `date.rb` is a stub) where they are. So the guard asks that
# question, in two steps, and raises LoadError if either answer is no:
#
# 1. Is this a canister? The wrapper gem has defined IC::DATA_DIR (every
#    canister packed by ruby_wasm_builder).
# 2. Is any of the three extensions real? Each is `require`d, with this gem's
#    standins directory taken off $LOAD_PATH for the moment so that the
#    require can only find the real thing. If any loads, the guard refuses,
#    naming it: partial presence is a refusal too, never a real extension
#    beside stand-ins for its neighbours.
#
# On ruby_wasm_builder 0.13.0, `full` links all three (refused); `minimal`
# links none (loads). Before 0.1.5 the guard counted encoding aliases, which
# held on `minimal` until 0.13.0 linked the encoding database into it.
#
# Decided once, at the first load, and kept in RubyWasmIcMinimal::ON_MINIMAL;
# a test harness may set that constant first (ruby_wasm_builder's MRI player
# does, for `minimal: true`).
module RubyWasmIcMinimal
  STANDINS = File.join(__dir__, "standins")
  PROBED = %w[stringio strscan date].freeze

  # The libraries among PROBED that a `require` finds, without this gem's own.
  def self.real_extensions
    saved = $LOAD_PATH.dup
    $LOAD_PATH.delete(STANDINS)
    begin
      PROBED.select do |lib|
        begin
          require lib
          true
        rescue LoadError
          false
        end
      end
    ensure
      $LOAD_PATH.replace(saved)
    end
  end

  # nil when this is a canister without the real extensions, else the reason.
  def self.refusal
    return "ruby_wasm_ic_minimal is only for a minimal canister, and this is not one" if defined?(IC::DATA_DIR).nil?

    real = real_extensions
    return nil if real.empty?

    "ruby_wasm_ic_minimal: this Base Module links #{real.join(', ')} (it is `full`, or a later `minimal`); " \
      "the stand-ins would shadow them. Remove ruby_wasm_ic_minimal from your Gemfile."
  end

  unless const_defined?(:ON_MINIMAL, false)
    REFUSAL = refusal
    ON_MINIMAL = REFUSAL.nil?
  end

  # `feature` is the library a stand-in stands in for, or nil for the entry
  # file, ruby_wasm_ic_minimal.rb.
  def self.guard!(feature = nil)
    return if ON_MINIMAL

    raise LoadError, REFUSAL if defined?(REFUSAL) && REFUSAL
    raise LoadError, "ruby_wasm_ic_minimal is only for a minimal canister, and this is not one" unless feature

    raise LoadError, "ruby_wasm_ic_minimal's #{feature}.rb stands in for #{feature} only in a minimal canister, " \
                     "and this is not one; take its standins directory off $LOAD_PATH so the real #{feature} loads"
  end
end
