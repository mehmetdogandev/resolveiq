module Decision
  module Classifier
    # Process-level cache of the active embedding model: its heads plus the labeled
    # training vectors used to show "most similar past requests" as the explanation.
    module EmbeddingStore
      Entry = Struct.new(:model_name, :identity, :heads, :neighbors, keyword_init: true)

      module_function

      def current
        model = DecisionModel.current(EmbeddingTrainer::FEATURE_TYPE)
        return nil unless model

        if @cached_id != model.id
          identity = model.payload["embedding"]
          @entry = Entry.new(
            model_name: model.name, identity: identity,
            heads: model.payload["heads"].transform_values { |head| LogisticRegression.from_h(head) },
            neighbors: DecisionExample.train.where(embedding_model: identity).where.not(embedding: nil)
                                      .pluck(:text, :birim, :embedding)
          )
          @cached_id = model.id
        end
        @entry
      end

      def reset!
        @cached_id = nil
        @entry = nil
      end
    end
  end
end
