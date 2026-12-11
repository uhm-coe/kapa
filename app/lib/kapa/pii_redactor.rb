# Makes a redacted copy of a file, for example for a clerk to download, with pii_scan.py --redact (Presidio).
# PDF pages are rendered to images, possible PII (the pii_entities types) is blacked out, and the pages are put
# back into an image-only PDF, so nothing survives in a text layer, metadata or form fields. Images keep their
# type (GIF becomes PNG); in plain text each hit becomes "[SSN REDACTED]" (or the entity's label). Office files
# are not supported. The copy is written to tmpdir only: nothing is stored, and the original is not touched.
# App settings (optional): pii_redact_score_threshold (default 0.3), pii_redact_max_pages (default 15).
module Kapa::PiiRedactor
  class Unsupported < StandardError; end
  class TooLarge < StandardError; end

  # content type => [kind, output extension, output content type]
  TYPES = {
    "application/pdf" => [:pdf, ".pdf", "application/pdf"],
    "application/x-pdf" => [:pdf, ".pdf", "application/pdf"],
    "image/png" => [:image, ".png", "image/png"],
    "image/gif" => [:image, ".png", "image/png"],
    "image/jpeg" => [:image, ".jpg", "image/jpeg"],
    "text/plain" => [:text, ".txt", "text/plain"]
  }.freeze
  PDF_DPI = 300
  STARTUP_TIMEOUT = 60   # seconds, plus PAGE_TIMEOUT per page
  PAGE_TIMEOUT = 20
  MAX_TEXT = 2.megabytes

  def self.supported?(content_type)
    TYPES.key?(content_type.to_s)
  end

  # Returns {:count => boxes or replacements, :pages => [1, 3], :path => copy in tmpdir, :content_type, :extension}.
  # Raises Unsupported, TooLarge, or Kapa::PiiDetector::Unavailable (the tools failed).
  def self.redact(path, content_type, tmpdir:)
    path = path.to_s
    kind, extension, output_type = TYPES[content_type.to_s]
    raise Unsupported, "This file type cannot be redacted automatically. Redact it by hand." unless kind

    output = ::File.join(tmpdir, "redacted#{extension}")
    args = ["--redact", "--output", output, "--entities", (Rails.configuration.try(:pii_entities) || "US_SSN").to_s,
            "--threshold", (Rails.configuration.try(:pii_redact_score_threshold) || 0.3).to_s]
    result =
      case kind
      when :pdf
        pages = page_count(path)
        raise TooLarge, "This PDF has #{pages} pages, too many for automatic redaction (at most #{max_pages}). Redact it by hand." if pages > max_pages
        Kapa::FileTextExtractor.run("pdftoppm", "-r", PDF_DPI.to_s, "-png", path, ::File.join(tmpdir, "page"))
        images = Dir.glob(::File.join(tmpdir, "page-*.png")).sort_by { |p| p[/(\d+)\.png\z/, 1].to_i }
        result = script(args + images.flat_map { |image| ["--image", image] }, nil, images.size)
        # The copy must have every page: a missing page would silently drop content.
        raise Kapa::PiiDetector::Unavailable, "redacted PDF has #{page_count(output)} of #{pages} pages" unless page_count(output) == pages
        result
      when :image
        script(args + ["--image", path], nil, 1)
      when :text
        raise TooLarge, "This text file is too large for automatic redaction. Redact it by hand." if ::File.size(path) > MAX_TEXT
        script(args, ::File.read(path).force_encoding("UTF-8").scrub, 1)
      end
    {:count => result["count"].to_i, :pages => Array(result["pages"]), :path => output, :content_type => output_type, :extension => extension}
  rescue Kapa::FileTextExtractor::Unreadable => e
    raise Kapa::PiiDetector::Unavailable, e.message
  end

  def self.script(args, text, pages)
    Kapa::PiiDetector.run_script(args, text, STARTUP_TIMEOUT + PAGE_TIMEOUT * pages)
  end

  def self.page_count(path)
    Kapa::FileTextExtractor.run("pdfinfo", path.to_s)[/^Pages:\s+(\d+)/, 1].to_i
  end

  def self.max_pages
    Rails.configuration.try(:pii_redact_max_pages) || 15
  end
end
