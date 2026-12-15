class DocsController < ApplicationController
  DOCS_DIR = Rails.root.join('db', 'docs').freeze

  LANGS = %w[ruby cpp].freeze

  def show
    lang = normalize_lang
    path = DOCS_DIR.join("#{lang}.json")
    unless File.exist?(path)
      render json: { error: "docs for #{lang} not found" }, status: 404
      return
    end

    # The client reads `data.entries`, so keep the dataset envelope and only add the derived
    # index the browser builds anyway.
    render json: JSON.parse(File.read(path, encoding: 'utf-8'))
  end

  def search
    lang = normalize_lang
    query = params[:q].to_s.strip

    if lang.nil? || query.empty?
      render json: { error: 'language and query required' }, status: 400
      return
    end

    path = DOCS_DIR.join("#{lang}.json")
    unless File.exist?(path)
      render json: { error: "docs for #{lang} not found" }, status: 404
      return
    end

    dataset = JSON.parse(File.read(path, encoding: 'utf-8'))
    entries = dataset.is_a?(Hash) ? Array(dataset['entries']) : Array(dataset)

    q = query.downcase
    hits = entries.select do |entry|
      [entry['symbol'], entry['receiver'], entry['signature'], entry['summary'], entry['gotchas']]
        .compact.join(' ').downcase.include?(q)
    end.take(20)

    render json: { lang: lang, query: query, entries: hits }
  end

  private

  # /api/docs/:lang gives :lang; keep :language as an alias for older links.
  def normalize_lang
    lang = (params[:lang] || params[:language]).to_s.strip.downcase
    LANGS.include?(lang) ? lang : nil
  end
end
