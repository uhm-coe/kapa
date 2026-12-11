require "test_helper"

# Kapa::FileTextExtractor turns an upload into text, page images for OCR, or nil (not scanned).
# Fixtures are in test/fixtures/files/ (fake numbers only; see generate.py there).
class FileTextExtractorTest < ActiveSupport::TestCase
  FIXTURES = Kapa::Engine.root.join("test/fixtures/files")
  DOCX = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
  XLSX = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
  ODT = "application/vnd.oasis.opendocument.text"

  def prepare(name, content_type, tmpdir = nil)
    Kapa::FileTextExtractor.prepare(FIXTURES.join(name), content_type, :tmpdir => tmpdir)
  end

  def poppler_installed?
    system("which pdftotext pdfimages pdftoppm > /dev/null 2>&1")
  end

  test "text PDF gives its text, with a form feed after each page" do
    skip "poppler-utils is not installed" unless poppler_installed?
    result = prepare("text_ssn.pdf", "application/pdf")
    pages = result[:text].split("\f")
    assert_equal 2, pages.reject(&:blank?).size
    assert_match(/SSN: 412-58-3907/, pages[1])
  end

  test "scanned PDF is rendered to one PNG per page in tmpdir" do
    skip "poppler-utils is not installed" unless poppler_installed?
    Dir.mktmpdir do |tmp|
      result = prepare("scanned_ssn.pdf", "application/pdf", tmp)
      assert_equal %w[page-1.png page-2.png], result[:images].map { |path| ::File.basename(path) }
      assert result[:images].all? { |path| path.start_with?(tmp) && ::File.size(path) > 0 }
    end
  end

  test "a PDF with one scanned page among typed pages is OCRed" do
    skip "poppler-utils is not installed" unless poppler_installed?
    Dir.mktmpdir do |tmp|
      assert_equal 2, prepare("mixed_ssn.pdf", "application/x-pdf", tmp)[:images].size
    end
  end

  test "a scanned PDF needs a tmpdir" do
    skip "poppler-utils is not installed" unless poppler_installed?
    assert_raises(ArgumentError) { prepare("scanned_ssn.pdf", "application/pdf") }
  end

  test "images are passed through as they are" do
    assert_equal({:images => [FIXTURES.join("photo_ssn.png").to_s]}, prepare("photo_ssn.png", "image/png"))
    assert_equal({:images => [FIXTURES.join("poor_scan.jpg").to_s]}, prepare("poor_scan.jpg", "image/jpeg"))
  end

  test "Word, Excel and ODF text keeps labels next to their values" do
    assert_includes prepare("ssn.docx", DOCX)[:text], "Social Security Number: 538-21-7746\n"
    assert_includes prepare("ssn.xlsx", XLSX)[:text], "SSN\t412-58-3907\n"
    assert_includes prepare("ssn.odt", ODT)[:text], "SSN 671.04.2289"
  end

  test "plain text is read as UTF-8" do
    text = prepare("ssn.txt", "text/plain")[:text]
    assert_equal Encoding::UTF_8, text.encoding
    assert_includes text, "SSN: 538 21 7746"
  end

  test "unsupported types give nil" do
    assert_nil prepare("legacy.doc", "application/msword")
    assert_nil prepare("ssn.txt", "application/zip")
    assert_nil prepare("ssn.txt", "audio/mpeg")
  end

  test "a corrupt file gives nil instead of raising" do
    skip "poppler-utils is not installed" unless poppler_installed?
    Tempfile.create(["corrupt", ".pdf"]) do |file|
      file.write("%PDF-1.4 not really a PDF"); file.flush
      assert_nil Kapa::FileTextExtractor.prepare(file.path, "application/pdf")
      assert_nil Kapa::FileTextExtractor.prepare(file.path, DOCX)
    end
  end
end
