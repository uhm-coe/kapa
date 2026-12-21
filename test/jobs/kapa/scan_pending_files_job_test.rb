require "test_helper"

# Kapa::ScanPendingFilesJob (nightly) scans uploads that have no scan yet or whose scan failed, then calls notify with
# a summary, which the app overrides; here notify is replaced to record its calls.
class Kapa::ScanPendingFilesJobTest < ActiveSupport::TestCase
  SETTINGS = {:pii_scan_enabled => true, :pii_scan_since => nil, :pii_sweep_limit => nil}

  setup do
    @settings = SETTINGS.keys.to_h { |key| [key, Rails.configuration.try(key)] }
    SETTINGS.each { |key, value| Rails.configuration.send("#{key}=", value) }
    Rails.configuration.pii_scan_since = 1.week.ago
    @person = Kapa::Person.create!(:first_name => "Jane", :last_name => "Sample")
    @summaries = summaries = []
    Kapa::ScanPendingFilesJob.define_method(:notify) { |summary| summaries << summary }
  end

  teardown do
    Kapa::ScanPendingFilesJob.remove_method(:notify)
    @settings.each { |key, value| Rails.configuration.send("#{key}=", value) }
  end

  # A file row without an attachment: the sweep only selects ids (the scan job is stubbed).
  def file(scan_status: nil, uploaded_by: "student", created_at: Time.now, **attributes)
    @person.files.create!({:name => "doc", :uploaded_by => uploaded_by, :scan_status => scan_status, :active => true}.merge(attributes))
           .tap { |f| f.update_column(:created_at, created_at) }
  end

  # Runs the sweep with Kapa::ScanFileForPiiJob.perform_now replaced; returns the scanned ids.
  def sweep(raise_for: nil)
    scanned = []
    scan = ->(id, *) { raise "boom" if id == raise_for; scanned << id }
    stub_singleton(Kapa::ScanFileForPiiJob, :perform_now, scan) { Kapa::ScanPendingFilesJob.perform_now }
    scanned
  end

  test "scans unscanned, failed and unfinished uploads only" do
    pending, failed, blank, unfinished = file, file(scan_status: "ER"), file(scan_status: ""), file(scan_status: "SC")
    skipped = %w[PI NR NF RV RD UN].map { |scan_status| file(scan_status: scan_status) }
    scanned = sweep
    picked = [pending, failed, blank, unfinished]
    assert_equal picked.map(&:id).sort, (scanned & (picked + skipped).map(&:id)).sort
  end

  test "scans every uploader's files, staff uploads included" do
    files = [file(uploaded_by: "reference"), file(uploaded_by: "admin")]
    assert_equal files.map(&:id), sweep & files.map(&:id)
  end

  test "skips archived files" do
    archived = file(archived_at: Time.now)
    assert_not_includes sweep, archived.id
  end

  test "skips inactive files and files from before pii_scan_since" do
    files = [file(active: false), file(created_at: 1.month.ago)]
    assert_empty sweep & files.map(&:id)
  end

  test "stops at pii_sweep_limit" do
    3.times { file }
    Rails.configuration.pii_sweep_limit = 2
    assert_equal 2, sweep.size
  end

  test "goes on with the next file when one fails" do
    first, second = file, file
    assert_includes sweep(raise_for: first.id), second.id
  end

  test "notifies a summary of scanned and failed files" do
    first, second = file, file
    sweep(raise_for: first.id)
    assert_equal 1, @summaries.size
    assert_includes @summaries.first[:scanned], second.id
    assert_not_includes @summaries.first[:scanned], first.id
    assert_equal({first.id => "boom"}, @summaries.first[:failed])
  end

  test "does not notify when no file is pending" do
    sweep
    assert_empty @summaries
  end

  test "a failing notify is logged and does not fail the sweep" do
    Kapa::ScanPendingFilesJob.define_method(:notify) { |*| raise "mail down" }
    file
    assert_nothing_raised { sweep }
  end

  test "the engine's notify only logs" do
    Kapa::ScanPendingFilesJob.remove_method(:notify)
    file
    assert_nothing_raised { sweep }
  ensure
    Kapa::ScanPendingFilesJob.define_method(:notify) { |*| }
  end

  test "does nothing when PII detection is off" do
    file
    Rails.configuration.pii_scan_enabled = false
    assert_empty sweep
  end
end
