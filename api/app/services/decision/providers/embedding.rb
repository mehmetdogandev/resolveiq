module Decision
  module Providers
    # Decision model on sentence embeddings: an embedding model (local or Gemini)
    # turns the text into a vector, a small logistic regression picks the option.
    # No text is generated and no instruction in the request is followed.
    class Embedding
      def name = "embedding"
      def kind = "decision_model"

      def available?
        entry = Decision::Classifier::EmbeddingStore.current
        return [ false, "Embedding modeli eğitilmedi (bin/rails decision:train_embedding)" ] unless entry
        return [ false, "Model #{entry.identity} ile eğitildi, ayar #{Embedder.identity}; yeniden eğitin" ] unless entry.identity == Embedder.identity

        Embedder.available?
      end

      def model_name
        entry = Decision::Classifier::EmbeddingStore.current
        entry && "#{entry.model_name} (#{entry.identity})"
      end

      def decide(text:, context: {})
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        entry = Decision::Classifier::EmbeddingStore.current
        raise ProviderError, "Eğitilmiş embedding modeli yok" unless entry

        vec = Embedder.embed([ text ]).first
        sparse = Decision::Classifier::EmbeddingTrainer.to_sparse(vec)
        fields = {}
        confidences = {}
        distribution = nil
        entry.heads.each do |field, head|
          label, confidence, dist = head.predict(sparse)
          fields[field] = label
          confidences[field] = confidence.round(4)
          distribution = dist if field == "birim"
        end

        Result.new(
          fields: fields, confidences: confidences, provider: name, model: model_name,
          latency_ms: ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round,
          tokens_in: 0, tokens_out: 0, cost_usd: 0,
          explanation: {
            "kind" => "embedding",
            "similar_examples" => similar(vec, entry.neighbors),
            "distribution" => distribution,
            "confidence_source" => "Softmax olasılığı (model çıktısı)"
          }
        )
      end

      private

      # Nearest labeled training requests by cosine similarity (vectors are unit length).
      def similar(vec, neighbors, limit: 3)
        neighbors.map { |text, birim, other| [ text, birim, vec.each_with_index.sum { |v, i| v * other[i] } ] }
                 .max_by(limit) { |_, _, score| score }
                 .map { |text, birim, score| { "text" => text.truncate(110), "birim" => Schema.label("birim", birim), "similarity" => score.round(3) } }
      end
    end
  end
end
