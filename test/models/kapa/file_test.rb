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
end
