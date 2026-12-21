module Decision
  module Classifier
    # Trains one logistic-regression head per decision field from decision_examples
    # (train split + human corrections) and stores the weights as the active model.
    module Trainer
      SEED = 42

      module_function

      def train!(examples: DecisionExample.train.order(:id).to_a, activate: true)
        raise ArgumentError, "Eğitim için etiketli örnek yok. Önce `bin/rails decision:seed` çalıştırın." if examples.empty?

        payload = fit(examples.map(&:text), examples.map(&:labels))
        model = nil
        DecisionModel.transaction do
          DecisionModel.active.where(feature_type: "tfidf").update_all(active: false) if activate
          model = DecisionModel.create!(
            name: "tfidf-logreg-#{Time.current.strftime('%Y%m%d%H%M%S')}",
            feature_type: "tfidf",
            payload: payload,
            trained_on: examples.size,
            active: activate,
            metrics: {}
          )
        end
        model.update!(metrics: validation_metrics(model))
        Store.reset!
        model
      end

      # Pure function (no database): used by the trainer and by tests.
      def fit(texts, label_rows)
        vocab, idf = Features.build_vocabulary(texts)
        vectors = texts.map { |text| Features.vectorize(text, vocab, idf) }
        heads = Schema::FIELDS.to_h do |field, classes|
          labels = label_rows.map { |row| row[field] }
          [ field, LogisticRegression.train(vectors, labels, classes: classes, dims: vocab.size, seed: SEED).to_h ]
        end
        { "vocab" => vocab, "idf" => idf, "heads" => heads, "seed" => SEED }
      end

      def validation_metrics(model)
        rows = DecisionExample.validation.order(:id).to_a
        return {} if rows.empty?

        predictor = Predictor.new(model.payload)
        Schema::FIELD_NAMES.to_h do |field|
          hits = rows.count { |row| predictor.predict(row.text)[:fields][field] == row[field] }
          [ "validation_accuracy_#{field}", (hits.to_f / rows.size).round(3) ]
        end.merge("validation_size" => rows.size)
      end
    end
  end
end
