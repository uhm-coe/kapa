require "test_helper"

# Kapa::PiiRedactor makes a redacted copy in a temp directory: image-only PDFs, images, or text.
# Tests that run Presidio are skipped when the /opt/presidio virtualenv is not installed.
class PiiRedactorTest < ActiveSupport::TestCase
  FIXTURES = Kapa::Engine.root.join("test/fixtures/files")

  def presidio_installed?
    ::File.executable?(Kapa::PiiDetector.python)
  end

  def redact(name, content_type)
    Dir.mktmpdir do |tmp|
      result = Kapa::PiiRedactor.redact(FIXTURES.join(name), content_type, :tmpdir => tmp)
      yield result, tmp
    end
  end

  # Pure black pixels in an image, counted with Pillow in the Presidio virtualenv.
  def black_pixels(path)
    script = "import sys; from PIL import Image; print(Image.open(sys.argv[1]).convert('L').histogram()[0])"
    Open3.capture2(Kapa::PiiDetector.python, "-c", script, path.to_s).first.to_i
  end

  # What the scan finds in a copy (it should find nothing).
  def rescan(result)
    Dir.mktmpdir { |tmp| Kapa::PiiDetector.scan(Kapa::FileTextExtractor.prepare(result[:path], result[:content_type], :tmpdir => tmp)) }
  end

  test "supported types" do
    assert Kapa::PiiRedactor.supported?("application/pdf")
    assert Kapa::PiiRedactor.supported?("image/gif")
    assert Kapa::PiiRedactor.supported?("text/plain")
    assert_not Kapa::PiiRedactor.supported?("application/vnd.openxmlformats-officedocument.wordprocessingml.document")
    assert_not Kapa::PiiRedactor.supported?("application/zip")
  end

  test "an unsupported type raises Unsupported" do
    assert_raises(Kapa::PiiRedactor::Unsupported) { redact("ssn.docx", "application/vnd.openxmlformats-officedocument.wordprocessingml.document") {} }
  end

  test "a PDF over pii_redact_max_pages raises TooLarge" do
    Rails.configuration.pii_redact_max_pages = 1
    assert_raises(Kapa::PiiRedactor::TooLarge) { redact("scanned_ssn.pdf", "application/pdf") {} }
  ensure
    Rails.configuration.pii_redact_max_pages = 15
  end

  test "a corrupt PDF raises Unavailable" do
    Tempfile.create(["corrupt", ".pdf"]) do |file|
      file.write("%PDF-1.4 not really a PDF"); file.flush
      Dir.mktmpdir do |tmp|
        assert_raises(Kapa::PiiDetector::Unavailable) { Kapa::PiiRedactor.redact(file.path, "application/pdf", :tmpdir => tmp) }
      end
    end
  end

  test "a PDF becomes an image-only PDF with every page, and the copy scans clean" do
    skip "Presidio is not installed (#{Kapa::PiiDetector.python})" unless presidio_installed?
    redact("text_ssn.pdf", "application/pdf") do |result, tmp|
      assert_equal 2, result[:count]
      assert_equal [2], result[:pages]
      assert result[:path].start_with?(tmp)
      assert_equal "application/pdf", result[:content_type]
      assert_equal 2, Kapa::PiiRedactor.page_count(result[:path])
      assert_equal "", Kapa::FileTextExtractor.run("pdftotext", result[:path], "-").delete("\f").strip  # no text layer
      assert_equal 0, rescan(result)[:count]
    end
  end

  test "an image is blacked out where the SSN was, and keeps its type" do
    skip "Presidio is not installed (#{Kapa::PiiDetector.python})" unless presidio_installed?
    redact("photo_misread.png", "image/png") do |result, _tmp|
      assert_equal 2, result[:count]
      assert_equal "image/png", result[:content_type]
      assert_equal 0, rescan(result)[:count]
      # Many pure black pixels now (the boxes); the original photo has none.
      assert_equal 0, black_pixels(FIXTURES.join("photo_misread.png"))
      assert_operator black_pixels(result[:path]), :>, 5000
    end
  end

  test "text has each SSN replaced" do
    skip "Presidio is not installed (#{Kapa::PiiDetector.python})" unless presidio_installed?
    redact("ssn.txt", "text/plain") do |result, _tmp|
      assert_equal 1, result[:count]
      text = ::File.read(result[:path])
      assert_includes text, "SSN: [SSN REDACTED]"
      assert_not_includes text, "538 21 7746"
    end
  end
end
