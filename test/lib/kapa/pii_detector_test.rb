require "test_helper"

# Kapa::PiiDetector runs pii_scan.py (Presidio) and returns counts and pages, never the values.
# The integration tests run the real script on the fixtures in test/fixtures/files/ (fake numbers)
# and are skipped when the /opt/presidio virtualenv is not installed.
class PiiDetectorTest < ActiveSupport::TestCase
  FIXTURES = Kapa::Engine.root.join("test/fixtures/files")
  CONTENT_TYPES = {".pdf" => "application/pdf", ".png" => "image/png", ".jpg" => "image/jpeg", ".txt" => "text/plain",
                   ".doc" => "application/msword", ".odt" => "application/vnd.oasis.opendocument.text",
                   ".docx" => "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
                   ".xlsx" => "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"}
  Status = Struct.new(:exitstatus) do
    def success? = exitstatus == 0
    def to_s = "exit #{exitstatus}"
  end

  # Replaces Open3.capture3 for the block, recording each call's arguments (minitest 6 has no stubs).
  def stub_capture3(output, exitstatus = 0, errors = "")
    calls, original = [], Open3.method(:capture3)
    Open3.define_singleton_method(:capture3) { |*args, **options| calls << [args, options]; [output, errors, Status.new(exitstatus)] }
    yield calls
  ensure
    Open3.define_singleton_method(:capture3, original)
  end

  def presidio_installed?
    ::File.executable?(Kapa::PiiDetector.python)
  end

  test "parses the script's JSON into counts and pages" do
    json = {:counts => {"US_SSN" => 2}, :max_score => 0.85, :pages => [1, 3], :ocr => true, :ocr_confidence => 91.4, :low_quality => false}.to_json
    stub_capture3(json) do
      result = Kapa::PiiDetector.scan(:images => ["a.png", "b.png", "c.png"])
      assert_equal({:count => 2, :max_score => 0.85, :entities => {"US_SSN" => 2}, :pages => [1, 3], :ocr => true,
                    :ocr_confidence => 91.4, :low_quality => false}, result)
    end
  end

  test "no hits" do
    stub_capture3({:counts => {}, :max_score => 0, :pages => [], :ocr => false, :low_quality => false}.to_json) do
      result = Kapa::PiiDetector.scan(:text => "Aloha")
      assert_equal 0, result[:count]
      assert_equal [], result[:pages]
    end
  end

  test "passes low_quality through" do
    stub_capture3({:counts => {}, :max_score => 0, :pages => [], :ocr => true, :ocr_confidence => 12.0, :low_quality => true}.to_json) do
      assert Kapa::PiiDetector.scan(:images => ["a.png"])[:low_quality]
    end
  end

  test "sends text on stdin, with the configured entities and threshold" do
    stub_capture3({:counts => {}}.to_json) do |calls|
      Kapa::PiiDetector.scan(:text => "SSN: 412-58-3907")
      args, options = calls.first
      assert_equal ["timeout", "120", Kapa::PiiDetector.python, Kapa::PiiDetector::SCAN_SCRIPT,
                    "--entities", "US_SSN", "--threshold", "0.4"], args
      assert_equal "SSN: 412-58-3907", options[:stdin_data]
    end
  end

  test "passes image paths as arguments, with more time per page" do
    stub_capture3({:counts => {}}.to_json) do |calls|
      Kapa::PiiDetector.scan(:images => ["/tmp/page-1.png", "/tmp/page-2.png"])
      args, options = calls.first
      assert_equal "150", args[1]
      assert_equal ["--image", "/tmp/page-1.png", "--image", "/tmp/page-2.png"], args.last(4)
      assert_equal "", options[:stdin_data]
    end
  end

  test "a failing script raises Unavailable" do
    stub_capture3("", 1, "ModuleNotFoundError: No module named 'presidio_analyzer'") do
      error = assert_raises(Kapa::PiiDetector::Unavailable) { Kapa::PiiDetector.scan(:text => "x") }
      assert_includes error.message, "presidio_analyzer"
    end
  end

  test "a timeout raises Unavailable" do
    stub_capture3("", 124) do
      error = assert_raises(Kapa::PiiDetector::Unavailable) { Kapa::PiiDetector.scan(:text => "x") }
      assert_includes error.message, "timed out"
    end
  end

  test "output that is not JSON raises Unavailable" do
    stub_capture3("Traceback ...") do
      assert_raises(Kapa::PiiDetector::Unavailable) { Kapa::PiiDetector.scan(:text => "x") }
    end
  end

  test "a missing python raises Unavailable" do
    python, Rails.configuration.pii_python = Rails.configuration.try(:pii_python), "/nonexistent/python3"
    assert_raises(Kapa::PiiDetector::Unavailable) { Kapa::PiiDetector.scan(:text => "x") }
  ensure
    Rails.configuration.pii_python = python
  end

  # --- Integration: the real script on the fixtures ---

  test "finds fake SSNs in text, with and without a label" do
    skip "Presidio is not installed (#{Kapa::PiiDetector.python})" unless presidio_installed?
    assert_equal 1, Kapa::PiiDetector.scan(:text => ::File.read(FIXTURES.join("ssn.txt")))[:count]
    assert_equal 1, Kapa::PiiDetector.scan(:text => "Social Security No. 305771452")[:count]
    assert_equal 0, Kapa::PiiDetector.scan(:text => "Student numbers: 305771452, 412583907")[:count]
    assert_equal 0, Kapa::PiiDetector.scan(:text => ::File.read(FIXTURES.join("invalid_ssns.txt")))[:count]
  end

  test "reports pages from form feeds in text" do
    skip "Presidio is not installed (#{Kapa::PiiDetector.python})" unless presidio_installed?
    result = Kapa::PiiDetector.scan(:text => "Cover letter\f\fSSN: 412-58-3907\f")
    assert_equal [3], result[:pages]
  end

  test "OCRs images: a photo, a label on the line above, misread digits, and an unreadable scan" do
    skip "Presidio is not installed (#{Kapa::PiiDetector.python})" unless presidio_installed?
    assert_equal({:count => 1, :pages => [1]}, Kapa::PiiDetector.scan(:images => [FIXTURES.join("photo_ssn.png")]).slice(:count, :pages))
    assert_equal 1, Kapa::PiiDetector.scan(:images => [FIXTURES.join("photo_split_label.png")])[:count]
    assert_equal 2, Kapa::PiiDetector.scan(:images => [FIXTURES.join("photo_misread.png")])[:count]
    poor = Kapa::PiiDetector.scan(:images => [FIXTURES.join("poor_scan.jpg")])
    assert_equal 0, poor[:count]
    assert poor[:low_quality]
  end

  test "every fixture matches expected.yml" do
    skip "Presidio is not installed (#{Kapa::PiiDetector.python})" unless presidio_installed?
    YAML.load_file(FIXTURES.join("expected.yml")).each do |name, expected|
      path = FIXTURES.join(name)
      Dir.mktmpdir("ssn_scan") do |tmp|
        input = Kapa::FileTextExtractor.prepare(path, CONTENT_TYPES.fetch(::File.extname(name)), :tmpdir => tmp)
        if expected["unsupported"]
          assert_nil input, name
          next
        end
        result = Kapa::PiiDetector.scan(input)
        assert_equal expected["count"], result[:count], "#{name}: count"
        assert_equal expected["pages"], result[:pages], "#{name}: pages" if expected.key?("pages")
        assert_equal !!expected["low_quality"], result[:low_quality], "#{name}: low_quality"
      end
    end
  end
end
