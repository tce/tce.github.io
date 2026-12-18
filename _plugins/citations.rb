require "json"
require "net/http"
require "nokogiri"
require "bibtex"

module ScholarCitations
  def self.fetch(user)
    works = {}
    Net::HTTP.start("scholar.google.com", 443, use_ssl: true,
                    open_timeout: 5, read_timeout: 10) do |http|
      offset = 0
      loop do
        query = { user: user, hl: "en", pagesize: 100 }
        query[:cstart] = offset if offset.positive?
        response = http.get("/citations?#{URI.encode_www_form(query)}")
        response.value
        page = Nokogiri::HTML(response.body)
        rows = page.css("tr.gsc_a_tr")
        more = page.at_css("#gsc_bpf_more")
        raise "Unexpected Scholar response" if rows.empty? || !more

        rows.each do |row|
          link = row.at_css(".gsc_a_at")
          id = link["href"][/citation_for_view=#{Regexp.escape(user)}:([\w-]+)/, 1]
          raise "Missing or repeated Scholar ID" if !id || works.key?(id)

          count = row.at_css(".gsc_a_ac").text.delete(",").strip
          works[id] = { "title" => link.text, "year" => row.at_css(".gsc_a_y").text.strip,
                        "count" => count.empty? ? 0 : Integer(count) }
        end
        break if more.key?("disabled")
        offset += rows.size
      end
    end
    works
  end

  def self.snapshot(key)
    cache = Jekyll::Cache.new("ScholarCitations")
    begin
      result = yield
    rescue StandardError => e
      Jekyll.logger.warn "Citations:", "#{key}: #{e.message}. Using cached counts."
      return cache[key] if cache.key?(key)
      return nil
    end
    cache[key] = result
    result
  end

  def self.normalize(title)
    title.to_s.downcase.gsub(/[^a-z0-9]/, "")
  end

  def self.get_json(host, path)
    response = Net::HTTP.start(host, 443, use_ssl: true, open_timeout: 5, read_timeout: 10) do |http|
      http.get(path)
    end
    response.value
    JSON.parse(response.body)
  end

  def self.semantic(author)
    works = {}
    offset = 0
    loop do
      path = "/graph/v1/author/#{author}/papers?fields=title,year,citationCount&limit=100"
      path += "&offset=#{offset}" if offset.positive?
      page = get_json("api.semanticscholar.org", path)
      page.fetch("data").each do |paper|
        works[paper.fetch("paperId")] = {
          "title" => paper["title"], "year" => paper["year"].to_s, "count" => paper["citationCount"]
        }
      end
      break unless page["next"]
      offset = page["next"]
    end
    works
  end

  def self.openalex(author)
    works = {}
    page = 1
    loop do
      path = "/works?filter=author.id:#{author}&select=id,title,publication_year,cited_by_count&per_page=200"
      path += "&page=#{page}" if page > 1
      result = get_json("api.openalex.org", path)
      result.fetch("results").each do |paper|
        works[paper.fetch("id").split("/").last] = {
          "title" => paper["title"], "year" => paper["publication_year"].to_s,
          "count" => paper["cited_by_count"]
        }
      end
      break if page * 200 >= result.fetch("meta").fetch("count")
      page += 1
    end
    works
  end

  def self.compare(best, entries, source, known, works)
    works ||= {}
    index = works.keys.group_by { |id| [normalize(works[id]["title"]), works[id]["year"]] }
    entries.each do |key, entry|
      id = known.dig(key, "id")
      candidates = index[[normalize(entry.title), entry.year.to_s]]
      id ||= candidates.first if candidates&.one?
      next unless id

      # A fresh zero supersedes any older positive count for this record.
      count = works.dig(id, "count") || known.dig(key, "count")
      next unless count.to_i > best.dig(key, "count").to_i
      best[key] = { "id" => id, "count" => count, "source" => source }
    end
  end

  def self.update(site)
    data = site.data.fetch("citations")
    entries = BibTeX.open(site.in_source_dir("_bibliography", "papers.bib")).entries.transform_keys(&:to_s)
    best = {}
    user = site.config.fetch("scholar_userid")
    google = snapshot("google-#{user}") { fetch(user) }
    compare(best, entries, "Google Scholar", data.fetch("works"), google)

    data.fetch("profiles").each do |author, known|
      if author.start_with?("A")
        works = snapshot("openalex-#{author}") { openalex(author) }
        compare(best, entries, "OpenAlex", known, works)
      else
        works = snapshot("s2-#{author}") { semantic(author) }
        compare(best, entries, "Semantic Scholar", known, works)
      end
    end
    site.data["citations"] = { "works" => best }
    Jekyll.logger.info "Citations:", best.values.map { |work| work["source"] }.tally.inspect
  end
end

Jekyll::Hooks.register :site, :post_read do |site|
  ScholarCitations.update(site)
end
