require "open3"

# Scans text or page images for PII (SSNs by default) with Presidio, by running pii_scan.py (next to this
# file) with the /opt/presidio virtualenv's python. Input comes from Kapa::FileTextExtractor.prepare.
# Nothing leaves the server, and the result never holds the matched values. See CONFIGURATION.md, "PII Detection".
# App settings (optional): pii_python (default /opt/presidio/bin/python), pii_entities (default "US_SSN";
# any Presidio entity types, comma separated), pii_score_threshold (default 0.4), pii_scan_enabled (default false).
module Kapa::PiiDetector
  class Unavailable < StandardError; end

  SCAN_SCRIPT = File.expand_path("pii_scan.py", __dir__)
  TEXT_TIMEOUT = 120   # seconds, plus PAGE_TIMEOUT per image page
  PAGE_TIMEOUT = 15

  # input: {:text => String} or {:images => [paths]}. Returns
  # {:count => 2, :max_score => 0.85, :entities => {"US_SSN" => 2}, :pages => [1, 3], :ocr => true,
  #  :ocr_confidence => 91.4, :low_quality => false}. Raises Unavailable when the scan cannot run.
  def self.scan(input)
    images = Array(input[:images]).map(&:to_s)
    args = ["--entities", (Rails.configuration.try(:pii_entities) || "US_SSN").to_s,
            "--threshold", (Rails.configuration.try(:pii_score_threshold) || 0.4).to_s]
    args += images.flat_map { |path| ["--image", path] }
    result = run_script(args, input[:text], TEXT_TIMEOUT + PAGE_TIMEOUT * images.size)
    entities = result["counts"].to_h
    {:count => entities.values.sum, :max_score => result["max_score"].to_f, :entities => entities,
     :pages => Array(result["pages"]), :ocr => result["ocr"] == true, :ocr_confidence => result["ocr_confidence"],
     :low_quality => result["low_quality"] == true}
  end

  # Runs pii_scan.py with args (text on stdin) and returns its JSON output. Also used by Kapa::PiiRedactor.
  def self.run_script(args, text, timeout)
    # coreutils timeout kills the script if it hangs (exit status 124).
    output, errors, status = Open3.capture3("timeout", timeout.to_s, python, SCAN_SCRIPT, *args, :stdin_data => text.to_s)
    raise Unavailable, "PII scan timed out after #{timeout}s" if status.exitstatus == 124
    raise Unavailable, "PII scan failed (#{status}): #{errors.to_s.strip.lines.last(3).join}" unless status.success?
    JSON.parse(output)
  rescue SystemCallError, JSON::ParserError => e
    raise Unavailable, "PII scan failed: #{e.message}"
  end

  # PII detection is on: uploads are scanned (Kapa::ScanFileForPiiJob, Kapa::ScanPendingFilesJob) and staff can
  # download redacted copies. Off by default (Rails.configuration.pii_scan_enabled), since it needs Presidio.
  def self.enabled?
    Rails.configuration.try(:pii_scan_enabled) == true
  end

  def self.python
    Rails.configuration.try(:pii_python) || "/opt/presidio/bin/python"
  end
end
