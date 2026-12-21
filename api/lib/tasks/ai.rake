namespace :ai do
  desc "List the Gemini models this key can call (Google ListModels) and check the configured chains against it"
  task gemini_models: :environment do
    abort "GEMINI_API_KEY tanımlı değil (api/.env)" if Llm.gemini_key.blank?

    live = Llm::GeminiClient.list_models(api_key: Llm.gemini_key, force: true)
    text = live.select { |m| m[:generate] }.map { |m| m[:id] }
    puts "generateContent destekleyen modeller (#{text.size}):"
    text.each_slice(4) { |row| puts "  #{row.join('  ')}" }
    puts "embedContent: #{live.select { |m| m[:embed] }.map { |m| m[:id] }.join(', ')}"
    { "Karar zinciri" => Llm::GeminiModels.decision, "Üretim zinciri" => Llm::GeminiModels.generation }.each do |label, chain|
      puts "\n#{label}:"
      chain.each { |id| puts "  #{text.include?(id) ? 'VAR ' : 'YOK '} #{id}" }
    end
  end
end
