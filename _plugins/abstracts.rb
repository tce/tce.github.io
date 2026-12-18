require "bibtex"
require "open3"
require "digest"
require "tempfile"

module PublicationAbstracts
  # Require a heading, a recognizable end, and a matching title or patent number.
  HEADING = /^[ \t]*(?:[\[(]57[\])]\s*)?abstract\b[ \t]*[.:—–-]?[ \t]*/i
  ENDING = /^[ \t]*(?:key[ -]?words|index terms|categories and subject|general terms|CCS concepts|\d+ claims?\b|(?:(?:1|I)[.)]?\s+)?(?:i\s*ntroduction|background)\b)/i

  def self.normalize(text)
    text.to_s.unicode_normalize(:nfkd).downcase.gsub(/[^[:alnum:]]/, "")
  end

  def self.extract(entry, text)
    text = text.unicode_normalize(:nfkc).delete("\u00ad")
    heading = HEADING.match(text)
    return unless heading

    prefix = heading.pre_match
    patent = entry[:note].to_s[/US Patent (?:No\.? )?([\d,]+)/i, 1]
    if patent
      return unless prefix.delete(", ").include?(patent.delete(","))
    else
      title = normalize(entry[:title]).sub(/\Athe/, "")
      return if title.empty? || !normalize(prefix).include?(title)
    end

    body, boundary, = heading.post_match.partition(ENDING)
    return if boundary.empty?
    return if body.include?("\f")
    body = body.gsub(/-\s*\n(?=[a-z])/, "").split.join(" ")
    return unless body.length.between?(80, 6000) && body.match?(/[.!?]["”)]?\z/)
    return if body.match?(/[{}\\\uFFFD]|@|copyright|all rights reserved/i)

    body.gsub(/[&%_$#]/) { |char| "\\#{char}" }
  end

  def self.read_pdf(path)
    text, _, status = Open3.capture3("pdftotext", "-raw", "-l", "2", path, "-")
    return unless status.success?
    return text unless text.strip.empty?
    ocr_available = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).any? do |dir|
      File.executable?(File.join(dir, "tesseract"))
    end

    return unless ocr_available

    # Scanned front pages need OCR. Keep rendered images out of the site.
    image, _, status = Open3.capture3("pdftoppm", "-singlefile", "-gray", "-scale-to", "3300", path)
    return unless status.success?
    text, _, status = Open3.capture3("tesseract", "stdin", "stdout", stdin_data: image)
    text if status.success?
  end

  def self.update(site)
    file = site.in_source_dir("_bibliography", "papers.bib")
    original = File.read(file)
    entries = BibTeX.parse(original).entries
    root = File.realpath(site.in_source_dir("assets", "pdf"))
    additions = {}
    missing = 0
    cache = Jekyll::Cache.new("PublicationAbstracts")
    entries.each_value do |entry|
      next if entry[:pdf].to_s.empty? || !entry[:abstract].to_s.strip.empty?
      missing += 1
      path = File.realpath(File.join(root, entry[:pdf].to_s))
      next unless path.start_with?(root + "/") && File.file?(path)
      # Recheck changed PDFs, but avoid repeated OCR during local regeneration.
      digest = Digest::SHA256.file(path).hexdigest
      text = cache.key?(digest) ? cache[digest] : read_pdf(path)
      cache[digest] = text if text && !cache.key?(digest)
      next if text.to_s.empty?
      abstract = extract(entry, text)
      additions[entry.key] = abstract if abstract
    rescue SystemCallError, EncodingError => e
      Jekyll.logger.warn "Abstracts:", "#{entry.key}: #{e.message}"
    end
    Jekyll.logger.info "Abstracts:", "#{missing} missing, #{additions.size} extracted"
    return if additions.empty?

    # Preserve BibDesk formatting, comments and unrelated fields.
    blank = /(\babstract\s*=\s*)(?:\{\s*\}|"\s*")/i
    updated = original.gsub(/^@\w+\s*\{\s*([^,]+),.*?(?=^@|\z)/m) do |record|
      value = additions[Regexp.last_match(1).strip]
      next record unless value
      if record.match?(blank)
        record.sub(blank) { "#{Regexp.last_match(1)}{#{value}}" }
      else
        record.sub(",") { ",\n\tabstract = {#{value}}," }
      end
    end
    parsed = BibTeX.parse(updated)
    unless parsed.errors.empty? && parsed.entries.keys == entries.keys &&
           additions.all? { |key, value| parsed.entries[key].abstract.to_s == value }
      raise "Abstract update failed BibTeX validation"
    end

    Tempfile.create([".abstracts", ".bib"], File.dirname(file)) do |tmp|
      tmp.write(updated)
      tmp.chmod(File.stat(file).mode & 0o777)
      tmp.close
      raise "Bibliography changed during extraction" unless File.read(file) == original
      File.rename(tmp.path, file)
    end
  end
end

Jekyll::Hooks.register :site, :post_read, priority: :high do |site|
  PublicationAbstracts.update(site)
end
