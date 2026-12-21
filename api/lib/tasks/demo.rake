namespace :demo do
  desc "Wipe all data and rebuild the synthetic demo dataset"
  task reset: :environment do
    puts DemoSeed.reset!.to_json
    puts DecisionSeed.reset!.to_json
    puts DocumentSeed.reset!.to_json
    puts OrderSeed.reset!.to_json
  end
end
