require 'test_helper'

class Kapa::FileTest < ActiveSupport::TestCase
  teardown do
    # Paperclip writes outside the database, so the transaction does not undo it.
    FileUtils.rm_rf(File.join(Rails.configuration.attachment_root.to_s, "kapa", "files"))
  end

  test "stores an attached pdf" do
    file = Kapa::File.create!(name: "Sample", data: file_fixture("sample.pdf").open)

    assert_equal "sample.pdf", file.data_file_name
    assert_equal "application/pdf", file.content_type
    assert_equal file_fixture("sample.pdf").size, file.file_size
    assert File.exist?(file.data.path)
    assert_equal file_fixture("sample.pdf").binread, File.binread(file.data.path)
  end

  test "rejects a content type that is not allowed" do
    html = Tempfile.new(["page", ".html"])
    html.write("<html><body>Hello</body></html>")
    html.rewind

    file = Kapa::File.new(name: "Page", data: html)
    assert_not file.valid?
    assert file.errors[:data_content_type].any?
  ensure
    html&.close!
  end

  test "reports application/x-pdf as application/pdf" do
    assert_equal "application/pdf", Kapa::File.new(data_content_type: "application/x-pdf").content_type
  end

  test "document fields" do
    file = Kapa::File.create!(name: "Sample", data: file_fixture("sample.pdf").open)
    assert_equal "FL" + file.id.to_s.rjust(9, "0"), file.document_id
    assert_equal "File", file.document_type
    assert_equal "Sample", file.document_title
  end

  test "scan_status_desc reads the scan_status property" do
    assert_equal "Possible PII", Kapa::File.new(scan_status: "PI").scan_status_desc
    assert_equal "Reviewed", Kapa::File.new(scan_status: "RV").scan_status_desc
  end

  test "archived? when archived_at is set" do
    assert Kapa::File.new(archived_at: Time.now).archived?
    assert_not Kapa::File.new.archived?
  end

  test "ssn_flagged? for possible SSN and needs review only" do
    assert Kapa::File.new(scan_status: "PI").ssn_flagged?
    assert Kapa::File.new(scan_status: "NR").ssn_flagged?
    %w[NF RV RD UN ER].push(nil).each { |status| assert_not Kapa::File.new(scan_status: status).ssn_flagged? }
  end

  test "ssn_scan holds the last scan" do
    file = Kapa::File.create!(name: "Sample", data: file_fixture("sample.pdf").open)
    assert_equal({}, file.ssn_scan)
    file.update_serialized_attributes!(:ssn_scan, count: 2, pages: [1, 3])
    assert_equal [1, 3], file.reload.ssn_scan[:pages]
  end

  test "search filters by scan_status" do
    flagged = Kapa::File.create!(name: "Flagged", scan_status: "PI", data: file_fixture("sample.pdf").open)
    clean = Kapa::File.create!(name: "Clean", scan_status: "NF", data: file_fixture("sample.pdf").open)
    user = Kapa::User.find_by!(uid: "admin")
    found = Kapa::File.search(filter: {user: user, scan_status: "PI"})
    assert_includes found, flagged
    assert_not_includes found, clean
    assert_includes Kapa::File.search(filter: {user: user, scan_status: ""}), clean
  end
end
