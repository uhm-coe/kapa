# Scans an uploaded file for possible SSNs (Kapa::FileTextExtractor + Kapa::PiiDetector) and records the result on
# the file. The system only flags: it never changes, blocks or redacts the file. Neither the record nor the
# notification holds the matched values. Runs only when PII detection is on (Rails.configuration.pii_scan_enabled).
#   ssn_scan (serialized): status, count, entities, pages, max_score, ocr, ocr_confidence, low_quality, scanned_at
#   scan_status: a scan_status property code (PI, NR, NF, UN, ER; RD after a replaced file is re-scanned clean). SC (scanning) while
#     the scan runs; ER if it raises, so a file is not left on SC.
# On a hit it calls notify(file, result, context), which only logs. The app sends its notice by overriding notify in
# its own Kapa::ScanFileForPiiJob (see CONFIGURATION.md, "PII Detection").
module Kapa::ScanFileForPiiJobBase
  extend ActiveSupport::Concern

  class_methods do
    # Queues a scan of the file when PII detection is on: after an upload, or with replaced: true after staff
    # replaced the file (a clean re-scan then marks it Redacted, RD). context is passed back to notify as is, for
    # the app to know whom to tell (e.g. {:program_id => 1}); it must be serializable by Active Job.
    def queue(file, replaced: false, context: nil)
      perform_later(file.id, replaced, context.presence) if Kapa::PiiDetector.enabled? && file&.id
    end

    def scan_status(result, replaced = false)
      case result[:status]
      when "unsupported" then "UN"
      when "error" then "ER"
      when "needs_review" then "NR"
      else result[:count].to_i > 0 ? "PI" : (replaced ? "RD" : "NF")
      end
    end
  end

  def perform(file_id, replaced = false, context = nil)
    return unless Kapa::PiiDetector.enabled?
    file = Kapa::File.find_by(:id => file_id)
    return if file.nil?

    # Not save, here and below: a scan must not change updated_at (the document date) or fail on an old record's validations.
    file.update_columns(:scan_status => "SC")
    begin
      result = scan(file)
    rescue StandardError
      file.update_columns(:scan_status => "ER")
      raise
    end
    result[:status] = "needs_review" if result[:status] == "scanned" && result[:low_quality] && result[:count].to_i == 0
    file.serialize(:ssn_scan, result.merge(:scanned_at => Time.now))
    file.scan_status = self.class.scan_status(result, replaced)
    file.update_columns(Rails.configuration.serialize_field => file[Rails.configuration.serialize_field], :scan_status => file.scan_status)
    logger.info "File #{file.id}: #{result[:status]}, #{result[:count].to_i} possible SSN(s)"

    return unless result[:count].to_i > 0
    begin
      notify(file, result, context || {})
    rescue StandardError => e
      # The result is recorded; a failed notice must not fail the scan.
      logger.error "File #{file.id}: possible SSN, but the notification failed: #{e.message}"
    end
  end

  # Called when a scan finds a possible SSN (file.scan_status is PI). The app overrides it to send its notice; result has
  # :count, :pages and :low_quality (never the matched values), and context is what the app passed to queue.
  def notify(file, result, context)
    logger.warn "File #{file.id}: possible SSN, but the app sends no notification (override Kapa::ScanFileForPiiJob#notify)"
  end

  private

  def scan(file)
    path = file.data.path
    return {:status => "unsupported", :reason => "missing"} if path.blank? || !::File.exist?(path)

    Dir.mktmpdir("ssn_scan") do |tmp|
      input = Kapa::FileTextExtractor.prepare(path, file.data_content_type, :tmpdir => tmp)
      input.nil? ? {:status => "unsupported"} : Kapa::PiiDetector.scan(input).merge(:status => "scanned")
    end
  rescue Kapa::PiiDetector::Unavailable => e
    logger.error "SSN scan unavailable for file #{file.id}: #{e.message}"
    {:status => "error"}
  end
end
