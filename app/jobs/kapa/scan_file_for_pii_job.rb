# Scans an uploaded file for possible SSNs (Kapa::FileTextExtractor + Kapa::PiiDetector), records the result on
# the file, and emails notifications_email (the app decides who; e.g. the program's contact) when it may contain one. The system only flags: it never changes, blocks or
# redacts the file. Neither the record nor the email holds the matched values. Runs only when PII detection is
# on (Rails.configuration.pii_scan_enabled). Inherits the app's ApplicationJob (logging, failure notices).
#   ssn_scan (serialized): status, count, entities, pages, max_score, ocr, ocr_confidence, low_quality, scanned_at
#   status: file_status code (PI, NR, NF, UN, ER; RD after a replaced file is re-scanned clean). SC (scanning) while
#     the scan runs; ER if it raises, so a file is not left on SC.
# App settings (optional):
#   pii_scan_fallback_email: gets the email when no notifications_email is given, and every email on beta
#     (Kapa.beta?). Without it, those emails are not sent.
#   pii_uploader_names: {uploaded_by => how the email names the uploader}, e.g. {"makalei_user" => "the student"}.
#     Other uploaders (staff) are named by their uploaded_by value.
# The email is the file_ssn_detected content, which the app registers (see README.md, "PII Detection").
class Kapa::ScanFileForPiiJob < ::ApplicationJob
  queue_as :default

  # Queues a scan of the file when PII detection is on: after an upload, or with replaced: true after staff
  # replaced the file (a clean re-scan then marks it Redacted, RD). A hit is emailed to notifications_email,
  # or to pii_scan_fallback_email without it.
  def self.queue(file, replaced: false, notifications_email: nil)
    perform_later(file.id, replaced, notifications_email.presence) if Kapa::PiiDetector.enabled? && file&.id
  end

  def perform(file_id, replaced = false, notifications_email = nil)
    return unless Kapa::PiiDetector.enabled?
    file = Kapa::File.find_by(:id => file_id)
    return if file.nil?

    # Not save, here and below: a scan must not change updated_at (the document date) or fail on an old record's validations.
    file.update_columns(:status => "SC")
    begin
      result = scan(file)
    rescue StandardError
      file.update_columns(:status => "ER")
      raise
    end
    result[:status] = "needs_review" if result[:status] == "scanned" && result[:low_quality] && result[:count].to_i == 0
    file.serialize(:ssn_scan, result.merge(:scanned_at => Time.now))
    file.status = self.class.file_status(result, replaced)
    file.update_columns(Rails.configuration.serialize_field => file[Rails.configuration.serialize_field], :status => file.status)
    logger.info "File #{file.id}: #{result[:status]}, #{result[:count].to_i} possible SSN(s)"

    notify(file, result, notifications_email.presence) if result[:count].to_i > 0
  end

  def self.file_status(result, replaced = false)
    case result[:status]
    when "unsupported" then "UN"
    when "error" then "ER"
    when "needs_review" then "NR"
    else result[:count].to_i > 0 ? "PI" : (replaced ? "RD" : "NF")
    end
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

  def notify(file, result, notifications_email)
    fallback = Rails.configuration.try(:pii_scan_fallback_email).presence
    to = Kapa.beta? ? fallback : (notifications_email || fallback)
    if to.blank?
      logger.warn "File #{file.id}: possible SSN, but no address to notify (pii_scan_fallback_email)"
      return
    end
    person = file.person
    scan_note = "The file is a scan of poor quality, so there may be more." if result[:low_quality]
    uploader = Rails.configuration.try(:pii_uploader_names).to_h.fetch(file.uploaded_by, file.uploaded_by).to_s
    Kapa::KapaMailer.build_from_content("file_ssn_detected", {:to => to},
      {:student_name => person&.full_name_ordered, :file_name => file.name, :person_id => person&.to_param,
       :file_id => file.to_param, :match_count => result[:count], :pages => Array(result[:pages]).join(", "),
       :scan_note => scan_note.to_s, :uploaded_by => uploader},
      :subject_prefix => ("[Beta: for #{notifications_email || to}] " if Kapa.beta?)).deliver_now
  rescue StandardError => e
    logger.error "Failed to send the SSN notice for file #{file.id} to #{to}: #{e.message}"
  end
end
