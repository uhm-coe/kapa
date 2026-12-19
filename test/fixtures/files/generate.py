# Generates the PII scan test documents with fake numbers: the committed fixtures in this folder and,
# with --samples, the uncommitted tuning set in tmp/pii_samples/ (in the kapa folder). Each set gets an
# expected.yml. Run from the kapa folder (for example in a host app's VM, where kapa is mounted at /kapa):
#
#   python3 test/fixtures/files/generate.py [--samples]
#
# Runs with the system python3, which has WeasyPrint (apt) and Pillow. All names are invented and all
# numbers are made up. See CONFIGURATION.md, "PII Detection".
import argparse, base64, io, os, random, zipfile
from PIL import Image, ImageDraw, ImageFilter, ImageFont
from weasyprint import HTML

HERE = os.path.dirname(os.path.abspath(__file__))
FONT_DIR = "/usr/share/fonts/truetype/liberation"
DPI = 200                                    # drawn pages: US Letter at 200 DPI
PAGE = (int(8.5 * DPI), int(11 * DPI))

def font(size, bold=False, mono=False):
    name = "LiberationMono" if mono else "LiberationSans"
    return ImageFont.truetype(f"{FONT_DIR}/{name}-{'Bold' if bold else 'Regular'}.ttf", size)

# --- Drawing ---------------------------------------------------------------------------------------------

def draw_page(lines, size=PAGE, margin=150, size_pt=11):
    """Draws lines of text on a white page. A line is a string, ("b", text) for bold, or "" for a gap."""
    image = Image.new("L", size, 255)
    draw = ImageDraw.Draw(image)
    px = int(size_pt * DPI / 72)
    y = margin
    for line in lines:
        bold = isinstance(line, tuple)
        text = line[1] if bold else line
        draw.text((margin, y), text, fill=0, font=font(px, bold))
        y += int(px * 1.6)
    return image

def draw_card(lines, size=(1000, 560)):
    """A plain ID-style card on a darker background, as a phone photo of a card would look."""
    image = Image.new("L", size, 255)
    draw = ImageDraw.Draw(image)
    draw.rectangle([4, 4, size[0] - 5, size[1] - 5], outline=60, width=4)
    y = 50
    for line in lines:
        bold = isinstance(line, tuple)
        text = line[1] if bold else line
        draw.text((50, y), text, fill=0, font=font(40 if bold else 34, bold))
        y += 70
    return image

