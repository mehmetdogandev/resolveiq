module Decision
  module Providers
    # The actual decision model: local TF-IDF + logistic regression. Free, fast,
    # deterministic, and it cannot be prompt-injected because it follows no instructions.
    class Classifier
      def name = "classifier"
      def kind = "decision_model"

      def available?
        Decision::Classifier::Store.current ? [ true, nil ] : [ false, "Eğitilmiş model yok (bin/rails decision:train)" ]
      end

      def model_name
        Decision::Classifier::Store.current&.last
      end

      def decide(text:, context: {})
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        predictor, model_name = Decision::Classifier::Store.current
        raise ProviderError, "Eğitilmiş sınıflandırıcı modeli yok" unless predictor

        prediction = predictor.predict(text)
        Result.new(
          fields: prediction[:fields],
          confidences: prediction[:confidences],
          provider: name,
          model: model_name,
          latency_ms: ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round,
          tokens_in: 0, tokens_out: 0, cost_usd: 0,
          explanation: {
            "kind" => "feature_weights",
            "top_terms" => prediction[:top_terms],
            "distribution" => prediction[:distributions]["birim"],
            "confidence_source" => "Softmax olasılığı (model çıktısı)"
          }
        )
      end
    end
  end
end
