require "test_helper"

# Kapa::ScanFileForPiiJob records the scan on the file (ssn_scan, status) and emails notifications_email on a hit.
# Kapa::PiiDetector.scan is stubbed except in the last test, which runs the real scan (skipped without Presidio).
class Kapa::ScanFileForPiiJobTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  FIXTURES = Kapa::Engine.root.join("test/fixtures/files")
  PROGRAM_EMAIL = "program@example.com"
  FALLBACK_EMAIL = "help@example.com"
  SETTINGS = {:pii_scan_enabled => true, :pii_scan_fallback_email => FALLBACK_EMAIL,
              :pii_uploader_names => {"student" => "the student", "reference" => "a reference"}}

  setup do
    @settings = SETTINGS.keys.to_h { |key| [key, Rails.configuration.try(key)] }
    SETTINGS.each { |key, value| Rails.configuration.send("#{key}=", value) }
    @release, ENV["APP_RELEASE"] = ENV["APP_RELEASE"], "live"
    # The app registers this email; the dummy app has no registry, so create the record here.
    Kapa::Content.create!(:type => "email", :code => "file_ssn_detected", :title => "Uploaded file may contain an SSN", :active => true,
                          :subject => "Uploaded file may contain an SSN ({{ student_name }})",
                          :body => "<p>A file uploaded by {{ uploaded_by }} for {{ student_name }} may contain {{ match_count }} SSN(s)" \
                                   "{% if pages != blank %}, on page(s) {{ pages }}{% endif %}. {{ scan_note }}</p>" \
                                   "<p>{{ sis_url }}/kapa/files/{{ file_id }}</p>")
    @person = Kapa::Person.create!(:first_name => "Jane", :last_name => "Sample")
    @files = []
    ActionMailer::Base.deliveries.clear
  end

  teardown do
    @settings.each { |key, value| Rails.configuration.send("#{key}=", value) }
    ENV["APP_RELEASE"] = @release
    FileUtils.rm_rf(File.join(Rails.configuration.attachment_root.to_s, "kapa", "files"))
  end

  def upload(name = "ssn.txt", uploaded_by: "student")
    Kapa::File.create!(:person => @person, :name => name, :uploaded_by => uploaded_by, :data => (FIXTURES + name).open)
  end

  def hit(count: 1, pages: [2], low_quality: false)
    {:count => count, :max_score => 0.85, :entities => {"US_SSN" => count}, :pages => pages, :ocr => false, :low_quality => low_quality}
  end

  def nothing(low_quality: false)
    {:count => 0, :max_score => 0, :entities => {}, :pages => [], :ocr => low_quality, :low_quality => low_quality}
  end

  # Runs the job with Kapa::PiiDetector.scan returning result (or raising it), and returns the emails sent.
  def perform(file, result, replaced = false, notifications_email: nil)
    scan = result.is_a?(Exception) ? ->(_input) { raise result } : result
    stub_singleton(Kapa::PiiDetector, :scan, scan) { Kapa::ScanFileForPiiJob.perform_now(file.id, replaced, notifications_email) }
    ActionMailer::Base.deliveries.dup
  end

  test "a hit records PI and emails notifications_email, with pages and no values" do
    file = upload
    mails = perform(file, hit(count: 2, pages: [1, 3]), notifications_email: PROGRAM_EMAIL)
    file.reload
    assert_equal "PI", file.status
    assert_equal "Possible SSN", file.status_desc
    assert_equal [2, [1, 3], "scanned"], file.ssn_scan.values_at(:count, :pages, :status)
    assert_equal [PROGRAM_EMAIL], mails.first.to
    assert_match "may contain an SSN", mails.first.subject
    body = mails.first.body.to_s
    assert_includes body, "on page(s) 1, 3"
    assert_includes body, "/kapa/files/#{file.to_param}"
    assert_includes body, "the student"
    assert_no_match(/\d{3}-\d{2}-\d{4}/, body)
  end

  test "nothing found records NF and sends no email" do
    file = upload
    assert_empty perform(file, nothing)
    assert_equal "NF", file.reload.status
  end

  test "a replaced file that scans clean records RD" do
    file = upload
    perform(file, nothing, true)
    assert_equal "RD", file.reload.status
  end

  test "a poor scan with nothing found needs review, without an email" do
    file = upload
    assert_empty perform(file, nothing(low_quality: true))
    assert_equal "NR", file.reload.status
    assert_equal "needs_review", file.ssn_scan[:status]
  end

  test "a poor scan with a hit is emailed with the scan note" do
    file = upload
    mails = perform(file, hit(low_quality: true))
    assert_equal "PI", file.reload.status
    assert_includes mails.first.body.to_s, "poor quality"
  end

  test "an unsupported type records UN without an email" do
    file = upload
    file.update_column(:data_content_type, "application/zip")
    assert_empty perform(file, hit)
    assert_equal "UN", file.reload.status
  end

  test "a file missing from the attachment store records UN" do
    file = upload
    File.delete(file.data.path)
    perform(file, hit)
    assert_equal "UN", file.reload.status
    assert_equal "missing", file.ssn_scan[:reason]
  end

  test "an unavailable scanner records ER without an email" do
    file = upload
    assert_empty perform(file, Kapa::PiiDetector::Unavailable.new("python missing"))
    assert_equal "ER", file.reload.status
  end

  test "the file is SC (scanning) while the scan runs" do
    file = upload
    during = nil
    perform(file, ->(_input) { during = Kapa::File.find(file.id).status; nothing })
    assert_equal "SC", during
    assert_equal "NF", file.reload.status
  end

  test "an unexpected error records ER, not SC, and is raised" do
    file = upload
    assert_raises(RuntimeError) { perform(file, RuntimeError.new("boom")) }
    assert_equal "ER", file.reload.status
  end

  test "a re-scan replaces the previous result" do
    file = upload
    perform(file, hit)
    perform(file, Kapa::PiiDetector::Unavailable.new("down"))
    scan = file.reload.ssn_scan
    assert_equal "error", scan[:status]
    assert_nil scan[:count]
  end

  test "without notifications_email the email goes to pii_scan_fallback_email" do
    assert_equal [FALLBACK_EMAIL], perform(upload, hit).first.to
  end

  test "without any address no email is sent" do
    Rails.configuration.pii_scan_fallback_email = nil
    file = upload
    assert_empty perform(file, hit)
    assert_equal "PI", file.reload.status
  end

  test "the email names the uploader from pii_uploader_names, or by uploaded_by" do
    assert_includes perform(upload(uploaded_by: "reference"), hit).first.body.to_s, "a reference"
    assert_includes perform(upload(uploaded_by: "jdoe"), hit).last.body.to_s, "uploaded by jdoe for"
  end

  test "beta sends only to the fallback address, naming notifications_email in the subject" do
    ENV["APP_RELEASE"] = "beta"
    mail = perform(upload, hit, notifications_email: PROGRAM_EMAIL).first
    assert_equal [FALLBACK_EMAIL], mail.to
    assert mail.subject.start_with?("[Beta: for #{PROGRAM_EMAIL}] ")
  end

  test "a scan does not change the file's updated_at" do
    file = upload
    file.update_column(:updated_at, 2.days.ago)
    updated_at = file.reload.updated_at
    perform(file, hit)
    assert_equal updated_at, file.reload.updated_at
  end

  test "does nothing when PII detection is off" do
    Rails.configuration.pii_scan_enabled = false
    file = upload
    assert_empty perform(file, hit)
    assert_nil file.reload.status
  end

  test "queue queues a scan only when PII detection is on" do
    file = upload
    Kapa::ScanFileForPiiJob.queue(file, :replaced => true)
    assert_enqueued_with(:job => Kapa::ScanFileForPiiJob, :args => [file.id, true, nil])
    Kapa::ScanFileForPiiJob.queue(file, :notifications_email => PROGRAM_EMAIL)
    assert_enqueued_with(:job => Kapa::ScanFileForPiiJob, :args => [file.id, false, PROGRAM_EMAIL])
    clear_enqueued_jobs
    Rails.configuration.pii_scan_enabled = false
    Kapa::ScanFileForPiiJob.queue(file)
    assert_no_enqueued_jobs
  end

  test "the real scan flags a fake SSN in a text file" do
    skip "Presidio is not installed (#{Kapa::PiiDetector.python})" unless File.executable?(Kapa::PiiDetector.python)
    file = upload
    Kapa::ScanFileForPiiJob.perform_now(file.id)
    assert_equal "PI", file.reload.status
    assert_equal 1, ActionMailer::Base.deliveries.size
  end
end
