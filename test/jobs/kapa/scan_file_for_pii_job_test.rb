require "test_helper"

# Kapa::ScanFileForPiiJob records the scan on the file (ssn_scan, scan_status) and calls notify on a hit, which the app
# overrides; here notify is replaced to record its calls. Kapa::PiiDetector.scan is stubbed except in the last test,
# which runs the real scan (skipped without Presidio).
class Kapa::ScanFileForPiiJobTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  FIXTURES = Kapa::Engine.root.join("test/fixtures/files")

  setup do
    @scan_enabled = Rails.configuration.try(:pii_scan_enabled)
    Rails.configuration.pii_scan_enabled = true
    @person = Kapa::Person.create!(:first_name => "Jane", :last_name => "Sample")
    @notices = notices = []
    Kapa::ScanFileForPiiJob.define_method(:notify) { |file, result, context| notices << [file.id, result, context] }
  end

  teardown do
    Kapa::ScanFileForPiiJob.remove_method(:notify)
    Rails.configuration.pii_scan_enabled = @scan_enabled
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

  # Runs the job with Kapa::PiiDetector.scan returning result (or raising it), and returns the notify calls.
  def perform(file, result, replaced = false, context: nil)
    scan = result.is_a?(Exception) ? ->(_input) { raise result } : result
    stub_singleton(Kapa::PiiDetector, :scan, scan) { Kapa::ScanFileForPiiJob.perform_now(file.id, replaced, context) }
    @notices.dup
  end

  test "a hit records PI and calls notify with the result and the app's context" do
    file = upload
    notices = perform(file, hit(count: 2, pages: [1, 3]), context: {:program_id => 7})
    file.reload
    assert_equal "PI", file.scan_status
    assert_equal "Possible PII", file.scan_status_desc
    assert_equal [2, [1, 3], "scanned"], file.ssn_scan.values_at(:count, :pages, :status)
    assert_equal 1, notices.size
    file_id, result, context = notices.first
    assert_equal [file.id, 2, [1, 3]], [file_id, result[:count], result[:pages]]
    assert_equal({:program_id => 7}, context)
  end

  test "without a context notify gets an empty hash" do
    assert_equal({}, perform(upload, hit).first.last)
  end

  test "a failing notify is logged and does not fail the scan" do
    Kapa::ScanFileForPiiJob.define_method(:notify) { |*| raise "mail down" }
    file = upload
    perform(file, hit)
    assert_equal "PI", file.reload.scan_status
  end

  test "the engine's notify only logs" do
    Kapa::ScanFileForPiiJob.remove_method(:notify)
    file = upload
    perform(file, hit)
    assert_equal "PI", file.reload.scan_status
  ensure
    Kapa::ScanFileForPiiJob.define_method(:notify) { |*| }
  end

  test "nothing found records NF and does not notify" do
    file = upload
    assert_empty perform(file, nothing)
    assert_equal "NF", file.reload.scan_status
  end

  test "a replaced file that scans clean records RD" do
    file = upload
    perform(file, nothing, true)
    assert_equal "RD", file.reload.scan_status
  end

  test "a poor scan with nothing found needs review, without a notice" do
    file = upload
    assert_empty perform(file, nothing(low_quality: true))
    assert_equal "NR", file.reload.scan_status
    assert_equal "needs_review", file.ssn_scan[:status]
  end

  test "a poor scan with a hit notifies with low_quality" do
    file = upload
    notices = perform(file, hit(low_quality: true))
    assert_equal "PI", file.reload.scan_status
    assert notices.first[1][:low_quality]
  end

  test "an unsupported type records UN without a notice" do
    file = upload
    file.update_column(:data_content_type, "application/zip")
    assert_empty perform(file, hit)
    assert_equal "UN", file.reload.scan_status
  end

  test "a file missing from the attachment store records UN" do
    file = upload
    File.delete(file.data.path)
    perform(file, hit)
    assert_equal "UN", file.reload.scan_status
    assert_equal "missing", file.ssn_scan[:reason]
  end

  test "an unavailable scanner records ER without a notice" do
    file = upload
    assert_empty perform(file, Kapa::PiiDetector::Unavailable.new("python missing"))
    assert_equal "ER", file.reload.scan_status
  end

  test "the file is SC (scanning) while the scan runs" do
    file = upload
    during = nil
    perform(file, ->(_input) { during = Kapa::File.find(file.id).scan_status; nothing })
    assert_equal "SC", during
    assert_equal "NF", file.reload.scan_status
  end

  test "an unexpected error records ER, not SC, and is raised" do
    file = upload
    assert_raises(RuntimeError) { perform(file, RuntimeError.new("boom")) }
    assert_equal "ER", file.reload.scan_status
  end

  test "a re-scan replaces the previous result" do
    file = upload
    perform(file, hit)
    perform(file, Kapa::PiiDetector::Unavailable.new("down"))
    scan = file.reload.ssn_scan
    assert_equal "error", scan[:status]
    assert_nil scan[:count]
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
    assert_nil file.reload.scan_status
  end

  test "queue queues a scan only when PII detection is on" do
    file = upload
    Kapa::ScanFileForPiiJob.queue(file, :replaced => true)
    assert_enqueued_with(:job => Kapa::ScanFileForPiiJob, :args => [file.id, true, nil])
    Kapa::ScanFileForPiiJob.queue(file, :context => {:program_id => 7})
    assert_enqueued_with(:job => Kapa::ScanFileForPiiJob, :args => [file.id, false, {:program_id => 7}])
    clear_enqueued_jobs
    Rails.configuration.pii_scan_enabled = false
    Kapa::ScanFileForPiiJob.queue(file)
    assert_no_enqueued_jobs
  end

  test "the real scan flags a fake SSN in a text file" do
    skip "Presidio is not installed (#{Kapa::PiiDetector.python})" unless File.executable?(Kapa::PiiDetector.python)
    file = upload
    Kapa::ScanFileForPiiJob.perform_now(file.id)
    assert_equal "PI", file.reload.scan_status
    assert_equal 1, @notices.size
  end
end
