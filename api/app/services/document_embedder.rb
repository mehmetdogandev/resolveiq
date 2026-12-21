# Optional dense vectors for document passages (GEMINI_EMBEDDINGS=1), task type
# RETRIEVAL. Vectors are stored as float arrays next to the passage; without
# pgvector the cosine similarity is computed in Ruby.
module DocumentEmbedder
  MODEL = "gemini-embedding-001".freeze

  class << self
    attr_accessor :test_embedder
  end

  module_function

  def enabled?
    return test_embedder.present? if Rails.env.test?

    ENV["GEMINI_EMBEDDINGS"].to_s == "1" && Llm.gemini_key.present?
  end

  def embed_document(document)
    document.chunks.where(embedding: nil).each_slice(4) do |slice|
      vectors = embed(slice.map(&:content), task: "RETRIEVAL_DOCUMENT", patient: true)
      slice.each_with_index { |chunk, i| chunk.update_columns(embedding: vectors[i], embedding_model: MODEL) }
    end
  rescue Decision::ProviderError, Llm::Error => e
    # Passages stay searchable by TF-IDF; vectors can be filled in later.
    Rails.logger.warn("[DocumentEmbedder] #{e.class}: #{e.message}")
  end

  def embed_query(text)
    embed([ text ], task: "RETRIEVAL_QUERY").first
  rescue Decision::ProviderError, Llm::Error
    nil
  end

  def embed(texts, task:, patient: false)
    return test_embedder.call(texts) if Rails.env.test?

    Decision::Embedder.with_quota_wait(patient) do
      uri = URI("#{Llm::GeminiClient::BASE}/models/#{MODEL}:batchEmbedContents")
      requests = texts.map { |text| { model: "models/#{MODEL}", content: { parts: [ { text: text.to_s.first(2000) } ] }, taskType: task } }
      body = Decision::Embedder.post(uri, { requests: requests }, { "x-goog-api-key" => Llm.gemini_key })
      Array(body["embeddings"]).map { |e| Decision::Embedder.normalize(e["values"]) }
    end
  end
end
