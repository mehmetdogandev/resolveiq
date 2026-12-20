module Decision
  module Classifier
    # Turns a request text into sparse TF-IDF features: Turkish-folded word stems,
    # word bigrams and in-word character 4-grams (robust to typos and chat spelling).
    module Features
      MAX_VOCAB = 3500
      MIN_DF = 2

      module_function

      def fold(text)
        text.to_s.downcase(:turkic).gsub(/[çğıöşüâîû]/, SimilarityIndex::FOLD)
      end

      def terms(text)
        folded = fold(text)
        words = SimilarityIndex.tokens(text)
        out = words.map { |w| "w:#{w}" }
        words.each_cons(2) { |a, b| out << "b:#{a}_#{b}" }
        folded.scan(/[a-z0-9]+/).each do |word|
          next if word.length < 4

          padded = "^#{word}$"
          (0..padded.length - 4).each { |i| out << "c:#{padded[i, 4]}" }
        end
        out << "m:exclaim" if text.to_s.count("!") >= 2
        out << "m:caps" if text.to_s.scan(/\b[A-ZÇĞİÖŞÜ]{4,}\b/).size >= 2
        out << "m:short" if folded.length < 40
        out << "m:url" if folded.match?(%r{https?://|www\.})
        out
      end

      # Returns [vocab(term => index), idf(array)] built from training texts only.
      def build_vocabulary(texts)
        df = Hash.new(0)
        texts.each { |text| terms(text).uniq.each { |term| df[term] += 1 } }
        kept = df.select { |_, count| count >= MIN_DF }.sort_by { |term, count| [ -count, term ] }.first(MAX_VOCAB)
        vocab = kept.each_with_index.to_h { |(term, _), index| [ term, index ] }
        n = texts.size.to_f
        idf = kept.map { |(_, count)| (Math.log((n + 1) / (count + 1)) + 1).round(5) }
        [ vocab, idf ]
      end

      # Sparse, L2-normalized vector: { index => weight }.
      def vectorize(text, vocab, idf)
        counts = Hash.new(0)
        terms(text).each do |term|
          index = vocab[term]
          counts[index] += 1 if index
        end
        vec = counts.to_h { |index, count| [ index, (1 + Math.log(count)) * idf[index] ] }
        norm = Math.sqrt(vec.values.sum { |v| v * v })
        norm.zero? ? {} : vec.transform_values { |v| v / norm }
      end
    end
  end
end
