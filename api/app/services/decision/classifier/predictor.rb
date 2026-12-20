module Decision
  module Classifier
    # Applies stored weights to a text. Stateless apart from the loaded payload.
    class Predictor
      def initialize(payload)
        @vocab = payload["vocab"]
        @idf = payload["idf"]
        @terms = @vocab.invert
        @heads = payload["heads"].transform_values { |head| LogisticRegression.from_h(head) }
      end

      def predict(text)
        vec = Features.vectorize(text, @vocab, @idf)
        fields = {}
        confidences = {}
        distributions = {}
        @heads.each do |field, head|
          label, confidence, distribution = head.predict(vec)
          fields[field] = label
          confidences[field] = confidence.round(4)
          distributions[field] = distribution
        end
        { fields: fields, confidences: confidences, distributions: distributions, top_terms: top_terms(vec, fields["birim"]) }
      end

      private

      # Readable evidence for "Neden bu birim?": only whole-word features are shown.
      def top_terms(vec, birim)
        @heads["birim"].contributions(vec, birim, limit: 40)
                       .map { |index, weight| [ @terms[index], weight ] }
                       .select { |term, _| term.start_with?("w:", "b:") }
                       .first(6)
                       .map { |term, weight| { "term" => term.sub(/\A[wb]:/, "").tr("_", " "), "weight" => weight.round(3) } }
      end
    end
  end
end