def photo(image, angle=2.0, blur=0.8, seed=1):
    """Phone-photo look: slight rotation on a grey surface, uneven light, slight blur."""
    rng = random.Random(seed)
    w, h = image.size
    canvas = Image.new("L", (w + 160, h + 160), 150)
    canvas.paste(image, (80, 80))
    canvas = canvas.rotate(angle, resample=Image.BICUBIC, fillcolor=150)
    light = Image.linear_gradient("L").resize(canvas.size).point(lambda v: 200 + v // 5)
    canvas = Image.composite(canvas, light, Image.new("L", canvas.size, 200))
    canvas = canvas.filter(ImageFilter.GaussianBlur(blur))
    return canvas.point(lambda v: max(0, min(255, v + rng.randint(-6, 6))))

def ruin(image, seed=2):
    """A scan too poor to read: shrunk to a few pixels per letter, blurred, noisy and heavily compressed."""
    rng = random.Random(seed)
    small = image.resize((image.width // 9, image.height // 9), Image.BILINEAR)
    image = small.resize(image.size, Image.BILINEAR).filter(ImageFilter.GaussianBlur(3))
    noise = Image.effect_noise(image.size, 60)
    image = Image.blend(image, noise, 0.45)
    return image.point(lambda v: max(0, min(255, v + rng.randint(-20, 20))))

def save_jpeg(image, path, quality=25):
    image.convert("L").save(path, "JPEG", quality=quality)

def save_png(image, path):
    image.convert("L").quantize(16).save(path, "PNG", optimize=True)

def image_pdf(pages, path):
    """An image-only PDF (no text layer), as a scanner produces."""
    pages = [p.convert("L") for p in pages]
    buffers = []
    for page in pages:                       # JPEG-encode each page to keep the file small
        buf = io.BytesIO()
        page.save(buf, "JPEG", quality=60)
        buffers.append(Image.open(io.BytesIO(buf.getvalue())))
    if os.path.exists(path):                 # Pillow memory-maps an existing PDF, which crashes on the VM's shared folder
        os.remove(path)
    buffers[0].save(path, "PDF", save_all=True, append_images=buffers[1:], resolution=DPI)

# --- Text PDFs (WeasyPrint) ------------------------------------------------------------------------------

def text_pdf(pages_html, path):
    css = "@page { size: letter; margin: 0.75in } body { font-family: 'Liberation Sans'; font-size: 11pt }" \
          " .page { page-break-after: always } .page:last-child { page-break-after: auto }" \
          " table { border-collapse: collapse } td, th { border: 1px solid #999; padding: 3px 8px }"
    body = "".join(f"<div class='page'>{html}</div>" for html in pages_html)
    HTML(string=f"<html><head><style>{css}</style></head><body>{body}</body></html>").write_pdf(path)

# --- Office files (minimal OOXML / ODF written by hand) -------------------------------------------------

def esc(text):
    return text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")

def docx(paragraphs, path):
    body = "".join(f"<w:p><w:r><w:t xml:space='preserve'>{esc(p)}</w:t></w:r></w:p>" for p in paragraphs)
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml",
                   "<?xml version='1.0' encoding='UTF-8'?><Types xmlns='http://schemas.openxmlformats.org/package/2006/content-types'>"
                   "<Default Extension='rels' ContentType='application/vnd.openxmlformats-package.relationships+xml'/>"
                   "<Default Extension='xml' ContentType='application/xml'/>"
                   "<Override PartName='/word/document.xml' ContentType='application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml'/></Types>")
        z.writestr("_rels/.rels",
                   "<?xml version='1.0' encoding='UTF-8'?><Relationships xmlns='http://schemas.openxmlformats.org/package/2006/relationships'>"
                   "<Relationship Id='rId1' Type='http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument' Target='word/document.xml'/></Relationships>")
        z.writestr("word/document.xml",
                   "<?xml version='1.0' encoding='UTF-8'?><w:document xmlns:w='http://schemas.openxmlformats.org/wordprocessingml/2006/main'>"
                   f"<w:body>{body}</w:body></w:document>")

def xlsx(rows, path):
    strings = [cell for row in rows for cell in row]
    shared = "".join(f"<si><t>{esc(s)}</t></si>" for s in strings)
    cells, i = "", 0
    for r, row in enumerate(rows, start=1):
        cells += f"<row r='{r}'>"
        for c, _ in enumerate(row):
            cells += f"<c r='{'AB'[c]}{r}' t='s'><v>{i}</v></c>"
            i += 1
        cells += "</row>"
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml",
                   "<?xml version='1.0' encoding='UTF-8'?><Types xmlns='http://schemas.openxmlformats.org/package/2006/content-types'>"
                   "<Default Extension='rels' ContentType='application/vnd.openxmlformats-package.relationships+xml'/>"
                   "<Default Extension='xml' ContentType='application/xml'/>"
                   "<Override PartName='/xl/workbook.xml' ContentType='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml'/>"
                   "<Override PartName='/xl/worksheets/sheet1.xml' ContentType='application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml'/>"
                   "<Override PartName='/xl/sharedStrings.xml' ContentType='application/vnd.openxmlformats-officedocument.spreadsheetml.sharedStrings+xml'/></Types>")
        z.writestr("_rels/.rels",
                   "<?xml version='1.0' encoding='UTF-8'?><Relationships xmlns='http://schemas.openxmlformats.org/package/2006/relationships'>"
                   "<Relationship Id='rId1' Type='http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument' Target='xl/workbook.xml'/></Relationships>")
        z.writestr("xl/workbook.xml",
                   "<?xml version='1.0' encoding='UTF-8'?><workbook xmlns='http://schemas.openxmlformats.org/spreadsheetml/2006/main' "
                   "xmlns:r='http://schemas.openxmlformats.org/officeDocument/2006/relationships'><sheets><sheet name='Sheet1' sheetId='1' r:id='rId1'/></sheets></workbook>")
        z.writestr("xl/_rels/workbook.xml.rels",
                   "<?xml version='1.0' encoding='UTF-8'?><Relationships xmlns='http://schemas.openxmlformats.org/package/2006/relationships'>"
                   "<Relationship Id='rId1' Type='http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet' Target='worksheets/sheet1.xml'/>"
                   "<Relationship Id='rId2' Type='http://schemas.openxmlformats.org/officeDocument/2006/relationships/sharedStrings' Target='sharedStrings.xml'/></Relationships>")
        z.writestr("xl/worksheets/sheet1.xml",
                   "<?xml version='1.0' encoding='UTF-8'?><worksheet xmlns='http://schemas.openxmlformats.org/spreadsheetml/2006/main'>"
                   f"<sheetData>{cells}</sheetData></worksheet>")
        z.writestr("xl/sharedStrings.xml",
                   "<?xml version='1.0' encoding='UTF-8'?><sst xmlns='http://schemas.openxmlformats.org/spreadsheetml/2006/main' "
                   f"count='{len(strings)}' uniqueCount='{len(strings)}'>{shared}</sst>")

def odt(paragraphs, path):
    body = "".join(f"<text:p>{esc(p)}</text:p>" for p in paragraphs)
    with zipfile.ZipFile(path, "w") as z:
        z.writestr("mimetype", "application/vnd.oasis.opendocument.text", compress_type=zipfile.ZIP_STORED)
        z.writestr("META-INF/manifest.xml",
                   "<?xml version='1.0' encoding='UTF-8'?><manifest:manifest xmlns:manifest='urn:oasis:names:tc:opendocument:xmlns:manifest:1.0' manifest:version='1.2'>"
                   "<manifest:file-entry manifest:full-path='/' manifest:media-type='application/vnd.oasis.opendocument.text'/>"
                   "<manifest:file-entry manifest:full-path='content.xml' manifest:media-type='text/xml'/></manifest:manifest>",
                   compress_type=zipfile.ZIP_DEFLATED)
        z.writestr("content.xml",
                   "<?xml version='1.0' encoding='UTF-8'?><office:document-content xmlns:office='urn:oasis:names:tc:opendocument:xmlns:office:1.0' "
                   "xmlns:text='urn:oasis:names:tc:opendocument:xmlns:text:1.0' office:version='1.2'>"
                   f"<office:body><office:text>{body}</office:text></office:body></office:document-content>",
                   compress_type=zipfile.ZIP_DEFLATED)

def write(path, text):
    with open(path, "w") as f:
        f.write(text)

def write_expected(directory, expected, header):
    lines = [f"# {header}", "# Generated by generate.py; do not edit by hand."]
    for name, e in expected.items():
        parts = [f"count: {e.get('count', 0)}"]
        if "pages" in e:
            parts.append(f"pages: [{', '.join(str(p) for p in e['pages'])}]")
        if e.get("low_quality"):
            parts.append("low_quality: true")
        if e.get("unsupported"):
            parts = ["unsupported: true"]
        lines.append(f"{name}: {{ {', '.join(parts)} }}")
    write(os.path.join(directory, "expected.yml"), "\n".join(lines) + "\n")

# --- Fixtures --------------------------------------------------------------------------------------------

LETTER = ["Aloha,", "", "Thank you for your interest in the College of Education.",
          "Please find my documents attached for the application review.", "", "Mahalo,", "Jane Sample"]

def fixtures():
    e = {}
    d = HERE

    # Text PDF: 2 pages, both SSNs on page 2 (checks page numbers from pdftotext's form feeds).
    text_pdf(["<h2>Application Supplement</h2>" + "".join(f"<p>{l}</p>" for l in LETTER),
              "<h2>Applicant Information</h2><p>Name: Jane Sample</p><p>SSN: 412-58-3907</p>"
              "<p>Spouse: John Sample, Social Security No. 305771452</p>"],
             f"{d}/text_ssn.pdf")
    e["text_ssn.pdf"] = {"count": 2, "pages": [2]}

    text_pdf(["<h2>Personal Statement</h2>" + "".join(f"<p>{l}</p>" for l in LETTER)], f"{d}/text_no_ssn.pdf")
    e["text_no_ssn.pdf"] = {"count": 0}

    # Scanned PDF: 2 image-only pages, the SSN on page 2 only.
    image_pdf([draw_page([("b", "Application Supplement")] + [""] + LETTER),
               draw_page([("b", "Applicant Information"), "", "Name: Jane Sample", "Date of birth: 01/15/2001",
                          "Social Security Number: 538-21-7746"])],
              f"{d}/scanned_ssn.pdf")
    e["scanned_ssn.pdf"] = {"count": 1, "pages": [2]}

    # Mixed PDF: a typed page, then a scanned page (an image with no text layer) holding the SSN.
    buf = io.BytesIO()
    draw_page([("b", "Attachment: ID card copy"), "", "Name: Jane Sample", "SSN 412-58-3907"]).save(buf, "PNG", optimize=True)
    scan = base64.b64encode(buf.getvalue()).decode()
    text_pdf(["<h2>Cover Letter</h2>" + "".join(f"<p>{l}</p>" for l in LETTER),
              f"<img src='data:image/png;base64,{scan}' style='width: 7in'>"], f"{d}/mixed_ssn.pdf")
    e["mixed_ssn.pdf"] = {"count": 1, "pages": [2]}

    # Phone photo of an ID-style card.
    save_png(photo(draw_card([("b", "SAMPLE - TEST DATA"), "Name: JANE SAMPLE", "SSN 671-04-2289"])), f"{d}/photo_ssn.png")
    e["photo_ssn.png"] = {"count": 1, "pages": [1]}

    # Label on one line, bare number on the next, as in a form.
    save_png(photo(draw_card([("b", "SAMPLE - TEST DATA"), "Social Security Number", "412583907"]), angle=-1.5, seed=3),
             f"{d}/photo_split_label.png")
    e["photo_split_label.png"] = {"count": 1, "pages": [1]}

    # Characters Tesseract often misreads in digit runs, drawn as letters; clean() turns them back into digits.
    save_png(photo(draw_card([("b", "SAMPLE - TEST DATA"), "SSN: 412-5B-39O7", "Spouse SSN: S38-21-7746"]), seed=4),
             f"{d}/photo_misread.png")
    e["photo_misread.png"] = {"count": 2, "pages": [1]}

    # A scan too poor to read: nothing found, flagged low quality.
    save_jpeg(ruin(draw_card([("b", "SAMPLE - TEST DATA"), "Name: JANE SAMPLE", "SSN 671-04-2289"])), f"{d}/poor_scan.jpg")
    e["poor_scan.jpg"] = {"count": 0, "low_quality": True}

    docx(["Applicant: Jane Sample", "Social Security Number: 538-21-7746", "Program: Elementary Education"], f"{d}/ssn.docx")
    e["ssn.docx"] = {"count": 1}
    xlsx([["Name", "Jane Sample"], ["SSN", "412-58-3907"], ["Program", "Secondary Education"]], f"{d}/ssn.xlsx")
    e["ssn.xlsx"] = {"count": 1}
    odt(["Applicant: Jane Sample", "SSN 671.04.2289"], f"{d}/ssn.odt")
    e["ssn.odt"] = {"count": 1}
    write(f"{d}/ssn.txt", "Applicant: Jane Sample\nSSN: 538 21 7746\nProgram: Special Education\n")
    e["ssn.txt"] = {"count": 1}

    # Look-alikes with no SSN label: UH IDs, phones, ZIP+4, CRN, dates, unlabeled 9-digit numbers.
    text_pdf(["<h2>Contact and Enrollment</h2><p>UH ID: 2345 6789 (also written 23456789)</p>"
              "<p>Phone: (808) 956-7849, mobile 808-956-7849</p><p>Address: 1776 University Ave, Honolulu HI 96822-2463</p>"
              "<p>Course: EDEF 310, CRN 83412, starts 09-12-2026</p>"
              "<table><tr><th>Student number</th><th>Course</th></tr><tr><td>305771452</td><td>EDEF 310</td></tr>"
              "<tr><td>412583907</td><td>EDEP 311</td></tr></table>"],
             f"{d}/lookalikes.pdf")
    e["lookalikes.pdf"] = {"count": 0}

    # Labeled but invalid numbers, rejected by Presidio (area 000/666, group 00, serial 0000, same digits, samples).
    write(f"{d}/invalid_ssns.txt", "\n".join(f"SSN: {n}" for n in
          ["000-12-3456", "666-12-3456", "412-00-3907", "412-58-0000", "111-11-1111", "123-45-6789", "078-05-1120"]) + "\n")
    e["invalid_ssns.txt"] = {"count": 0}

    # Old binary Word file: not scanned.
    with open(f"{d}/legacy.doc", "wb") as f:
        f.write(b"\xd0\xcf\x11\xe0\xa1\xb1\x1a\xe1" + b"\x00" * 504)
    e["legacy.doc"] = {"unsupported": True}

    write_expected(d, e, "Expected scan results for the fixtures in this folder (count of hits, pages, low_quality).")

# --- Tuning set ------------------------------------------------------------------------------------------

def samples():
    d = os.path.join(HERE, "../../../tmp/pii_samples")
    d = os.path.normpath(d)
    os.makedirs(d, exist_ok=True)
    e = {}
    mark = ("b", "SAMPLE - TEST DATA")

    docs = {
        "transcript": ([mark, ("b", "Unofficial Academic Transcript"), "Student: Kalani Example", "Student ID: 23456789",
                        "SSN: XXX-XX-3907", "", "Fall 2024   EDEF 310  Foundations of Education   3.0  A",
                        "Fall 2024   EDEP 311  Educational Psychology     3.0  A-", "Spring 2025 ITE 360   Teaching Methods  3.0  B+",
                        "Cumulative GPA: 3.72"], 0),
        "transcript_ssn": ([mark, ("b", "Academic Transcript"), "Student: Kalani Example", "Social Security No. 305771452",
                            "", "Fall 2024   EDEF 310  Foundations of Education   3.0  A", "Cumulative GPA: 3.72"], 1),
        "praxis": ([mark, ("b", "Praxis Score Report"), "Examinee: Leilani Example", "Registration number: 1234567",
                    "SSN (last four): 7746", "Test 5002 Reading and Language Arts   Score 176   Passing 157"], 0),
        "praxis_ssn": ([mark, ("b", "Praxis Score Report"), "Examinee: Leilani Example", "Social Security Number: 538-21-7746",
                        "Test 5003 Mathematics   Score 168   Passing 157"], 1),
        "w2": ([mark, ("b", "Wage and Tax Statement (sample layout)"), "a  Employee's social security number", "671-04-2289",
                "b  Employer identification number (EIN)   99-1234567", "1  Wages, tips, other compensation   28,450.00",
                "e  Employee's name   Keoni Example"], 1),
        "ssn_card": ([mark, ("b", "SOCIAL SECURITY (sample card)"), "412-58-3907", "KEONI EXAMPLE"], 1),
        "application": ([mark, ("b", "Application Form"), "Name: Malia Example", "Date of birth: 03/04/2002",
                         "Social Security Number:", "Name on card: Malia Example", "305771452", "Phone: (808) 956-7849"], 1),
        "recommendation": ([mark, ("b", "Letter of Recommendation"), "I recommend Noelani Example (UH ID 2345 6789).",
                            "She can be reached at 808-956-7849.", "Her student number is 412583907.", "Sincerely, Dr. Sample"], 0),
        "fafsa": ([mark, ("b", "Student Aid Summary (sample layout)"), "Student's SSN: 538 21 7746", "Date of birth: 07/08/2001",
                   "Expected family contribution: 0"], 1),
        "itin": ([mark, ("b", "Tax Information"), "Taxpayer: Ikaika Example", "SSN or ITIN: 912-34-5678"], 1),
    }
    # Each document: a clean text PDF, a scanned PDF, a phone photo (JPEG) and a poor photo (JPEG).
    for n, (name, (lines, count)) in enumerate(docs.items()):
        html = "".join(f"<p><b>{l[1]}</b></p>" if isinstance(l, tuple) else f"<p>{l}</p>" for l in lines)
        text_pdf([html], f"{d}/{name}.pdf")
        e[f"{name}.pdf"] = {"count": count}
        page = draw_page(lines)
        image_pdf([page], f"{d}/{name}_scan.pdf")
        e[f"{name}_scan.pdf"] = {"count": count}
        save_jpeg(photo(page.resize((page.width * 3 // 4, page.height * 3 // 4)), angle=1.5 - n * 0.3, blur=1.0, seed=n), f"{d}/{name}_photo.jpg", 70)
        e[f"{name}_photo.jpg"] = {"count": count}
        save_jpeg(photo(page.resize((page.width // 2, page.height // 2)), angle=3 - n * 0.5, blur=1.6, seed=n + 50), f"{d}/{name}_poor.jpg", 35)
        e[f"{name}_poor.jpg"] = {"count": count}
    write_expected(d, e, "Expected scan results for the tuning set (not committed). An unreadable photo may come out low_quality instead.")
    print(f"Wrote {len(e)} samples to {d}")

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--samples", action="store_true", help="also write the tuning set to tmp/pii_samples/")
    args = parser.parse_args()
    fixtures()
    print(f"Wrote fixtures to {HERE}")
    if args.samples:
        samples()
