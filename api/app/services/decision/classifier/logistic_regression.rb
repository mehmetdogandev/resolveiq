module Decision
  module Classifier
    # Multinomial (softmax) logistic regression trained with seeded SGD.
    # Dependency-free and deterministic: same data + same seed => same weights.
    class LogisticRegression
      attr_reader :classes, :weights, :bias

      def initialize(classes:, weights: nil, bias: nil, dims: nil)
        @classes = classes
        @weights = weights || Array.new(classes.size) { Array.new(dims, 0.0) }
        @bias = bias || Array.new(classes.size, 0.0)
      end

      def self.train(vectors, labels, classes:, dims:, epochs: 80, learning_rate: 1.0, l2: 2e-4, seed: 42)
        model = new(classes: classes, dims: dims)
        model.fit(vectors, labels, epochs: epochs, learning_rate: learning_rate, l2: l2, seed: seed)
        model
      end

      def fit(vectors, labels, epochs:, learning_rate:, l2:, seed:)
        rng = Random.new(seed)
        targets = labels.map { |label| classes.index(label) }
        counts = targets.tally
        # Balanced class weights so rare classes (risk=var, cevaplayan=bot) are not ignored.
        class_weight = classes.each_index.map { |c| counts[c] ? targets.size.to_f / (classes.size * counts[c]) : 0.0 }
        order = (0...vectors.size).to_a

        epochs.times do |epoch|
          rate = learning_rate / (1 + 0.03 * epoch)
          order.shuffle!(random: rng)
          order.each do |i|
            vec = vectors[i]
            probs = probabilities(vec)
            scale = class_weight[targets[i]]
            classes.each_index do |c|
              gradient = (probs[c] - (c == targets[i] ? 1.0 : 0.0)) * scale
              next if gradient.abs < 1e-9

              row = @weights[c]
              vec.each { |index, value| row[index] -= rate * (gradient * value + l2 * row[index]) }
              @bias[c] -= rate * gradient
            end
          end
        end
        self
      end

      def scores(vec)
        classes.each_index.map do |c|
          row = @weights[c]
          @bias[c] + vec.sum { |index, value| row[index] * value }
        end
      end

      def probabilities(vec)
        raw = scores(vec)
        max = raw.max
        exps = raw.map { |s| Math.exp(s - max) }
        total = exps.sum
        exps.map { |e| e / total }
      end

      # => [label, confidence, { label => probability }]
      def predict(vec)
        probs = probabilities(vec)
        best = probs.each_with_index.max_by { |p, _| p }.last
        [ classes[best], probs[best], classes.zip(probs.map { |p| p.round(4) }).to_h ]
      end

      # Features that pushed the decision toward +label+, strongest first.
      def contributions(vec, label, limit: 6)
        row = @weights[classes.index(label)]
        vec.map { |index, value| [ index, row[index] * value ] }.select { |_, c| c.positive? }.max_by(limit) { |_, c| c }
      end

      def to_h
        { "classes" => classes, "weights" => weights.map { |row| row.map { |w| w.round(5) } }, "bias" => bias.map { |b| b.round(5) } }
      end

      def self.from_h(hash)
        new(classes: hash["classes"], weights: hash["weights"], bias: hash["bias"])
      end
    end
  end
end
