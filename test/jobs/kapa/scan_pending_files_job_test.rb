require "test_helper"

# Kapa::ScanPendingFilesJob (nightly) scans uploads that have no scan yet or whose scan failed.
class Kapa::ScanPendingFilesJobTest < ActiveSupport::TestCase
  SETTINGS = {:pii_scan_enabled => true, :pii_scan_since => nil, :pii_sweep_limit => nil}

  setup do
    @settings = SETTINGS.keys.to_h { |key| [key, Rails.configuration.try(key)] }
    SETTINGS.each { |key, value| Rails.configuration.send("#{key}=", value) }
    Rails.configuration.pii_scan_since = 1.week.ago
    @person = Kapa::Person.create!(:first_name => "Jane", :last_name => "Sample")
  end

  teardown do
    @settings.each { |key, value| Rails.configuration.send("#{key}=", value) }
  end

  # A file row without an attachment: the sweep only selects ids (the scan job is stubbed).
  def file(status: nil, uploaded_by: "student", created_at: Time.now, **attributes)
    @person.files.create!({:name => "doc", :uploaded_by => uploaded_by, :status => status, :active => true}.merge(attributes))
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
    pending, failed, blank, unfinished = file, file(status: "ER"), file(status: ""), file(status: "SC")
    skipped = %w[PI NR NF RV RD UN].map { |status| file(status: status) }
    scanned = sweep
    picked = [pending, failed, blank, unfinished]
    assert_equal picked.map(&:id).sort, (scanned & (picked + skipped).map(&:id)).sort
  end

  test "scans every uploader's files, staff uploads included" do
    files = [file(uploaded_by: "reference"), file(uploaded_by: "admin")]
    assert_equal files.map(&:id), sweep & files.map(&:id)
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

  test "does nothing when PII detection is off" do
    file
    Rails.configuration.pii_scan_enabled = false
    assert_empty sweep
  end
end
