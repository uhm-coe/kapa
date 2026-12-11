# Scans text (stdin) or page images (--image, OCRed locally with Tesseract) for PII with Presidio and
# prints the findings as JSON. Run by Kapa::PiiDetector with the /opt/presidio virtualenv's python.
# With --redact (Kapa::PiiRedactor), it also writes a redacted copy to --output: page images with the hits
# blacked out (one PNG/JPEG, or all pages as one PDF), or text with each hit replaced.
# Never prints the matched values or the text.
import argparse, json, logging, re, sys, warnings

warnings.filterwarnings("ignore")
logging.disable(logging.WARNING)

parser = argparse.ArgumentParser()
parser.add_argument("--entities", default="US_SSN")
parser.add_argument("--threshold", type=float, default=0.4)
parser.add_argument("--ocr-threshold", type=float, default=40, help="drop OCR words below this confidence")
parser.add_argument("--low-quality", type=float, default=75, help="mean OCR confidence below this is low quality")
parser.add_argument("--context-words", type=int, default=10, help="words before a number searched for a label such as SSN")
parser.add_argument("--image", action="append", default=[])
parser.add_argument("--redact", action="store_true", help="write a redacted copy to --output")
parser.add_argument("--output", help="redacted copy: .pdf (all pages), .png/.jpg (one image) or .txt")
parser.add_argument("--padding", type=int, default=6, help="pixels added around each blacked-out word")
args = parser.parse_args()

CHUNK = 100_000          # characters per analyze call; spaCy's max_length is 1,000,000
# Redacted text: "[<label> REDACTED]" for each hit, by entity type (the type name for others).
LABELS = {"US_SSN": "SSN", "US_ITIN": "ITIN", "US_DRIVER_LICENSE": "DRIVER LICENSE", "US_PASSPORT": "PASSPORT",
          "US_BANK_NUMBER": "BANK ACCOUNT", "CREDIT_CARD": "CARD NUMBER", "IBAN_CODE": "IBAN"}

def ocr_page(path):
    """Returns (text, mean word confidence) for one page image. Lines are kept as Tesseract found them."""
    import pytesseract
    from PIL import Image
    with Image.open(path) as image:
        image.seek(0)                                          # first frame only (animated GIF)
        data = pytesseract.image_to_data(image.convert("RGB"), output_type=pytesseract.Output.DICT)
    lines, confs = {}, []
    for i, word in enumerate(data["text"]):
        conf = float(data["conf"][i])
        if not word.strip() or conf < args.ocr_threshold:
            continue
        confs.append(conf)
        key = (data["block_num"][i], data["par_num"][i], data["line_num"][i])
        lines.setdefault(key, []).append(word)
    text = "\n".join(" ".join(words) for words in lines.values())
    return text, (sum(confs) / len(confs) if confs else 0)

# SSN-shaped runs (3-2-4, with or without - . or space) where some digits may be misread letters. Other entity
# types get no misread fixes yet.
MISREAD = re.compile(r"(?<![\w$])[0-9OoIlSB$]{3}[-. ]?[0-9OoIlSB$]{2}[-. ]?[0-9OoIlSB$]{4}(?![\w])")
DIGITS = str.maketrans("OoIlSB$", "0011585")

def fix_digits(text):
    """Turns misread letters in SSN-shaped runs back into digits (412-5B-39O7 -> 412-58-3907, $38 -> 538).
    Keeps the length, so OCR word positions stay valid."""
    return MISREAD.sub(lambda m: m.group(0).translate(DIGITS) if sum(c.isdigit() for c in m.group(0)) >= 6 else m.group(0), text)

def clean(text):
    """Fixes OCR text: joins words hyphenated across lines, fixes misread digits, and collapses spaces."""
    text = re.sub(r"(\w)-\n(\w)", r"\1\2", text)
    return re.sub(r"[ \t]+", " ", fix_digits(text))

def chunks(text, size):
    """Yields (start offset, text) pieces of at most about `size` characters, split at line breaks."""
    start = 0
    while start < len(text):
        end = len(text) if len(text) - start <= size else (text.rfind("\n", start, start + size) + 1 or start + size)
        yield start, text[start:end]
        start = end

def build_analyzer():
    from presidio_analyzer import AnalyzerEngine
    from presidio_analyzer.context_aware_enhancers import LemmaContextAwareEnhancer
    from presidio_analyzer.nlp_engine import NlpEngineProvider
    nlp = NlpEngineProvider(nlp_configuration={
        "nlp_engine_name": "spacy",
        "models": [{"lang_code": "en", "model_name": "en_core_web_sm"}]}).create_engine()
    # Presidio looks 5 words back for a label by default. Forms often put another line between the label and the
    # number ("Social Security Number:" / "Name on card: ..." / "305771452"); 10 words catches those, while 15
    # starts boosting unrelated numbers (a ZIP+4 a few lines after "SSN:").
    enhancer = LemmaContextAwareEnhancer(context_prefix_count=args.context_words, context_suffix_count=0)
    return AnalyzerEngine(nlp_engine=nlp, supported_languages=["en"], context_aware_enhancer=enhancer)

