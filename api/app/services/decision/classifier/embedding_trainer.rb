module Decision
  module Classifier
    # Same logistic-regression heads as the TF-IDF classifier, but trained on dense
    # sentence embeddings. Vectors are cached on decision_examples per embedding model.
    module EmbeddingTrainer
      FEATURE_TYPE = "embedding".freeze
      # Dense unit vectors have small components, so they need a larger step than sparse TF-IDF.
      HYPER = { epochs: 60, learning_rate: 4.0, l2: 1e-5 }.freeze

      module_function

      def train!(examples: DecisionExample.train.order(:id).to_a)
        raise ArgumentError, "Eğitim için etiketli örnek yok. Önce `bin/rails decision:seed` çalıştırın." if examples.empty?

        ok, reason = Embedder.available?
        raise ArgumentError, "Embedding üretilemiyor: #{reason}" unless ok

        ensure_embeddings!(examples + DecisionExample.validation.to_a)
        examples.each(&:reload)
        payload = fit(examples.map(&:embedding), examples.map(&:labels)).merge("embedding" => Embedder.identity)

        model = nil
        DecisionModel.transaction do
          DecisionModel.active.where(feature_type: FEATURE_TYPE).update_all(active: false)
          model = DecisionModel.create!(
            name: "embed-logreg-#{Time.current.strftime('%Y%m%d%H%M%S')}", feature_type: FEATURE_TYPE,
            payload: payload, trained_on: examples.size, active: true, metrics: {}
          )
        end
        model.update!(metrics: validation_metrics(model).merge("embedding" => Embedder.identity))
        EmbeddingStore.reset!
        model
      end

      # Pure function: vectors (arrays) + label rows -> heads.
      def fit(vectors, label_rows, **hyper)
        dims = vectors.first.size
        sparse = vectors.map { |vec| to_sparse(vec) }
        heads = Schema::FIELDS.to_h do |field, classes|
          labels = label_rows.map { |row| row[field] }
          [ field, LogisticRegression.train(sparse, labels, classes: classes, dims: dims, seed: Trainer::SEED, **HYPER.merge(hyper)).to_h ]
        end
        { "heads" => heads, "dims" => dims, "seed" => Trainer::SEED }
      end

      def to_sparse(vec)
        vec.each_with_index.to_h { |value, index| [ index, value ] }
      end

      def ensure_embeddings!(examples)
        identity = Embedder.identity
        missing = examples.reject { |e| e.embedding_model == identity && e.embedding.present? }
        missing.each_slice(Embedder::BATCH) do |slice|
          Embedder.embed(slice.map(&:text), patient: true).each_with_index do |vec, i|
            slice[i].update_columns(embedding: vec, embedding_model: identity)
          end
        end
        missing.size
      end

      def validation_metrics(model)
        rows = DecisionExample.validation.where(embedding_model: model.payload["embedding"]).order(:id).to_a
        return {} if rows.empty?

        heads = model.payload["heads"].transform_values { |head| LogisticRegression.from_h(head) }
        Schema::FIELD_NAMES.to_h do |field|
          hits = rows.count { |row| heads[field].predict(to_sparse(row.embedding)).first == row[field] }
          [ "validation_accuracy_#{field}", (hits.to_f / rows.size).round(3) ]
        end.merge("validation_size" => rows.size)
      end
    end
  end
end
