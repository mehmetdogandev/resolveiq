module Decision
  module Classifier
    # Process-level cache of the active model's predictor.
    module Store
      module_function

      def current
        model = DecisionModel.current
        return nil unless model

        if @cached_id != model.id
          @predictor = Predictor.new(model.payload)
          @cached_id = model.id
          @model_name = model.name
        end
        [ @predictor, @model_name ]
      end

      def reset!
        @cached_id = nil
        @predictor = nil
      end
    end
  end
end
