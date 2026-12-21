namespace :decision do
  desc "Load decision-layer seed (units, agents, KB, 300+ labeled requests) and train the classifier"
  task seed: :environment do
    DemoSeed.run! if User.count.zero?
    puts JSON.pretty_generate(DecisionSeed.run!)
  end

  desc "Wipe decision-layer data and rebuild it from the seed files"
  task reset: :environment do
    DemoSeed.run! if User.count.zero?
    puts JSON.pretty_generate(DecisionSeed.reset!)
  end

  desc "Retrain the classic classifier from the training split + human corrections"
  task train: :environment do
    model = Decision::Classifier::Trainer.train!
    puts JSON.pretty_generate(model.summary_json)
  end

  desc "Embed the labeled requests (Ollama or Gemini) and train the embedding classifier"
  task train_embedding: :environment do
    model = Decision::Classifier::EmbeddingTrainer.train!
    puts JSON.pretty_generate(model.summary_json)
  end

  desc "Call each configured provider once with a sample request (verifies keys and structured output)"
  task smoke: :environment do
    text = "Aldığım bataryanın şarjı 3 ayda %20'ye düştü, garantiden değişim yapılır mı?"
    Decision::Providers.status.each do |status|
      unless status[:available]
        puts "#{status[:name].ljust(11)} ATLANDI  #{status[:reason]}"
        next
      end
      begin
        result = Decision::Providers.build(status[:name]).decide(text: text, context: { kb_titles: KnowledgeArticle.published.pluck(:title) })
        problems = result.schema_errors
        puts "#{status[:name].ljust(11)} #{problems.empty? ? 'TAMAM  ' : 'ŞEMA HATASI'} model=#{result.model} #{result.latency_ms}ms #{result.fields.to_json} #{problems.join('; ')}"
      rescue StandardError => e
        puts "#{status[:name].ljust(11)} HATA    #{e.class}: #{e.message.truncate(200)}"
      end
    end
  end

  desc "Benchmark providers on the fixed test split. Usage: bin/rails 'decision:benchmark[classifier,gemini,ollama]'"
  task :benchmark, [ :providers ] => :environment do |_, args|
    names = (args[:providers] || ENV["PROVIDERS"] || "classifier").split(/[,\s]+/) + args.extras
    report = Decision::Benchmark.run(names: names.uniq)
    puts report[:markdown]
    puts "\nYazıldı: #{report[:paths].join(', ')}"
  end
end
