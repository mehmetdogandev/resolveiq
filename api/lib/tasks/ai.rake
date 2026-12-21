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

# `bin/rails ai:eval -- --dry-run` : rake would treat "--dry-run" after "--" as a task name.
ARGV.select { |arg| arg.start_with?("--") }.each { |arg| task(arg.to_sym) { } } if ARGV.include?("ai:eval")

namespace :ai do
  desc "Evaluate rules / Gemini decision chain / full system on db/eval/tickets.yml -> docs/eval-results.md. " \
       "No API calls: `bin/rails ai:eval -- --dry-run` or DRY_RUN=1. Options: LIMIT=20 PATHS=rules,system EVAL_RPM=30"
  task eval: :environment do
    dry = ARGV.include?("--dry-run") || ENV["DRY_RUN"] == "1"
    out = ENV["EVAL_OUT"].presence || Rails.root.join("..", "docs", dry ? "eval-results-dry-run.md" : "eval-results.md")
    report = Decision::Evaluation.run(dry_run: dry, limit: ENV["LIMIT"]&.to_i, paths: (ENV["PATHS"] || "rules,gemini,system").split(","), out: out)
    puts report[:markdown]
    puts "Yazıldı: #{report[:path]}"
  end
end
