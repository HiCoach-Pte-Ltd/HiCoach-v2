# SEEDS=1..50 bin/rails test <this file>. SHOW=seed prints one story in full; SHRINK=0 leaves failures long.
require "test_helper"
require_relative "stories"

class MoneyStoriesRun < ActionDispatch::IntegrationTest
  include Stories
  parallelize(workers: 1) if respond_to?(:parallelize)

  setup { @paynow_was, ENV["AIRWALLEX_PAYNOW"] = ENV["AIRWALLEX_PAYNOW"], "1" }
  teardown { ENV["AIRWALLEX_PAYNOW"] = @paynow_was }

  def write_catalog
    File.write(File.join(__dir__, "catalog#{ENV["N"]}.txt"), catalog.sort_by { |k, _| k }.map { |(who, shape), seen| "#{who} | #{seen.count} | #{shape}\n      e.g. #{seen.example}" }.join("\n"))
  end

  def shrink(world, ops, rule)
    size = [ ops.size / 2, 1 ].max
    loop do
      cut = false
      i = 0
      while i < ops.size
        less = ops[0...i] + ops[(i + size)..].to_a
        if less.any? && run_story(world, less).key?(rule) then ops, cut = less, true
        else i += size
        end
      end
      next if cut && size == 1
      break if size == 1
      size = [ size / 2, 1 ].max
    end
    plain = { start: Stories::START, fee_on: nil, rate: 8000, window: 24, step: 15, no_trip: false, payout: "per_lesson", weeks: 52, package: [ 2, 16_000 ] }
    plain.each { |k, v| world = world.merge(k => v) if world[k] != v && run_story(world.merge(k => v), ops).key?(rule) }
    [ world, ops ]
  end

  test "stories" do
    from, to = ENV.fetch("SEEDS", "1..20").split("..").map(&:to_i)
    out = File.open(ENV.fetch("OUT", File.join(__dir__, "out#{ENV["N"]}.txt")), "a")
    out.sync = true
    seen = Hash.new(0)
    began = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    known = File.exist?(File.join(__dir__, "known.txt")) ? File.readlines(File.join(__dir__, "known.txt"), chomp: true).reject(&:empty?).map { Regexp.new(_1) } : []
    runs = 0
    (from..to).step(ENV.fetch('STEP', 1).to_i).each do |seed|
      world, ops = make(seed)
      runs += 1
      run_story(world, ops).each do |sign, found|
        next if known.any? { _1.match?(sign) }

        seen[sign] += 1
        next if seen[sign] > 1

        out.puts "seed #{seed}: #{found[0]} | #{found[1].lines.first.to_s.strip[0, 420]}"
        next if ENV["SHRINK"] == "0"

        small, less = shrink(world, ops, sign)
        ENV["TELL"] = "1" if ENV["LOUD"]
        again = run_story(small, less)[sign] || found
        ENV.delete("TELL")
        out.puts "  SHORTEST #{small}", *less.map { "    op #{_1}" }, *again[1].lines.map { "    #{_1.chomp}" }, *again[2].map { "    #{_1}" }, ""
      end
      write_catalog if (runs % 5).zero?
      out.puts "  (#{runs} read, last #{seed})" if (runs % 10).zero?
    end
    write_catalog
    took = Process.clock_gettime(Process::CLOCK_MONOTONIC) - began
    (@tally || {}).each { |what, n| out.puts "  TALLY #{n} | #{what}" }
    out.puts "DONE #{from}..#{to} in #{took.round}s, #{@checks} checks; did #{@did.to_a.sort.to_h}; refused #{@refused_ops.to_a.sort.to_h}; time #{times} jobs #{jobs_time}", *@why.to_a.sort_by { -_2 }.map { |w, n| "  refused #{n} x #{w}" }, seen.map { |k, n| "  #{n} x #{k}" }
  end
end