analyzer = build_analyzer()
entities = [e.strip() for e in args.entities.split(",") if e.strip()]
options = dict(language="en", entities=entities, score_threshold=args.threshold)

def read_stdin():
    return sys.stdin.buffer.read().decode("utf-8", "replace")

# --- Scan ------------------------------------------------------------------------------------------------

def scan():
    # Pages: OCRed images, or text split on form feeds (pdftotext ends each page with \f). Plain text with
    # no form feed has no page numbers.
    pages, low_quality, confidences = [], False, []
    if args.image:
        for n, path in enumerate(args.image, start=1):
            text, conf = ocr_page(path)
            confidences.append(conf)
            if conf < args.low_quality or len(text.strip()) < 20:
                low_quality = True
            pages.append((n, clean(text)))
    else:
        text = read_stdin()
        if "\f" in text:
            pages = [(n, page) for n, page in enumerate(text.split("\f"), start=1)]
            if not pages[-1][1].strip():
                pages.pop()
        else:
            pages = [(None, text)]

    full, page_starts = "", []
    for n, text in pages:
        page_starts.append((len(full), n))
        full += text + "\n\n"

    def page_of(pos):
        page = None
        for start, n in page_starts:
            if start > pos:
                break
            page = n
        return page

    results = []
    for start, chunk in chunks(full, CHUNK):
        if chunk.strip():
            results += [(start + r.start, r) for r in analyzer.analyze(text=chunk, **options)]

    counts, found_pages = {}, set()
    for pos, r in results:
        counts[r.entity_type] = counts.get(r.entity_type, 0) + 1
        if page_of(pos):
            found_pages.add(page_of(pos))

    return {"counts": counts,
            "max_score": round(max((r.score for _, r in results), default=0), 2),
            "pages": sorted(found_pages),
            "ocr": bool(args.image),
            "ocr_confidence": round(min(confidences), 1) if confidences else None,
            "low_quality": low_quality}

# --- Redact ----------------------------------------------------------------------------------------------

def redact_images():
    """Blacks out the hits on each page image (Presidio's ImageAnalyzerEngine gives a box per OCR word) and
    writes the pages to --output: one PDF, or a single PNG/JPEG."""
    from PIL import Image, ImageDraw
    from presidio_image_redactor import ImageAnalyzerEngine, TesseractOCR

    class CleanTesseractOCR(TesseractOCR):
        """Tesseract with the same misread-digit fixes as the scan, word by word (lengths are kept)."""
        def perform_ocr(self, image, **kwargs):
            result = super().perform_ocr(image, **kwargs)
            result["text"] = [fix_digits(word) for word in result["text"]]
            return result

    engine = ImageAnalyzerEngine(analyzer_engine=analyzer, ocr=CleanTesseractOCR())
    pages, count, found_pages = [], 0, []
    for n, path in enumerate(args.image, start=1):
        with Image.open(path) as source:
            source.seek(0)                                     # first frame only (animated GIF)
            image = source.convert("RGB")
        boxes = engine.analyze(image, ocr_kwargs={"ocr_threshold": args.ocr_threshold}, **options)
        hits = {(box.start, box.end) for box in boxes}
        if hits:
            count += len(hits)
            found_pages.append(n)
        draw, p = ImageDraw.Draw(image), args.padding
        for box in boxes:
            draw.rectangle([box.left - p, box.top - p, box.left + box.width + p, box.top + box.height + p], fill="black")
        pages.append(image)

    output = args.output.lower()
    if output.endswith(".pdf"):
        pages[0].save(args.output, "PDF", save_all=True, append_images=pages[1:], resolution=300)
    elif output.endswith((".jpg", ".jpeg")):
        pages[0].save(args.output, "JPEG", quality=90)
    else:
        pages[0].save(args.output, "PNG")
    return {"count": count, "pages": found_pages, "page_count": len(pages)}

def redact_text():
    """Replaces each hit in the text (stdin) with "[<label> REDACTED]" and writes it to --output."""
    from presidio_anonymizer import AnonymizerEngine
    from presidio_anonymizer.entities import OperatorConfig
    text = read_stdin()
    results = analyzer.analyze(text=text, **options)
    redacted = AnonymizerEngine().anonymize(text=text, analyzer_results=results,
                                            operators={e: OperatorConfig("replace", {"new_value": f"[{LABELS.get(e, e)} REDACTED]"})
                                                       for e in {r.entity_type for r in results} | {"DEFAULT"}})
    with open(args.output, "w", encoding="utf-8") as f:
        f.write(redacted.text)
    return {"count": len(results), "pages": [], "page_count": None}

if args.redact:
    if not args.output:
        parser.error("--redact needs --output")
    print(json.dumps(redact_images() if args.image else redact_text()))
else:
    print(json.dumps(scan()))
