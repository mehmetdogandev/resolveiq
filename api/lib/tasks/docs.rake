namespace :docs do
  desc "Build the synthetic product manuals and policy PDFs from db/seed_docs/source/*.yml"
  task build_pdfs: :environment do
    require_relative "seed_docs_builder"
    SeedDocsBuilder.build_all.each { |path| puts "#{File.basename(path)}  #{(File.size(path) / 1024.0).round} KB" }
  end

  desc "Load db/seed_docs/pdf into the database (idempotent: same SHA-256 is skipped)"
  task seed: :environment do
    puts DocumentSeed.run!.to_json
  end
end
