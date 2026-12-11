require "open3"
require "zip"

# Prepares an uploaded file for the PII scan (Kapa::PiiDetector.scan). Returns
#   {:text => String}     the file has a text layer, extracted here;
#   {:images => [paths]}  an image, or a scanned PDF rendered to page images in tmpdir (OCRed by the scan);
#   nil                   the type is not supported (old .doc/.xls/.ppt, zip, audio), the file cannot be read
#                         (corrupt, or a tool timed out), or a tool is missing. The reason is logged.
# PDFs need poppler-utils (pdftotext, pdfimages, pdftoppm). Tools run with an argument array, never a shell
# string, under coreutils timeout, so a malformed file cannot hang the scan.
module Kapa::FileTextExtractor
  PDF_TEXT_PAGES = 50          # pages read by pdftotext
  PDF_IMAGE_PAGES = 20         # pages rendered for OCR
  PDF_DPI = 300                # the resolution Tesseract reads best at
  SCANNED_PAGE_CHARS = 50      # a page with less text than this, and an image, is treated as scanned
  MAX_TEXT = 2.megabytes       # plain text read
  MAX_XML = 20.megabytes       # uncompressed XML read from an Office/ODF file
  TOOL_TIMEOUT = 60            # seconds per pdftotext/pdfimages/pdftoppm call

  PDF = %w[application/pdf application/x-pdf]
  IMAGES = %w[image/jpeg image/png image/gif]
  OOXML = {
    "application/vnd.openxmlformats-officedocument.wordprocessingml.document" => :docx,
    "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" => :xlsx,
    "application/vnd.openxmlformats-officedocument.presentationml.presentation" => :pptx
  }
  ODF = %w[application/vnd.oasis.opendocument.text application/vnd.oasis.opendocument.spreadsheet
           application/vnd.oasis.opendocument.presentation]

  class Unreadable < StandardError; end

  def self.prepare(path, content_type, tmpdir: nil)
    path = path.to_s
    case content_type.to_s
    when *PDF then pdf(path, tmpdir)
    when *IMAGES then {:images => [path]}
    when *OOXML.keys then {:text => ooxml(path, OOXML[content_type.to_s])}
    when *ODF then {:text => xml_text(read_zip(path, ["content.xml"]))}
    when "text/plain" then {:text => ::File.read(path, MAX_TEXT).to_s.force_encoding("UTF-8").scrub}
    end
  rescue Unreadable, Zip::Error => e
    Rails.logger.error("Kapa::FileTextExtractor: #{::File.basename(path)}: #{e.message}")
    nil
  end

  # Text from pdftotext (pages end with a form feed). If any page is scanned (almost no text, but an
  # image), all pages are rendered to PNGs in tmpdir instead and OCRed by the scan.
  def self.pdf(path, tmpdir)
    text = run("pdftotext", "-layout", "-l", PDF_TEXT_PAGES.to_s, path, "-")
    pages = text.split("\f")
    image_pages = run("pdfimages", "-list", "-l", PDF_IMAGE_PAGES.to_s, path).to_s.lines.drop(2).map { |line| line.split.first.to_i }.uniq
    scanned = image_pages.any? { |page| pages[page - 1].to_s.gsub(/\s/, "").length < SCANNED_PAGE_CHARS }
    return {:text => text} unless scanned

    raise ArgumentError, "tmpdir is required to render scanned PDF pages" if tmpdir.blank?
    run("pdftoppm", "-r", PDF_DPI.to_s, "-png", "-l", PDF_IMAGE_PAGES.to_s, path, ::File.join(tmpdir, "page"))
    {:images => Dir.glob(::File.join(tmpdir, "page-*.png")).sort_by { |p| p[/(\d+)\.png\z/, 1].to_i }}
  end

  # Word paragraphs, Excel rows (shared strings resolved, so a label sits next to its value) and slide text.
  def self.ooxml(path, type)
    case type
    when :docx
      xml_text(read_zip(path, ["word/document.xml"]))
    when :pptx
      xml_text(read_zip(path, /\Appt\/slides\/slide\d+\.xml\z/))
    when :xlsx
      shared = read_zip(path, ["xl/sharedStrings.xml"]).scan(/<si>(.*?)<\/si>/m).map { |(si)| xml_text(si).strip }
      read_zip(path, /\Axl\/worksheets\/sheet\d+\.xml\z/).scan(/<row[^>]*>(.*?)<\/row>/m).map do |(row)|
        row.scan(/<c([^>]*?)(?:\/>|>(.*?)<\/c>)/m).map do |attrs, body|
          value = body.to_s[/<v>(.*?)<\/v>/m, 1]
          if attrs =~ /t="s"|t='s'/ then shared[value.to_i]
          elsif attrs =~ /t="inlineStr"|t='inlineStr'/ then xml_text(body.to_s).strip
          else value
          end
        end.compact.join("\t")
      end.join("\n")
    end
  end

  # Reads the named entries (or the entries matching a pattern, in name order) of a zip file, up to MAX_XML.
  def self.read_zip(path, names)
    total = 0
    Zip::File.open(path) do |zip|
      entries = names.is_a?(Regexp) ? zip.entries.select { |e| e.name =~ names }.sort_by { |e| e.name[/\d+/].to_i } :
                                      names.filter_map { |name| zip.find_entry(name) }
      entries.map do |entry|
        total += entry.size
        raise Zip::Error, "uncompressed content over #{MAX_XML} bytes" if total > MAX_XML
        entry.get_input_stream.read.to_s.force_encoding("UTF-8").scrub
      end.join("\n")
    end
  end

  # Text of an XML fragment: paragraphs, line breaks, rows and cells become line breaks/tabs, tags are dropped.
  def self.xml_text(xml)
    text = xml.gsub(/<\/(?:w:p|a:p|text:p|text:h)>|<(?:w:br|text:line-break)\s*\/>/, "\n")
              .gsub(/<(?:w:tab|text:tab)\s*\/>|<\/(?:w:tc|table:table-cell)>/, "\t")
              .gsub(/<[^>]+>/, "")
    CGI.unescapeHTML(text)
  end

  # Runs a command line tool and returns its stdout. Raises Unreadable if the tool is missing, times out,
  # or fails on the file.
  def self.run(*command)
    output, errors, status = Open3.capture3("timeout", TOOL_TIMEOUT.to_s, *command)
    raise Unreadable, "#{command.first} is not installed" if status.exitstatus == 127
    raise Unreadable, "#{command.first} timed out" if status.exitstatus == 124
    raise Unreadable, "#{command.first} failed (#{status}): #{errors.to_s.strip.lines.last(2).join}" unless status.success?
    output.force_encoding("UTF-8").scrub
  end
end
