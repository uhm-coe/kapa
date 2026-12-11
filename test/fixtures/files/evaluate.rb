# Tuning run for the PII scan: runs Kapa::FileTextExtractor + Kapa::PiiDetector on the fixtures in this folder
# and on the tuning set in tmp/pii_samples/ (generate.py --samples), compares each result with expected.yml,
# and prints misses, false alarms, low-quality flags and scan time per file. Run from the kapa folder:
#
#   bin/rails runner test/fixtures/files/evaluate.rb
#   THRESHOLD=0.3 bin/rails runner test/fixtures/files/evaluate.rb
Rails.configuration.pii_score_threshold = ENV["THRESHOLD"].to_f if ENV["THRESHOLD"].present?

CONTENT_TYPES = {".pdf" => "application/pdf", ".png" => "image/png", ".jpg" => "image/jpeg", ".txt" => "text/plain",
                 ".doc" => "application/msword", ".odt" => "application/vnd.oasis.opendocument.text",
                 ".docx" => "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
                 ".xlsx" => "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"}

sets = [Kapa::Engine.root.join("test/fixtures/files"), Kapa::Engine.root.join("tmp/pii_samples")].select { |dir| dir.join("expected.yml").exist? }
totals = Hash.new(0)
puts "Threshold #{Rails.configuration.try(:pii_score_threshold) || 0.4}"
puts format("%-34s %-8s %-8s %-6s %-6s %-6s %s", "file", "expected", "found", "score", "ocr%", "secs", "result")

sets.each do |dir|
  puts "-- #{dir.relative_path_from(Kapa::Engine.root)}"
  YAML.load_file(dir.join("expected.yml")).each do |name, expected|
    started = Time.now
    result = Dir.mktmpdir("ssn_scan") do |tmp|
      input = Kapa::FileTextExtractor.prepare(dir.join(name), CONTENT_TYPES.fetch(::File.extname(name)), :tmpdir => tmp)
      input && Kapa::PiiDetector.scan(input)
    end
    secs = Time.now - started

    outcome =
      if expected["unsupported"] then result.nil? ? "ok (unsupported)" : "WRONG: expected unsupported"
      elsif result.nil? then "WRONG: not scanned"
      elsif expected["count"].to_i > 0 && result[:count] == 0 then result[:low_quality] ? "missed, but flagged low quality" : "MISS"
      elsif expected["count"].to_i == 0 && result[:count] > 0 then "FALSE ALARM"
      elsif result[:count] != expected["count"].to_i then "count differs"
      else "ok"
      end
    totals[outcome[/\A[A-Za-z]+(?: [a-z]+)?/]] += 1
    puts format("%-34s %-8s %-8s %-6s %-6s %-6.1f %s", name, expected["count"] || "-", result ? result[:count] : "-",
                result ? result[:max_score] : "-", result&.dig(:ocr_confidence) || "-", secs, outcome)
  end
end

puts "", totals.sort.map { |outcome, n| "#{outcome}: #{n}" }.join(", ")
